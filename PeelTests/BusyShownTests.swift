import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct BusyShownTests {
    @Test(.untilItIsAHang) func aSpinnerShowsBeforeItsButtonForAsLongAsTheWorkRuns() async throws {
        let button = { SpinnerBefore(isBusy: $0) { Text(verbatim: "Check") } }
        let host = NSHostingView(rootView: button(false))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.borderless], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil }
        let resting = host.fittingSize.width

        host.rootView = button(true)
        try await until("the spinner shows", pause: .milliseconds(10)) {
            window.layoutIfNeeded()
            return host.fittingSize.width > resting + 10
        }

        host.rootView = button(false)
        try await until("the spinner goes", pause: .milliseconds(10)) {
            window.layoutIfNeeded()
            return host.fittingSize.width == resting
        }
    }

    @Test func everyBusySignHasSomethingToDrawFromTheStart() throws {
        let startsEmpty = #/BusyShown\([^{]*\{ (\w+) in\s+if \1 \{/#
        #expect("BusyShown(isBusy: true) { isShown in\n    if isShown {".contains(startsEmpty))

        let app = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Peel")
        let walk = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        let texts = try walk.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .map { (name: $0.lastPathComponent, text: try String(contentsOf: $0, encoding: .utf8)) }
        let found = texts.filter { $0.text.contains(startsEmpty) }.map(\.name)

        #expect(texts.contains { $0.text.contains("BusyShown(") })
        #expect(found.isEmpty, "\(found)")
    }
}
