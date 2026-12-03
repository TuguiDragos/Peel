import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct MarksBesideLinesTests {
    @Observable
    final class Words {
        var text = "One line"
    }

    private final class Seen {
        var height: CGFloat = 0
    }

    /// Reads the words itself, so a change of theirs reaches the row only as a change of its lines' size.
    private struct Lines: View {
        let words: Words

        var body: some View {
            Text(verbatim: words.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct Row: View {
        let words: Words

        var body: some View {
            MarksAfterLines(spacing: 10) {
                MarkBeforeLines {
                    Color.red.frame(width: 16, height: 16)
                } lines: {
                    Lines(words: words)
                }
            } marks: {
                Color.blue.frame(width: 20, height: 20)
            }
        }
    }

    /// The row stands in a frame that never changes, so it is offered one size before and after: what it worked out
    /// for that size must not outlive the lines it was worked out for.
    @Test func aRowFollowsItsLinesWhenTheyChange() async {
        let words = Words()
        let seen = Seen()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(
            rootView: Row(words: words)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { seen.height = $0 }
                .frame(width: 200, height: 200, alignment: .top)
        )
        for _ in 0..<100 where seen.height == 0 {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(5))
        }
        let oneLine = seen.height

        words.text = "Lines that are long enough to take three lines of words in a row two hundred points wide"
        for _ in 0..<100 where seen.height == oneLine {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(oneLine > 0)
        #expect(seen.height > 2 * oneLine, "\(oneLine) \(seen.height)")
    }
}
