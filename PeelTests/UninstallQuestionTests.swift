import AppKit
@testable import Peel
import PeelCore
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

    @Test func bothOptionsStartSelected() {
        let one = RemovalPlan(app: example)
        let several = BulkRemovalPlan(apps: [example])
        #expect(one.resetsPrivacy)
        #expect(one.removesDockTile)
        #expect(several.resetsPrivacy)
        #expect(several.removesDockTiles)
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
        #expect(UninstallQuestion.accessoryWidth(title: "Move A to the Trash?", options: ["Remove from the Dock"])
            == UninstallQuestion.narrowest)
        let title = "Переместить 37 приложений (412,8 ГБ) в Корзину?"
        let bold = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let needed = (title as NSString).size(withAttributes: [.font: bold]).width
        let width = UninstallQuestion.accessoryWidth(title: title, options: [])
        #expect(width - 8 >= needed + 4)
        #expect(width < UninstallQuestion.widest)
        let option = "Datenschutzberechtigungen zurücksetzen und noch viel mehr"
        let regular = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        #expect(UninstallQuestion.accessoryWidth(title: "", options: [option])
            >= (option as NSString).size(withAttributes: [.font: regular]).width + 20)
        #expect(UninstallQuestion.accessoryWidth(title: String(repeating: "W", count: 300), options: [])
            == UninstallQuestion.widest)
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

    @Test func theQuestionClosesWhenItsPageGoes() async {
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
        for _ in 0..<100 where question.isAsking {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(!question.isAsking)
    }
}
