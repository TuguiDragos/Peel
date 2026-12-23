import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

/// Each kind of control a page can hold looks while the page rests as it did before.
@MainActor
struct ControlsAtRestTests {
    enum Control: String, CaseIterable {
        case plain, bordered, prominent, offByItself, destructive, symbol, website, disclosure, select, note, badge
        case box, checkedBox, mixedBox, offBox, lock, privacy
    }

    private final class Rows: RowSelection {
        var selectedURLs: Set<URL> = []
    }

    private struct Shown: View {
        let control: Control
        let rest: PageAtRestTests.Rest

        var body: some View {
            HStack(spacing: 6) {
                shown
                PageAtRestTests.Watch(rest: rest)
            }
            .padding(12)
            .buttonStyle(keptAtRest: .automatic)
            .rests(while: rest.isOn)
        }

        @ViewBuilder
        private var shown: some View {
            switch control {
            case .plain: Button("Quit Tide") {}
            case .bordered: Button("Copy") {}.buttonStyle(keptAtRest: .bordered).controlSize(.small)
            case .prominent: Button("Move to Trash") {}.buttonStyle(keptAtRest: .borderedProminent)
            case .offByItself: Button("Upgrade") {}.buttonStyle(keptAtRest: .borderedProminent).disabled(true)
            case .destructive: DestructiveButton("Uninstall") {}
            case .symbol: RowSymbolButton("Show in Finder", systemImage: "finder") {}
            case .website:
                Link("example.org", destination: URL(string: "https://example.org")!).buttonStyle(keptAtRest: .link)
            case .disclosure:
                DisclosureGroup("Install", isExpanded: .constant(true)) { Text(verbatim: "brew install tide") }
                    .disclosureGroupStyle(ButtonDisclosureStyle())
            case .select:
                let rows = [URL(filePath: "/Users/you/Tide"), URL(filePath: "/Users/you/Wave")]
                SelectMenu(
                    list: SelectableRows(rows: rows, selectable: rows, recommended: [rows[0]]), place: Text("Files"),
                    selection: Rows()
                )
            case .note: InfoNote(name: "Caches", detail: Text(verbatim: "What an app can make again."))
            case .badge:
                NoteBadge(title: Text("Pinned"), systemImage: "pin", name: "Pinned", detail: Text(verbatim: "Kept."))
            case .box, .checkedBox, .mixedBox:
                NativeCheckbox(isOn: .constant(control == .checkedBox), label: "Tide", isMixed: control == .mixedBox)
                Text(verbatim: "Tide").checkboxTitle()
            case .offBox:
                Group {
                    NativeCheckbox(isOn: .constant(true), label: "Tide")
                    Text(verbatim: "Tide").checkboxTitle()
                }
                .disabled(true)
            case .lock:
                ExplainingCheckbox(
                    isOn: .constant(false), label: "Tide",
                    whyNot: .init(heading: "Left alone", detail: "", symbol: "lock")
                )
            case .privacy:
                PrivacyResetRow(isOn: .constant(true), detail: Text(verbatim: "What macOS asks you again."))
            }
        }
    }

    @Test(.untilItIsAHang, arguments: Control.allCases)
    func aControlAtRestLooksAsItDid(control: Control) async throws {
        let rest = PageAtRestTests.Rest()
        let window = ScaledWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 80), styleMask: [.borderless], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: Shown(control: control, rest: rest)
            .frame(width: 320, height: 80, alignment: .leading).background(.white).environment(\.colorScheme, .light))
        window.contentView = host
        defer { window.contentView = nil }
        window.layoutIfNeeded()
        let before = try DrawnPage(host)

        rest.isOn = true
        try await until("\(control) is off", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return rest.hasArrived
        }
        let atRest = try DrawnPage(host)
        let changed = before.places(unlike: atRest)
        #expect(changed.isEmpty, "\(control): \(changed)")
    }

    private final class Flag {
        var isOn = false
        var presses = 0
    }

    private struct Box: View {
        let flag: Flag
        let rest: PageAtRestTests.Rest

        var body: some View {
            NativeCheckbox(isOn: Binding(get: { flag.isOn }, set: { flag.isOn = $0; flag.presses += 1 }), label: "Tide")
                .rests(while: rest.isOn)
        }
    }

    @Test func aCheckboxAtRestTakesNoPressAndIsHeardOnce() async throws {
        let flag = Flag(), rest = PageAtRestTests.Rest()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 60, height: 60), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: Box(flag: flag, rest: rest))
        window.contentView = host
        window.layoutIfNeeded()
        let button = try #require(buttons(in: host).first)
        button.performClick(nil)
        #expect(flag.presses == 1)

        rest.isOn = true
        try await until("the checkbox is off", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return !button.isEnabled
        }
        button.performClick(nil)
        #expect(flag.presses == 1)
        let look = try #require(buttons(in: host).first { $0 !== button })
        #expect(look.isEnabled)
        #expect(!look.isAccessibilityElement() && look.cell?.isAccessibilityElement() == false)
        #expect(!look.acceptsFirstResponder)
        look.performClick(nil)
        #expect(flag.presses == 1)
    }

    private func buttons(in view: NSView) -> [NSButton] {
        view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons(in: $0) }
    }

    @Test func aCheckboxAtRestShowsTheStateItIsGiven() throws {
        let host = NativeCheckbox.Host()
        host.rests(true)
        host.show(.on)
        host.layout()
        let buttons = host.subviews.compactMap { $0 as? NSButton }
        #expect(buttons.map(\.state) == [.on, .on])
        #expect(buttons.map(\.alphaValue) == [1, 0])
        host.rests(false)
        #expect(host.subviews == [host.button])
        #expect(host.button.alphaValue == 1)
    }
}
