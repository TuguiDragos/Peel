import Foundation
@testable import PeelCore
import Testing

struct KnownCasksTests {
    private func app(_ name: String, _ bundleIdentifier: String) -> InstalledApp {
        InstalledApp(
            url: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory),
            bundleIdentifier: bundleIdentifier,
            name: name
        )
    }

    @Test func guessesTheNameHomebrewWouldUse() {
        #expect(CaskEvidence.tokens(for: app("Visual Studio Code", "com.microsoft.VSCode")).first == "visual-studio-code")
        #expect(CaskEvidence.tokens(for: app("iTerm2", "com.googlecode.iterm2")).first == "iterm2")
        #expect(CaskEvidence.tokens(for: app("YouTube to MP3", "com.mediahuman.y")).first == "youtube-to-mp3")
        #expect(CaskEvidence.tokens(for: app("1Password", "com.1password.1password")).first == "1password")
        // Punctuation collapses to one hyphen and never trails.
        #expect(CaskEvidence.tokens(for: app("Adobe  Photoshop!", "com.adobe.ps")).first == "adobe-photoshop")
        #expect(CaskEvidence.tokens(for: app("Zoom.us", "us.zoom.xos")).first == "zoom-us")
    }

    /// Homebrew's token does not always follow the app's name, so several spellings are tried. Each one is
    /// only a guess until the cask proves it is this app.
    @Test func triesTheSpellingsHomebrewActuallyUses() {
        #expect(CaskEvidence.tokens(for: app("AltTab", "com.lwouis.alt-tab-macos")).contains("alt-tab"))
        #expect(CaskEvidence.tokens(for: app("Hidden Bar", "com.dwarvesv.minimalbar")).contains("hiddenbar"))
        #expect(CaskEvidence.tokens(for: app("HandBrake", "fr.handbrake.HandBrake")).contains("handbrake-app"))
        #expect(CaskEvidence.tokens(for: app("Numi", "com.dmitrynikolaev.numi")) == ["numi", "numi-app"])
        #expect(CaskEvidence.tokens(for: app("YouTube to MP3", "com.mediahuman.y")).first == "youtube-to-mp3")
        #expect(CaskEvidence.tokens(for: app("iTerm2", "com.googlecode.iterm2")).contains("iterm2"))
    }

    /// A guessed name is never believed on its own: the cask has to prove it is this app.
    @Test func believesACaskOnlyWhenItProvesItIsTheApp() {
        let code = app("Visual Studio Code", "com.microsoft.VSCode")

        let byAppName = HomebrewPackage(name: "visual-studio-code", kind: .cask, appNames: ["Visual Studio Code.app"])
        #expect(CaskEvidence.proves(byAppName, isThe: code))

        let byQuit = HomebrewPackage(name: "visual-studio-code", kind: .cask, quitIdentifiers: ["com.microsoft.VSCode"])
        #expect(CaskEvidence.proves(byQuit, isThe: code))

        let unrelated = HomebrewPackage(name: "visual-studio-code", kind: .cask, appNames: ["Something Else.app"], quitIdentifiers: ["com.other.thing"])
        #expect(!CaskEvidence.proves(unrelated, isThe: code), "a cask that names another app was believed")

        let nothing = HomebrewPackage(name: "visual-studio-code", kind: .cask)
        #expect(!CaskEvidence.proves(nothing, isThe: code), "a cask that proves nothing was believed")

        let formula = HomebrewPackage(name: "visual-studio-code", kind: .formula, appNames: ["Visual Studio Code.app"])
        #expect(!CaskEvidence.proves(formula, isThe: code))
    }

    /// A cask that installs its app through a package has no app artifact to match, so its installer receipt
    /// is the proof.
    @Test func believesAPackageCaskWhenItsReceiptIsOnThisMac() {
        let adguard = app("AdGuard", "com.adguard.mac.adguard")
        let cask = HomebrewPackage(name: "adguard", kind: .cask, packageIdentifiers: ["com.adguard.mac.adguard-pkg"])

        #expect(CaskEvidence.proves(cask.noting(receipts: ["com.adguard.mac.adguard-pkg"]), isThe: adguard))
        #expect(!CaskEvidence.proves(cask, isThe: adguard), "a receipt that isn't installed was believed")
        #expect(!CaskEvidence.proves(cask.noting(receipts: ["com.someone.else"]), isThe: adguard))

        let wrongVendor = HomebrewPackage(name: "adguard", kind: .cask, packageIdentifiers: ["com.other.vendor-pkg"])
        #expect(!CaskEvidence.proves(wrongVendor.noting(receipts: ["com.other.vendor-pkg"]), isThe: adguard))

        // A receipt proves the app only if the app's identifier ends there or a separator follows it:
        // `com.adguard.mac.adguard2` is another product.
        let neighbor = HomebrewPackage(name: "adguard", kind: .cask, packageIdentifiers: ["com.adguard.mac.adguard2.pkg"])
        #expect(!CaskEvidence.proves(neighbor.noting(receipts: ["com.adguard.mac.adguard2.pkg"]), isThe: adguard))
    }

    /// Which receipts are installed is noted on the cask where they are known (`noting(receipts:)`), so every
    /// place that uses the cask (an uninstall, the inventory, an update check) reaches the same answer.
    @Test func aCaskProvenByItsReceiptStillGivesEvidence() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("home/Library/Application Support/AdGuard")
        let adguard = app("AdGuard", "com.adguard.mac.adguard")
        let cask = HomebrewPackage(
            name: "adguard",
            kind: .cask,
            leftoverPatterns: ["~/Library/Application Support/AdGuard"],
            packageIdentifiers: ["com.adguard.mac.adguard-pkg"]
        )
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)

        #expect(CaskEvidence.evidence(for: adguard, casks: [cask], home: home) == nil)
        let noted = cask.noting(receipts: ["com.adguard.mac.adguard-pkg"])
        let combined = CaskEvidence.combined(installed: [noted], known: [])
        #expect(CaskEvidence.evidence(for: adguard, casks: combined, home: home)?.items.count == 1)
        #expect(CaskEvidence.cask(for: adguard, in: combined) != nil)
    }

    /// Two real casks install a `Caffeine.app`: `caffeine` quits `com.intelliscapesolutions.caffeine`, and
    /// `domzilla-caffeine` quits `net.domzilla.caffeine`. A file name is not proof against an identifier that
    /// says otherwise.
    @Test func aBundleNameIsNotEnoughWhenTheCaskQuitsSomeoneElse() {
        let domzilla = app("Caffeine", "net.domzilla.caffeine")
        let other = HomebrewPackage(name: "caffeine", kind: .cask, appNames: ["Caffeine.app"], quitIdentifiers: ["com.intelliscapesolutions.caffeine"])
        let own = HomebrewPackage(name: "domzilla-caffeine", kind: .cask, appNames: ["Caffeine.app"], quitIdentifiers: ["net.domzilla.caffeine"])
        let silent = HomebrewPackage(name: "caffeine", kind: .cask, appNames: ["Caffeine.app"])

        #expect(!CaskEvidence.proves(other, isThe: domzilla), "another product's cask was believed on the bundle's file name")
        #expect(CaskEvidence.proves(own, isThe: domzilla))
        #expect(CaskEvidence.proves(silent, isThe: domzilla))
    }

    @Test func aBundleNameIsNotEnoughWhenTheCasksPathsAreNamedForSomeoneElse() {
        let buzz = InstalledApp(
            url: URL(filePath: "/Applications/Buzz.app"), bundleIdentifier: "org.example.buzz", name: "Buzz",
            version: "0.5.28"
        )
        let other = HomebrewPackage(
            name: "buzz", kind: .cask, latestVersion: "1.4.5", appNames: ["Buzz.app"],
            leftoverPatterns: [
                "~/Library/Preferences/com.example.buzz.plist",
                "~/Library/Saved Application State/com.example.buzz.savedState",
            ]
        ).noting(lastUpdateCheck: .now)
        let own = HomebrewPackage(
            name: "example-buzz", kind: .cask, latestVersion: "0.5.28", appNames: ["Buzz.app"],
            leftoverPatterns: ["~/Library/Preferences/org.example.buzz.plist"]
        )
        let plain = HomebrewPackage(
            name: "plain-buzz", kind: .cask, appNames: ["Buzz.app"],
            leftoverPatterns: [
                "~/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments",
                "~/Library/Caches/com.plausiblelabs.crashreporter.data/Buzz",
                "~/Library/Caches/Buzz",
            ]
        )

        #expect(!CaskEvidence.proves(other, isThe: buzz), "another product's cask was believed on the bundle's file name")
        #expect(UpdateChecker.catalogCask(for: buzz, in: [other]) == nil)
        #expect(UpdateChecker.catalogStatus(of: other, appVersion: buzz.version, at: .now) != nil, "the control")
        let globbed = HomebrewPackage(
            name: "globbed-buzz", kind: .cask, appNames: ["Buzz.app"],
            leftoverPatterns: ["~/Library/Caches/com.example.crashreporter", "~/Library/Saved Application State/org.example.buzz.*"]
        )
        let grouped = HomebrewPackage(
            name: "grouped-buzz", kind: .cask, appNames: ["Buzz.app"],
            leftoverPatterns: ["~/Library/Caches/com.example.crashreporter", "~/Library/Group Containers/group.org.example.buzz"]
        )
        let atlas = app("Buzz", "com.electron.buzz")
        let electron = HomebrewPackage(
            name: "electron-buzz", kind: .cask, appNames: ["Buzz.app"],
            leftoverPatterns: ["~/Library/Caches/com.example.crashreporter", "~/Library/Caches/com.electron.buzz"]
        )

        #expect(CaskEvidence.proves(own, isThe: buzz))
        #expect(CaskEvidence.proves(plain, isThe: buzz))
        #expect(CaskEvidence.proves(globbed, isThe: buzz))
        #expect(CaskEvidence.proves(grouped, isThe: buzz))
        #expect(CaskEvidence.proves(electron, isThe: atlas))
    }

    /// Quiet is a Markdown editor and, as another product, a messenger, whose cask names no identifier at all.
    @Test func aCaskKnownOnlyByAFileNameSaysNothingOfTheVersion() {
        let hush = InstalledApp(
            url: URL(filePath: "/Applications/Hush.app"), bundleIdentifier: "org.example.hush", name: "Hush",
            version: "11.0.2"
        )
        func cask(quitting identifiers: [String] = [], receipts: Set<String> = []) -> HomebrewPackage {
            HomebrewPackage(
                name: "hush", kind: .cask, latestVersion: "11.3.1", appNames: ["Hush.app"],
                leftoverPatterns: ["~/Library/Application Support/Hush"], quitIdentifiers: identifiers,
                packageIdentifiers: ["org.example.hush.pkg"]
            ).noting(receipts: receipts).noting(lastUpdateCheck: .now)
        }

        #expect(UpdateChecker.catalogCask(for: hush, in: [cask()]) == nil)
        #expect(UpdateChecker.catalogCask(for: hush, in: [cask(quitting: ["org.example.hush"])]) != nil)
        #expect(UpdateChecker.catalogCask(for: hush, in: [cask(receipts: ["org.example.hush.pkg"])]) != nil)
        #expect(CaskEvidence.proves(cask(), isThe: hush), "its paths are still looked at")
    }

    @Test func asksForEveryLineOfAGuessedCask() {
        let fox = app("Fox", "org.example.fox")
        let known: Set<String> = ["fox", "fox@esr", "fox@beta", "foxtrot", "other@esr"]

        #expect(Set(CaskEvidence.tokens(for: [fox], among: known)) == ["fox", "fox@esr", "fox@beta"])
    }

    @Test(arguments: [
        ("140.4.0", "fox@esr"), ("144.0.1", "fox"), ("144.0b9", "fox@beta"), ("7.0", "fox@6"), ("3.1", nil), (nil, "fox"),
    ] as [(String?, String?)])
    func aCopyIsComparedWithTheLineItIsOn(version: String?, line: String?) {
        let copy = InstalledApp(
            url: URL(filePath: "/Applications/Fox.app"), bundleIdentifier: "org.example.fox", name: "Fox",
            version: version
        )
        let lines = [("fox@beta", "144.0b9"), ("fox@esr", "140.4.0"), ("fox", "144.0.2"), ("fox@5", "5.8"), ("fox@6", "6.5")]
        let casks = lines.map {
            HomebrewPackage(
                name: $0.0, kind: .cask, latestVersion: $0.1, appNames: ["Fox.app"], quitIdentifiers: ["org.example.fox"]
            ).noting(lastUpdateCheck: .now)
        }

        #expect(CaskEvidence.cask(for: copy, in: casks)?.name == line)
        #expect(CaskEvidence.cask(for: copy, in: casks.filter { $0.name == "fox@5" })?.name == "fox@5")
    }

    @Test func twoLinesAtTheCopysVeryVersionGiveThePlainOne() {
        let copy = InstalledApp(
            url: URL(filePath: "/Applications/Fox.app"), bundleIdentifier: "org.example.fox", name: "Fox",
            version: "145.0"
        )
        let casks = ["fox@beta", "fox"].map {
            HomebrewPackage(
                name: $0, kind: .cask, latestVersion: "145.0", appNames: ["Fox.app"], quitIdentifiers: ["org.example.fox"]
            )
        }

        #expect(CaskEvidence.cask(for: copy, in: casks)?.name == "fox")
    }

    @Test(arguments: [("143.0.4", "fox"), ("141.0", "fox"), ("146.0", nil)] as [(String, String?)])
    func aCopyBehindOnAProductWhoseOtherLinesAreChannelsIsOnThePlainLine(version: String, line: String?) {
        let copy = InstalledApp(
            url: URL(filePath: "/Applications/Fox.app"), bundleIdentifier: "org.example.fox", name: "Fox",
            version: version
        )
        let casks = [("fox@beta", "145.0b9"), ("fox@esr", "140.4.0"), ("fox", "144.0.2")].map {
            HomebrewPackage(
                name: $0.0, kind: .cask, latestVersion: $0.1, appNames: ["Fox.app"], quitIdentifiers: ["org.example.fox"]
            )
        }

        #expect(CaskEvidence.cask(for: copy, in: casks)?.name == line)
    }

    @Test func aCaskThatQuitsTheAppsOwnHelperProvesAnAppWhoseIdentifierNamesNoMaker() {
        let atlas = app("Atlas", "com.electron.atlas")
        let ownHelper = HomebrewPackage(
            name: "atlas", kind: .cask, appNames: ["Atlas.app"], quitIdentifiers: ["com.electron.atlas.helper"]
        )
        let anotherApp = HomebrewPackage(
            name: "other-atlas", kind: .cask, appNames: ["Atlas.app"], quitIdentifiers: ["com.electron.other"]
        )

        #expect(CaskEvidence.proves(ownHelper, isThe: atlas))
        #expect(!CaskEvidence.proves(anotherApp, isThe: atlas))
    }

    @Test func aWildcardProvesTheAppTheCaskNamesAndNoOlderOneItAlsoQuits() {
        let named = HomebrewPackage(
            name: "atlas", kind: .cask, appNames: ["Atlas.app"], quitIdentifiers: ["com.electron.atlas*"]
        )
        let newest = HomebrewPackage(
            name: "atlas", kind: .cask, appNames: ["Atlas 4.app"], quitIdentifiers: ["org.example.Atlas*"]
        )

        #expect(CaskEvidence.proves(named, isThe: app("Atlas", "com.electron.atlas")))
        #expect(!CaskEvidence.proves(named, isThe: app("Atlas", "com.electron.other")))
        #expect(CaskEvidence.proves(newest, isThe: app("Atlas 4", "org.example.Atlas4")))
        #expect(!CaskEvidence.proves(newest, isThe: app("Atlas 3", "org.example.Atlas3")), "sold as an app of its own")
    }

    @Test func aWildcardProvesTheAppOfACaskThatNamesNoneButNotEveryAppOfAMaker() {
        let package = HomebrewPackage(name: "tide", kind: .cask, quitIdentifiers: ["org.example.tide*"])
        let everything = HomebrewPackage(name: "tide", kind: .cask, quitIdentifiers: ["org.example.*"])

        #expect(CaskEvidence.proves(package, isThe: app("Tide", "org.example.tide.app")))
        #expect(!CaskEvidence.proves(package, isThe: app("Ebb", "org.example.ebb")))
        #expect(!CaskEvidence.proves(everything, isThe: app("Tide", "org.example.tide")))
    }

    /// Two makers can give their apps one name, and Homebrew keeps the plain token for the one that came first:
    /// here the `scribe` cask is one maker's editor, which ships `Scribe 2.app`, while another maker's app is
    /// `Scribe.app`. The token guessed from the name points to the wrong cask, and only the proof keeps Peel from
    /// offering one app's files as the other's.
    @Test func refusesACaskThatIsADifferentProductWithTheSameName() {
        let otherScribe = app("Scribe", "com.other.ScribeMac")
        let makersScribe = HomebrewPackage(
            name: "scribe",
            kind: .cask,
            appNames: ["Scribe 2.app"],
            leftoverPatterns: ["~/Library/Application Support/Maker/Scribe 2"]
        )

        #expect(CaskEvidence.tokens(for: otherScribe).contains("scribe"), "the guess lands on the wrong cask, as it must")
        #expect(!CaskEvidence.proves(makersScribe, isThe: otherScribe), "one product's files were offered under another's name")

        let real = HomebrewPackage(name: "other-scribe", kind: .cask, appNames: ["Scribe.app"], quitIdentifiers: ["com.other.ScribeMac"])
        #expect(CaskEvidence.proves(real, isThe: otherScribe))
    }

    /// An installed cask records where Homebrew put the app (`"target": "/Applications/Firefox.app"`). A second
    /// copy elsewhere is the same product, but it is not the copy `brew upgrade` changes.
    @Test func onlyTheCopyHomebrewPutThereIsHomebrews() throws {
        let json = Data(#"{"app": ["Firefox.app"], "target": "/Applications/Firefox.app"}"#.utf8)
        let artifact = try JSONDecoder().decode(CaskArtifact.self, from: json)
        #expect(artifact.appNames == ["Firefox.app"])
        #expect(artifact.appTargets == ["/Applications/Firefox.app"])

        let cask = HomebrewPackage(
            name: "firefox",
            kind: .cask,
            installedVersion: "130.0",
            appNames: artifact.appNames,
            appTargets: artifact.appTargets
        )
        let brewed = app("Firefox", "org.mozilla.firefox")
        let copy = InstalledApp(url: URL(filePath: "/Users/me/Applications/Firefox.app", directoryHint: .isDirectory), bundleIdentifier: "org.mozilla.firefox", name: "Firefox")

        #expect(CaskEvidence.installedCask(for: brewed, in: [cask]) != nil)
        #expect(CaskEvidence.installedCask(for: copy, in: [cask]) == nil, "a second copy was called Homebrew's")
        #expect(CaskEvidence.cask(for: copy, in: [cask]) != nil, "what the cask knows about the product still holds for the copy")
    }

    @Test func onlyTheCopyACasksPackagesWroteIsHomebrews() {
        let cask = HomebrewPackage(name: "example", kind: .cask, installedVersion: "1.0")
            .noting(packagedApps: ["/Applications/Example.app"])
        let brewed = app("Example", "org.example.app")
        let copy = InstalledApp(
            url: URL(filePath: "/Users/me/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app",
            name: "Example"
        )

        #expect(CaskEvidence.installedCask(for: brewed, in: [cask]) != nil)
        #expect(CaskEvidence.installedCask(for: copy, in: [cask]) == nil, "a second copy was called Homebrew's")
    }

    @Test func anAppInTheFolderHomebrewInstalledIsHomebrews() {
        func cask(installed version: String?) -> HomebrewPackage {
            HomebrewPackage(name: "example", kind: .cask, installedVersion: version)
                .placing(suites: ["/Applications/Example"], takingAway: [])
        }
        func editor(at path: String) -> InstalledApp {
            let url = URL(filePath: path, directoryHint: .isDirectory)
            return InstalledApp(url: url, bundleIdentifier: "org.example.editor", name: "Editor")
        }
        let brewed = editor(at: "/Applications/Example/Editor.app")

        #expect(CaskEvidence.installedCask(for: brewed, in: [cask(installed: "1.0")]) != nil)
        #expect(CaskEvidence.proves(cask(installed: "1.0"), isThe: brewed))
        #expect(CaskEvidence.installedCask(for: brewed, in: [cask(installed: nil)]) == nil)
        #expect(!CaskEvidence.proves(cask(installed: nil), isThe: brewed))
        for elsewhere in ["/Applications/Editor.app", "/Applications/Example 2/Editor.app"].map(editor(at:)) {
            #expect(CaskEvidence.installedCask(for: elsewhere, in: [cask(installed: "1.0")]) == nil)
        }
    }

    @Test func anInstalledCaskCarriesTheReceiptsOnThisMac() async {
        let cask = HomebrewPackage(
            name: "example", kind: .cask, installedVersion: "1.0", packageIdentifiers: ["org.example.synth.app.pkg"]
        )
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            arguments == ["--pkgs-plist"] ? PkgutilAnswer.packages("org.example.synth.app.pkg") : nil
        }

        let checked = await Homebrew.checkedOnThisMac([cask], pkgutil: pkgutil)

        #expect(CaskEvidence.installedCask(for: app("Synth", "org.example.synth"), in: checked) != nil)
    }

    @Test func asksForNothingWhenThereIsNothingToAskAbout() async {
        #expect(await CaskEvidence.knownCasks(for: []).isEmpty)
    }

    /// A `brew` that writes each call to `calls` and answers `info` about every name, unless one is in `unreadable`.
    private func brew(refusing unreadable: String, in directory: borrowing TemporaryDirectory) throws -> URL {
        let calls = directory.url.appending(path: "calls").path(percentEncoded: false)
        let script = """
        #!/bin/sh
        echo "$*" >> '\(calls)'
        kind=$3
        shift 3
        [ "$1" = -- ] && shift
        for name in "$@"; do
          case " \(unreadable) " in *" $name "*|*" * "*) echo "Error: '$name' is unreadable" >&2; exit 1;; esac
        done
        printf '{"formulae": ['
        separator=''
        if [ "$kind" = --formula ]; then
          for name in "$@"; do
            printf '%s{"name": "%s", "installed": [], "versions": {"stable": "1"}, "outdated": false, "pinned": false, "dependencies": []}' "$separator" "$name"
            separator=,
          done
        fi
        printf '], "casks": ['
        if [ "$kind" = --cask ]; then
          for name in "$@"; do
            printf '%s{"token": "%s", "version": "1", "outdated": false}' "$separator" "$name"
            separator=,
          done
        fi
        printf ']}'
        """
        let url = try directory.file("brew", contents: Data(script.utf8))
        chmod(url.path(percentEncoded: false), 0o755)
        return url
    }

    @Test func aCaskHomebrewCantReadCostsOnlyItself() async throws {
        let directory = try TemporaryDirectory()
        let stand = try brew(refusing: "broken", in: directory)

        let found = await Homebrew.$standIn.withValue(stand) {
            await Homebrew.casks(named: ["first", "second", "broken", "third", "fourth"])
        }

        #expect(Set(found.map(\.name)) == ["first", "second", "third", "fourth"])
        #expect(found.allSatisfy { $0.kind == .cask })
    }

    @Test func aFormulaHomebrewCantReadCostsOnlyItself() async throws {
        let directory = try TemporaryDirectory()
        let stand = try brew(refusing: "broken", in: directory)

        let found = await Homebrew.$standIn.withValue(stand) {
            await Homebrew.formulae(named: ["broken", "first", "second"])
        }

        #expect(Set(found.map(\.name)) == ["first", "second"])
        #expect(found.allSatisfy { $0.kind == .formula })
    }

    @Test func casksThatCanAllBeReadTakeOneCall() async throws {
        let directory = try TemporaryDirectory()
        let stand = try brew(refusing: "broken", in: directory)

        let found = await Homebrew.$standIn.withValue(stand) { await Homebrew.casks(named: ["first", "second"]) }

        #expect(found.count == 2)
        let calls = try String(contentsOf: directory.url.appending(path: "calls"), encoding: .utf8)
        #expect(calls.split(whereSeparator: \.isNewline).count == 1)
    }

    @Test func aHomebrewThatRefusesEverythingIsNotAskedAboutEachName() async throws {
        let directory = try TemporaryDirectory()
        let stand = try brew(refusing: "*", in: directory)

        let found = await Homebrew.$standIn.withValue(stand) {
            await Homebrew.casks(named: (0..<200).map { "cask\($0)" })
        }

        #expect(found.isEmpty)
        let calls = try String(contentsOf: directory.url.appending(path: "calls"), encoding: .utf8)
        #expect(calls.split(whereSeparator: \.isNewline).count <= 32)
    }

    @Test func aHomebrewThatDoesNotRunIsAskedOnce() async throws {
        let directory = try TemporaryDirectory()

        let found = await Homebrew.$standIn.withValue(directory.url.appending(path: "no-brew")) {
            await Homebrew.casks(named: ["first", "second", "third"])
        }

        #expect(found.isEmpty)
        #expect(!directory.url.appending(path: "calls").isThere)
    }

    /// Reads Homebrew's local copy of the cask definitions and finds nothing without Homebrew. The result
    /// depends on the machine running the test, so only its shape is checked: casks only, no guessed token
    /// Homebrew does not know, and each dated by Homebrew's last check. That nothing is downloaded rests on
    /// `hasLocalDefinitions`, which a test cannot see.
    @Test func readsOnlyCasksHomebrewKnowsOnThisMac() async {
        let apps = [
            app("Visual Studio Code", "com.microsoft.VSCode"),
            app("Definitely Not A Real App", "com.example.nope"),
        ]
        let found = await CaskEvidence.knownCasks(for: apps)

        guard Homebrew.executableURL != nil else {
            #expect(found.isEmpty)
            return
        }
        #expect(found.allSatisfy { $0.kind == .cask })
        #expect(!found.contains { $0.name == "definitely-not-a-real-app" })
        let checked = await Homebrew.lastUpdateCheck()
        #expect(found.allSatisfy { $0.lastUpdateCheck == checked })
    }
}
