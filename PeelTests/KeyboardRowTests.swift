import AppKit
@testable import Peel
import PeelCore
import Testing

@MainActor
struct KeyboardRowTests {
    private final class Rows: RowSelection {
        var selectedURLs: Set<URL> = []
    }

    @Test func spaceFlipsTheCheckboxOfTheRowTheKeyboardIsOn() {
        let rows = Rows()
        let file = URL(filePath: "/org.example/file.txt")
        let held = URL(filePath: "/org.example/held.txt")

        #expect(rows.toggle(file, among: [file]))
        #expect(rows.isSelected(file))
        #expect(rows.toggle(file, among: [file]))
        #expect(!rows.isSelected(file))
        #expect(!rows.toggle(held, among: [file]))
        #expect(!rows.isSelected(held))
        #expect(!rows.toggle(nil, among: [file]))
    }

    private final class Page: UninstallPlan, RowSelection {
        let question = RemovalQuestion()
        let scanRun = ScanRun()
        var selectedURLs: Set<URL> = []
        var request: RemovalRequest { RemovalRequest(urls: selectedURLs, sizes: [:]) }

        func warns(moving urls: Set<URL>) -> Bool { false }
        func processesToQuit() async -> [NSRunningApplication] { [] }
    }

    @Test func spaceFlipsNothingWhileThePageRests() async throws {
        let page = Page(), file = URL(filePath: "/org.example/file.txt")
        let work = MadeUpPages.Gate()
        let scanning = Task { await page.scanRun.run { await work.pass() } }
        try await until("the page rests", observing: { page.scanRun.saysItRuns }) { $0 }
        #expect(!page.takesSpace(on: file, among: [file]))
        #expect(page.selectedURLs.isEmpty)

        work.open()
        await scanning.value
        #expect(page.takesSpace(on: file, among: [file]))
        #expect(page.selectedURLs == [file])
    }
}
