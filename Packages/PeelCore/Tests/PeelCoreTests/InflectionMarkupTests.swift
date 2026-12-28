import Foundation
import Testing

struct InflectionMarkupTests {
    @Test func noPlainLocalizedStringCarriesInflection() throws {
        let call = "String(localized:"
        let markup = "](inflect: true)"
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles() {
            let lines = try String(contentsOf: file, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
            for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                let plain = line.replacingOccurrences(of: "Attributed" + call, with: "")
                if plain.contains(call), plain.contains(markup) {
                    found.append("\(file.path(percentEncoded: false).dropFirst(root.count)):\(index + 1)")
                }
            }
        }
        #expect(found.isEmpty, "String(localized:) shows inflection markup as written; use String(inflecting:): \(found)")
    }

    @Test func digitsRollOnlyThroughTheRuleThatAsksReduceMotion() throws {
        let call = ".numeric" + "Text("
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        let rule = ["Motion.swift", "MotionTests.swift"]
        for file in try LineLengthTests.swiftFiles() where !rule.contains(file.lastPathComponent) {
            let text = try String(contentsOf: file, encoding: .utf8)
            if text.contains(call) { found.append(String(file.path(percentEncoded: false).dropFirst(root.count))) }
        }
        #expect(found.isEmpty, "SwiftUI rolls digits under Reduce Motion too; use numberTransition(value:)")
    }

    @Test func aDateIsSaidFromNowOnlyThroughTheRuleThatKnowsALaterOne() throws {
        let call = ".relative" + "(presentation"
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        let rule = ["SinceNow.swift", "SinceNowTests.swift"]
        for file in try LineLengthTests.swiftFiles() where !rule.contains(file.lastPathComponent) {
            let text = try String(contentsOf: file, encoding: .utf8)
            if text.contains(call) { found.append(String(file.path(percentEncoded: false).dropFirst(root.count))) }
        }
        #expect(found.isEmpty, "A date later than now would read as a promise; use .sinceNow: \(found)")
    }

    /// A hosted test's time limit counts its wait for the main thread, which every hosted test shares, so a short one
    /// fails a test that is only waiting its turn. Each takes the one limit that outlasts the suite.
    @Test func aHostedTestThatWaitsTakesTheLimitThatOutlastsTheSuite() throws {
        let call = ".time" + "Limit("
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles()
        where file.path(percentEncoded: false).contains("/PeelTests/") && file.lastPathComponent != "HangLimit.swift" {
            if try String(contentsOf: file, encoding: .utf8).contains(call) { found.append(file.lastPathComponent) }
        }
        #expect(found.isEmpty, "Use .untilItIsAHang: \(found.sorted())")
    }

    /// The sidebar steps aside for the tabs of a page only when the window knows how wide they are.
    @Test func everyPageWithTabsTellsTheWindowHowWideTheyAre() throws {
        let views = LineLengthTests.repository.appending(path: "Peel/Views")
        let window = try String(contentsOf: views.appending(path: "ContentView.swift"), encoding: .utf8)
        var pages: [String] = []
        for file in try LineLengthTests.swiftFiles() where file.path(percentEncoded: false).contains("/Peel/Views/") {
            let text = try String(contentsOf: file, encoding: .utf8)
            for tabs in text.matches(of: /\sTabView[ (]/) {
                let page = text[..<tabs.range.lowerBound].matches(of: /struct (\w+): View/).last
                pages.append(String(try #require(page).output.1))
            }
        }
        #expect(!pages.isEmpty)
        #expect(pages.filter { !window.contains("\($0).tabBarWidth") } == [])
    }

    /// Package Receipts, Homebrew, and every other page ask as always, whatever Settings > Applications says.
    @Test func onlyThePagesOfApplicationsFollowTheirSettings() throws {
        let followers: Set = [
            "SettingsView.swift", "ApplicationsSettingsView.swift", "UninstallPlan.swift", "RemovalPlan.swift",
            "BulkRemovalPlan.swift", "AppDetailView.swift", "MultipleAppsView.swift", "SelectCommandsOfApps.swift",
        ]
        let app = LineLengthTests.repository.appending(path: "Peel").path(percentEncoded: false)
        let readers = try LineLengthTests.swiftFiles().filter { file in
            guard file.path(percentEncoded: false).hasPrefix(app + "/") else { return false }
            let text = try String(contentsOf: file, encoding: .utf8)
            return text.contains(/asksBefore(Moving|Quitting|SelectingAll)|selectsEverything|UninstallQuestions/)
                || text.contains(/(Menu|Commands)OfApps/)
        }.map(\.lastPathComponent)
        #expect(!readers.isEmpty)
        #expect(Set(readers).subtracting(followers) == [])
    }

    /// A notice in a grouped form draws no box of its own only where the form says it is one, through `groupedForm()`.
    @Test func everyGroupedFormGoesThroughGroupedForm() throws {
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles() {
            let path = String(file.path(percentEncoded: false).dropFirst(root.count))
            guard path.hasPrefix("Peel/") else { continue }
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            for (index, line) in lines.enumerated() where line.contains("formStyle(.grouped)")
                && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                && !line.contains(".environment(\\.isInAGroupedForm, true)") {
                found.append("\(path):\(index + 1)")
            }
        }
        #expect(found.isEmpty, "Use groupedForm(): \(found)")
    }

    /// The host the tests run in carries Peel's identifier, so its standard domain is the one of the Peel on the Mac.
    @Test func peelReachesItsOwnPreferencesOnlyThroughItsStore() throws {
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        var givenToViews: [String] = []
        for file in try LineLengthTests.swiftFiles() where file.lastPathComponent != "PeelPreferences.swift" {
            let path = String(file.path(percentEncoded: false).dropFirst(root.count))
            guard path.hasPrefix("Peel/") || path.hasPrefix("PeelTests/") else { continue }
            let lines = try String(contentsOf: file, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
            for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                if line.contains(".defaultAppStorage" + "(") { givenToViews.append("\(path):\(index + 1)") }
                guard path.hasPrefix("Peel/") else { continue }
                let standard = ["UserDefaults" + ".standard", "UserDefaults = " + ".standard", "UserDefaults" + "()"]
                    .contains { line.contains($0) }
                if standard || line.contains("@AppStorage(") && !line.contains("store:") {
                    found.append("\(path):\(index + 1)")
                }
            }
        }
        #expect(found.isEmpty, "Use PeelPreferences.store: \(found)")
        #expect(givenToViews.isEmpty, "Each AppStorage of Peel names its store, so a default one does nothing: \(givenToViews)")
    }

    @Test func peelReachesItsFilesOnlyThroughItsFolder() throws {
        let root = LineLengthTests.repository.path(percentEncoded: false)
        let naming = try LineLengthTests.swiftFiles().filter { file in
            let path = file.path(percentEncoded: false).dropFirst(root.count)
            guard path.hasPrefix("Peel/") || path.hasPrefix("Packages/PeelCore/Sources/PeelCore/") else { return false }
            return try String(contentsOf: file, encoding: .utf8).contains("Application Support/Peel")
        }
        #expect(naming.map(\.lastPathComponent) == ["PeelFolder.swift"], "Use PeelFolder.url")
    }

    /// The shared store of cookies in the host is the one of the Peel on the Mac, written when the host ends.
    @Test func peelReachesItsCookiesOnlyThroughItsStore() throws {
        let root = LineLengthTests.repository.path(percentEncoded: false)
        let shared = ["HTTPCookieStorage" + ".shared", "HTTPCookieStorage = " + ".shared", "URLSession" + ".shared"]
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles() {
            let path = String(file.path(percentEncoded: false).dropFirst(root.count))
            guard path.hasPrefix("Peel/") || path.hasPrefix("PeelTests/") else { continue }
            let lines = try String(contentsOf: file, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
            for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                if shared.contains(where: line.contains) { found.append("\(path):\(index + 1)") }
            }
        }
        #expect(found.isEmpty, "Use PeelUpdater.cookies: \(found)")
    }

    @Test func anUpgradeHomebrewOffersIsReadOnlyWhereCheckForAppUpdatesIsAsked() throws {
        let fact = try Regex(#"\.waitsForAnUpgrade\b(?!\()"#)
        let root = LineLengthTests.repository.path(percentEncoded: false)
        // The door that asks the switch, what the page hides, the page of Peel, and the words of a scan report.
        let readers = [
            "Peel/Model/HomebrewLibrary.swift": 2, "Peel/Views/Homebrew/HomebrewDetailView.swift": 1,
            "Peel/Views/Homebrew/HomebrewVulnerabilities.swift": 1,
        ]
        var found: [String: Int] = [:]
        for file in try LineLengthTests.swiftFiles() {
            let path = String(file.path(percentEncoded: false).dropFirst(root.count))
            guard path.hasPrefix("Peel/") else { continue }
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            let count = lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .reduce(0) { $0 + $1.matches(of: fact).count }
            if count > 0 { found[path] = count }
        }
        #expect(found == readers, "Read it through HomebrewLibrary.waitsForAnUpgrade(_:): \(found)")
    }

    @Test func aMarkThatStandsForTheThemeIsNeverAFixedBlue() throws {
        let blue = try Regex(#"\.blue\b"#)
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        // The Terminal page draws a theme's own colors, blue among them.
        for file in try LineLengthTests.swiftFiles()
        where file.path(percentEncoded: false).contains("/Peel/Views/") && !file.path(percentEncoded: false).contains("/Terminal/") {
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            for (index, line) in lines.enumerated()
            where line.contains(blue) && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                found.append("\(file.path(percentEncoded: false).dropFirst(root.count)):\(index + 1)")
            }
        }
        #expect(found.isEmpty, "A fixed blue follows no theme; use Color.accentColor: \(found)")
    }

    @Test func aTooltipRepeatsItsTextOnlyWhereTheTextIsCut() throws {
        let repeated = try Regex(
            #"(?:Text|line)\((?:verbatim: )?(?:\w+ \?\? )?([\w.\[\]]+?)(?:\.abbreviatedPath)?\)"#
                + #"(?:\s*\n\s*\.(?!help\()[^\n]*)*\s*\.help\((?:Text\(verbatim: )?\1(?:\.fullPath)?\)"#
        )
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles()
        where file.path(percentEncoded: false).contains("/Peel/Views/") {
            let source = try String(contentsOf: file, encoding: .utf8)
            found += source.matches(of: repeated).map { "\(file.lastPathComponent): \(source[$0.range].prefix(60))" }
        }
        #expect(found.isEmpty, "Say it with helpWhereCut: \(found)")
    }

    /// SwiftUI works out a view that reads a setting again whenever any setting is written, and its rows with it.
    @Test func noPageOfRowsReadsASettingItself() throws {
        let rows = try Regex(#"\b(RemovalRow|ToolRow)\("#)
        let pages = try LineLengthTests.swiftFiles().filter { file in
            guard file.path(percentEncoded: false).contains("/Peel/Views/") else { return false }
            return try String(contentsOf: file, encoding: .utf8).contains(rows)
        }
        let reading = try pages.filter { try String(contentsOf: $0, encoding: .utf8).contains("@AppStorage") }

        #expect(pages.count > 10)
        #expect(reading.isEmpty, "Read it in a small view of its own: \(reading.map(\.lastPathComponent))")
    }

    @Test func everyPageBesideAListIsBuiltOnceItsRowHasLitUp() throws {
        let page = try String(
            contentsOf: LineLengthTests.repository.appending(path: "Peel/Views/ToolPage.swift"), encoding: .utf8
        )
        let pages = page.matches(of: /case \.\w+: (\w+Detail)\n/).map { String($0.1) }
        #expect(!pages.isEmpty)
        for name in pages {
            #expect(page.contains("private var \(name): some View {\n        PageOfChoice("), "\(name) holds back its row")
        }
    }

    /// A page stays on screen while the page of the row chosen next is built, and its commands would act on the row
    /// before.
    @Test func everyCommandAPageOffersAsksWhetherItsRowIsStillChosen() throws {
        let commands = ["moveToTrash", "selectRows", "forgetReceipt", "openStorageSettings"]
        var offers = 0
        // What a list offers is its own, whichever row is chosen.
        for file in try LineLengthTests.swiftFiles()
        where file.path(percentEncoded: false).contains("/Peel/Views/")
            && !file.lastPathComponent.hasSuffix("List.swift") {
            let text = try String(contentsOf: file, encoding: .utf8)
            for offer in text.split(separator: /\.focused(?:Scene)?Value\(/).dropFirst() {
                let lines = offer.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                guard let command = commands.first(where: { lines[0].hasPrefix("\\.\($0),") }) else { continue }
                offers += 1
                let whole = lines[0].hasSuffix(",") ? lines[1] : lines[0]
                #expect(
                    whole.contains(/\.from\((?:standing|pageStanding)\)/),
                    "\(file.lastPathComponent) offers \(command) after its row"
                )
            }
        }
        #expect(offers >= 6)
    }

    /// The list, the words beside it, Stop in the toolbar and the bar at the foot change together only when what a scan
    /// found fills its page in the update in which the scan ends.
    @Test func aLibraryFillsItsPageBeforeItWaitsForAnythingElse() throws {
        let fills = [
            "AppLibrary": ["adopt("], "BackgroundItemLibrary": ["show("], "BulkRemovalPlan": ["show("],
            "CloudLibrary": ["files = "], "DeveloperLibrary": ["environments = "],
            "DuplicateLibrary": ["scan = "], "ExtensionLibrary": ["show("],
            "FileSearchLibrary": ["results = "], "HomebrewLibrary": ["packages = "], "InstallerLibrary": ["scan = "],
            "IntelLibrary": ["show("], "OrphanLibrary": ["scan = "], "PackageLibrary": ["receipts = "],
            "PluginLibrary": ["plugins = "], "ProjectLibrary": ["groups = "], "RemovalPlan": ["uninstallation = "],
            "ResetPlan": ["reset = "], "SpaceLibrary": ["report = ", "keep("],
        ]
        var libraries: Set<String> = []
        for file in try LineLengthTests.swiftFiles() where file.path(percentEncoded: false).contains("/Peel/Model/") {
            let text = try String(contentsOf: file, encoding: .utf8)
            // Duplicates runs its scan by itself, and says so with a flag of its own.
            let scan = text.contains("= ScanRun()") ? "scanRun.run" : "await scanning"
            guard text.contains(scan) else { continue }
            let library = file.deletingPathExtension().lastPathComponent
            libraries.insert(library)
            let filling = try #require(fills[library], "\(library) fills its page")
            for call in text.ranges(of: scan) {
                let after = Self.afterTheCall(text[call.upperBound...]).prefix { $0 != "    }" }
                let filled = after.firstIndex { line in filling.contains { line.contains($0) } }
                let waits = after.firstIndex { $0.contains(/^[^\/]*\bawait\b/) } ?? after.endIndex
                #expect(filled.map { $0 < waits } == true, "\(library) waits between its scan and its page")
                let ends = after.firstIndex { $0.contains("isScanning = false") }
                #expect(ends.map { $0 < waits } != false, "\(library) says it scans after it filled its page")
            }
        }
        #expect(libraries == Set(fills.keys))
    }

    /// The lines after the one on which a call ends, given the source from its first bracket on.
    private static func afterTheCall(_ source: Substring) -> ArraySlice<Substring> {
        var depth = 0
        let end = source.firstIndex { character in
            if "({[".contains(character) { depth += 1 }
            if ")}]".contains(character) { depth -= 1 }
            return depth == 0 && ")}]".contains(character)
        }
        return source[(end ?? source.startIndex)...].split(separator: "\n", omittingEmptySubsequences: false).dropFirst()
    }

    /// On a network disk that stopped answering, each of these would hold the main thread: the models read such facts.
    @Test func whatTheAppShowsNeverAsksTheDiskForAPath() throws {
        let ofADisk = /fileExists\(|displayName\(atPath:|icon\(forFile: (?!Bundle\.main)|\bl?stat\(|resourceValues\(/
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles() {
            let path = String(file.path(percentEncoded: false).dropFirst(root.count))
            guard path.hasPrefix("Peel/") else { continue }
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            let isAView = path.hasPrefix("Peel/Views/")
            for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                && (line.contains(".standardizedFileURL") || line.contains(/url\.isMissing|URL\([^)]*\)\.isMissing/)
                    || isAView && line.contains(ofADisk)) {
                found.append("\(path):\(index + 1)")
            }
        }
        #expect(found.isEmpty, "Asks the disk where the app draws: \(found)")
    }

    /// Japanese and Chinese write no space between two sentences, so the catalog says what stands there.
    @Test func twoSentencesOfTheAppAreJoinedOnlyThroughTheCatalog() throws {
        let notSentences: Set = ["HomebrewLibrary.swift", "HomeDeviceCard.swift", "HomebrewFindingRow.swift"]
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles() where !notSentences.contains(file.lastPathComponent) {
            let path = String(file.path(percentEncoded: false).dropFirst(root.count))
            guard path.hasPrefix("Peel/") else { continue }
            for (index, line) in try String(contentsOf: file, encoding: .utf8).split(separator: "\n").enumerated()
            where line.contains(/joined\(separator: " "\)|\+ " "|" " \+|\+= AttributedString\(" "/) {
                found.append("\(path):\(index + 1)")
            }
        }
        #expect(found.isEmpty, "Two sentences go through joinedAsSentences(): \(found)")
    }

    @Test func aPathThePersonSeesOrCopiesEndsWithoutASlash() throws {
        let raw = ".path(percentEncoded: false)"
        let shown = ["Text(verbatim:", "setString(", "explanation)\""]
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles() where file.path(percentEncoded: false).contains("/Peel/Views/") {
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            for (index, line) in lines.enumerated() where line.contains(raw) && shown.contains(where: line.contains) {
                found.append("\(file.path(percentEncoded: false).dropFirst(root.count)):\(index + 1)")
            }
        }
        #expect(found.isEmpty, "A folder's URL keeps its slash in path(percentEncoded:); use fullPath: \(found)")
    }

    @Test func aCommandForThePersonNeverNamesBrewByHand() throws {
        let command = try Regex("[`\"](sudo )?brew (upgrade|uninstall|reinstall|install|update|unpin|info|services stop)")
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles() where !file.path(percentEncoded: false).contains("Tests/") {
            let lines = try String(contentsOf: file, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
            for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                if line.contains(command) {
                    found.append("\(file.path(percentEncoded: false).dropFirst(root.count)):\(index + 1)")
                }
            }
        }
        #expect(found.isEmpty, "Terminal may find another Homebrew under `brew`; use Homebrew.wordForTerminal: \(found)")
    }
}
