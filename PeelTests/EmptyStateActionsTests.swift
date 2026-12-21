import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct EmptyStateActionsTests {
    private final class Frames {
        var all: [String: CGRect] = [:]
    }

    private struct Buttons: View {
        let frames: Frames
        let tag: String

        var body: some View {
            ForEach(["Open Home", "Copy Details", "Help"], id: \.self) { title in
                Button(title) {}
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                        frames.all["\(tag) \(title)"] = $0
                    }
            }
        }
    }

    @Test func buttonsThatFitStandAsAnEmptyStateSpacesItsOwn() async throws {
        let frames = Frames()
        let page = VStack {
            ContentUnavailableView {
                Label(String("Own"), systemImage: "folder")
            } actions: {
                Buttons(frames: frames, tag: "own")
            }
            ContentUnavailableView {
                Label(String("Wrapped"), systemImage: "folder")
            } actions: {
                EmptyStateActions { Buttons(frames: frames, tag: "wrapped") }
            }
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled],
            backing: .buffered, defer: true
        )
        window.contentView = NSHostingView(rootView: page)

        try await until("the six buttons are laid out", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return frames.all.count >= 6
        }

        func gap(_ tag: String) -> CGFloat? {
            guard let first = frames.all["\(tag) Open Home"], let second = frames.all["\(tag) Copy Details"] else {
                return nil
            }
            return second.minX - first.maxX
        }
        #expect(gap("own") != nil)
        #expect(gap("wrapped") == gap("own"))
        #expect(frames.all["wrapped Open Home"]?.minY == frames.all["wrapped Help"]?.minY)
    }

    private static let titles = ["Show Folders", "Turn On Full Disk Access"]

    @Test(arguments: [260.0, 300, 340, 600])
    func noButtonOfAnEmptyStateComesOutNarrowerThanItsWords(width: Double) async throws {
        let frames = try await Self.laidOut(width: width)

        for title in Self.titles {
            let frame = try #require(frames.all[title])
            let own = NSHostingView(rootView: Button(title) {}).fittingSize.width
            #expect(frame.width >= own - 0.5, "\(title) is \(frame.width) wide, its words need \(own)")
        }
    }

    @Test(arguments: [260.0, 600])
    func theButtonsOfAnEmptyStateStandInTheMiddleOfIt(width: Double) async throws {
        let frames = try await Self.laidOut(width: width)
        let first = try #require(frames.all[Self.titles[0]])
        let second = try #require(frames.all[Self.titles[1]])
        let words = try #require(frames.all["words"])
        let middle = width / 2

        if first.minY == second.minY {
            #expect(abs((first.minX + second.maxX) / 2 - middle) < 1)
        } else {
            #expect(abs(first.midX - middle) < 1)
            #expect(abs(second.midX - middle) < 1)
            #expect(second.minY >= first.maxY)
        }
        #expect(first.minY >= words.maxY)
    }

    private static func laidOut(width: Double) async throws -> Frames {
        let frames = Frames()
        let view = ContentUnavailableView {
            Label("Not Everything Could Be Read", systemImage: "exclamationmark.triangle")
        } description: {
            Text(verbatim: "Peel did not read 1 folder.")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("page")) } action: {
                    frames.all["words"] = $0
                }
        } actions: {
            EmptyStateActions {
                ForEach(titles, id: \.self) { title in
                    Button(title) {}
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("page")) } action: {
                            frames.all[title] = $0
                        }
                }
            }
        }
        .frame(width: width)
        .coordinateSpace(.named("page"))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: view)
        // Laid out until a pass moves nothing: the pass after the first can still move what it placed.
        var placed: [String: CGRect] = [:]
        try await until("the words and both buttons are laid out", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            defer { placed = frames.all }
            return frames.all["words"] != nil && titles.allSatisfy { frames.all[$0] != nil } && frames.all == placed
        }
        return frames
    }
}
