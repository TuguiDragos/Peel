import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct DuplicateRescanTests {
    @Test(.untilItIsAHang) func aRescanDrawsNoLineAcrossTheColumn() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let (answers, answer) = AsyncStream<Void>.makeStream()
        defer { answer.finish() }
        let exclusions = ExclusionsStore(store: ExclusionStore(url: URL(filePath: "/nowhere/exclusions.json")))
        let duplicates = DuplicateLibrary(defaults: madeUp.defaults, exclusions: exclusions) { _, _, _ in
            for await _ in answers { break }
            return DuplicateScan(groups: [], unreadableLocations: [])
        }
        let window = window(over: duplicates, exclusions: exclusions, defaults: madeUp.defaults)
        duplicates.startScan()
        answer.yield()
        try await until("the list of the first scan shows", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return !duplicates.isScanning && views(in: window).contains { $0 is NSTableView && $0.frame.width > 300 }
        }
        #expect(lines(in: window).isEmpty)

        duplicates.startScan()
        var drawn: Set<CGFloat> = []
        try await until("the bar of the second shows", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            drawn.formUnion(lines(in: window))
            return views(in: window).contains { $0 is NSProgressIndicator }
        }
        #expect(drawn.isEmpty, "lines at \(drawn.sorted()) from the top of the window")
        #expect(!ExclusionsStore.shared.exclusions.isKnown, "a test read the exclusions of whoever runs it")
    }

    @Test(.untilItIsAHang) func whatAScanFoundTakesThePlaceOfItsBarInTheUpdateInWhichItEnds() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let (answers, answer) = AsyncStream<Void>.makeStream()
        defer { answer.finish() }
        let exclusions = ExclusionsStore(store: ExclusionStore(url: URL(filePath: "/nowhere/exclusions.json")))
        let duplicates = DuplicateLibrary(defaults: madeUp.defaults, exclusions: exclusions) { _, _, _ in
            for await _ in answers { break }
            return DuplicateScan(groups: [], unreadableLocations: [])
        }
        let window = window(over: duplicates, exclusions: exclusions, defaults: madeUp.defaults)
        duplicates.startScan()
        try await until("the scan runs", pause: .milliseconds(1)) { duplicates.isScanning }
        window.layoutIfNeeded()
        #expect(views(in: window).contains { $0 is NSProgressIndicator }, "the press shows no bar")

        answer.yield()
        try await until("the scan ends", pause: .milliseconds(1)) { duplicates.scan != nil }
        #expect(!duplicates.isScanning, "the words beside the list come before it")
        window.layoutIfNeeded()
        #expect(!views(in: window).contains { $0 is NSProgressIndicator }, "the bar outlasts its scan")
        #expect(views(in: window).contains { $0 is NSTableView && $0.frame.width > 300 }, "the list waits")
    }

    private final class Offered {
        var commands: SelectCommands?
    }

    private struct Reader: View {
        @FocusedValue(\.selectRows) private var commands
        let offered: Offered

        var body: some View {
            let _ = (offered.commands = commands)
            Color.clear.frame(width: 1, height: 1)
        }
    }

    @Test(.untilItIsAHang) func editSelectChoosesInTheGroupsTheListShowsAndNeverEveryCopy() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let copies = ["One", "Two", "Three"].map { name in
            DuplicateFile(
                url: URL(filePath: "/Users/me/\(name)/a.jpg"), size: 200_000, reclaimableSize: 200_000,
                allocatedSize: 200_000, identity: FileIdentity(stat())
            )
        }
        let exclusions = ExclusionsStore(store: ExclusionStore(url: URL(filePath: "/nowhere/exclusions.json")))
        let duplicates = DuplicateLibrary(defaults: madeUp.defaults, exclusions: exclusions) { _, _, _ in
            DuplicateScan(groups: [DuplicateGroup(id: "a", files: copies)], unreadableLocations: [])
        }
        let offered = Offered()
        let window = window(over: duplicates, exclusions: exclusions, defaults: madeUp.defaults, offered: offered)
        #expect(offered.commands == nil)

        duplicates.startScan()
        try await until("the menu offers what the list shows", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return offered.commands != nil
        }
        #expect(offered.commands?.all.isEnabled == false)
        offered.commands?.none.perform()
        #expect(duplicates.selectedURLs.isEmpty)
        offered.commands?.part?.perform()
        #expect(duplicates.selectedURLs == Set(copies.dropFirst().map(\.url)))
    }

    private func window(
        over duplicates: DuplicateLibrary, exclusions: ExclusionsStore, defaults: UserDefaults,
        offered: Offered = Offered()
    ) -> NSWindow {
        let columns = NavigationSplitView {
            List { Text(verbatim: "Duplicates") }
        } content: {
            DuplicateList()
                .listColumn()
        } detail: {
            DetailPlaceholder(
                title: Tool.duplicates.title, systemImage: Tool.duplicates.systemImage, description: nil
            )
                .toolbar { ToolbarItem(placement: .primaryAction) { Spacer() } }
        }
        let host = NSHostingController(rootView: columns
            .background(Reader(offered: offered))
            .environment(duplicates)
            .environment(ListColumn())
            .environment(HomeModel(helper: .notAsking(), defaults: defaults))
            .environment(exclusions))
        host.sceneBridgingOptions = .all
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_307, height: 756),
            styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: true
        )
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1_307, height: 756))
        return window
    }

    private func views(in window: NSWindow) -> [NSView] {
        func shown(_ view: NSView) -> [NSView] {
            view.isHidden || view.alphaValue == 0 ? [] : [view] + view.subviews.flatMap(shown)
        }
        return window.contentView?.superview.map(shown) ?? []
    }

    /// How far from the top of the window each thin view as wide as the column stands.
    private func lines(in window: NSWindow) -> [CGFloat] {
        views(in: window)
            .map { $0.convert($0.bounds, to: nil) }
            .filter { $0.height <= 1.5 && $0.width > 300 }
            .map { window.frame.height - $0.maxY }
    }
}
