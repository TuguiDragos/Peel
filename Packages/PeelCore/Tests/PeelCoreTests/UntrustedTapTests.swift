import Foundation
@testable import PeelCore
import Testing

struct UntrustedTapTests {
    private static func installed(read: Bool) -> Data {
        let definition = read
            ? #""name": ["Tidepool"], "desc": "A made-up app", "homepage": "https://example.org/", "url": "https://example.org/Tidepool-2.0.zip", "ruby_source_path": "Casks/tidepool.rb""#
            : #""name": [], "desc": null, "homepage": null, "url": "", "ruby_source_path": null"#
        return Data("""
            {"formulae": [], "casks": [{"token": "tidepool", "full_token": "example/test/tidepool",
            "tap": "example/test", \(definition), "version": "2.0", "installed": "2.0", "outdated": false,
            "artifacts": [{"app": ["Tidepool.app"], "target": "/Applications/Tidepool.app"}]}]}
            """.utf8)
    }

    @Test func aCaskHomebrewCouldNotReadNamesItsTapOnlyWhileHomebrewDoesNotTrustIt() throws {
        let refused = try #require(Homebrew.parseInstalled(Self.installed(read: false))?.first)
        let read = try #require(Homebrew.parseInstalled(Self.installed(read: true))?.first)

        #expect(refused.tapWithoutDefinition == "example/test")
        #expect(read.tapWithoutDefinition == nil)
        #expect(refused.noting(untrustedTaps: ["example/test"]).untrustedTap == "example/test")
        #expect(refused.noting(untrustedTaps: []).untrustedTap == nil)
        #expect(read.noting(untrustedTaps: ["example/test"]).untrustedTap == nil)
    }

    @Test func readsWhichInstalledTapsHomebrewDoesNotTrust() {
        let info = Data(#"""
            [{"name": "example/test", "installed": true, "trusted": false},
             {"name": "example/other", "installed": true, "trusted": true},
             {"name": "example/gone", "installed": false, "trusted": false}]
            """#.utf8)

        #expect(Homebrew.untrustedTaps(inTapInfo: info) == ["example/test"])
        #expect(Homebrew.untrustedTaps(inTapInfo: Data("not json".utf8)).isEmpty)
    }

    /// A Cellar with `folders`, each a formula and its version, and in each the receipt Homebrew 7.0.22 writes.
    private func cellar(
        _ folders: [String], in directory: borrowing TemporaryDirectory, installed: Date = .distantPast,
        onRequest: Bool = true
    ) throws -> URL {
        for folder in folders {
            try directory.file("Cellar/\(folder)/INSTALL_RECEIPT.json", contents: Data("""
                {"installed_on_request": \(onRequest), "time": \(Int(installed.timeIntervalSince1970)),
                "runtime_dependencies": [{"full_name": "jq", "declared_directly": true},
                {"full_name": "oniguruma", "declared_directly": false}],
                "source": {"tap": "example/test", "spec": "stable"}}
                """.utf8))
        }
        return directory.url.appending(path: "Cellar", directoryHint: .isDirectory)
    }

    private static func answer(naming formulae: String...) -> Data {
        Data(#"{"formulae": [\#(formulae.joined(separator: ", "))], "casks": []}"#.utf8)
    }

    private static let jq = #"{"name": "jq", "full_name": "jq", "versions": {"stable": "1.8.1"}, "installed": [{"version": "1.8.1"}]}"#

    @Test func aFormulaHomebrewLeavesOutIsListedFromItsReceipt() throws {
        let directory = try TemporaryDirectory()
        let cellar = try cellar(["jq/1.8.1", "tide/1.9", "tide/1.10"], in: directory)

        let packages = try #require(Homebrew.parseInstalled(Self.answer(naming: Self.jq), cellar: cellar))

        #expect(packages.map(\.name) == ["jq", "tide"])
        #expect(packages.map(\.isUnread) == [false, true])
        let tide = try #require(packages.last)
        #expect(tide.kind == .formula && tide.fullName == "example/test/tide" && tide.installedVersion == "1.10")
        #expect(Homebrew.uninstallWords(for: tide) == ["uninstall", "--formula", "--force"])
        #expect(tide.dependencies == ["jq"] && tide.isInstalledOnRequest && !tide.isOutdated)
        #expect(tide.noting(untrustedTaps: ["example/test"]).untrustedTap == "example/test")
    }

    @Test func aFormulaHomebrewReadUnderAnotherNameIsListedOnce() throws {
        let directory = try TemporaryDirectory()
        let cellar = try cellar(["old-tide/1.0", "tide@1/1.0"], in: directory)
        let tide = #"{"name": "tide", "oldnames": ["old-tide"], "aliases": ["tide@1"], "versions": {}, "installed": []}"#

        #expect(Homebrew.parseInstalled(Self.answer(naming: tide), cellar: cellar)?.map(\.name) == ["tide"])
    }

    @Test func aFormulaInstalledSinceHomebrewWasAskedIsNotLeftOut() throws {
        let directory = try TemporaryDirectory()
        let cellar = try cellar(["tide/1.0"], in: directory, installed: .now)

        #expect(Homebrew.parseInstalled(Self.answer(), cellar: cellar, askedAt: .now - 60)?.isEmpty == true)
    }

    @Test func aFormulaWithNoReceiptIsListedWithNoTap() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Cellar/tide/1.0/bin")
        let cellar = directory.url.appending(path: "Cellar", directoryHint: .isDirectory)

        let tide = try #require(Homebrew.parseInstalled(Self.answer(), cellar: cellar)?.first)

        #expect(tide.name == "tide" && tide.fullName == "tide" && tide.isUnread && tide.tapWithoutDefinition == nil)
    }

    @Test func aBrewfileAlsoNamesTheFormulaeHomebrewLeavesOut() throws {
        let directory = try TemporaryDirectory()
        let asked = try cellar(["tide/1.0", "a\"; system(\"true\") #/1.0"], in: directory)
        let needed = try TemporaryDirectory()
        let cellars = [asked, try cellar(["dependency/1.0"], in: needed, onRequest: false)]
        let unread = try cellars.flatMap { try #require(Homebrew.parseInstalled(Self.answer(), cellar: $0)) }

        #expect(unread.count == 3)
        #expect(Homebrew.brewfile("tap \"example/test\"\nbrew \"jq\"", alsoNaming: unread) == """
            tap "example/test"
            brew "jq"
            # Homebrew left these out, since it could not read them.
            brew "example/test/tide"

            """)
        #expect(Homebrew.brewfile("brew \"jq\"\n", alsoNaming: []) == "brew \"jq\"\n")
    }
}
