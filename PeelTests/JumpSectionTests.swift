import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct JumpSectionTests {
    private final class Frames {
        var list = CGRect.zero
        var heading = CGRect.zero
        var firstRow = CGRect.zero
    }

    private struct Page: View {
        let frames: Frames

        var body: some View {
            ScrollViewReader { proxy in
                CheckboxList(rows: [Int](), press: { _ in false }) {
                    Section {
                        ForEach(0..<40, id: \.self) { Text(verbatim: "org.example.App\($0).app") }
                    } header: {
                        SectionHeaderLine { Text(verbatim: "Apps") } actions: { Button("Select") {} }
                    }
                    JumpSection(jump: "files") {
                        RemovalColumnHeaders()
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                                frames.firstRow = $0
                            }
                        ForEach(0..<40, id: \.self) { Text(verbatim: "org.example.leftover\($0)") }
                    } header: {
                        SectionHeaderLine { Text(verbatim: "Files They Leave Behind") } actions: { Button("Select") {} }
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                                frames.heading = $0
                            }
                    }
                    Section {
                        ForEach(0..<40, id: \.self) { Text(verbatim: "org.example.review\($0)") }
                    } header: {
                        SectionHeaderLine { Text(verbatim: "Review Before Removing") } actions: { Button("Select") {} }
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.list = $0 }
                .task {
                    try? await Task.sleep(for: .milliseconds(200))
                    proxy.scrollTo("files", anchor: .top)
                }
            }
        }
    }

    @Test func aJumpShowsTheListsFirstRowRightUnderItsHeading() async throws {
        let frames = Frames()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: Page(frames: frames))
        try await until("the list jumps to the heading", pause: .milliseconds(10)) {
            window.layoutIfNeeded()
            window.displayIfNeeded()
            let heading = frames.heading
            return heading.height > 0 && frames.firstRow.height > 0 && heading.minY - frames.list.minY < heading.height
        }
        // As many layouts again as the test once waited for the jump, so what follows is where the list stays.
        for _ in 0..<150 {
            window.layoutIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }

        let headingFromTheTop = frames.heading.minY - frames.list.minY
        #expect(headingFromTheTop < frames.heading.height, "list \(frames.list), heading \(frames.heading)")
        #expect(frames.firstRow.minY >= frames.heading.maxY - 0.5, "heading \(frames.heading), row \(frames.firstRow)")
        #expect(frames.firstRow.maxY <= frames.list.maxY, "list \(frames.list), row \(frames.firstRow)")
    }
}
