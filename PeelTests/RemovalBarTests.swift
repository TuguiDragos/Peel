import AppKit
import Observation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@Observable
private final class Waited {
    var names: String?
}

@MainActor
struct RemovalBarTests {
    private func parts(_ count: Int) -> [CarriedSelection.Part] {
        (1...count).map { index in
            CarriedSelection.Part(
                page: CarriedSelection.Page(tool: "orphans", scope: "org.example.gone\(index)"),
                title: "org.example.gone\(index)", source: "org.example.gone\(index)", sourceKey: nil,
                sizes: [URL(filePath: "/Users/me/Library/Caches/org.example.gone\(index)"): 4_096]
            )
        }
    }

    @Test func listsTheFirstPagesOfALongSelectionAndCountsTheItemsOfTheRest() {
        let lines = RemovalBar.lines(for: parts(80))
        let most = RemovalFailureAlert.mostListed
        #expect(lines.count == most + 1)
        for (index, line) in lines.prefix(most).enumerated() {
            #expect(line.hasPrefix("org.example.gone\(index + 1):"), "\(line)")
        }
        #expect(lines.last?.contains("76") == true, "\(lines.last ?? "")")
        #expect(RemovalBar.lines(for: parts(most)).count == most)
    }

    @Test func refusesASelectionHistoryCouldNotKeep() {
        let many = (0...RemovalLog.maximumRecords).map { URL(filePath: "/Users/me/Library/Caches/org.example.app\($0)") }
        let selection = CarriedSelection.Part(
            page: Tool.duplicates.page(), title: "Duplicates", source: "Duplicates", sourceKey: "tool",
            sizes: Dictionary(uniqueKeysWithValues: many.map { ($0, 1) })
        )

        let tooMany = RemovalBar.tooMany(in: [selection])

        #expect(tooMany?.count == many.count)
        #expect(tooMany?.most == RemovalLog.maximumRecords)
        #expect(RemovalBar.tooMany(in: parts(3)) == nil)
    }

    @Test func theBarFollowsAReadingBeforeAMoveAndItsStopEndsIt() async throws {
        let progress = MoveProgress()
        let moving = Task {
            await progress.run(toMove: 1) {
                await MoveCount.reading { [count = MoveCount.current] in
                    count?.willRead(80_000)
                    count?.didRead(12_000)
                    while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(1)) }
                    return true
                }
            }
        }

        try await until("the bar knows how much was read", observing: { progress.bytesRead }) { $0 == 12_000 }
        #expect(progress.isReading && progress.bytesToRead == 80_000)

        progress.stopReading()
        #expect(await moving.value == nil)
        #expect(!progress.isMoving && !progress.isReading)
    }

    @Test(.untilItIsAHang) func theBarSaysThatItWaitsWithThePageAndStopsWithIt() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let history = RemovalHistoryStore(
            log: RemovalLog(url: folder.appending(path: "removals.json")),
            refusals: RefusalLog(url: folder.appending(path: "refusals.json")), knowsTheExclusions: { true }
        )
        let apps = AppLibrary(
            defaults: made.defaults, releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "notes.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        let carrier = SelectionCarrier(tools: [:], apps: apps, history: history, outcome: RemovalOutcome())
        let wait = LongWait()
        let host = NSHostingView(
            rootView: RemovalBar(page: Tool.space.page("org.example.area"), isScanning: false, waitingFor: wait)
                .environment(history).environment(carrier).environment(ExclusionsStore.shared)
        )
        func spins() -> Bool {
            host.layoutSubtreeIfNeeded()
            func inside(_ view: NSView) -> Bool { view is NSProgressIndicator || view.subviews.contains(where: inside) }
            return inside(host)
        }

        wait.begins()
        #expect(!spins())
        try await until("the bar says it waits", pause: .milliseconds(10)) { spins() }
        #expect(wait.isSaid)
        wait.ends()
        #expect(!spins())
    }

    @Test func anActionHistoryDoesntRecordWaitsOnlyForTheExclusions() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let unreadable = folder.appending(path: "removals.json")
        try FileManager.default.createDirectory(at: unreadable, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = RemovalHistoryStore(
            log: RemovalLog(url: unreadable), refusals: RefusalLog(url: folder.appending(path: "refusals.json")),
            knowsTheExclusions: { true }
        )
        await history.checkReadability()
        #expect(history.isUnreadable)

        #expect(RemovalBar.mayAct(recordsInHistory: false, history: history, exclusionsAreKnown: true))
        #expect(!RemovalBar.mayAct(recordsInHistory: false, history: history, exclusionsAreKnown: false))
        #expect(!RemovalBar.mayAct(recordsInHistory: true, history: history, exclusionsAreKnown: true))
    }

    @Test func saysNothingSelectedOnlyWhenNothingIs() {
        let empty = SizeTotal(known: 0, isComplete: true)

        #expect(RemovalBar.words(for: empty, hasSelection: false) == .nothingSelected)
        #expect(RemovalBar.words(for: empty, hasSelection: true) == .selected(empty), "an empty file read as none")
        let page = SizeTotal(known: 4_096, isComplete: true)
        #expect(RemovalBar.words(for: page, hasSelection: true) == .selected(page))
    }

    private struct Bar: View {
        let waited: Waited

        var body: some View {
            RemovalBar(
                selectedSize: 0, hasSelection: false, isScanning: false, isEnabled: false, onRemove: {},
                waitingToQuit: waited.names
            )
        }
    }

    /// A window nobody sees, where SwiftUI lays `view` out on the pixels of the display.
    private func window(showing view: some View) -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = NSHostingView(rootView: view)
        return window
    }

    private func width(in window: NSWindow) -> CGFloat? {
        window.layoutIfNeeded()
        return window.contentView?.fittingSize.width
    }

    /// How wide the bar is while it says that Peel waits for `names`.
    private func width(naming names: String) -> CGFloat? {
        width(in: window(showing: FloatingBar {
            ProgressView().controlSize(.small)
            Text("Waiting for \(names) to quit")
        } action: {
            Button("Move to Trash", systemImage: "trash") {}
        }))
    }

    @Test(.untilItIsAHang) func namesTheAppsItWaitsForAsLongAsItSaysSo() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let history = RemovalHistoryStore(
            log: RemovalLog(url: folder.appending(path: "removals.json")),
            refusals: RefusalLog(url: folder.appending(path: "refusals.json")), knowsTheExclusions: { true }
        )
        let apps = AppLibrary(
            defaults: made.defaults, releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "notes.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        let waited = Waited()
        let window = self.window(
            showing: Bar(waited: waited)
                .environment(history)
                .environment(ExclusionsStore(store: ExclusionStore(url: folder.appending(path: "exclusions.json"))))
                .environment(SelectionCarrier(tools: [:], apps: apps, history: history, outcome: RemovalOutcome()))
        )
        var seen: [CGFloat?] = []
        let width = {
            let width = self.width(in: window)
            if seen.last != width { seen.append(width) }
            return width
        }
        let atRest = width()

        waited.names = "Reef and Tide"
        try await until("the bar says that it waits", pause: .milliseconds(5)) { width() != atRest }
        waited.names = "Tide"
        try await until("one of the two has quit", pause: .milliseconds(5)) { _ = width(); return seen.count == 3 }
        waited.names = nil
        try await until("the bar is back at rest", pause: .milliseconds(5)) { width() == atRest }

        #expect(seen == [atRest, self.width(naming: "Reef and Tide"), self.width(naming: "Tide"), atRest])
    }
}
