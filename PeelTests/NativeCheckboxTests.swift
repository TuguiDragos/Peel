import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@Observable
private final class Choice {
    var isOn = false
    var isMixed = false
    var isItsRowChosen = false
    var hasHeard = false
}

@MainActor
struct NativeCheckboxTests {
    private struct Row: View {
        let choice: Choice

        var body: some View {
            NativeCheckbox(
                isOn: Binding(get: { choice.isOn }, set: { choice.isOn = $0 }),
                label: "An item",
                isMixed: choice.isMixed
            )
            .environment(\.backgroundProminence, choice.isItsRowChosen ? .increased : .standard)
            .onChange(of: choice.isItsRowChosen) { choice.hasHeard = true }
        }
    }

    private func checkbox(in view: NSView) -> RowCheckbox? {
        for subview in view.subviews {
            if let found = subview as? RowCheckbox ?? checkbox(in: subview) { return found }
        }
        return nil
    }

    private func shown(_ choice: Choice) throws -> (NSWindow, RowCheckbox) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled], backing: .buffered, defer: true
        )
        let host = NSHostingView(rootView: Row(choice: choice))
        window.contentView = host
        window.layoutIfNeeded()
        return (window, try #require(checkbox(in: host)))
    }

    private func settle(_ window: NSWindow, until isDone: () -> Bool) async throws {
        try await until("the checkbox shows the state it was given", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return isDone()
        }
    }

    @Test func theCheckmarkChangesOnceSwiftUIHasFinishedUpdating() async throws {
        let choice = Choice()
        let (window, checkbox) = try shown(choice)
        var stacks: [[String]] = []
        let watch = checkbox.observe(\.state) { _, _ in
            MainActor.assumeIsolated { stacks.append(Thread.callStackSymbols) }
        }
        defer { watch.invalidate() }

        choice.isOn = true
        try await settle(window) { checkbox.state == .on }
        choice.isOn = false
        try await settle(window) { checkbox.state == .off }

        #expect(stacks.count == 2)
        #expect(!stacks.joined().contains { $0.contains("AttributeGraph") })
    }

    @Test func aStateWaitsForTheNextLayoutAndTheLastOneAskedForIsShown() {
        let host = NativeCheckbox.Host()
        host.show(.on)
        #expect(host.checkbox.state == .off)
        host.show(.mixed)
        host.layout()
        #expect(host.checkbox.state == .mixed)
    }

    @Test func aLayoutLeavesWhatAClickChangedAlone() {
        let host = NativeCheckbox.Host()
        host.show(.on)
        host.show(.off)
        host.checkbox.state = .on
        host.layout()
        #expect(host.checkbox.state == .on)
    }

    @Test func aNewCheckboxShowsItsStateFromTheStart() throws {
        let on = Choice()
        on.isOn = true
        #expect(try shown(on).1.state == .on)
        let mixed = Choice()
        mixed.isMixed = true
        #expect(try shown(mixed).1.state == .mixed)
    }

    @Test func aMixedCheckboxLeavesTheMixedStateWhenItGoes() async throws {
        let choice = Choice()
        choice.isMixed = true
        let (window, checkbox) = try shown(choice)
        choice.isMixed = false
        choice.isOn = true
        try await settle(window) { checkbox.state == .on }
    }

    @Test func theCheckboxIsDrawnAgainWhenItsRowIsChosen() async throws {
        let choice = Choice()
        let (window, checkbox) = try shown(choice)
        let row = NSTableRowView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let host = try #require(window.contentView)
        window.contentView = row
        row.addSubview(host)
        func pixels() throws -> [UInt8] {
            let bitmap = try #require(checkbox.bitmapImageRepForCachingDisplay(in: checkbox.bounds))
            checkbox.cacheDisplay(in: checkbox.bounds, to: bitmap)
            return Array(UnsafeBufferPointer(start: try #require(bitmap.bitmapData), count: bitmap.bytesPerPlane))
        }
        try await settle(window) { checkbox.subviews.isEmpty }
        let before = try pixels()

        row.isEmphasized = true
        row.isSelected = true
        choice.isItsRowChosen = true
        try await settle(window) { choice.hasHeard }
        window.layoutIfNeeded()
        #expect(try pixels() != before)
    }
}
