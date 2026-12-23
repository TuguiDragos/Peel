import Foundation
@testable import PeelCore
@testable import PeelPrivileged
import Testing

struct DocumentationTests {
    static let documents = [
        "README.md", "SAFETY.md", "ARCHITECTURE.md", "CONTRIBUTING.md", "AGENTS.md", "TERMINAL.md", "GUIDE.md",
        "PRIVACY.md", "SECURITY.md", "CHANGELOG.md",
    ]

    @Test func everyNameADocumentGivesIsInTheCode() throws {
        let words = try Self.words(in: Self.code())
        var missing: [String] = []
        for document in Self.documents {
            let text = try String(contentsOf: LineLengthTests.repository.appending(path: document), encoding: .utf8)
            for name in Self.names(in: text) where !words.contains(Substring(name)) && !Self.isInTheSDK(name) {
                missing.append("\(document): \(name)")
            }
        }
        #expect(missing.isEmpty, "\(missing.joined(separator: "\n"))")
    }

    @Test func everyNumberADocumentGivesIsTheCodes() throws {
        func text(_ document: String) throws -> String {
            try String(contentsOf: LineLengthTests.repository.appending(path: document), encoding: .utf8)
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        let quitting = LineLengthTests.repository.appending(path: "Peel/Model/QuitBeforeRemoving.swift")
        let patience = try #require(
            try String(contentsOf: quitting, encoding: .utf8).firstMatch(of: /patience: Duration = \.seconds\((\d+)\)/)
        ).output.1
        let themes = TerminalThemeCatalog.all.count
        let languages = try StringCatalogTests.declaredLanguages().count + 1
        let tweaks = TweakCatalog.all.filter { $0.group != .terminal }.count
        let records = RemovalLog.maximumRecords.formatted(.number.locale(Locale(identifier: "en_US")))
        let ledgerItems = HelperLedger.entriesKept.formatted(.number.locale(Locale(identifier: "en_US")))
        let idle = Int(HelperLifetime.standardIdleTimeout)
        let results = FileSearch.maximumResults.formatted(.number.locale(Locale(identifier: "en_US")))
        let minutes = Int(HoldBack.stillInUse / 60)
        let days = Int(ProjectArtifacts.recentlyActive / (24 * 60 * 60))
        let spaceFloor = SpaceInventory.minimumSize / 1_000_000
        let looked = FolderEntries.lookLimit.formatted(.number.locale(Locale(identifier: "en_US")))
        let listed = ScanReads.entryLimit.formatted(.number.locale(Locale(identifier: "en_US")))
        let refused = RefusalLog.maximumRecords.formatted(.number.locale(Locale(identifier: "en_US")))
        let duplicatesFloor = DuplicateScanOptions.defaultMinimumSize / 1_000
        let installersFloor = Installers.minimumSize / 1_000_000
        #expect(Installers.stillDownloading == 24 * 60 * 60, "the documents say a download that changed in the last day")
        #expect(Homebrew.autoUpdateInterval == 24 * 60 * 60, "the documents say what Homebrew says counts for a day")
        let said = [
            ("GUIDE.md", "comes with \(themes) dark themes"),
            ("TERMINAL.md", "\(themes) dark themes"),
            ("README.md", "Available in \(languages) languages"),
            ("GUIDE.md", "Tweaks gathers \(tweaks) settings"),
            ("README.md", "keeps the latest \(records) items"),
            ("SAFETY.md", "keeps the most recent \(records) items"),
            ("SAFETY.md", "holds the last \(ledgerItems) items it moved"),
            ("ARCHITECTURE.md", "keeps the most recent \(records) items"),
            ("SAFETY.md", "at most \(HelperRequest.maximumItems) items in one request"),
            ("SAFETY.md", "and the \(LibraryFolder.plugIns.count) that hold plug-ins"),
            ("ARCHITECTURE.md", "at most \(HelperRequest.maximumItems) items"),
            ("ARCHITECTURE.md", "JSON keeps each value whole"),
            ("AGENTS.md", "Peel deletes outright only 6 things"),
            ("ARCHITECTURE.md", "answers, within \(Int(PrivilegedHelper.answerWait)) seconds"),
            ("ARCHITECTURE.md", "at most \(Int(PrivilegedHelper.requestWait)) seconds for a request"),
            ("ARCHITECTURE.md", "begins nothing of a request after \(Int(HelperRequest.timeToMove)) seconds"),
            ("SAFETY.md", "quits \(idle) seconds after its last request ends"),
            ("AGENTS.md", "still open \(patience) seconds after Peel asked it"),
            ("ARCHITECTURE.md", "still open \(patience) seconds after Peel asked it"),
            ("SAFETY.md", "still open after \(patience) seconds"),
            ("GUIDE.md", "still open after \(patience) seconds"),
            ("GUIDE.md", "keeps the latest \(records) items"),
            ("GUIDE.md", "up to \(results) at a time"),
            ("GUIDE.md", "in the last \(minutes) minutes"),
            ("SAFETY.md", "in the last \(minutes) minutes"),
            ("SAFETY.md", "changed in the last \(days) days, and a download that changed in the last day"),
            ("GUIDE.md", "changed in the last \(days) days"),
            ("GUIDE.md", "An area smaller than \(spaceFloor) MB is not listed,"),
            ("SAFETY.md", "holding more than \(looked) items, too many for that quick look"),
            ("GUIDE.md", "a folder that holds more than \(listed) items is listed as one row and"),
            ("GUIDE.md", "Not Moved keeps the latest \(refused) items"),
            ("SAFETY.md", "keeps the latest \(refused) items"),
            ("ARCHITECTURE.md", "the latest \(refused) items at most"),
            ("GUIDE.md", "Files under \(duplicatesFloor) KB"),
            ("GUIDE.md", "An installer, download, or update smaller than \(installersFloor) MB is not listed."),
            ("docs/index.html", "\(themes) dark themes"),
            ("docs/llms.txt", "\(themes) dark themes"),
            ("docs/index.html", "\(tweaks) settings macOS already has"),
            ("docs/llms.txt", "\(tweaks) settings"),
            ("docs/index.html", "id=\"languages\""),
            ("docs/languages/index.html", "url=/#languages"),
            ("README.md", "<a href=\"https://peel.tuguidragos.com/languages\">"),
            ("README.md", "<a href=\"#install\">"),
            ("README.md", "## Install > [!CAUTION]"),
            (".github/workflows/downloads.yml", "test(\"\\\\.(dmg|zip)$\")"),
            (".github/downloads.json", "\"label\": \"Downloaded\""),
            ("README.md", "<a href=\"https://github.com/TuguiDragos/Peel/releases\"><img src=\"https://img.shields.io/endpoint"),
        ]

        let wrong = try said.filter { try !text($0.0).contains($0.1) }
        #expect(wrong.isEmpty, "\(wrong)")
    }

    /// `Scripts/set_version.py <version> <build>` sets them all at once.
    @Test func everyPlaceThatNamesPeelsVersionNamesTheProjects() throws {
        let repository = LineLengthTests.repository
        let check = Process()
        check.executableURL = URL(filePath: "/usr/bin/python3")
        check.arguments = [repository.appending(path: "Scripts/set_version.py").path(percentEncoded: false), "--check"]
        let said = Pipe()
        check.standardOutput = said
        check.standardError = said
        try check.run()
        let words = String(decoding: said.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        check.waitUntilExit()
        #expect(check.terminationStatus == 0, "\(words)")

        let project = try String(contentsOf: repository.appending(path: "Peel.xcodeproj/project.pbxproj"), encoding: .utf8)
        let version = try #require(project.firstMatch(of: /MARKETING_VERSION = (\d+\.\d+\.\d+);/)).output.1
        var places = Self.documents.filter { $0 != "CHANGELOG.md" } + ["docs/index.html", "docs/llms.txt"]
        for folder in [".github/ISSUE_TEMPLATE", ".github/DISCUSSION_TEMPLATE"] {
            let inside = repository.appending(path: folder).path(percentEncoded: false)
            places += try FileManager.default.contentsOfDirectory(atPath: inside).map { "\(folder)/\($0)" }
        }
        var others: [String] = []
        for place in places {
            let text = try String(contentsOf: repository.appending(path: place), encoding: .utf8)
            for match in text.matches(of: /Peel[- ](\d+\.\d+\.\d+)| v(\d+\.\d+\.\d+)/)
            where (match.output.1 ?? match.output.2) != version {
                others.append("\(place): \(match.output.0)")
            }
        }
        #expect(others.isEmpty, "Name \(version), the version of the project's targets: \(others)")
    }

    @Test func everyPictureOfTheSiteLeadsToItsOriginal() throws {
        let repository = StringCatalogTests.repository
        let page = try String(contentsOf: repository.appending(path: "docs/index.html"), encoding: .utf8)
        let shot = /<a class="shot[^"]*" href="([^"]+)"[^>]*>\s*<picture>\s*<source[^>]*images\/peel-([a-z]+)-/
        let shots = page.matches(of: shot)
        #expect(!shots.isEmpty)
        #expect(shots.count == page.matches(of: /<picture/).count)
        let folder = "https://raw.githubusercontent.com/TuguiDragos/Peel/main/"
        for shot in shots {
            let address = String(shot.output.1)
            #expect(address.hasPrefix(folder + "readme-assets/peel-") && address.hasSuffix(".png"), "\(address)")
            let original = repository.appending(path: String(address.dropFirst(folder.count)))
            #expect(FileManager.default.fileExists(atPath: original.path(percentEncoded: false)), "\(address)")
            let words = original.deletingPathExtension().lastPathComponent.split(separator: "-")
            #expect(words.contains(shot.output.2), "\(address) for \(shot.output.2)")
        }
    }

    @Test func theSiteShowsTheDownloadCountAsItsWorkflowWritesIt() throws {
        let repository = StringCatalogTests.repository
        let file = try Data(contentsOf: repository.appending(path: ".github/downloads.json"))
        let badge = try #require(try JSONSerialization.jsonObject(with: file) as? [String: Any])
        #expect(badge["label"] as? String == "Downloaded")
        let message = try #require(badge["message"] as? String)
        #expect(message.wholeMatch(of: /\d{1,3}(,\d{3})* times/) != nil, "\(message)")
        let page = try String(contentsOf: repository.appending(path: "docs/index.html"), encoding: .utf8)
        let written = page.matches(of: /data-downloads>([^<]*)</).map { String($0.output.1) }
        #expect(written == Array(repeating: "Downloaded \(message)", count: page.matches(of: /data-download>/).count))
        #expect(page.firstMatch(of: /data-stars>.*?<span>\d+(\.\d)?[kM]?<\/span>/) != nil)
        let numbers = try String(contentsOf: repository.appending(path: "docs/llms.txt"), encoding: .utf8)
        #expect(numbers.contains("- Downloads: \(message.dropLast(6)) on "))
        #expect(numbers.firstMatch(of: /\n- Stars: [\d,]+ on \d{4}-\d{2}-\d{2}\n/) != nil)

        // A count cut short keeps its digits and takes the decimal mark of the language: 1.2k is 1,2k in Romanian.
        let stars = { (text: String) in
            text.firstMatch(of: /data-stars>.*?<span>([^<]*)<\/span>/)?.output.1.replacing(",", with: ".")
        }
        let digits = { (text: Substring) in String(text.filter { ("0"..."9").contains($0) }) }
        let downloads = written.map { digits($0[...]) }
        let map = try String(contentsOf: repository.appending(path: "docs/sitemap.xml"), encoding: .utf8)
        let folders = map.matches(of: /<loc>https:\/\/peel\.tuguidragos\.com\/([a-z-]+)\/<\/loc>/).map(\.output.1)
        #expect(folders.count == 17)
        for folder in folders {
            let other = try String(
                contentsOf: repository.appending(path: "docs/\(folder)/index.html"), encoding: .utf8)
            let counts = other.matches(of: /data-downloads>([^<]*)</).map { digits($0.output.1) }
            #expect(counts == downloads, "docs/\(folder) writes other downloads than the English page")
            #expect(stars(other) == stars(page), "docs/\(folder) writes other stars than the English page")
        }
    }

    /// GitHub reads a workflow only once it is pushed, so a job added without the condition would show only then.
    @Test func theCommitOfTheDownloadCountStartsNoCheckAndStopsNone() throws {
        let file = StringCatalogTests.repository.appending(path: ".github/workflows/checks.yml")
        let checks = try String(contentsOf: file, encoding: .utf8)
        let conditions = checks.matches(of: /\n {4}if: (.*)/).map { String($0.output.1) }
        #expect(conditions == ["&starts >-", "*starts", "*starts", "always() && needs.app.result != 'skipped'"])
        #expect(checks.matches(of: /\n {4}runs-on:/).count == conditions.count)
        #expect(checks.matches(of: /github\.actor != 'peel-downloads\[bot\]'/).count == 1)
        #expect(checks.contains("group: checks-${{ github.ref }}-${{ github.actor }}\n"))
    }

    @Test func everyLanguageOfTheSiteIsWrittenFromTheEnglishPageAndItsTranslations() throws {
        let repository = StringCatalogTests.repository
        let check = Process()
        check.executableURL = URL(filePath: "/usr/bin/python3")
        let script = repository.appending(path: "Scripts/translate_site.py").path(percentEncoded: false)
        check.arguments = [script, "--check"]
        let said = Pipe()
        check.standardOutput = said
        check.standardError = said
        try check.run()
        let words = String(decoding: said.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        check.waitUntilExit()
        #expect(check.terminationStatus == 0, "\(words)")
    }

    @Test func theSiteHoldsItsOneKeyForIndexNowInAFileNamedAfterIt() throws {
        let site = StringCatalogTests.repository.appending(path: "docs")
        let keys = try FileManager.default.contentsOfDirectory(at: site, includingPropertiesForKeys: nil)
            .filter { file in
                let name = file.deletingPathExtension().lastPathComponent
                return file.pathExtension == "txt" && name.wholeMatch(of: /[A-Za-z0-9-]{8,128}/) != nil
                    && (try? String(contentsOf: file, encoding: .utf8)) == name
            }
        #expect(keys.count == 1, "IndexNow takes the pages of the site only with the key file the site serves.")
    }

    @Test func everyPlaceThatDeletesOutrightIsOneTheDocumentsName() throws {
        let call = try Regex(#"\b(unlinkat?|rmdir|removefile|removeItem|SecItemDelete)\("#)
        var calls: [String: Int] = [:]
        for file in try LineLengthTests.swiftFiles() where !file.path(percentEncoded: false).contains("/Tests/") {
            let code = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            let count = code.reduce(0) { $0 + $1.matches(of: call).count }
            if count > 0 { calls[file.lastPathComponent] = count }
        }

        #expect(calls == [
            "TrashMover.swift": 2, "PreferenceBackup.swift": 1, "DirectoryHandle.swift": 3, "SelfRemoval.swift": 1,
            "HistorySeal.swift": 1,
        ], "Name a new one in AGENTS.md, SAFETY.md, and ARCHITECTURE.md, and say why it holds nothing of the person's.")
    }

    @Test func everyPlaceThatRegistersAnAppIsOneTheDocumentsName() throws {
        var calls: [String: Int] = [:]
        for file in try LineLengthTests.swiftFiles() where !file.path(percentEncoded: false).contains("/Tests/") {
            let code = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            let count = code.reduce(0) { $0 + $1.matches(of: /\bLSRegisterURL\(/).count }
            if count > 0 { calls[file.lastPathComponent] = count }
        }

        #expect(calls == ["PrivacyReset.swift": 1, "TrashService.swift": 1],
                "Name a new one in SAFETY.md, SECURITY.md, ARCHITECTURE.md, and AGENTS.md.")
        for document in ["SAFETY.md", "SECURITY.md"] {
            let text = try String(contentsOf: LineLengthTests.repository.appending(path: document), encoding: .utf8)
            #expect(text.contains("Launch Services"), "\(document)")
        }
    }

    @Test func architectureNamesEveryShellWhoseStartupFilesAreRead() throws {
        let code = try String(
            contentsOf: LineLengthTests.repository.appending(
                path: "Packages/PeelCore/Sources/PeelCore/Removal/ShellReferences.swift"
            ),
            encoding: .utf8
        )
        let text = try String(contentsOf: LineLengthTests.repository.appending(path: "ARCHITECTURE.md"), encoding: .utf8)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let shells = [("zsh", ".zshrc"), ("bash", ".bashrc"), ("tcsh", ".tcshrc"), ("fish", "config.fish")]
            .filter { code.contains($0.1) }.map(\.0)
        let named = shells.dropLast().joined(separator: ", ") + ", and " + shells[shells.count - 1]

        #expect(text.contains("reads the files \(named) start with"))
    }

    @Test func everyAddressPrivacyMDNamesIsInSettingsPrivacy() throws {
        let privacy = try String(contentsOf: LineLengthTests.repository.appending(path: "PRIVACY.md"), encoding: .utf8)
        let addresses = privacy.split(separator: "\n").compactMap { line in
            line.firstMatch(of: /^\| `([a-z0-9.-]+)` \|/).map { String($0.output.1) }
        }
        let pane = LineLengthTests.repository.appending(path: "Peel/Views/Settings/PrivacySettingsView.swift")
        let hosts = try String(contentsOf: pane, encoding: .utf8)

        #expect(addresses.count >= 5)
        let missing = addresses.filter { !hosts.contains("address: \"\($0)\"") }
        #expect(missing.isEmpty, "\(missing)")
    }

    @Test func everyAddressAnUpdateCheckWritesItselfIsInPrivacyMD() throws {
        let privacy = try String(contentsOf: LineLengthTests.repository.appending(path: "PRIVACY.md"), encoding: .utf8)
        let folder = LineLengthTests.repository.appending(path: "Packages/PeelCore/Sources/PeelCore/Updates")
        let sources = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .map { try String(contentsOf: $0, encoding: .utf8) }
        let hosts = Set(sources.flatMap { $0.matches(of: /"https:\/\/([a-z0-9.-]+)/).map { String($0.output.1) } })

        #expect(hosts.contains("update.code.visualstudio.com"))
        let missing = hosts.filter { !privacy.contains("| `\($0)` |") }
        #expect(missing.isEmpty, "\(missing)")
    }

    @Test func aFileNameInTheCodeCountsAsItsWords() {
        #expect(Self.words(in: #"let tag = "CACHEDIR.TAG" // BrowserWallets.swift"#).isSuperset(of: ["CACHEDIR", "BrowserWallets"]))
    }

    @Test func readsEveryNameOfAPathOrACall() {
        let text = "`TrashService`, `RemovalLog.canBeRead`, `Homebrew.overrides()`, `TrashService.trash(apps:thenFiles:)`, "
            + "`peel`, `HOMEBREW_NO_AUTO_UPDATE`"
        #expect(
            Self.names(in: text)
                == ["TrashService", "RemovalLog", "canBeRead", "Homebrew", "overrides", "TrashService", "trash"]
        )
    }

    /// Every name of a type, a path through it, or a call, its labels left out, so a member renamed in the code is
    /// found as well as a type.
    static func names(in text: String) -> [String] {
        let name = try! Regex(
            #"`([A-Z][A-Za-z0-9]+(?:\.[A-Za-z_][A-Za-z0-9_]*)*)(?:\([^`()]*\))?`"#, as: (Substring, Substring).self
        )
        return text.matches(of: name).flatMap { $0.output.1.split(separator: ".").map(String.init) }
    }

    static func code() throws -> String {
        var files = try LineLengthTests.swiftFiles()
        files.append(LineLengthTests.repository.appending(path: "Peel.xcodeproj/project.pbxproj"))
        let support = LineLengthTests.repository.appending(path: "Support", directoryHint: .isDirectory)
        files += try FileManager.default.contentsOfDirectory(at: support, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "plist" }
        return try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    static func words(in text: String) -> Set<Substring> {
        Set(text.split { !($0.isLetter || $0.isNumber || $0 == "_") })
    }

    /// The folder of the SDK this Mac builds with.
    static func sdk() -> String? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/xcrun")
        process.arguments = ["--show-sdk-path"]
        let output = Pipe()
        process.standardOutput = output
        guard (try? process.run()) != nil else { return nil }
        let sdk = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        process.waitUntilExit()
        return sdk.isEmpty ? nil : sdk
    }

    static func isInTheSDK(_ name: String) -> Bool {
        guard let sdk = sdk() else { return false }
        let grep = Process()
        grep.executableURL = URL(filePath: "/usr/bin/grep")
        grep.arguments = ["-rlqw", "--include=*.h", "--include=*.swiftinterface", name, "\(sdk)/System/Library/Frameworks"]
        grep.standardOutput = FileHandle.nullDevice
        grep.standardError = FileHandle.nullDevice
        guard (try? grep.run()) != nil else { return false }
        grep.waitUntilExit()
        return grep.terminationStatus == 0
    }
}
