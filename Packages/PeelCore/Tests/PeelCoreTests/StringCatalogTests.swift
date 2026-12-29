import AppKit
import Foundation
import Testing

/// Every language the project declares is complete and sound in every catalog. The build checks almost
/// none of this: a reordered placeholder without numbers, a plural with no `other`, an empty value and a
/// broken `inflect` all compile, and show a wrong number, `(null)`, a crash or raw markup at run time.
@Suite struct StringCatalogTests {
    static let catalogs = [
        Catalog(path: "Localization/Peel/Localizable.xcstrings", table: .localizable),
        Catalog(path: "Localization/PeelFinder/Localizable.xcstrings", table: .localizable),
        Catalog(path: "Localization/Peel/InfoPlist.xcstrings", table: .infoPlist),
        Catalog(path: "Localization/PeelFinder/InfoPlist.xcstrings", table: .infoPlist),
        Catalog(path: "Localization/Peel/AppShortcuts.xcstrings", table: .appShortcuts),
        Catalog(path: "Localization/Peel/DebugBuild.xcstrings", table: .localizable),
    ]

    @Test(arguments: catalogs) func everyDeclaredLanguageIsCompleteAndSound(catalog: Catalog) throws {
        var checker = CatalogChecker(root: Self.repository, required: try Self.declaredLanguages())
        checker.check(catalog)
        for warning in checker.warnings { Issue.record("\(warning)", severity: .warning) }
        #expect(checker.problems.isEmpty, "\(checker.problems.prefix(40).map(\.description).joined(separator: "\n"))")
    }

    @Test func noSentenceSaysThatOnlyStartingOverHelps() throws {
        let checker = CatalogChecker(root: Self.repository, required: [])
        let file = checker.load("Localization/Peel/Localizable.xcstrings")
        let strings = try #require(file?["strings"] as? [String: [String: Any]])

        let alone = strings.filter { $0.value["extractionState"] as? String != "stale" }.keys
            .filter { $0.localizedCaseInsensitiveContains("until you start") }

        #expect(alone.isEmpty, "\(alone.sorted().joined(separator: "\n"))")
    }

    /// Foundation inflects formula into formulas, and Homebrew and the rest of Peel write formulae.
    @Test func severalFormulaeReadAsHomebrewWritesThem() throws {
        let checker = CatalogChecker(root: Self.repository, required: [])
        let file = checker.load("Localization/Peel/Localizable.xcstrings")
        let strings = try #require(file?["strings"] as? [String: [String: Any]])
        let counted = strings.filter {
            $0.key.contains("formula](inflect: true)") && $0.value["extractionState"] as? String != "stale"
        }
        #expect(!counted.isEmpty)

        for (key, entry) in counted {
            let english = (entry["localizations"] as? [String: Any])?["en"] as? [String: Any]
            let plural = (english?["variations"] as? [String: Any])?["plural"] as? [String: Any]
            let several = (plural?["other"] as? [String: Any])?["stringUnit"] as? [String: Any]
            #expect((several?["value"] as? String)?.contains("formulae") == true, "\(key)")
        }
    }

    /// Every text of an Info.plist that macOS shows, the permission prompts and the copyright, is in its InfoPlist
    /// catalog, or macOS shows it in English in every language.
    @Test(arguments: [
        ("Support/Peel-Info.plist", "Localization/Peel/InfoPlist.xcstrings"),
        ("Support/PeelFinder-Info.plist", "Localization/PeelFinder/InfoPlist.xcstrings"),
    ])
    func infoPlistTextIsInItsCatalog(plist path: String, catalog catalogPath: String) throws {
        let data = try Data(contentsOf: Self.repository.appending(path: path))
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let shown = Set(plist.keys.filter { $0.hasSuffix("UsageDescription") || $0 == "NSHumanReadableCopyright" })
        let checker = CatalogChecker(root: Self.repository, required: [])
        let file = checker.load(catalogPath)
        let catalog = try #require(file?["strings"] as? [String: [String: Any]])
        let translated = Set(catalog.filter { $0.value["shouldTranslate"] as? Bool != false }.keys)
        #expect(shown == translated)
    }

    @Test func theFinderExtensionsCopyrightReadsAsTheAppsInEveryLanguage() throws {
        let checker = CatalogChecker(root: Self.repository, required: [])
        func copyright(in path: String) throws -> [String: Any] {
            let strings = try #require(checker.load(path)?["strings"] as? [String: [String: Any]])
            return try #require(strings["NSHumanReadableCopyright"]?["localizations"] as? [String: Any])
        }
        let app = try copyright(in: "Localization/Peel/InfoPlist.xcstrings")
        let finder = try copyright(in: "Localization/PeelFinder/InfoPlist.xcstrings")
        let differing = Set(app.keys).union(finder.keys).sorted().filter {
            app[$0] as? NSDictionary != finder[$0] as? NSDictionary
        }
        #expect(differing.isEmpty, "the extension's copyright differs from the app's in \(differing)")
    }

    /// Items Peel puts in menus SwiftUI builds use SwiftUI's own words in each language, or the menu reads as if
    /// two apps wrote it: German puts a no-break space before its ellipsis, and Traditional Chinese writes ⋯. The
    /// same goes for the one name SwiftUI looks up in Peel's own strings.
    @Test func menuWordsAreApples() throws {
        var checker = CatalogChecker(root: Self.repository, required: try Self.declaredLanguages())
        checker.checkMenuWords()
        #expect(checker.problems.isEmpty, "\(checker.problems.map(\.description).joined(separator: "\n"))")
    }

    /// The places and commands Peel names most read as macOS names them in each language, from the system's own
    /// tables on this Mac.
    @Test func placesAndCommandsAreMacOSsWords() throws {
        var checker = CatalogChecker(root: Self.repository, required: try Self.declaredLanguages())
        checker.checkSystemWords()
        #expect(checker.problems.isEmpty, "\(checker.problems.map(\.description).joined(separator: "\n"))")
    }

    @Test func appsOfMacOSAreNamedAsTheyNameThemselves() throws {
        var checker = CatalogChecker(root: Self.repository, required: try Self.declaredLanguages())
        checker.checkAppNames()
        #expect(checker.problems.isEmpty, "\(checker.problems.map(\.description).joined(separator: "\n"))")
    }

    /// A sentence that sends the person to the Screenshot app names what to click there as that app does.
    @Test func theLabelsOfTheScreenshotAppAreItsOwn() throws {
        let table = URL(filePath: "/System/Library/CoreServices/screencaptureui.app/Contents/Resources/Localizable.loctable")
        let words = try #require(
            PropertyListSerialization.propertyList(from: Data(contentsOf: table), format: nil) as? [String: Any]
        )
        let catalog = try Self.localizable()
        let sentences = catalog.keys.filter { $0.hasSuffix("click Options, and choose it under Save to.") }
        #expect(sentences.count == 5)
        for language in try Self.declaredLanguages() {
            let labels = try #require(words[CatalogChecker.appleLanguages[language] ?? language] as? [String: Any])
            let options = try #require(labels["Options"] as? String)
            let saveTo = try #require(labels["Save to"] as? String).trimmingCharacters(in: [":"])
            for sentence in sentences {
                let said = Self.value(of: sentence, in: language, catalog)?.replacing("\u{00A0}", with: " ") ?? ""
                let afterOptions = said.range(of: options).map { said[$0.upperBound...] }
                #expect(afterOptions?.contains(saveTo) == true, "\(language) names no \(options) and \(saveTo): \(said)")
            }
        }
    }

    /// The app quotes the Finder extension's menu item by name, so both catalogs have to agree on it.
    @Test func theFinderItemIsQuotedAsTranslated() throws {
        var checker = CatalogChecker(root: Self.repository, required: try Self.declaredLanguages())
        checker.checkFinderItem()
        #expect(checker.problems.isEmpty, "\(checker.problems.map(\.description).joined(separator: "\n"))")
    }

    @Test func romanianCallsAReceiptARecord() throws {
        let checker = CatalogChecker(root: Self.repository, required: [])
        var found: [String] = []
        for catalog in Self.catalogs {
            let strings = try #require(checker.load(catalog.path)?["strings"] as? [String: [String: Any]])
            for (key, entry) in strings {
                let romanian = (entry["localizations"] as? [String: Any])?["ro"] as? [String: Any] ?? [:]
                if checker.leaves(romanian).contains(where: { $0.text.localizedCaseInsensitiveContains("recipis") }) {
                    found.append(key)
                }
            }
        }
        #expect(found.isEmpty, "Romanian writes „înregistrare” for a receipt: \(found.sorted())")
    }

    /// A row the person selects gives other words before the same reason (`RemovalRow.caution`).
    @Test func everyNoteOfAnUnselectedRowBeginsWithTheSameWords() throws {
        let catalog = try Self.localizable()
        let words = "Not selected:"
        for language in try Self.declaredLanguages() {
            let notes = catalog.keys.filter { $0.hasPrefix(words) }.compactMap {
                Self.value(of: $0, in: language, catalog)
            }
            let beginnings = Set(notes.map { note in
                note.firstIndex { ":：".contains($0) }.map { String(note[...$0]) } ?? note
            })
            #expect(beginnings.count <= 1, "\(language): \(beginnings.sorted())")
        }
    }

    @Test func aCommandLineToolHasOneName() throws {
        let catalog = try Self.localizable()
        var problems: [String] = []
        for language in try Self.declaredLanguages() {
            guard let kind = Self.value(of: "Command-Line Tool", in: language, catalog),
                  let name = Self.value(of: "Command-line tool", in: language, catalog) else { continue }
            // Some languages capitalize every word of a kind, as Portuguese and Turkish do.
            let locale = Locale(identifier: language)
            if kind.lowercased(with: locale) != name.lowercased(with: locale) {
                problems.append("\(language): a table's kind reads \(kind.debugDescription), Settings \(name.debugDescription)")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// Each sidebar name fits in the font the sidebar draws with, at both weights for Bold Text. The sidebar grows
    /// to 320 points for its longest name and cuts a longer one: 37 of those points are the row's insets, and 26
    /// are the symbol and its gap.
    @Test func namesFitTheirPlaces() throws {
        let catalog = try Self.localizable()
        let room = Self.sidebarMaximum - Self.sidebarRowInsets - Self.sidebarSymbol
        var problems: [String] = []
        for language in try Self.declaredLanguages() {
            for key in Self.sidebarNames {
                guard let text = Self.value(of: key, in: language, catalog), Self.width(text, in: language) > room
                else { continue }
                problems.append("\(language): \(text.debugDescription) is \(Int(Self.width(text, in: language))) points, and a sidebar row has \(Int(room))")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// On macOS 26, a page's tabs are one segmented control in the title bar, with equal segments: the widest
    /// title plus 23.5 points each, or 27 at either end. The toolbar keeps the control only while its column is
    /// 24 points wider, and otherwise moves it into its overflow menu. Without the sidebar, the column must be 160
    /// points wider, since the window buttons and the sidebar button come first. When the window is too narrow for
    /// both, the sidebar steps aside for the tabs of Tweaks, Terminal, and Settings (`TabBar.width`). The Settings
    /// window lays its tabs out as toolbar items and is not checked here.
    @MainActor @Test func tabBarsFitTheirWindows() throws {
        let catalog = try Self.localizable()
        let settings = ["General", "Exclusions", "Privacy", "Helper", "Applications"]
        let tweaks = ["Dock", "Screenshots", "Finder", "Typing", "Windows", "Privacy"]
        let terminal = ["Themes", "Terminal", "Shell", "Git", "SSH", "Tools"]
        var problems: [String] = []
        for language in try Self.declaredLanguages() {
            let font = Self.font(NSFont.systemFont(ofSize: NSFont.systemFontSize), in: language)
            func bar(_ keys: [String]) -> CGFloat {
                let titles = keys.map { Self.value(of: $0, in: language, catalog) ?? $0 }
                let widest = titles.indices.map { index in
                    let end = index == 0 || index == titles.count - 1
                    return ceil(
                        (titles[index] as NSString).size(withAttributes: [.font: font]).width + (end ? 27 : 23.5)
                    )
                }.max() ?? 0
                return CGFloat(titles.count) * widest
            }
            let widestName =
                Self.sidebarNames.map { Self.width(Self.value(of: $0, in: language, catalog) ?? $0, in: language) }
                .max() ?? 0
            // Plus a scroll bar's width, which `ToolSidebar` adds where scroll bars show beside the content.
            let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
            let sidebar = max(
                min(ceil(widestName + Self.sidebarSymbol) + Self.sidebarRowInsets, Self.sidebarMaximum) + scroller,
                220
            )
            let checks: [(needs: CGFloat, room: CGFloat, what: String)] = [
                (sidebar + bar(settings) + 24, 1120, "Settings' tabs beside the sidebar at the default window"),
                (bar(settings) + 160, 960, "Settings' tabs alone at the narrowest window"),
                (sidebar + bar(terminal) + 24, 1120, "Terminal's tabs beside the sidebar at the default window"),
                (bar(terminal) + 160, 960, "Terminal's tabs alone at the narrowest window"),
                (sidebar + bar(tweaks) + 24, 1120, "Tweaks' tabs beside the sidebar at the default window"),
                (bar(tweaks) + 160, 960, "Tweaks' tabs alone at the narrowest window"),
            ]
            for check in checks where check.needs > check.room {
                problems.append("\(language): \(check.what) need \(Int(check.needs)) points of \(Int(check.room))")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test func theBadgesOfACopyReadApartAndTheNoteNamesTheOneThatStaysAsItReads() throws {
        let strings = try Self.localizable()
        let note = "A copy marked Stays is never moved. Click its symbol to see why."
        for language in try Self.declaredLanguages() {
            let stays = try #require(Self.value(of: "Stays", in: language, strings))
            #expect(Self.value(of: "Keep", in: language, strings) != stays, "\(language)")
            #expect(Self.value(of: note, in: language, strings)?.contains(stays) == true, "\(language)")
        }
    }

    @Test func everyAboutCreditFitsOnOneLine() throws {
        let localizable = try Self.localizable()
        let debugBuild = try Self.strings(in: "Localization/Peel/DebugBuild.xcstrings")
        let credits = [
            (localizable, "The peel command uses [swift-argument-parser](peel-license:swift-argument-parser-LICENSE)"),
            (localizable, "The face’s motion is adapted from [blobatar](peel-license:blobatar-LICENSE)"),
            (debugBuild, "The DEV icon is made with [blueprint](https://github.com/MustafaNatur/blueprint)"),
            (localizable, "Peel updates itself with [Sparkle](peel-license:Sparkle-LICENSE)"),
        ]
        let aboutWidth: CGFloat = 380
        let padding: CGFloat = 32
        let callout = NSFont.preferredFont(forTextStyle: .callout)
        var problems: [String] = []
        for language in try ["en"] + Self.declaredLanguages() {
            let font = Self.font(callout, in: language)
            for (catalog, key) in credits {
                guard catalog[key] != nil else {
                    problems.append("\(key.debugDescription) is not in the catalog")
                    continue
                }
                let text = (Self.value(of: key, in: language, catalog) ?? key)
                    .replacing(/\[([^\]]+)\]\([^)]+\)/) { String($0.output.1) }
                let width = (text as NSString).size(withAttributes: [.font: font]).width
                if width > aboutWidth - 2 * padding {
                    problems.append("\(language): \(text.debugDescription) is \(Int(width.rounded(.up))) points, and About has \(Int(aboutWidth - 2 * padding))")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// Home's greeting on Peel's birthday fits beside its cake at its smallest scale, 0.7, in the weight it is drawn
    /// with and in the black that Bold Text draws it with. Home's column is 360 points with 28 on each side, and the
    /// cake takes 38 and the 10 before it.
    @Test func theBirthdayGreetingFitsBesideItsCake() throws {
        let key = "Happy birthday, Peel!"
        let catalog = try Self.localizable()
        let room: CGFloat = (360 - 2 * 28 - 38 - 10) / 0.7
        var problems: [String] = []
        for language in try ["en"] + Self.declaredLanguages() {
            let text = Self.value(of: key, in: language, catalog) ?? key
            for weight in [NSFont.Weight.bold, .black] {
                let system = NSFont.systemFont(ofSize: 26, weight: weight)
                let rounded = system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 26) }
                let font = Self.font(rounded ?? system, in: language)
                let width = (text as NSString).size(withAttributes: [.font: font]).width
                if width > room {
                    problems.append("\(language): \(text.debugDescription) is \(Int(width.rounded(.up))) points, and the greeting has \(Int(room))")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// A notice puts its buttons under its words when they don't fit beside them (`NoticePlan`), across the notice's
    /// whole width, so each button has to fit there on its own, in every language and with Bold Text. A page is never
    /// narrower than 480 points, a notice in its list has 16 on each side, and its buttons have the rest inside its
    /// margins of 12. A bordered button is about 30 points wider than its words.
    @Test func everyButtonFitsInANoticeOnTheNarrowestPage() throws {
        let catalog = try Self.localizable()
        let room: CGFloat = 480 - 2 * 16 - 2 * 12
        let bezel: CGFloat = 30
        let labels = try Self.buttonLabels()
        #expect(labels.count > 50)
        var problems: [String] = []
        for language in try ["en"] + Self.declaredLanguages() {
            for label in labels.sorted() {
                let text = Self.value(of: label, in: language, catalog) ?? label
                let width = Self.width(text, in: language) + bezel
                if width > room {
                    problems.append("\(language): \(text.debugDescription) is \(Int(width.rounded(.up))) points, and a notice has \(Int(room))")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// The count of what a scan has read stays on one line under the bar of its page, which is 320 points wide.
    @Test func whatAScanHasReadFitsOnOneLineUnderItsBar() throws {
        let key = "Looked at ^[%lld item](inflect: true)"
        let checker = CatalogChecker(root: Self.repository, required: [])
        let translations = try #require(try Self.localizable()[key]?["localizations"] as? [String: [String: Any]])
        var problems: [String] = []
        for language in try ["en"] + Self.declaredLanguages() {
            let count = 999_999_999.formatted(.number.locale(Locale(identifier: language)))
            for text in translations[language].map({ checker.leaves($0).map(\.text) }) ?? ["Looked at %lld items"] {
                let said = text.replacing("%lld", with: count)
                let width = Self.width(said, in: language)
                if width > 320 {
                    problems.append("\(language): \(said.debugDescription) is \(Int(width.rounded(.up))) points")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test func onlyJapaneseAndChineseWriteNoSpaceBetweenTwoSentences() throws {
        let catalog = try Self.localizable()
        for language in try Self.declaredLanguages() {
            let space = ["ja", "zh-Hans", "zh-Hant"].contains(language) ? "" : " "
            let joined = Self.value(of: "Two sentences", in: language, catalog)
            #expect(joined == "%1$@\(space)%2$@", "\(language)")
        }
    }

    /// The words of every button Peel draws, as its code writes them: `Button("…")`, `Link("…"`, and the title of a
    /// `CopyButton`. A label made while Peel runs is left out, since its words aren't in the catalog as they show.
    static func buttonLabels() throws -> Set<String> {
        let folder = repository.appending(path: "Peel", directoryHint: .isDirectory)
        let files = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects ?? [])
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let patterns = [#/(?:Button|Link)\("((?:[^"\\]|\\.)*)"/#, #/CopyButton\(.*title: "((?:[^"\\]|\\.)*)"/#]
        var labels: Set<String> = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for pattern in patterns {
                for match in source.matches(of: pattern) where !match.output.1.contains("\\(") {
                    labels.insert(String(match.output.1))
                }
            }
        }
        return labels
    }

    static let sidebarNames = [
        "Home", "Tweaks", "Terminal", "History", "Settings", "Applications", "Orphaned Files", "Intel Software",
        "Package Receipts", "Space", "Developer", "Build Artifacts", "Installers and Backups", "Duplicates",
        "iCloud Drive", "File Search", "Background Items", "Extensions", "Plug-ins",
    ]
    static let sidebarMaximum: CGFloat = 320
    static let sidebarRowInsets: CGFloat = 37
    static let sidebarSymbol: CGFloat = 26

    static func localizable() throws -> [String: [String: Any]] {
        try strings(in: "Localization/Peel/Localizable.xcstrings")
    }

    static func strings(in path: String) throws -> [String: [String: Any]] {
        let checker = CatalogChecker(root: repository, required: [])
        return try #require(checker.load(path)?["strings"] as? [String: [String: Any]])
    }

    static func value(of key: String, in language: String, _ catalog: [String: [String: Any]]) -> String? {
        let node = (catalog[key]?["localizations"] as? [String: Any])?[language] as? [String: Any]
        return (node?["stringUnit"] as? [String: Any])?["value"] as? String
    }

    /// The width of `text` in the regular or the bold system font, whichever is wider, since Bold Text may be on.
    static func width(_ text: String, in language: String) -> CGFloat {
        [NSFont.systemFont(ofSize: NSFont.systemFontSize), NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)]
            .map { (text as NSString).size(withAttributes: [.font: font($0, in: language)]).width }.max() ?? 0
    }

    /// `font` as an app running in `language` draws it, with the fallback fonts that language picks for the
    /// characters the font lacks. In an English process, Japanese kana would come from a Chinese font and draw wider.
    static func font(_ font: NSFont, in language: String) -> NSFont {
        let cascade = CTFontCopyDefaultCascadeListForLanguages(font, [language] as CFArray) as? [CTFontDescriptor] ?? []
        return NSFont(descriptor: font.fontDescriptor.addingAttributes([.cascadeList: cascade]), size: font.pointSize)
            ?? font
    }

    /// With no language declared, the checks above would have nothing to look at, so this runs them on a
    /// catalog with one of each defect.
    @Test func theRulesCatchWhatTheyAreFor() throws {
        let directory = try TemporaryDirectory()
        let folder = directory.url
        try FileManager.default.createDirectory(at: folder.appending(path: "Localization/Peel"), withIntermediateDirectories: true)
        func unit(_ value: String, _ state: String = "translated") -> [String: Any] {
            ["stringUnit": ["state": state, "value": value]]
        }
        func plural(_ forms: [String: String]) -> [String: Any] {
            ["variations": ["plural": forms.mapValues { unit($0) }]]
        }
        let strings: [String: Any] = [
            "Kept": ["localizations": [:]],
            "Empty": ["localizations": ["ro": unit("")]],
            "Waiting": ["localizations": ["ro": unit("În așteptare", "needs_review")]],
            "Gone": ["extractionState": "stale", "localizations": ["ro": unit("Dispărut")]],
            "Peel": ["shouldTranslate": false, "localizations": ["ro": unit("Coajă")]],
            "%@ free of %@": ["localizations": ["ro": unit("%@ din %lld")]],
            "%1$@ in %2$@": ["localizations": ["ro": unit("%2$@ în %@")]],
            "^[%lld file](inflect: true)": ["localizations": ["ro": unit("^[%lld fișier](inflect: true)")]],
            "^[%lld kind](inflect: true) of ^[file](agreeWithArgument: 1)": ["localizations": ["ro": plural(["one": "%lld fel de fișier", "few": "%lld feluri de fișiere", "other": "%lld de feluri de fișiere"])]],
            "%lld files": ["localizations": ["ro": plural(["one": "%lld fișier", "other": "%lld de fișiere"])]],
            "%lld kept": ["localizations": ["ro": unit("%lld păstrate")]],
            "Step %lld of %lld": ["localizations": ["ro": unit("Pasul %lld din %lld")]],
            "%lld apps": ["localizations": ["ro": plural(["one": "Aplicație", "few": "Aplicații", "other": "Aplicații"])]],
            "%lld folders": ["localizations": ["fr": plural(["one": "Un dossier", "many": "%lld de dossiers", "other": "%lld dossiers"])]],
            "^[%lld file](inflect: true) in ^[%lld folder](inflect: true)": ["localizations": ["ro": [
                "stringUnit": ["state": "translated", "value": "%#@files@ în %#@folders@"],
                "substitutions": [
                    "files": ["argNum": 1, "formatSpecifier": "lld", "variations": ["plural": ["one": unit("%arg fișier"), "few": unit("%arg fișiere"), "other": unit("%arg de fișiere")]]],
                    "folders": ["argNum": 2, "formatSpecifier": "lld", "variations": ["plural": ["one": unit("%arg dosar"), "few": unit("%arg dosare")]]],
                ],
            ]]],
            "Move to Trash": ["localizations": ["ro": unit("Mutați — acum")]],
            "Choose…": ["localizations": ["ro": unit("Alegeți...")]],
            "Run `brew unpin`": ["localizations": ["ro": unit("Rulați brew unpin")]],
            "Uses [a tool](peel-license:tool)": ["localizations": ["ro": unit("Folosește [un instrument](peel-license:instrument)")]],
            "OrbStack": ["localizations": ["ro": unit("OrbStack"), "fr": unit("OrbStack")]],
            "Don't": ["localizations": ["ro": unit("Nu"), "fr": unit("Non")]],
            "Can’t open %@": ["localizations": ["ro": unit("Nu se poate deschide %@"), "fr": unit("Impossible d'ouvrir %@")]],
            "Open in Photos": ["localizations": ["ro": unit("Deschide în Poze"), "fr": unit("Ouvrir dans Photos"), "nl": unit("Open in Foto's")]],
            "%@: links": ["localizations": ["ro": unit("Linkuri %@:"), "fr": unit("liens %@")]],
            "%@ used": ["localizations": ["ro": unit("%@ folosiți"), "fr": unit("%@ utilisés")]],
            "In the Trash": ["localizations": ["ro": unit("În Coș"), "fr": unit("Dans la Corbeille"), "cs": unit("V koši")]],
            "With Peel": ["localizations": ["ro": unit("Cu Peel"), "fr": unit("Avec Peel"), "ru": unit("С\u{00A0}Peel"), "pl": unit("Z\u{00A0}Peel")]],
            "Run `a b`": ["localizations": ["ro": unit("Rulați `a b`"), "fr": unit("Exécutez `a b`"), "cs": unit("Spusťte `a b`")]],
            "^[%lld folder](inflect: true) here": ["localizations": ["ro": plural(["one": "%lld dosar aici", "few": "%lld dosare aici", "other": "%lld de dosare aici"]), "fr": plural(["one": "%lld dossier ici", "many": "%lld de dossiers ici", "other": "%lld dossiers ici"]), "pl": plural(["one": "%lld folder tutaj", "few": "%lld\u{00A0}foldery tutaj", "many": "%lld\u{00A0}folderów tutaj", "other": "%lld\u{00A0}folderu tutaj"])]],
            "It would replace it": ["localizations": ["ro": unit("L-ar înlocui"), "fr": unit("Il le remplacerait")]],
            "Plug-ins in [a folder](peel-license:a-b)": ["localizations": ["ro": unit("Plug-inuri în [un dosar-nou](peel-license:a-b)"), "fr": unit("Plug-ins dans [un dossier](peel-license:a-b)")]],
            "About Peel": ["localizations": ["ro": unit("Despre Peel"), "fr": unit("À propos de Peel"), "ru": unit("О приложении «Peel»")]],
            "Made by Ana-Maria": ["localizations": ["ro": unit("Făcut de Ana-Maria"), "fr": unit("Fait par Ana-Maria")]],
            "Before zsh-autosuggestions, without --set-upstream": ["localizations": ["ro": unit("Înainte de zsh-autosuggestions, fără --set-upstream"), "fr": unit("Avant zsh-autosuggestions, sans --set-upstream")]],
            "Control-click an app": ["localizations": ["ro": unit("Faceți Control-clic pe o aplicație"), "fr": unit("Cliquez sur une app en maintenant Contrôle")]],
            "Needs your attention": ["localizations": ["ro": unit("Necesită atenția dumneavoastră"), "fr": unit("Requiert votre attention")]],
            "Choose a Folder…": ["localizations": ["ro": unit("Alegeți un dosar…"), "fr": unit("Choisir un dossier…"), "de": unit("Ordner auswählen …")]],
            "Add Folder…": ["localizations": ["ro": unit("Adăugați un dosar…"), "fr": unit("Ajouter un dossier…"), "de": unit("Ordner hinzufügen\u{00A0}…")]],
            "Forget %@?": ["localizations": ["ro": unit("Uitați %@?"), "fr": unit("Oublier %@ ?")]],
            "Forget it?": ["localizations": ["ro": unit("Îl uitați?"), "fr": unit("L’oublier\u{00A0}?")]],
            "Excluded with “%@”": ["localizations": ["ro": unit("Exclus odată cu „%@”"), "fr": unit("Exclu avec « %@ »")]],
            "Type `a :b`": ["localizations": ["ro": unit("Tastați `a :b`"), "fr": unit("Tapez `a :b`")]],
            "From the App Store": ["localizations": ["ro": unit("Din App Store"), "fr": unit("De l’App Store")]],
            "In the App Store": ["localizations": ["ro": unit("În App Store"), "fr": unit("Dans l’App\u{00A0}Store")]],
            "Run `brew pin`": ["localizations": ["ro": unit("Rulați `brew pinn`"), "fr": unit("Exécutez `brew pin`")]],
            "Run `peel uninstall %@`": ["localizations": ["ro": unit("Rulați `peel uninstall %1$@`"), "fr": unit("Exécutez `peel uninstall %@`")]],
            "Done.\n\nIt went.": ["localizations": ["ro": unit("Gata.\nA mers."), "fr": unit("Terminé.\n\nC’est fait.")]],
            "Paused": ["localizations": ["ro": unit("În pauză "), "fr": unit("En pause")]],
            "Forget this one?": ["localizations": ["ro": unit("Îl uitați."), "fr": unit("L’oublier\u{00A0}?")]],
            "Needs your approval": ["localizations": ["ro": unit("Necesită aprobarea dvs."), "fr": unit("Requiert votre accord")]],
            "%lld documents": ["localizations": ["ro": plural(["one": "Un document", "few": "Câteva documente", "other": "%lld de documente"]), "fr": plural(["one": "%lld document", "many": "%lld de documents", "other": "%lld documents"])]],
            "^[%lld photo](inflect: true) and ^[%lld video](inflect: true)": ["localizations": ["ro": [
                "stringUnit": ["state": "translated", "value": "%#@photos@ și %#@videos@"],
                "substitutions": [
                    "photos": ["argNum": 1, "formatSpecifier": "lld", "variations": ["plural": ["one": unit("o fotografie"), "few": unit("câteva fotografii"), "other": unit("%arg de fotografii")]]],
                    "videos": ["argNum": 2, "formatSpecifier": "lld", "variations": ["plural": ["one": unit("%arg video"), "few": unit("%arg videoclipuri"), "other": unit("%arg de videoclipuri")]]],
                ],
            ]]],
            "Start": ["localizations": ["ro": unit("Porniţi"), "fr": unit("Démarrer")]],
            "Named “%@”": ["localizations": ["ro": unit("Numit “%@”"), "fr": unit("Nommé «\u{00A0}%@\u{00A0}»")]],
            "Open": ["localizations": ["ro": unit("Deschideți"), "fr": unit("Ouvrir"), "uk": unit("Открыть")]],
            "Settings": ["localizations": ["ro": unit("Configurări"), "fr": unit("Réglages"), "zh-Hans": unit("設定")]],
        ]
        let catalog: [String: Any] = ["sourceLanguage": "en", "strings": strings, "version": "1.0"]
        try JSONSerialization.data(withJSONObject: catalog).write(to: folder.appending(path: "Localization/Peel/Localizable.xcstrings"))

        var checker = CatalogChecker(root: folder, required: ["ro", "fr"])
        checker.check(Catalog(path: "Localization/Peel/Localizable.xcstrings", table: .localizable))
        let phrases: [String: Any] = ["Show ${place} in ${applicationName}": ["localizations": [
            "en": ["stringSet": ["state": "new", "values": ["Show ${place} in ${applicationName}", "Open ${place} in ${applicationName}"]]],
            "ro": ["stringSet": ["state": "translated", "values": ["Arată ${place} în ${applicationName}", "Deschide ${applicationName}"]]],
            "fr": ["stringSet": ["state": "translated", "values": ["Afficher ${place} dans ${applicationName}", "Ouvrir ${place} dans ${applicationName}"]]],
        ]]]
        try JSONSerialization.data(withJSONObject: ["sourceLanguage": "en", "strings": phrases, "version": "1.0"])
            .write(to: folder.appending(path: "Localization/Peel/AppShortcuts.xcstrings"))
        checker.check(Catalog(path: "Localization/Peel/AppShortcuts.xcstrings", table: .appShortcuts))
        let caught = Dictionary(grouping: checker.problems, by: \.rule).mapValues { Set($0.map(\.key)) }

        #expect(caught["missing"]?.contains("Kept") == true)
        #expect(caught["empty"]?.contains("Empty") == true)
        #expect(caught["state"]?.contains("Waiting") == true)
        #expect(caught["stale"]?.contains("Gone") == true)
        #expect(caught["shouldTranslate"]?.contains("Peel") == true)
        #expect(caught["placeholder"]?.contains("%@ free of %@") == true, "a type changed")
        #expect(caught["placeholder"]?.contains("%1$@ in %2$@") == true, "numbered and unnumbered mixed")
        #expect(caught["inflect"]?.contains("^[%lld file](inflect: true)") == true, "Romanian cannot inflect")
        #expect(caught["plural"]?.contains("%lld files") == true, "Romanian has one, few, other")
        #expect(caught["plural"]?.contains("%lld kept") == true, "a count with one form")
        #expect(caught["plural"]?.contains("Step %lld of %lld") != true, "a position needs no form of its own")
        #expect(caught["plural"]?.contains("%lld apps") == true, "no form shows the number")
        #expect(caught["plural"]?.contains("%lld folders") == true, "French `one` is 0 as well as 1")
        let substituted = "^[%lld file](inflect: true) in ^[%lld folder](inflect: true)"
        #expect(caught["placeholder"]?.contains(substituted) != true, "a count written as a substitution fills its slot")
        #expect(caught["plural"]?.contains(substituted) == true, "a substitution is missing Romanian's other")
        #expect(caught["dash"]?.contains("Move to Trash") == true)
        #expect(caught["ellipsis"]?.contains("Choose…") == true)
        #expect(caught["markdown"]?.contains("Run `brew unpin`") == true)
        #expect(caught["markdown"]?.contains("Uses [a tool](peel-license:tool)") == true, "a link's address changed")
        #expect(
            caught["markdown"]?.contains("^[%lld kind](inflect: true) of ^[file](agreeWithArgument: 1)") != true,
            "an agreement is no link"
        )
        #expect(caught["sameEverywhere"]?.contains("OrbStack") == true, "a name or a command, never to translate")
        #expect(caught["apostrophe"]?.contains("Don't") == true, "the English writes the curly apostrophe")
        #expect(caught["apostrophe"]?.contains("Can’t open %@") == true, "French writes its own apostrophe")
        #expect(caught["apostrophe"]?.contains("Open in Photos") != true, "Dutch writes the straight one, as its macOS does")
        #expect(caught["case"]?.contains("%@: links") == true, "a word that starts the line takes a capital")
        #expect(caught["case"]?.contains("%@ used") != true, "the line starts with the figure")
        #expect(caught["space"]?.contains("In the Trash") == true, "a line could end with a one-letter word")
        #expect(caught["space"]?.contains("With Peel") != true, "a no-break space keeps it with the next word")
        #expect(caught["space"]?.contains("Run `a b`") != true, "code is written as it is typed")
        #expect(caught["space"]?.contains("Choose a Folder…") == true, "German keeps the ellipsis with its word")
        #expect(caught["space"]?.contains("Add Folder…") != true, "a no-break space before the ellipsis")
        #expect(caught["space"]?.contains("Forget %@?") == true, "French keeps its question mark with the word")
        #expect(caught["space"]?.contains("Forget it?") != true, "a no-break space before the question mark")
        #expect(caught["space"]?.contains("Excluded with “%@”") == true, "and inside its quotation marks")
        #expect(caught["space"]?.contains("Type `a :b`") != true, "code is written as it is typed")
        #expect(caught["space"]?.contains("From the App Store") == true, "French holds App Store together, Romanian doesn't")
        #expect(caught["space"]?.contains("In the App Store") != true, "a no-break space inside the name")
        #expect(caught["space"]?.contains("^[%lld folder](inflect: true) here") == true, "Polish keeps a count with its noun")
        #expect(caught["space"]?.contains("About Peel") != true, "SwiftUI's own words stay SwiftUI's")
        #expect(caught["hyphen"]?.contains("It would replace it") == true, "a hyphen that splits a Romanian word")
        #expect(caught["hyphen"]?.contains("Plug-ins in [a folder](peel-license:a-b)") != true, "plug-in and a link keep theirs")
        #expect(caught["hyphen"]?.contains("Made by Ana-Maria") != true, "a compound name keeps its own hyphen")
        #expect(caught["hyphen"]?.contains("Before zsh-autosuggestions, without --set-upstream") != true, "a name or an option the English has is typed as it is")
        #expect(caught["hyphen"]?.contains("Control-click an app") == true, "only a whole word the English has, never a part of one")
        #expect(caught["address"]?.contains("Needs your attention") == true, "Romanian writes dvs., as macOS does")
        #expect(caught["code"]?.contains("Run `brew pin`") == true, "code is typed as the English has it")
        #expect(caught["code"]?.contains("Run `peel uninstall %@`") != true, "a numbered placeholder is the same one")
        #expect(caught["edges"]?.contains("Done.\n\nIt went.") == true, "as many new lines as the English")
        #expect(caught["edges"]?.contains("Paused") == true, "no space at an end the English doesn't have")
        #expect(caught["end"]?.contains("Forget this one?") == true, "a question stays a question")
        #expect(caught["end"]?.contains("Needs your approval") != true, "dvs. carries its own full stop")
        #expect(caught["end"]?.contains("%@: links") != true, "a colon after a placeholder is part of what fills it")
        #expect(caught["plural"]?.contains("%lld documents") == true, "only the form for one may leave the number out")
        let photos = "^[%lld photo](inflect: true) and ^[%lld video](inflect: true)"
        #expect(caught["plural"]?.contains(photos) == true, "and so in a substitution")
        #expect(caught["cedilla"]?.contains("Start") == true, "Romanian writes ș and ț with a comma below")
        #expect(caught["quotes"]?.contains("Named “%@”") == true, "Romanian opens with „")
        #expect(caught["quotes"]?.contains("Excluded with “%@”") != true, "each language's own marks")
        #expect(caught["script"]?.contains("Open") == true, "a Russian letter in Ukrainian")
        #expect(caught["script"]?.contains("Settings") == true, "a Traditional character in Simplified Chinese")
        #expect(caught["phrase"]?.contains("Show ${place} in ${applicationName}") == true, "a phrase that lost its place")
    }

    /// Text the user reads always goes through the catalogs. `Text(verbatim:)` is only for what is not words, or
    /// for a name.
    @Test func noVerbatimTextIsAnInterfaceSentence() throws {
        let allowed: Set<String> = [
            "Peel", "PEEL", "brew", "brew.sh", "Țugui Dragoș-Constantin", "github.com/TuguiDragos/Peel", "© 2026", "·",
        ]
        let literal = try NSRegularExpression(pattern: #"Text\(verbatim: "((?:[^"\\]|\\.)*)"\)"#)
        var found: [String] = []
        for folder in ["Peel", "PeelFinder"] {
            let enumerator = FileManager.default.enumerator(
                at: Self.repository.appending(path: folder),
                includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                guard url.pathExtension == "swift", let source = try? String(contentsOf: url, encoding: .utf8) else {
                    continue
                }
                for match in literal.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                    let text = String(source[Range(match.range(at: 1), in: source)!])
                    guard !allowed.contains(text), text.contains(where: \.isLetter), !text.contains("\\(") else { continue }
                    found.append("\(url.lastPathComponent): \(text)")
                }
            }
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    static let repository = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    /// The languages the project declares, which are the ones the build ships. English and Base, the source,
    /// are left out.
    static func declaredLanguages() throws -> [String] {
        let project = try String(contentsOf: repository.appending(path: "Peel.xcodeproj/project.pbxproj"), encoding: .utf8)
        guard let range = project.range(of: #"knownRegions = \(([^)]*)\);"#, options: .regularExpression) else { return [] }
        return project[range]
            .dropFirst("knownRegions = (".count).dropLast(2)
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \n\t\"")) }
            .filter { !$0.isEmpty && $0 != "en" && $0 != "Base" }
    }
}

struct Catalog: CustomTestStringConvertible, Sendable {
    enum Table: Sendable { case localizable, infoPlist, appShortcuts }
    let path: String
    let table: Table
    var testDescription: String { path }
}

struct CatalogProblem: CustomStringConvertible {
    let catalog: String
    let key: String
    let language: String
    let rule: String
    let detail: String
    var description: String { "\(rule) [\(catalog) \(language)] \(key.debugDescription): \(detail)" }
}

struct CatalogChecker {
    /// The CLDR 48 cardinal plural categories of each language (cldr-json 48.2.2, `plurals.json`). Portuguese
    /// ships as `pt` with Brazilian text.
    static let plurals: [String: Set<String>] = [
        "en": ["one", "other"], "de": ["one", "other"], "nl": ["one", "other"], "sv": ["one", "other"], "tr": ["one", "other"],
        "ro": ["one", "few", "other"],
        "fr": ["one", "many", "other"], "es": ["one", "many", "other"], "it": ["one", "many", "other"], "pt": ["one", "many", "other"],
        "ja": ["other"], "ko": ["other"], "zh-Hans": ["other"], "zh-Hant": ["other"],
        "ru": ["one", "few", "many", "other"], "uk": ["one", "few", "many", "other"], "pl": ["one", "few", "many", "other"],
        "cs": ["one", "few", "many", "other"],
    ]
    static let dashes: Set<Character> = ["\u{2012}", "\u{2013}", "\u{2014}", "\u{2015}", "\u{2E3A}", "\u{2E3B}", "\u{FE31}", "\u{FE32}", "\u{FE58}"]
    /// The languages whose macOS writes the straight apostrophe, inside words and as its quotes: Apple's Dutch writes
    /// `Foto's` and `de map 'Apps'`. Every other language, English included, writes its own typographic marks.
    static let straightApostrophe: Set<String> = ["nl"]
    /// The languages whose macOS writes App Store with a no-break space, so a line never breaks inside the name.
    static let appStoreHeldTogether: Set<String> = ["cs", "de", "es", "fr", "ko", "nl", "pl", "ru", "uk"]
    /// Keys whose numbers are positions, or stand after a colon, with no word that changes with them.
    static let countsWithoutAgreement: Set<String> = [
        "Step %lld of %lld", "%@, line %lld", "This isn’t a valid property list. Look at line %lld.",
        "Files that go without their app: %lld", "Empty folders that go too: %lld",
        "Apps with steps for you before or after they go, listed on this page: %lld",
    ]
    /// Languages where `one` covers more than 1, so a `one` form without the number would also show for other
    /// counts. In French and Portuguese 0 takes `one`, and in Russian and Ukrainian 21 and 101 do.
    static let oneIsMoreThanOne: Set<String> = ["fr", "pt", "ru", "uk"]
    static let integer = try! NSRegularExpression(pattern: #"%(\d+\$)?(ll|l)?d"#)
    /// The language codes Apple's tables use where they differ from Peel's.
    static let appleLanguages = ["zh-Hans": "zh_CN", "zh-Hant": "zh_TW", "pt": "pt_BR"]
    /// The double quotation marks each language's macOS writes, opening and closing.
    static let quotationMarks: [String: (open: Character, close: Character)] = [
        "ro": ("„", "”"), "de": ("„", "“"), "fr": ("«", "»"), "es": ("“", "”"), "pt": ("“", "”"), "it": ("“", "”"),
        "ja": ("“", "”"), "zh-Hans": ("“", "”"), "zh-Hant": ("「", "」"), "nl": ("'", "'"), "ko": ("‘", "’"),
        "ru": ("«", "»"), "pl": ("„", "”"), "tr": ("“", "”"), "sv": ("”", "”"), "cs": ("„", "“"), "uk": ("«", "»"),
    ]
    static let doubleQuotationMarks: Set<Character> = ["“", "”", "„", "‟", "«", "»", "‹", "›", "「", "」", "『", "』", "\""]
    /// Letters only one of two sister languages writes, so a value pasted from the other shows.
    static let sisterLetters: [String: Set<Character>] = [
        "uk": ["ы", "Ы", "э", "Э", "ъ", "Ъ", "ё", "Ё"], "ru": ["і", "І", "ї", "Ї", "є", "Є", "ґ", "Ґ"],
    ]
    /// The ICU transforms that would change a character the other Chinese script writes.
    static let otherChineseScript: [String: StringTransform] = [
        "zh-Hans": StringTransform("Traditional-Simplified"), "zh-Hant": StringTransform("Simplified-Traditional"),
    ]
    /// The plural forms that may leave their count out: "one file", "no files".
    static let mayLeaveTheNumberOut: Set<String> = ["one", "zero"]
    static let endMarks: [Character: Character] = [
        ".": ".", "。": ".", "?": "?", "？": "?", ":": ":", "：": ":", "!": "!", "！": "!", "…": "…", "⋯": "…",
    ]

    /// What is between backticks, in order of text, a numbered placeholder read as the unnumbered one.
    static func codeSpans(_ text: String) -> [String] {
        let parts = text.components(separatedBy: "`")
        return stride(from: 1, to: parts.count, by: 2).map { parts[$0].replacing(/%\d+\$/, with: "%") }.sorted()
    }

    /// A sentence's words without its code and its links' addresses.
    static func prose(_ text: String) -> String {
        let parts = text.components(separatedBy: "`")
        return stride(from: 0, to: parts.count, by: 2).map { parts[$0] }.joined(separator: " ")
            .replacing(/\]\([^)]*\)/, with: "]")
    }

    /// The whitespace a text starts and ends with, and how many lines it has.
    static func edges(_ text: String) -> [String] {
        [String(text.prefix(while: \.isWhitespace)), String(text.reversed().prefix(while: \.isWhitespace)),
         String(text.count(where: { $0 == "\n" }))]
    }

    /// The mark a sentence ends with, after its closing quotation marks, brackets, and formatting, or nil for none.
    static func endMark(_ text: String) -> Character? {
        let closing: Set<Character> = ["”", "“", "\"", "»", "«", "」", "』", ")", "）", "’", "'", "`", "*", "_"]
        let rest = text.reversed().drop { $0.isWhitespace || closing.contains($0) }
        return rest.first.map { endMarks[$0] ?? " " }.flatMap { $0 == " " ? nil : $0 }
    }

    /// Whether a translation ends as its English does. A colon right after a placeholder belongs to what fills it,
    /// such as a link's scheme ("https:"), and Romanian's dvs. carries the full stop of the abbreviation, which may
    /// or may not end the sentence too.
    static func endsAlike(_ text: String, _ source: String, language: String) -> Bool {
        let filled = { (text: String) in text.replacing(/(%(?:\d+\$)?(?:lld|ld|d|@)):/) { String($0.1) } }
        let mark = endMark(filled(source))
        if language == "ro", text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("dvs.") {
            return mark == nil || mark == "."
        }
        return endMark(filled(text)) == mark
    }

    static func phrases(_ node: Any?) -> [String]? {
        ((node as? [String: Any])?["stringSet"] as? [String: Any])?["values"] as? [String]
    }
    /// What Peel says in macOS's own words, each with the system table and key that hold them.
    static let systemWords: [(key: String, table: String, apple: String)] = [
        ("Full Disk Access", "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable", "ALL_FILES"),
        ("App Management", "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable", "APPLICATION_BUNDLES"),
        ("Show in Finder", "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable", "REVEAL_IN_FINDER"),
        ("Login Items & Extensions", "/System/Library/ExtensionKit/Extensions/LoginItems.appex/Contents/Resources/Localizable.loctable", "Login Items & Extensions"),
        ("Check the spelling or try a new search.", "/System/Library/Frameworks/SwiftUI.framework/Versions/Current/Resources/Localizable.loctable", "ContentUnavailableView_Search_Secondary_Text"),
        ("Network Extensions", "/System/Library/ExtensionKit/Extensions/SettingsSystemExtensionController.appex/Contents/Resources/Localizable.loctable", "NETWORK_EXTENSIONS"),
        ("Camera Extensions", "/System/Library/ExtensionKit/Extensions/SettingsSystemExtensionController.appex/Contents/Resources/Localizable.loctable", "CMIO_EXTENSIONS"),
        ("Driver Extensions", "/System/Library/ExtensionKit/Extensions/SettingsSystemExtensionController.appex/Contents/Resources/Localizable.loctable", "DRIVERKIT_EXTENSIONS"),
        ("Endpoint Security Extensions", "/System/Library/ExtensionKit/Extensions/SettingsSystemExtensionController.appex/Contents/Resources/Localizable.loctable", "ENDPOINT_SECURITY_EXTENSIONS"),
    ]
    /// Words an update of macOS 27 changed, by place and language: macOS 26 and the first 27 show the older word,
    /// later ones the newer, which the catalog holds, so the older one on this Mac passes too.
    static let renamedWithinMacOS27: [String: [String: (older: String, newer: String)]] = [
        "Full Disk Access": ["ru": (older: "Доступ к диску", newer: "Полный доступ к диску")],
    ]
    /// The sentences that name an app of macOS, each with the app whose own name it carries.
    static let appNames: [(key: String, app: String)] = [
        ("It is the folder where the Music app keeps its media, or a folder in it.", "/System/Applications/Music.app"),
        ("It is the folder where the TV app keeps its media, or a folder in it.", "/System/Applications/TV.app"),
    ]
    /// The items Peel puts in menus SwiftUI builds, each with SwiftUI's key. Their words are SwiftUI's, whatever
    /// the English says: in Polish, About Peel reads "Peel…".
    static let menuWords = ["About Peel": "About %@", "Quit Peel": "Quit %@", "Settings…": "Settings…", "Find": "Find", "Undo": "Undo", "Redo": "Redo", "Copy": "Copy", "Select All": "Select All"]
    /// Names SwiftUI looks up in the app's own strings, so an app without the key shows them in English: here, the
    /// name of the tab bar a `TabView` puts in the toolbar, which VoiceOver reads and the overflow menu shows.
    static let swiftUIWords = ["Navigation Tab Bar": "Navigation Tab Bar"]
    static let oneLetterWords: [String: String] = ["cs": "vkszaiou", "ru": "вксиоуа", "pl": "wziaou"]
    static let countBeforeASpace = try! NSRegularExpression(pattern: #"%(\d+\$)?(ll|l)?d (?=\p{L})"#)

    static func oneLetterWordBeforeASpace(in text: String, language: String) -> String? {
        guard let letters = oneLetterWords[language] else { return nil }
        let prose = text.replacing(/`[^`]*`/, with: "")
        let pattern = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}\\-’'])([\(letters)\(letters.uppercased())]) (?=\\S)")
        guard let match = pattern.firstMatch(in: prose, range: NSRange(prose.startIndex..., in: prose)) else {
            return nil
        }
        return String(prose[Range(match.range(at: 1), in: prose)!])
    }

    static func plainSpaceBesideAFrenchMark(in text: String) -> Character? {
        let prose = text.replacing(/`[^`]*`/, with: "x")
        for (first, second) in zip(prose, prose.dropFirst()) {
            if first == " ", "?:!;»".contains(second) { return second }
            if first == "«", second == " " { return first }
        }
        return nil
    }

    static func hyphenInsideAWord(_ text: String, source: String) -> String? {
        let prose = text.replacing(/`[^`]*`/, with: "").replacing(/\[[^\]]*\]\([^)]*\)/, with: "")
        for match in prose.matches(of: /(\p{L}+)-(\p{L}+)/) {
            let (first, second) = (match.output.1, match.output.2)
            guard first.lowercased() != "plug", !(first.first!.isUppercase && second.first!.isUppercase),
                  !isAWholeWord(match.output.0, of: source) else { continue }
            return String(match.output.0)
        }
        return nil
    }

    static func isAWholeWord(_ word: Substring, of text: String) -> Bool {
        text.ranges(of: word).contains { range in
            !(range.lowerBound > text.startIndex && text[text.index(before: range.lowerBound)].isLetter)
                && !(range.upperBound < text.endIndex && text[range.upperBound].isLetter)
        }
    }

    /// A named count comes first in the pattern: read as a specifier, `%#@selected@` would be a `%@` with a `#` flag.
    static let specifier = try! NSRegularExpression(
        pattern: #"%#@[A-Za-z0-9_]+@|\$\{[A-Za-z]+\}|%(?:(\d+)\$)?[-+ #0']*\d*(?:\.\d+)?(hh|h|ll|l|q|L|z|t|j)?([@dDiuUxXoOfFeEgGcCsSpaA])|%%"#
    )

    let root: URL
    let required: [String]
    var problems: [CatalogProblem] = []
    var warnings: [CatalogProblem] = []

    /// Whether a translation may keep the `inflect` markup, which needs Foundation to inflect the language.
    /// Korean is left out: its particles inflect, but every English key marks a count, and Korean counts have
    /// one form.
    static func keepsInflection(_ language: String) -> Bool {
        language != "ko" && InflectionRule.canInflect(language: language)
    }

    struct Slot: Hashable, Comparable {
        let position: Int
        let kind: String
        static func < (a: Slot, b: Slot) -> Bool { (a.position, a.kind) < (b.position, b.kind) }
    }

    /// The arguments a string reads, by position, and whether it numbered them.
    static func slots(_ text: String) -> (slots: [Slot], numbered: Int, unnumbered: Int, named: [String]) {
        var slots: [Slot] = []
        var numbered = 0, unnumbered = 0, next = 1
        var named: [String] = []
        for match in specifier.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let whole = String(text[Range(match.range, in: text)!])
            if whole == "%%" { continue }
            if whole.hasPrefix("${") || whole.hasPrefix("%#@") { named.append(whole); continue }
            let length =
                match.range(at: 2).location == NSNotFound ? "" : String(text[Range(match.range(at: 2), in: text)!])
            let conversion = String(text[Range(match.range(at: 3), in: text)!])
            let kind = conversion == "@" ? "@" : length + conversion
            if match.range(at: 1).location != NSNotFound {
                numbered += 1
                slots.append(Slot(position: Int(text[Range(match.range(at: 1), in: text)!])!, kind: kind))
            } else {
                unnumbered += 1
                slots.append(Slot(position: next, kind: kind))
                next += 1
            }
        }
        return (slots.sorted(), numbered, unnumbered, named.sorted())
    }

    /// The addresses of a string's Markdown links, which a translation keeps as they are. A run marked `^[…](…)` is
    /// Apple's grammar agreement, such as `inflect` or `agreeWithArgument`, and no link.
    static func linkTargets(_ text: String) -> [String] {
        let link = try! NSRegularExpression(pattern: #"(?<!\^)\[[^\]]*\]\(([^)]*)\)"#)
        return link.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .map { String(text[Range($0.range(at: 1), in: text)!]) }
            .sorted()
    }

    /// Nil when the markup is sound: every `^[` became one inflected run and nothing of the syntax is left.
    static func brokenInflection(_ text: String) -> String? {
        let opened = text.components(separatedBy: "^[").count - 1
        guard opened > 0 || text.contains("(inflect") else { return nil }
        do {
            let parsed = try AttributedString(
                markdown: text,
                including: \.foundation,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            )
            let runs = parsed.runs.filter { $0.inflect != nil }.count
            let left = String(parsed.characters)
            if runs != opened { return "\(opened) ^[ but \(runs) inflected runs" }
            if left.contains("^[") || left.contains("](") { return "markup left in the text" }
            return nil
        } catch {
            return "Foundation cannot parse it"
        }
    }

    mutating func fail(_ catalog: String, _ key: String, _ language: String, _ rule: String, _ detail: String) {
        problems.append(CatalogProblem(catalog: catalog, key: key, language: language, rule: rule, detail: detail))
    }

    mutating func warn(_ catalog: String, _ key: String, _ language: String, _ rule: String, _ detail: String) {
        warnings.append(CatalogProblem(catalog: catalog, key: key, language: language, rule: rule, detail: detail))
    }

    func load(_ path: String) -> [String: Any]? {
        guard let data = try? Data(contentsOf: root.appending(path: path)) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    struct Leaf {
        var category: String?
        var state: String?
        var text: String
        /// One form of a count inside a sentence with several, where `%arg` stands for the count.
        var isSubstitution = false
    }

    /// Every leaf a language holds for one key: its plural category, if any, its state and its text.
    func leaves(_ node: [String: Any], category: String? = nil, isSubstitution: Bool = false) -> [Leaf] {
        var found: [Leaf] = []
        if let unit = node["stringUnit"] as? [String: Any] {
            found.append(
                Leaf(
                    category: category,
                    state: unit["state"] as? String,
                    text: unit["value"] as? String ?? "",
                    isSubstitution: isSubstitution
                )
            )
        }
        if let set = node["stringSet"] as? [String: Any] {
            found += (set["values"] as? [String] ?? [""]).map { Leaf(category: category, state: set["state"] as? String, text: $0) }
        }
        for (_, kinds) in node["variations"] as? [String: Any] ?? [:] {
            for (name, child) in kinds as? [String: Any] ?? [:] {
                found += leaves(child as? [String: Any] ?? [:], category: name, isSubstitution: isSubstitution)
            }
        }
        for (_, substitution) in node["substitutions"] as? [String: Any] ?? [:] {
            found += leaves(substitution as? [String: Any] ?? [:], isSubstitution: true)
        }
        return found
    }

    /// The arguments a sentence with several counts reads through `%#@name@`, by name.
    static func substitutions(_ node: [String: Any]) -> [String: Slot] {
        var found: [String: Slot] = [:]
        for (name, value) in node["substitutions"] as? [String: Any] ?? [:] {
            guard let substitution = value as? [String: Any], let position = substitution["argNum"] as? Int else { continue }
            let specifier = substitution["formatSpecifier"] as? String ?? "@"
            found["%#@\(name)@"] = Slot(position: position, kind: specifier)
        }
        return found
    }

    mutating func check(_ catalog: Catalog) {
        let path = catalog.path
        guard let file = load(path) else {
            fail(path, "", "", "missing", "cannot read the catalog")
            return
        }
        let strings = file["strings"] as? [String: [String: Any]] ?? [:]
        var present: Set<String> = []
        for (key, entry) in strings.sorted(by: { $0.key < $1.key }) {
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            let translated = localizations.keys.filter { $0 != "en" }
            present.formUnion(translated)
            if entry["extractionState"] as? String == "stale" { fail(path, key, "", "stale", "the code no longer has it, and it still ships") }
            if entry["shouldTranslate"] as? Bool == false {
                if !translated.isEmpty { fail(path, key, "", "shouldTranslate", "marked never to translate, and translated") }
                continue
            }
            // A key with a value of its own (`Unknown (extension state)`) is translated from that value.
            let source = englishValue(localizations) ?? key
            if source.contains("'") { fail(path, key, "en", "apostrophe", "the straight apostrophe: write ’, as macOS does") }
            // The same words in every language are a name or a command, which no translator should be asked for.
            let values = required.map { ((localizations[$0] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String }
            if !required.isEmpty, source.contains(where: \.isLetter), values.allSatisfy({ $0 == source }) {
                fail(path, key, "", "sameEverywhere", "the English in every language: mark it never to translate")
            }
            let sourceSlots = Self.slots(source)
            for language in Set(required).union(translated).sorted() {
                guard let node = localizations[language] as? [String: Any] else {
                    if required.contains(language) { fail(path, key, language, "missing", "no translation") }
                    continue
                }
                let found = leaves(node)
                if found.isEmpty { fail(path, key, language, "shape", "no stringUnit, stringSet or variation") }
                if catalog.table == .appShortcuts {
                    let english = Self.phrases(localizations["en"]) ?? [source]
                    let phrases = Self.phrases(node) ?? []
                    if phrases.count != english.count {
                        fail(path, key, language, "phrase", "\(phrases.count) phrases against the English \(english.count)")
                    }
                    for (phrase, original) in zip(phrases, english)
                    where Self.slots(phrase).named.sorted() != Self.slots(original).named.sorted() {
                        fail(path, key, language, "phrase", "\(Self.slots(phrase).named) against \(Self.slots(original).named)")
                    }
                }
                let substitutions = Self.substitutions(node)
                if (Self.plurals[language]?.count ?? 1) > 1, !Self.countsWithoutAgreement.contains(key),
                   Self.integer.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) != nil,
                   found.allSatisfy({ $0.category == nil }) {
                    fail(path, key, language, "plural", "it counts something, and this language needs a plural variation for it")
                }
                if ((node["variations"] as? [String: Any])?["plural"]) != nil,
                   Self.integer.numberOfMatches(in: source, range: NSRange(source.startIndex..., in: source)) > 1 {
                    fail(path, key, language, "plural", "plural forms beside two numbers, which the catalog ties to neither: give the counted one a substitution")
                }
                let categories = Set(found.filter { !$0.isSubstitution }.compactMap(\.category))
                let forms = found.filter { $0.category != nil && !$0.isSubstitution }
                if !forms.isEmpty,
                   !forms.contains(where: {
                       Self.integer.firstMatch(in: $0.text, range: NSRange($0.text.startIndex..., in: $0.text)) != nil
                   }) {
                    fail(path, key, language, "plural", "no form shows the number, which Xcode refuses to build: write a key for one and one for more")
                }
                if Self.oneIsMoreThanOne.contains(language) {
                    let ones = found.filter { $0.category == "one" }
                    if ones.contains(where: {
                        $0.isSubstitution
                            ? !$0.text.contains("%arg")
                            : Self.integer.firstMatch(in: $0.text, range: NSRange($0.text.startIndex..., in: $0.text))
                                == nil
                    }) {
                        fail(path, key, language, "plural", "`one` is not only 1 in this language, so its form shows the number")
                    }
                }
                if !categories.isEmpty, let cldr = Self.plurals[language] {
                    let missing = cldr.subtracting(categories)
                    let extra = categories.subtracting(cldr).subtracting(["zero"])
                    if !missing.isEmpty { fail(path, key, language, "plural", "missing \(missing.sorted())") }
                    if !extra.isEmpty { fail(path, key, language, "plural", "\(extra.sorted()) is no category of this language") }
                }
                for leaf in found {
                    check(
                        leaf,
                        key: key,
                        source: source,
                        sourceSlots: sourceSlots,
                        substitutions: substitutions,
                        language: language,
                        catalog: catalog
                    )
                }
                for (name, forms) in Self.substitutionCategories(node) {
                    guard let cldr = Self.plurals[language], !forms.isEmpty else { continue }
                    if !cldr.subtracting(forms).isEmpty { fail(path, key, language, "plural", "\(name) is missing \(cldr.subtracting(forms).sorted())") }
                }
            }
        }
        for language in present.subtracting(required).sorted() {
            warn(path, "", language, "undeclared", "translations exist and the language is not in knownRegions, so it ships half done")
        }
    }

    private mutating func check(
        _ leaf: Leaf,
        key: String,
        source: String,
        sourceSlots: (slots: [Slot], numbered: Int, unnumbered: Int, named: [String]),
        substitutions: [String: Slot], language: String, catalog: Catalog
    ) {
        let path = catalog.path
        let text = leaf.text
        guard !text.isEmpty else {
            fail(path, key, language, "empty", "an empty value ships empty, and crashes AttributedString(localized:) with an argument")
            return
        }
        if required.contains(language), leaf.state != "translated" { fail(path, key, language, "state", leaf.state ?? "no state") }
        if let dash = text.first(where: { Self.dashes.contains($0) }) {
            fail(path, key, language, "dash", "U+\(String(dash.unicodeScalars.first!.value, radix: 16, uppercase: true))")
        }
        if text.contains("'"), !Self.straightApostrophe.contains(language) {
            fail(path, key, language, "apostrophe", "the straight apostrophe: write this language's own, as its macOS does")
        }
        if language == "ro", let letter = text.first(where: { "şŞţŢ".contains($0) }) {
            fail(path, key, language, "cedilla", "“\(letter)” has a cedilla: Romanian writes ș and ț with a comma below")
        }
        let words = Self.prose(text)
        if let marks = Self.quotationMarks[language] {
            let used = words.filter(Self.doubleQuotationMarks.contains)
            let opened = used.count(where: { $0 == marks.open })
            let closed = used.count(where: { $0 == marks.close })
            if let wrong = used.first(where: { $0 != marks.open && $0 != marks.close }) {
                fail(path, key, language, "quotes", "\(wrong) is another language's mark: this one writes \(marks.open) and \(marks.close)")
            } else if marks.open == marks.close ? used.count % 2 != 0 : opened != closed {
                fail(path, key, language, "quotes", "as many \(marks.open) as \(marks.close)")
            }
        }
        if let letters = Self.sisterLetters[language], let letter = words.first(where: letters.contains) {
            fail(path, key, language, "script", "“\(letter)” is a letter of the sister language")
        }
        if let transform = Self.otherChineseScript[language],
           let converted = words.applyingTransform(transform, reverse: false), converted != words {
            let character = zip(words, converted).first { $0 != $1 }.map { String($0.0) } ?? ""
            fail(path, key, language, "script", "“\(character)” is written as the other Chinese script writes it")
        }
        // A key that starts with a placeholder starts its line, so a translation that starts with a word instead
        // capitalizes it. A substitution sits inside its sentence.
        if !leaf.isSubstitution, source.first == "%", let first = text.first, first.isLetter, first.isLowercase {
            fail(path, key, language, "case", "the line starts with this word here, so it takes a capital")
        }
        if text.contains("...") { fail(path, key, language, "ellipsis", "three full stops") }
        let ellipsis: Character = language == "zh-Hant" ? "\u{22EF}" : "…"
        if Self.menuWords[key] == nil, text.filter({ $0 == ellipsis }).count != source.filter({ $0 == "…" }).count {
            fail(path, key, language, "ellipsis", "the English has \(source.filter { $0 == "…" }.count), written \(ellipsis) in this language")
        }
        for mark in ["`", "*", "_"]
        where text.components(separatedBy: mark).count != source.components(separatedBy: mark).count {
            fail(path, key, language, "markdown", "\(mark) is formatting: as many as the English has")
        }
        if Self.linkTargets(text) != Self.linkTargets(source) { fail(path, key, language, "markdown", "a link's address has to stay as the English has it") }
        if let broken = Self.brokenInflection(text) { fail(path, key, language, "inflect", broken) }
        if text.contains("^["), !source.contains("^[") { fail(path, key, language, "inflect", "markup only where the English has it") }
        if text.contains("^["), !Self.keepsInflection(language) { fail(path, key, language, "inflect", "this language cannot inflect: use a plural variation") }
        if Self.menuWords[key] == nil, Self.swiftUIWords[key] == nil,
           let word = Self.oneLetterWordBeforeASpace(in: text, language: language) {
            fail(path, key, language, "space", "a no-break space after “\(word)”, so a line never ends with it")
        }
        if language == "pl",
           Self.countBeforeASpace.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
            fail(path, key, language, "space", "a no-break space between a count and its noun")
        }
        if language == "de", zip(" " + text, text).contains(where: { $1 == "…" && $0 != "\u{00A0}" }) {
            fail(path, key, language, "space", "a no-break space before the ellipsis, as macOS writes German")
        }
        if language == "fr", let mark = Self.plainSpaceBesideAFrenchMark(in: text) {
            fail(path, key, language, "space", "a no-break space beside “\(mark)”, as macOS writes French")
        }
        if Self.appStoreHeldTogether.contains(language), text.contains("App Store") {
            fail(path, key, language, "space", "App Store takes a no-break space, as this language's macOS writes it")
        }
        if language == "ro", let word = Self.hyphenInsideAWord(text, source: source) {
            fail(path, key, language, "hyphen", "U+2011 inside “\(word)”, as macOS writes a Romanian word")
        }
        if language == "ro", text.range(of: "dumneavoastr", options: .caseInsensitive) != nil {
            fail(path, key, language, "address", "dvs., as macOS writes it")
        }
        if catalog.table == .appShortcuts {
            if text.components(separatedBy: "${applicationName}").count != 2 { fail(path, key, language, "phrase", "needs ${applicationName} exactly once") }
            if Self.slots(text).named.filter({ $0 != "${applicationName}" }).count > 1 { fail(path, key, language, "phrase", "one parameter at most") }
            return
        }
        if leaf.isSubstitution {
            if text != text.trimmingCharacters(in: .whitespacesAndNewlines) {
                fail(path, key, language, "edges", "a form inside a sentence starts and ends with its words")
            }
            if let category = leaf.category, !Self.mayLeaveTheNumberOut.contains(category), !text.contains("%arg") {
                fail(path, key, language, "plural", "only the form for one may leave the number out")
            }
            return
        }
        if Self.codeSpans(text) != Self.codeSpans(source) {
            fail(path, key, language, "code", "what is between backticks is typed as the English has it")
        }
        if Self.menuWords[key] == nil, Self.swiftUIWords[key] == nil {
            if Self.edges(text) != Self.edges(source) {
                fail(path, key, language, "edges", "the spaces at its ends and its lines are the English's")
            }
            if !Self.endsAlike(text, source, language: language) {
                fail(path, key, language, "end", "it ends with another mark than the English")
            }
        }
        var slots = Self.slots(text)
        for name in slots.named where substitutions[name] != nil {
            slots.slots.append(substitutions[name]!)
        }
        slots.slots.sort()
        slots.named.removeAll { substitutions[$0] != nil }
        if slots.numbered > 0, slots.unnumbered > 0 { fail(path, key, language, "placeholder", "numbered and unnumbered mixed") }
        if slots.named != sourceSlots.named { fail(path, key, language, "placeholder", "\(slots.named) against \(sourceSlots.named)") }
        if slots.slots != sourceSlots.slots {
            let dropped = Set(sourceSlots.slots).subtracting(slots.slots)
            let added = Set(slots.slots).subtracting(sourceSlots.slots)
            // A plural form may leave its count out ("one file"), but never a name, and only when what is
            // left is numbered: an unnumbered %@ would then read the count.
            let dropsItsCount =
                leaf.category != nil && added.isEmpty && dropped.allSatisfy { $0.kind != "@" } && slots.unnumbered == 0
            if dropsItsCount, let category = leaf.category, !Self.mayLeaveTheNumberOut.contains(category) {
                fail(path, key, language, "plural", "only the form for one may leave the number out")
            } else if !dropsItsCount {
                fail(path, key, language, "placeholder", "\(slots.slots.map { "\($0.position):\($0.kind)" }) against \(sourceSlots.slots.map { "\($0.position):\($0.kind)" })")
            }
        }
        if source.contains("Peel"), !text.contains("Peel") { warn(path, key, language, "name", "Peel is missing") }
    }

    /// The plural forms of each count in a sentence with several counts.
    static func substitutionCategories(_ node: [String: Any]) -> [String: Set<String>] {
        var found: [String: Set<String>] = [:]
        for (name, value) in node["substitutions"] as? [String: Any] ?? [:] {
            let plural = ((value as? [String: Any])?["variations"] as? [String: Any])?["plural"] as? [String: Any] ?? [:]
            found[name] = Set(plural.keys)
        }
        return found
    }

    func englishValue(_ localizations: [String: Any]) -> String? {
        ((localizations["en"] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
    }

    mutating func checkMenuWords() {
        check(Self.menuWords, against: "MainMenu", rule: "menu")
        check(Self.swiftUIWords, against: "Localizable", rule: "swiftui")
        checkPathsThroughTheViewMenu()
    }

    /// A text that sends the person to one of Peel's pages through the View menu names that menu as SwiftUI does,
    /// since SwiftUI builds it. A path through the menus of another app stays as that app writes it.
    private mutating func checkPathsThroughTheViewMenu() {
        let file = "Localization/Peel/Localizable.xcstrings"
        let table = "/System/Library/Frameworks/SwiftUI.framework/Versions/Current/Resources/MainMenu.loctable"
        guard let data = try? Data(contentsOf: URL(filePath: table)),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let catalog = load(file)?["strings"] as? [String: [String: Any]] else { return }
        let marks = Set(Self.quotationMarks.values.flatMap { [$0.open, $0.close] }).union(Self.doubleQuotationMarks)
        for (key, entry) in catalog.sorted(by: { $0.key < $1.key }) {
            guard let page = key.firstMatch(of: /View > ([^>,.()]+)/)?.output.1,
                  catalog[page.trimmingCharacters(in: .whitespaces)] != nil,
                  let localizations = entry["localizations"] as? [String: Any] else { continue }
            for (language, node) in localizations where language != "en" {
                let names = plist[Self.appleLanguages[language] ?? language] as? [String: Any]
                guard let menu = names?["View"] as? String else {
                    fail(file, key, language, "menu", "SwiftUI names no View menu")
                    continue
                }
                for leaf in leaves(node as? [String: Any] ?? [:]) {
                    let leads = leaf.text.components(separatedBy: menu).dropFirst().contains { rest in
                        rest.drop { $0.isWhitespace || marks.contains($0) }.first.map { ">＞".contains($0) } == true
                    }
                    guard !leads else { continue }
                    fail(file, key, language, "menu", "SwiftUI names the View menu \(menu.debugDescription)")
                }
            }
        }
    }

    /// Compares each of `words` in Peel's catalog with one of SwiftUI's own tables. A key the catalog lacks
    /// fails too, since SwiftUI then shows its English.
    private mutating func check(_ words: [String: String], against table: String, rule: String) {
        let url = URL(filePath: "/System/Library/Frameworks/SwiftUI.framework/Versions/Current/Resources/\(table).loctable")
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let catalog = load("Localization/Peel/Localizable.xcstrings")?["strings"] as? [String: [String: Any]] else { return }
        for (key, apple) in words.sorted(by: { $0.key < $1.key }) {
            guard let localizations = catalog[key]?["localizations"] as? [String: Any] else {
                fail("Localization/Peel/Localizable.xcstrings", key, "en", rule, "missing, so SwiftUI shows its English")
                continue
            }
            for (language, node) in localizations where language != "en" {
                let swiftUILanguage = Self.appleLanguages[language] ?? language
                guard
                    let expected = (plist[swiftUILanguage] as? [String: String])?[apple]?.replacingOccurrences(
                        of: "%@",
                        with: "Peel"
                    ),
                      let value = leaves(node as? [String: Any] ?? [:]).first?.text else { continue }
                if value != expected { fail("Localization/Peel/Localizable.xcstrings", key, language, rule, "SwiftUI says \(expected.debugDescription)") }
            }
        }
    }

    /// Compares each of `systemWords` in Peel's catalog with the name macOS gives it in that language. A no-break
    /// space counts as a space: some languages keep a short word on the line of the next one.
    mutating func checkSystemWords() {
        guard let catalog = load("Localization/Peel/Localizable.xcstrings")?["strings"] as? [String: [String: Any]] else { return }
        func spaced(_ text: String) -> String {
            text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
        }
        for word in Self.systemWords {
            guard let data = try? Data(contentsOf: URL(filePath: word.table)),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            else {
                fail("Localization/Peel/Localizable.xcstrings", word.key, "en", "system", "\(word.table) is not on this Mac")
                continue
            }
            let localizations = catalog[word.key]?["localizations"] as? [String: Any] ?? [:]
            for language in required {
                guard
                    let expected = (plist[Self.appleLanguages[language] ?? language] as? [String: Any])?[word.apple]
                        as? String
                else {
                    fail("Localization/Peel/Localizable.xcstrings", word.key, language, "system", "macOS has no \(word.apple) in this language")
                    continue
                }
                let value = leaves(localizations[language] as? [String: Any] ?? [:]).first?.text
                if let renamed = Self.renamedWithinMacOS27[word.key]?[language],
                   spaced(expected) == spaced(renamed.older), value.map(spaced) == spaced(renamed.newer) {
                    continue
                }
                if value.map(spaced) != spaced(expected) {
                    fail("Localization/Peel/Localizable.xcstrings", word.key, language, "system", "macOS says \(expected.debugDescription)")
                }
            }
        }
    }

    mutating func checkAppNames() {
        guard let catalog = load("Localization/Peel/Localizable.xcstrings")?["strings"] as? [String: [String: Any]] else { return }
        for sentence in Self.appNames {
            let table = URL(filePath: sentence.app).appending(path: "Contents/Resources/InfoPlist.loctable")
            guard let data = try? Data(contentsOf: table),
                  let names = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            else {
                fail("Localization/Peel/Localizable.xcstrings", sentence.key, "en", "app name", "\(sentence.app) is not on this Mac")
                continue
            }
            let localizations = catalog[sentence.key]?["localizations"] as? [String: Any] ?? [:]
            for language in required {
                // An app's own table writes Brazilian Portuguese as pt, where a system table writes pt_BR.
                let local = names[Self.appleLanguages[language] ?? language] ?? names[language]
                guard let name = (local as? [String: Any])?["CFBundleDisplayName"] as? String else {
                    fail("Localization/Peel/Localizable.xcstrings", sentence.key, language, "app name", "the app has no name in this language")
                    continue
                }
                let value = leaves(localizations[language] as? [String: Any] ?? [:]).first?.text
                if value?.contains(name) != true {
                    fail("Localization/Peel/Localizable.xcstrings", sentence.key, language, "app name", "the app calls itself \(name.debugDescription)")
                }
            }
        }
    }

    mutating func checkFinderItem() {
        guard let finder = load("Localization/PeelFinder/Localizable.xcstrings")?["strings"] as? [String: [String: Any]],
              let app = load("Localization/Peel/Localizable.xcstrings")?["strings"] as? [String: [String: Any]],
              let item = finder["Uninstall with Peel…"]?["localizations"] as? [String: Any] else { return }
        for (language, node) in item where language != "en" {
            guard let name = leaves(node as? [String: Any] ?? [:]).first?.text else { continue }
            // The app names the item in running text, where it has no ellipsis.
            let quoted = name.trimmingCharacters(in: CharacterSet(charactersIn: "…\u{22EF} \u{00A0}"))
            for (key, entry) in app where key.contains("Uninstall with Peel") {
                guard let local = (entry["localizations"] as? [String: Any])?[language] as? [String: Any],
                      let text = leaves(local).first?.text else { continue }
                if !text.contains(quoted) { fail("Localization/Peel/Localizable.xcstrings", key, language, "finder", "does not quote \(quoted.debugDescription)") }
            }
        }
    }
}
