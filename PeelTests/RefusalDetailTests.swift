import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct RefusalDetailTests {
    /// The order of a first opening: the list draws its rows, and the look at what is still there answers later. Only
    /// a row whose item is still there differs from one whose item is gone, by its Show in Finder button.
    @Test func anItemStillThereIsOfferedInFinderOnceTheLookAnswers() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let there = folder.appending(path: "Locked1", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: there, withIntermediateDirectories: true)
        let exclusions = ExclusionsStore(store: ExclusionStore(url: folder.appending(path: "exclusions.json")))

        let shown = try await Self.drawn(refusing: there, exclusions: exclusions)
        let gone = try await Self.drawn(refusing: folder.appending(path: "Locked2"), exclusions: exclusions)

        let trailing = Int(Double(shown.pixelsWide) * 0.75)..<shown.pixelsWide - 4
        let differs = (0..<min(shown.pixelsHigh, gone.pixelsHigh)).contains { y in
            trailing.contains { x in shown.colorAt(x: x, y: y) != gone.colorAt(x: x, y: y) }
        }
        #expect(differs, "the row of an item still there has no Show in Finder button")
    }

    private static func drawn(refusing url: URL, exclusions: ExclusionsStore) async throws -> NSBitmapImageRep {
        let record = RefusalRecord(
            failure: TrashFailure(url: url, reason: .locked), source: "Example", tool: Tool.orphans.rawValue
        )
        let batch = try #require(RefusalRecord.grouped([record]).first.map(RefusalBatch.init))
        let host = NSHostingView(
            rootView: RefusalDetailView(batch: batch).environment(exclusions).frame(width: 600, height: 300)
                .environment(\.colorScheme, .light)
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Drawn before the look can answer, which happens only once this turn of the main actor ends.
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try await Task.sleep(for: .milliseconds(500))
        host.layoutSubtreeIfNeeded()
        host.cacheDisplay(in: host.bounds, to: rep)
        window.contentView = nil
        return rep
    }
}
