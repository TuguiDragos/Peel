import AppKit
import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct OrphanGroupRowTests {
    private final class Rows: RowSelection {
        var selectedURLs: Set<URL> = []
        func select(_ selection: Set<URL>) { selectedURLs = selection }
    }

    private struct Shown {
        let window: NSWindow
        let box: NSButton
    }

    private final class Laid {
        var isDone = false
    }

    private static let cache = OrphanItem(
        url: URL(filePath: "/Users/me/Library/Caches/org.example.tide"), kind: .caches, size: 10,
        modificationDate: nil, requiresPrivileges: false
    )

    @Test func aGroupsBoxSelectsWhatPeelRecommendsAndThenNothing() async throws {
        let rows = Rows()
        var asked = 0
        let shown = try await Self.show(OrphanGroup(identifier: "org.example.tide", items: [Self.cache]), rows) {
            asked += 1
        }

        #expect(shown.box.isEnabled)
        shown.box.performClick(nil)
        #expect(rows.selectedURLs == [Self.cache.url])
        shown.box.performClick(nil)
        #expect(rows.selectedURLs.isEmpty)
        #expect(asked == 0)
    }

    @Test func theBoxOfAGroupPeelIsUnsureOfLooksTheSameAndAsksBeforeItSelects() async throws {
        var group = OrphanGroup(identifier: "org.example.tide", items: [Self.cache])
        group.confidence = OrphanConfidence(level: .unsure, reasons: [.running("Tide")])
        let rows = Rows()
        var asked = 0
        let shown = try await Self.show(group, rows) { asked += 1 }

        #expect(shown.box.isEnabled)
        shown.box.performClick(nil)
        #expect(asked == 1)
        #expect(rows.selectedURLs.isEmpty)
    }

    @Test func aGroupWithNothingToSelectShowsWhyInPlaceOfItsBox() async throws {
        let daemon = OrphanItem(
            url: URL(filePath: "/Library/LaunchDaemons/org.example.tide.helper.plist"), kind: .launchDaemons,
            size: 10, modificationDate: nil, requiresPrivileges: true
        )
        let group = OrphanGroup(identifier: "org.example.tide", items: [daemon])
        let selectable = try await Self.laidOut(OrphanGroup(identifier: "org.example.tide", items: [Self.cache]))
        let host = try await Self.laidOut(group)
        let why = OrphanGroupRow.whyNothingCanBeSelected(in: group)

        #expect(Self.checkbox(in: selectable) != nil, "the same wait shows the box of a group that has something to select")
        #expect(Self.checkbox(in: host) == nil, "a group with nothing to select kept its checkbox")
        #expect(why.symbol == "lock.fill")
        #expect(why.detail == String(
            localized: "It needs administrator access, which the Peel helper provides. Settings > Helper says what the helper needs."
        ))
    }

    /// The row of `group` laid out in a window, once it has reported its size, with no helper that can act.
    private static func laidOut(_ group: OrphanGroup) async throws -> NSView {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 80), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        let laid = Laid()
        let host = NSHostingView(
            rootView: OrphanGroupRow(group: group, selection: Rows(), keepsAMarksPlace: true, canUseHelper: false) {}
                .frame(width: 480, height: 80, alignment: .top)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in laid.isDone = true }
        )
        window.contentView = host
        try await until("the row is laid out", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return laid.isDone
        }
        return host
    }

    /// `ImageRenderer` draws AppKit's checkbox only as a placeholder, so the row is laid out in a window.
    private static func show(
        _ group: OrphanGroup, _ rows: Rows, canUseHelper: Bool = true, ask: @escaping () -> Void
    ) async throws -> Shown {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 80), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        let host = NSHostingView(
            rootView: OrphanGroupRow(
                group: group, selection: rows, keepsAMarksPlace: true, canUseHelper: canUseHelper, ask: ask
            )
            .frame(width: 480, height: 80, alignment: .top)
        )
        window.contentView = host
        try await until("the checkbox of the group is laid out", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return checkbox(in: host) != nil
        }
        return Shown(window: window, box: try #require(checkbox(in: host)))
    }

    private static func checkbox(in view: NSView) -> NSButton? {
        for subview in view.subviews {
            if let button = subview as? RowCheckboxButton { return button }
            if let found = checkbox(in: subview) { return found }
        }
        return nil
    }
}

@MainActor
struct OrphanSelectionBarTests {
    @Test func theBarStandsForTheFirstPageWhoseSelectionCounts() {
        let parts = ["a", "b"].map { name in
            CarriedSelection.Part(
                page: CarriedSelection.Page(tool: "orphans", scope: "org.example.\(name)"), title: name, source: name,
                sourceKey: nil, sizes: [URL(filePath: "/Users/me/Library/Caches/org.example.\(name)"): 10]
            )
        }

        #expect(OrphanSelectionBar.page(of: parts, seen: { _ in false }) == nil)
        #expect(OrphanSelectionBar.page(of: parts, seen: { $0 == parts[1].page }) == parts[1].page)
        #expect(OrphanSelectionBar.page(of: parts, seen: { _ in true }) == parts[0].page)
        #expect(OrphanSelectionBar.page(of: [], seen: { _ in true }) == nil)
    }
}
