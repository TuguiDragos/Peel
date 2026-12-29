import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct UninstallQuestionTests {
    private let example = InstalledApp(
        url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "org.example.app", name: "Example"
    )

    @Observable
    final class Page {
        var isShown = true
    }

    private struct PageHost: View {
        let page: Page
        let question: RemovalQuestion

        var body: some View {
            if page.isShown {
                Color.clear.uninstallQuestion(question) {
                    UninstallQuestion.Content(words: UninstallQuestion.words(items: 1, total: SizeTotal([nil])))
                } move: { _ in }
            }
        }
    }

    @Test func theDockOptionSaysWhatTakingAnIconOutDoes() {
        #expect(UninstallQuestion.dockRestart.key == Tweak.Restart.dock.sentence?.key)
    }

    @Test func oneAppIsNamedWithTheSizeAndItsFilesAreCounted() {
        let size: Int64 = 190_700_000
        let words = UninstallQuestion.words(app: "Northwind", files: 44, total: SizeTotal([size]))
        #expect(words.title == "Move Northwind (\(size.byteCount)) to the Trash?")
        #expect(words.message == "Its 44 files go with it.")
        #expect(UninstallQuestion.words(app: "Northwind", files: 1, total: SizeTotal([size])).message
            == "Its 1 file goes with it.")
        #expect(UninstallQuestion.words(app: "Northwind", files: 0, total: SizeTotal([size])).message.isEmpty)
    }

    @Test func filesThatGoWithoutTheirAppAreCountedAsOtherPagesCountThem() {
        let size: Int64 = 3_000
        let words = UninstallQuestion.words(items: 3, total: SizeTotal([size]))
        #expect(words.title == "Move 3 items (\(size.byteCount)) to the Trash?")
        #expect(words.message.isEmpty)
    }

    @Test func severalAppsAreCountedAndNamedWithTheirFiles() {
        let size: Int64 = 356_400_000_000
        let names = ["Harbor Sync", "Lantern", "Northwind"]
        let words = UninstallQuestion.words(apps: names, files: 54, total: SizeTotal([size]))
        #expect(words.title == "Move 3 apps (\(size.byteCount)) to the Trash?")
        #expect(words.message == "Harbor Sync, Lantern, and Northwind go with their 54 files.")
        #expect(UninstallQuestion.words(apps: names, files: 1, total: SizeTotal([size]))
            .message == "Harbor Sync, Lantern, and Northwind go with their 1 file.")
        #expect(UninstallQuestion.words(apps: Array(names.prefix(2)), files: 0, total: SizeTotal([size]))
            .message == "Harbor Sync and Lantern")
    }

    @Test func aFolderTheMoveLeavesEmptyIsSaidToGoToo() {
        let support = URL(filePath: "/Library/Application Support/Example")
        let logs = URL(filePath: "/Library/Logs/Example")
        let said = { UninstallQuestion.leftEmpty($0).map { String(localized: $0) } }
        #expect(said([]) == nil)
        #expect(said([support]) == "/Library/Application Support/Example goes too, since nothing else is in it.")
        #expect(said([support, logs])
            == "/Library/Application Support/Example and /Library/Logs/Example go too, since nothing else is in them.")
        let many = (1...6).map { URL(filePath: "/Library/Logs/\($0)") }
        #expect(said(many)
            == "/Library/Logs/1, /Library/Logs/2, /Library/Logs/3, /Library/Logs/4, and 2 more folders go too, since nothing else is in them.")
    }

    private func command(_ app: String, afterwards: Bool) -> CommandToRun {
        CommandToRun(
            app: app, said: Text(CommandToRun.homebrewKeepsListingIt), command: "true", isForAfterwards: afterwards
        )
    }

    @Test func eachKindOfThingToKnowAboutSeveralAppsIsOneLine() {
        let several = UninstallQuestion.SeveralApps(
            staying: ["Vellum"], filesWithoutTheirApp: 2, uninstallingThemselves: ["Tidewatch"],
            leavingARootCertificate: ["Harbor", "Lantern"], keepingDataInside: ["Vanilla"],
            commands: [
                command("Tidewatch", afterwards: false), command("Harbor", afterwards: false),
                command("Harbor", afterwards: true), command("Lantern", afterwards: true), command("Lantern", afterwards: true),
            ],
            leftEmpty: [URL(filePath: "/Library/Logs/Example")]
        )
        #expect(several.lines.map { String(localized: $0) } == [
            "Apps that stay: Vellum",
            "Files that go without their app: 2",
            "Empty folders that go too: 1",
            "Apps whose own uninstaller then runs, which History cannot undo: Tidewatch",
            "Apps with steps for you before or after they go, listed on this page: 4",
        ])
        #expect(UninstallQuestion.SeveralApps().lines.isEmpty)
        #expect(UninstallQuestion.SeveralApps(staying: ["Vellum"], filesWithoutTheirApp: 2).lines.count == 2)
        #expect(UninstallQuestion.SeveralApps(staying: ["Harbor", "Lantern", "Vellum"]).lines.map { String(localized: $0) }
            == ["Apps that stay: Harbor and 2 more apps"])
    }

    @Test func theQuestionAboutOneAppPointsToTheCommandsOnItsPage() {
        let first = command("Harbor", afterwards: false), after = command("Harbor", afterwards: true)
        var uninstaller = first
        uninstaller.isInsteadOfTheMove = true
        let line = { UninstallQuestion.pointing(to: $0).map { String(localized: $0) } }

        #expect(line([]) == nil)
        #expect(line([uninstaller]) == nil)
        #expect(line([first]) == "This page says what to run in Terminal before it goes.")
        #expect(line([uninstaller, after]) == "This page says what to run in Terminal afterward.")
        #expect(line([first, after]) == "This page says what to run in Terminal before it goes, and afterward.")
    }

    @Test func theNotesAboutOneAppAreOfTheAppOnlyWhenItGoes() {
        let charles = InstalledApp(
            url: URL(filePath: "/Applications/Charles.app"), bundleIdentifier: "com.xk72.Charles", name: "Charles",
            teamIdentifier: "9A5PCU4FSD"
        )
        let notes = {
            UninstallQuestion.notes(
                about: $0, uninstaller: .deletesTheApp, root: TrustedRoot.of(charles), data: nil, commands: [],
                leftEmpty: []
            )
        }
        #expect(notes(charles).count == 3)
        #expect(notes(nil).isEmpty)
    }

    @Test func theQuestionSaysThatTheDataInsideTheAppGoesAndHowToKeepIt() {
        let data = DataInsideTheApp(app: example.url, appName: example.name, folder: "Contents/Java")
        let notes = UninstallQuestion.notes(
            about: example, uninstaller: nil, root: nil, data: data, commands: [], leftEmpty: []
        )
        #expect(notes == [Text(data.goesToTheTrash), Text(data.stepToKeepIt)])
        #expect(String(localized: data.goesToTheTrash).hasPrefix("Example"))
        #expect(String(localized: data.stepToKeepIt).contains("Contents/Java"))
    }

    private nonisolated static let languages = Bundle.main.localizations.filter { $0 != "Base" }

    /// No taller than 600 points: a 13 inch Mac set to Larger Text shows 633 under the menu bar.
    private func fits(_ notes: [Text], under words: UninstallQuestion.Words, in language: String) throws -> Bool {
        var environment = EnvironmentValues()
        environment.locale = Locale(identifier: language)
        let alert = UninstallQuestion.alert(UninstallQuestion.Content(
            words: words, privacy: .constant(true), dock: .constant(true),
            notes: notes.map { Text(verbatim: $0._resolveText(in: environment)) }
        ))
        alert.layout()
        let size = alert.window.frame.size, notesWidth = try #require(alert.accessoryView).frame.width
        return size.height <= 600 && size.width - notesWidth == 32
    }

    @Test(arguments: languages) func theFullestQuestionAboutSeveralAppsFitsTheSmallestScreen(language: String) throws {
        let names = ["Microsoft Remote Desktop", "Burp Suite Community Edition"]
        let several = UninstallQuestion.SeveralApps(
            staying: names, filesWithoutTheirApp: 1_284, uninstallingThemselves: names, leavingARootCertificate: names,
            leftEmpty: names.map { URL(filePath: "/Library/Application Support/\($0)") }
        )
        #expect(several.lines.count == 5)
        let words = UninstallQuestion.words(
            apps: names + ["Rancher Desktop", "Citrix Workspace", "Charles"], files: 1_284, total: SizeTotal([1_234_000_000])
        )
        #expect(try fits(several.lines.map { Text($0) }, under: words, in: language))
    }

    @Test(arguments: languages) func theFullestQuestionAboutOneAppFitsTheSmallestScreen(language: String) throws {
        typealias Signed = (identifier: String, team: String)
        let apps: [(name: String, trustsARoot: Signed?, uninstaller: UninstallsItself.Uninstaller?)] = [
            ("Wireshark", nil, nil),
            ("Burp Suite Community Edition", ("com.install4j.6592-1155-2163-3973.70", "N82YM748DZ"), nil),
            ("Proxyman", ("com.proxyman.NSProxy", "3X57WP8E8V"), nil),
            ("Mullvad VPN", nil, .logsOut(command: "'/Applications/Mullvad VPN.app/Contents/Resources/uninstall.sh'")),
            ("Mullvad VPN", nil, .logsOut(command: nil)),
            ("Citrix Workspace", nil, .deletesTheApp),
            ("IDrive", nil, .removesItsComponents),
            ("BlueStacks", nil, .deletesItsSuite),
            ("NoMachine", nil, .uninstallsWithoutAsking),
            ("Microsoft Remote Desktop", nil, .watchedByAJob),
            ("Blender", nil, nil),
        ]
        for (name, trustsARoot, uninstaller) in apps {
            let app = InstalledApp(
                url: URL(filePath: "/Applications/\(name).app"), bundleIdentifier: trustsARoot?.identifier, name: name,
                teamIdentifier: trustsARoot?.team
            )
            let root = TrustedRoot.of(app)
            #expect((root != nil) == (trustsARoot != nil), "\(name)")
            let first = root == nil && uninstaller == nil ? [command(name, afterwards: false)] : []
            let data = name == "Blender"
                ? DataInsideTheApp(app: app.url, appName: name, folder: "Contents/Resources/portable") : nil
            let notes = UninstallQuestion.notes(
                about: app, uninstaller: uninstaller, root: root, data: data,
                commands: first + [command(name, afterwards: true)],
                leftEmpty: [URL(filePath: "/Library/Application Support/\(name)")]
            )
            let words = UninstallQuestion.words(app: name, files: 1_284, total: SizeTotal([1_234_000_000]))
            #expect(try fits(notes, under: words, in: language), "\(name)")
        }
    }

    @Test func aSizeThatIsNotAllKnownIsSaid() {
        let partly = SizeTotal([Int64(5_000), nil])
        #expect(UninstallQuestion.words(app: "Northwind", files: 1, total: partly).title
            == "Move Northwind (over \(Int64(5_000).byteCount)) to the Trash?")
        #expect(UninstallQuestion.words(app: "Northwind", files: 1, total: SizeTotal([nil])).title
            == "Move Northwind (size unknown) to the Trash?")
        #expect(UninstallQuestion.words(apps: ["A", "B"], files: 2, total: SizeTotal([nil]))
            .title == "Move 2 apps (size unknown) to the Trash?")
    }

    @Test func theAlertWidensSoItsTitleAndEachOptionStayOnOneLine() {
        let short = UninstallQuestion.accessoryWidth(
            title: "Move A to the Trash?", message: "", options: ["Remove from the Dock"]
        )
        #expect(short == UninstallQuestion.narrowest)
        let title = "Переместить 37 приложений (412,8 ГБ) в Корзину?"
        let bold = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let needed = (title as NSString).size(withAttributes: [.font: bold]).width
        let width = UninstallQuestion.accessoryWidth(title: title, message: "", options: [])
        #expect(width - 8 >= needed + 4)
        #expect(width < UninstallQuestion.widest)
        let option = "Datenschutzberechtigungen zurücksetzen und noch viel mehr"
        let regular = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        #expect(UninstallQuestion.accessoryWidth(title: "", message: "", options: [option])
            >= (option as NSString).size(withAttributes: [.font: regular]).width + 20)
        #expect(UninstallQuestion.accessoryWidth(title: String(repeating: "W", count: 300), message: "", options: [])
            == UninstallQuestion.widest)
    }

    private func field(showing text: String, in alert: NSAlert) throws -> NSTextField {
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.stringValue == text { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        return try #require(alert.window.contentView.flatMap(find))
    }

    /// macOS 26 centers a title with no message under it.
    @Test(arguments: ["MultiMC", "Northwind", "Microsoft OneNote"]) func noWordOfTheTitleIsCutOff(app: String) throws {
        let words = UninstallQuestion.words(app: app, files: 0, total: SizeTotal([65_800_000]))
        let alert = UninstallQuestion.alert(UninstallQuestion.Content(words: words, privacy: .constant(true)))
        alert.layout()
        let field = try field(showing: words.title, in: alert)
        let room = NSRect(x: 0, y: 0, width: field.frame.width, height: .greatestFiniteMagnitude)
        #expect(try #require(field.cell).cellSize(forBounds: room).height <= field.frame.height)
    }

    /// How many lines the field of a laid out alert that shows `text` takes.
    private func lines(of text: String, in alert: NSAlert) throws -> Int {
        let field = try field(showing: text, in: alert)
        let line = ("X" as NSString).size(withAttributes: [.font: try #require(field.font)]).height
        return Int((field.frame.height / line).rounded())
    }

    @Test func theNotesAndOptionsStartWhereTheMessageDoes() throws {
        let words = UninstallQuestion.Words(
            title: "Move Example (487 kB) to the Trash?", message: "Its 3 files go with it."
        )
        let alert = UninstallQuestion.alert(UninstallQuestion.Content(
            words: words, privacy: .constant(true),
            notes: [Text(verbatim: "~/Library/Application Support/Example goes too, since nothing else is in it.")]
        ))
        alert.window.appearance = NSAppearance(named: .aqua)
        alert.layout()
        let content = try #require(alert.window.contentView)
        let rep = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / content.bounds.width
        func isInk(_ x: Int, _ y: Int) -> Bool {
            guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.3 else {
                return false
            }
            return (color.redComponent + color.greenComponent + color.blueComponent) / 3 < 0.85
        }
        func pixelRows(of frame: NSRect) -> Range<Int> {
            let top = Int(((content.bounds.height - frame.maxY) * scale).rounded())
            return top..<Int(((content.bounds.height - frame.minY) * scale).rounded())
        }
        func firstInkColumn(in rows: some Sequence<Int>) -> Int? {
            rows.compactMap { y in (0..<rep.pixelsWide).first { isInk($0, y) } }.min()
        }
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.stringValue == words.message { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        let message = try #require(find(content))
        let messageInk = try #require(firstInkColumn(in: pixelRows(of: message.convert(message.bounds, to: content))))
        let accessory = try #require(alert.accessoryView)
        let inked = pixelRows(of: accessory.convert(accessory.bounds, to: content)).filter { y in
            (0..<rep.pixelsWide).contains { isInk($0, y) }
        }
        let lines = inked.reduce(into: [[Int]]()) { lines, y in
            if lines.last?.last == y - 1 { lines[lines.count - 1].append(y) } else { lines.append([y]) }
        }
        let noteRows = try #require(lines.first)
        let optionRows = try #require(lines.last)
        let note = try #require(firstInkColumn(in: noteRows))
        let option = try #require(firstInkColumn(in: optionRows))

        #expect(abs(CGFloat(note - messageInk)) / scale <= 1, "note \(note), message \(messageInk), at \(scale)x")
        #expect(abs(CGFloat(option - messageInk)) / scale <= 1, "box \(option), message \(messageInk), at \(scale)x")
    }

    @Test func aLastLineOfAWordOrTwoIsTakenUpByAWiderAlert() throws {
        let words = UninstallQuestion.Words(
            title: "Mutați Harbor (127 kB) în Coș?", message: "Pleacă împreună cu cele 4 fișiere ale sale."
        )
        let alert = UninstallQuestion.alert(UninstallQuestion.Content(words: words))
        alert.layout()
        #expect(try lines(of: words.title, in: alert) == 1)
        #expect(try lines(of: words.message, in: alert) == 1)
    }

    @Test func aShortLastLineOfALongMessageIsTakenUpByAnAlertHardlyWider() throws {
        let words = UninstallQuestion.Words(
            title: "Move 12 apps (3.4 GB) to the Trash?",
            message: "Harbor Sync, Lantern, Northwind, Old Synth, and 8 more go with their 540 files."
        )
        let alert = UninstallQuestion.alert(UninstallQuestion.Content(words: words))
        alert.layout()
        let width = try #require(alert.accessoryView).frame.width
        let unwidened = UninstallQuestion.accessoryWidth(title: words.title, message: "", options: [])
        #expect(try lines(of: words.message, in: alert) == 2)
        #expect(width > unwidened)
        #expect(width <= unwidened * 1.25)

        // Three points narrower, the same words take a line more: neither line could give the other a word.
        let narrower = NSAlert()
        narrower.informativeText = words.message
        narrower.accessoryView = NSView(frame: NSRect(x: 0, y: 0, width: width - 3, height: 1))
        narrower.layout()
        #expect(try lines(of: words.message, in: narrower) == 3)
    }

    @Test func aMessageWhoseLastLineIsHalfFullLeavesTheAlertAsWideAsItWas() throws {
        let words = UninstallQuestion.Words(
            title: "Mutați 6 aplicații (393 kB) în Coș?",
            message: "Harbor, Lantern, Northwind, Old Synth și încă 2 aplicații pleacă împreună cu cele 5 fișiere ale lor."
        )
        let alert = UninstallQuestion.alert(UninstallQuestion.Content(words: words))
        alert.layout()
        #expect(try lines(of: words.message, in: alert) == 3)
        #expect(try #require(alert.accessoryView).frame.width
            == UninstallQuestion.accessoryWidth(title: words.title, message: "", options: []))
    }

    @Test func cancelAnswersEscapeWhateverALanguageCallsIt() {
        // AppKit gives Escape only to a button titled with its own word for Cancel, and Return to the first button.
        let plain = NSAlert()
        plain.addButton(withTitle: "Move to Trash")
        #expect(plain.addButton(withTitle: "Zzyzx").keyEquivalent.isEmpty)

        let question = NSAlert()
        question.addButton(withTitle: "Move to Trash")
        #expect(question.addCancelButton(withTitle: "Zzyzx").keyEquivalent == "\u{1b}")
    }

    @Test func theQuestionClosesWhenItsPageGoes() async throws {
        let question = RemovalQuestion()
        // Asked before the page appears, so no alert is ever shown.
        question.ask(RemovalRequest(urls: [example.url], sizes: [:]))
        let page = Page()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: PageHost(page: page, question: question))
        window.layoutIfNeeded()
        #expect(question.isAsking)

        page.isShown = false
        try await until("the question closes with its page", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return !question.isAsking
        }
    }
}
