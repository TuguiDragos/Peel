import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
private final class Baselines {
    var y: [String: CGFloat] = [:]
}

private extension View {
    func baseline(as name: String, into baselines: Baselines) -> some View {
        background(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
            Color.clear
                .frame(width: 1, height: 0)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("flow")).minY } action: {
                    baselines.y[name] = $0
                }
        }
    }
}

@MainActor
struct FlowLayoutTests {
    @Test(arguments: [1.0, 2.0]) func wordsOfTwoSizesShareTheirFirstBaseline(scale: CGFloat) async throws {
        let baselines = Baselines()
        let flow = FlowLayout(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "Update to 2.0")
                .font(.headline)
                .baseline(as: "title", into: baselines)
            Button {} label: {
                Text(verbatim: "Release Notes")
                    .baseline(as: "notes", into: baselines)
                    .minimumTarget()
            }
            .buttonStyle(.link)
            .font(.callout)
        }
        .coordinateSpace(.named("flow"))
        let window = ScaledWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.scale = scale
        window.contentView = NSHostingView(rootView: flow.frame(width: 400))
        try await until("both baselines are read", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return baselines.y.count >= 2
        }
        let title = try #require(baselines.y["title"])
        let notes = try #require(baselines.y["notes"])

        #expect(abs(title - notes) < 0.01)
    }
}
