import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct WindowAlertsTests {
    @Observable
    final class Shown {
        var isHere = true
    }

    private struct Left<Page: View>: View {
        let shown: Shown
        let page: Page

        var body: some View {
            if shown.isHere { page }
        }
    }

    /// Presses `button` on `page`, takes the page away, lets the work end, and answers what its window was told.
    private func told(
        by page: some View, pressing button: String, whileWorking isWorking: @escaping () -> Bool,
        thenEnding end: () -> Void
    ) async throws -> WindowAlerts.Alert? {
        let (alerts, shown) = (WindowAlerts(), Shown())
        let window = PressedPage(Left(shown: shown, page: page).environment(\.windowAlerts, alerts))
        defer { window.close() }
        try window.press(button)
        try await until("the work has started") { isWorking() }
        shown.isHere = false
        try await until("the page has gone") { window.buttons.isEmpty }
        #expect(alerts.current == nil)
        end()
        try await until("the window was told") { alerts.current != nil }
        return alerts.current
    }

    @Test func whyTheHelperCouldNotBeInstalledIsToldOnceItsPageHasGone() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let (waiting, ending) = AsyncStream<Void>.makeStream()
        struct Refused: LocalizedError { var errorDescription: String? { "org.example.refused" } }
        let helper = HelperModel(
            performing: { _ in
                for await _ in waiting {}
                throw Refused()
            },
            announcing: { _ in }, status: .notRegistered,
            reading: {
                .init(
                    status: .notRegistered, isAdministrator: true, isResponding: nil, isRegisteredByAnotherCopy: false
                )
            },
            approving: { .approved }, openingLoginItems: {}
        )
        await helper.checkConnection()
        let home = HomeModel(helper: helper, defaults: made.defaults)

        let alert = try await told(
            by: HelperSettingsView().environment(helper).environment(home),
            pressing: String(localized: "Install Helper"), whileWorking: { helper.isChanging },
            thenEnding: { ending.finish() }
        )

        #expect(alert?.title == Text("The Peel helper could not be installed."))
        #expect(alert?.message == Text(verbatim: "org.example.refused"))
    }

    @Test func thatAnOldFileCouldNotBeSetAsideIsToldOnceItsPageHasGone() async throws {
        let (waiting, ending) = AsyncStream<Void>.makeStream()
        var isWorking = false
        let file = URL(filePath: "/org.example/exclusions.json")
        let button = StartOverButton(file: file, startedOver: "Started the list of exclusions over.") {
            isWorking = true
            for await _ in waiting {}
            return .couldNotSetAside(.notAFile)
        }

        let alert = try await told(
            by: button, pressing: String(localized: "Start Over"), whileWorking: { isWorking },
            thenEnding: { ending.finish() }
        )

        #expect(alert?.title == Text("Peel couldn’t set the old file aside"))
        #expect(alert?.step.map { String(localized: $0.title) } == String(localized: "Show in Finder"))
    }

    @Test func eachIsToldInTurnAndNothingIsToldForNothing() {
        let alerts = WindowAlerts()
        alerts.tell(nil)
        #expect(alerts.current == nil)

        alerts.tell(.init(title: Text(verbatim: "org.example.one")))
        alerts.tell(.init(title: Text(verbatim: "org.example.two")))
        #expect(alerts.current?.title == Text(verbatim: "org.example.one"))

        alerts.dismissCurrent()
        #expect(alerts.current?.title == Text(verbatim: "org.example.two"))
    }

    @Test func whatAClosedWindowOrPopoverIsToldIsLeftToTheWindowThatStays() {
        let (window, popover) = (WindowAlerts(), WindowAlerts())
        func title(_ name: String) -> Text { Text(verbatim: "org.example.\(name)") }
        popover.opens()
        popover.tell(.init(title: title("while open")))
        #expect(popover.current?.title == title("while open") && window.current == nil)

        popover.closes(leavingTheRestTo: window)
        #expect(popover.current == nil && window.current?.title == title("while open"))
        window.dismissCurrent()
        popover.tell(.init(title: title("once closed")))
        #expect(popover.current == nil && window.current?.title == title("once closed"))
        window.dismissCurrent()

        popover.opens()
        popover.tell(.init(title: title("open again")))
        #expect(popover.current?.title == title("open again") && window.current == nil)
    }
}

/// A page in a window out of sight, whose buttons are pressed as VoiceOver presses them.
@MainActor
private final class PressedPage {
    private let window = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.borderless], backing: .buffered,
        defer: true
    )
    private let listening = "accessibilityEnhancedUserInterface"
    private let before: Any?

    init(_ page: some View) {
        before = NSApp.value(forKey: listening)
        NSApp.setValue(true, forKey: listening)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: page)
        window.layoutIfNeeded()
    }

    var buttons: [NSObject] {
        window.layoutIfNeeded()
        return window.contentView.map(Self.elements)?.filter {
            $0.value(forKey: "accessibilityRole") as? String == NSAccessibility.Role.button.rawValue
        } ?? []
    }

    func press(_ name: String) throws {
        let button = try #require(buttons.first { $0.value(forKey: "accessibilityLabel") as? String == name }, "\(name)")
        _ = button.perform(#selector(NSView.accessibilityPerformPress))
    }

    func close() {
        window.contentView = nil
        NSApp.setValue(before, forKey: listening)
    }

    private static func elements(under element: NSObject) -> [NSObject] {
        guard element.responds(to: #selector(NSView.accessibilityChildren)) else { return [] }
        return [element] + (element.value(forKey: "accessibilityChildren") as? [NSObject] ?? []).flatMap(elements)
    }
}
