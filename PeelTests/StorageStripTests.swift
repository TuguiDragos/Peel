import AppKit
import Observation
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct StorageStripTests {
    @Observable
    final class Layout {
        var isLower = false
    }

    private struct Page: View {
        let layout: Layout

        var body: some View {
            let free: Int64 = layout.isLower ? 40_000_000_000 : 50_000_000_000
            VStack(spacing: 0) {
                Color.white.frame(height: layout.isLower ? 80 : 20)
                StorageStrip(storage: .init(total: 100_000_000_000, free: free))
                Spacer(minLength: 0)
            }
            .frame(width: 300, height: 200)
            .background(.white)
            .environment(\.colorScheme, .light)
        }
    }

    @Test func theBarStandsWhereItIsLaidOutAtOnceWhileItsFiguresChange() async throws {
        let layout = Layout()
        let host = NSHostingView(rootView: Page(layout: layout))
        host.frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        defer { window.contentView = nil }
        /// How far down the bar begins: the first line with ink between the words that stand over it.
        func top() -> Double? {
            host.layoutSubtreeIfNeeded()
            guard let drawn = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
            host.cacheDisplay(in: host.bounds, to: drawn)
            let column = drawn.pixelsWide * 2 / 3
            return (0..<drawn.pixelsHigh).first { drawn.colorAt(x: column, y: $0)?.brightnessComponent ?? 1 < 0.97 }
                .map { Double($0) * 200 / Double(drawn.pixelsHigh) }
        }
        let before = try #require(top())

        layout.isLower = true
        var after = top()
        try await until("the page is laid out again") {
            after = top()
            return after != before
        }

        #expect(after == before + 60)
    }
}
