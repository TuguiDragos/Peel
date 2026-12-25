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
        #expect(UninstallQuestion.leftEmpty([]) == nil)
        #expect(UninstallQuestion.leftEmpty([support])
            == "/Library/Application Support/Example goes too, since nothing else is in it.")
        #expect(UninstallQuestion.leftEmpty([support, logs])
            == "/Library/Application Support/Example and /Library/Logs/Example go too, since nothing else is in them.")
        let many = (1...6).map { URL(filePath: "/Library/Logs/\($0)") }
        #expect(UninstallQuestion.leftEmpty(many)
            == "/Library/Logs/1, /Library/Logs/2, /Library/Logs/3, /Library/Logs/4, and 2 more folders go too, since nothing else is in them.")
    }

    @Test func severalAppsWithCommandsToRunAreNamedOnceForEachMoment() {
        func command(_ app: String, afterwards: Bool) -> CommandToRun {
            CommandToRun(app: app, said: Text(verbatim: ""), command: "true", isForAfterwards: afterwards)
        }
        let commands = [
            command("Harbor", afterwards: false), command("Harbor", afterwards: true),
            command("Lantern", afterwards: true), command("Lantern", afterwards: true),
        ]
        #expect(UninstallQuestion.naming([]).isEmpty)
        #expect(UninstallQuestion.naming(commands) == [
            "Apps with a command to run first: Harbor",
            "Apps with a command to run afterwards: Harbor and Lantern",
            "The commands are on this page, under Commands to Run.",
        ])
        #expect(UninstallQuestion.naming(Array(commands.suffix(1))).count == 2)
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

    /// How many lines the field of a laid out alert that shows `text` takes.
    private func lines(of text: String, in alert: NSAlert) throws -> Int {
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.stringValue == text { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        let field = try #require(alert.window.contentView.flatMap(find))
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

    private func alert(notes: Int) -> NSAlert {
        let note = Text(verbatim: "Example leaves /etc/paths.d/example on this Mac after it goes, and only an administrator can remove it from there.")
        let alert = UninstallQuestion.alert(UninstallQuestion.Content(
            words: UninstallQuestion.words(apps: ["Harbor", "Lantern"], files: 12, total: SizeTotal([1_000])),
            privacy: .constant(true), dock: .constant(true), notes: Array(repeating: note, count: notes)
        ))
        alert.layout()
        return alert
    }

    @Test func theAlertStaysWithinTheSmallestScreenHoweverManyNotesItHolds() throws {
        for notes in [0, 1, 6, 9, 18, 60] {
            let alert = alert(notes: notes)
            #expect(alert.window.frame.height <= UninstallQuestion.tallest, "\(notes) notes")
        }
        let scrolled = try #require(alert(notes: 60).accessoryView)
        #expect(scrolled.frame.height > 200, "the notes were given no room")
    }

    @Test func theAlertKeepsTheShapeOfAnyOtherHoweverManyNotesItHolds() throws {
        for notes in [0, 1, 6, 18] {
            let alert = alert(notes: notes)
            let accessory = try #require(alert.accessoryView)
            #expect(alert.window.frame.width - accessory.frame.width == 32, "\(notes) notes")
        }
    }

    @Test func theAlertDrawsItsNotesOnce() throws {
        func hosts(in view: NSView) -> Int {
            (view.className.contains("NSHostingView") ? 1 : 0) + view.subviews.map(hosts).reduce(0, +)
        }
        for notes in [1, 18] {
            #expect(hosts(in: try #require(alert(notes: notes).window.contentView)) == 1, "\(notes) notes")
        }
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
