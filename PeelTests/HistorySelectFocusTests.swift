import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct HistorySelectFocusTests {
    private final class Offered {
        var commands: SelectCommands?
    }

    /// Reads what Edit > Select offers in the window, as the menu bar reads it.
    private struct Reader: View {
        @FocusedValue(\.selectRows) private var commands
        let offered: Offered

        var body: some View {
            let _ = (offered.commands = commands)
            Color.clear.frame(width: 1, height: 1)
        }
    }

    @Test(.holdsTheSkeletonShapes) func editSelectActsOnTheListThatHasTheKeyboardFocus() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let trash = folder.appending(path: "Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let history = RemovalHistoryStore(
            log: RemovalLog(url: folder.appending(path: "removals.json")),
            refusals: RefusalLog(url: folder.appending(path: "refusals.json")),
            knowsTheExclusions: { true },
            defaults: madeUp.defaults
        )
        var removal = RemovalInProgress()
        let items = ["One", "Two"].map {
            TrashedItem(originalURL: folder.appending(path: $0), trashedURL: trash.appending(path: $0), date: .now)
        }
        for item in items { try Data().write(to: item.trashedURL) }
        let part = RemovalPart(source: "Example", sourceKey: nil, tool: Tool.developer.rawValue)
        await history.record(TrashResult(trashed: items), part: part, sizes: [:], in: &removal)
        await history.finish(removal)
        await history.load()
        let batch = try #require(history.batches.first)

        let offered = Offered()
        let page = NavigationSplitView {
            HistoryList()
        } detail: {
            HistoryDetailView(batch: batch)
        }
        .background(Reader(offered: offered))
        .environment(history)
        .environment(ExclusionsStore(store: ExclusionStore(url: folder.appending(path: "exclusions.json"))))
        .environment(LifetimeStats(defaults: madeUp.defaults, history: folder.appending(path: "removals.json")))
        .environment(HelperModel(status: .notRegistered, reading: {
            .init(status: .notRegistered, isAdministrator: true, isResponding: nil, isRegisteredByAnotherCopy: false)
        }))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: page)

        let lists = try await outlines(in: window, count: 2)
        let removals = lists[0], itemsList = lists[1]

        #expect(try await offer(in: window, focusing: itemsList, offered) { $0?.part == nil })
        offered.commands?.all.perform()
        #expect(history.selectedIDs == Set(batch.records.map(\.id)))
        #expect(history.checkedRemovals.isEmpty)

        #expect(try await offer(in: window, focusing: removals, offered) { $0?.part != nil })
        offered.commands?.all.perform()
        #expect(history.checkedRemovals == [batch.id])
    }

    /// The lists of the window, left to right, once SwiftUI has made `count` of them and the page has its items.
    private func outlines(in window: NSWindow, count: Int) async throws -> [NSOutlineView] {
        var found: [NSOutlineView] = []
        try await until("SwiftUI makes the lists and the page has its items", pause: .milliseconds(50)) {
            found = Self.outlines(in: window.contentView).sorted {
                $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX
            }
            return found.count >= count && found[1].numberOfRows > 3
        }
        return found
    }

    private static func outlines(in view: NSView?) -> [NSOutlineView] {
        guard let view else { return [] }
        return (view as? NSOutlineView).map { [$0] } ?? view.subviews.flatMap { outlines(in: $0) }
    }

    /// Gives `list` the keyboard focus, then waits until what the window offers answers `wanted`.
    private func offer(
        in window: NSWindow, focusing list: NSOutlineView, _ offered: Offered, _ wanted: (SelectCommands?) -> Bool
    ) async throws -> Bool {
        guard window.makeFirstResponder(list) else { return false }
        return try await holds(within: waitLimit, pause: .milliseconds(50)) {
            offered.commands != nil && wanted(offered.commands)
        }
    }
}
