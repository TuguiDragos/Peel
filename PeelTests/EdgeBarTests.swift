import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct EdgeBarTests {
    private final class Bar {
        var frame = CGRect.zero
    }

    /// On macOS 26 the system blurs the rows there, and they take no clicks.
    @available(macOS 27, *)
    @Test func theRowsBesideTheBarAtTheFootTakeTheirClicks() async throws {
        let bar = Bar()
        let page = List {
            ForEach(0..<40, id: \.self) { row in
                HStack {
                    NativeCheckbox(isOn: .constant(true), label: "\(row)")
                    Text(verbatim: "\(row)")
                    Spacer()
                }
            }
        }
        .edgeBar(.top) { Color.clear.frame(height: 40) }
        .edgeBar(.bottom) {
            FloatingBar { Text(verbatim: "8 MB") } action: { Button("Move to Trash", systemImage: "trash") {} }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bar.frame = $0 }
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil }
        let host = NSHostingView(rootView: page)
        window.contentView = host
        window.layoutIfNeeded()
        for _ in 0..<3 { await MainLoopPass.ends() }

        let list = try #require(window.views(NSTableView.self).first)
        func theRowsTake(_ x: Double, _ y: Double) -> Bool {
            host.hitTest(NSPoint(x: x, y: y))?.isDescendant(of: list) == true
        }
        let boxes = window.views(RowCheckbox.self).map { $0.convert($0.bounds, to: nil) }
        let beside = boxes.filter { (4...40).contains($0.midY) }
        try #require(!beside.isEmpty)
        #expect(beside.allSatisfy { theRowsTake($0.midX, $0.midY) })
        #expect(theRowsTake(120, 30))
        #expect(theRowsTake(bar.frame.minX - 20, 30) && theRowsTake(bar.frame.maxX + 20, 30))
        for x in stride(from: bar.frame.minX - 8, through: bar.frame.maxX + 8, by: 4) {
            #expect(!theRowsTake(x, 52) && !theRowsTake(x, 30) && !theRowsTake(x, 4), "the bar itself, at \(x)")
        }
        #expect(!theRowsTake(120, 480), "under the bar at the top")
    }
}
