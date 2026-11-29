import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
private final class TitleFrames {
    var title = CGRect.zero
    var note = CGRect.zero
    var wholeTitle = CGSize.zero
}

@MainActor
struct TitleBesideItsNoteTests {
    private static let words = "Rosetta ничему не нужна"

    @Test(arguments: [1.0, 0.95])
    func theCircledIStaysOnTheLineOfATitleThatNeedsAtMostATenthLess(share: Double) async throws {
        let frames = await Self.laidOut(share: share)

        #expect(frames.note.minX >= frames.title.maxX)
        #expect(frames.note.midY > frames.title.minY && frames.note.midY < frames.title.maxY)
        if share < 1 {
            #expect(frames.title.height < frames.wholeTitle.height, "the title was cut rather than made smaller")
            #expect(frames.title.height >= frames.wholeTitle.height * 0.9 - 1)
        } else {
            #expect(frames.title.size == frames.wholeTitle)
        }
    }

    @Test func theCircledIStandsUnderATitleThatWouldNeedMoreThanATenthLess() async throws {
        let frames = await Self.laidOut(share: 0.8)

        #expect(frames.note.minY >= frames.title.maxY)
        #expect(abs(frames.note.midX - frames.title.midX) < 1)
    }

    private static func laidOut(share: Double) async -> TitleFrames {
        let frames = TitleFrames()
        let title = Text(verbatim: words).font(.title.bold())
        let note = InfoNote(name: "Rosetta", detail: nil).font(.title.bold())
        frames.wholeTitle = NSHostingView(rootView: title).fittingSize
        let titleWidth = frames.wholeTitle.width
        let noteWidth = NSHostingView(rootView: note).fittingSize.width
        let width = (titleWidth * share).rounded(.up) + 4 + noteWidth + 1
        let view = TitleBesideItsNote {
            title.onGeometryChange(for: CGRect.self) { $0.frame(in: .named("page")) } action: { frames.title = $0 }
            note.onGeometryChange(for: CGRect.self) { $0.frame(in: .named("page")) } action: { frames.note = $0 }
        }
        .frame(width: width)
        .coordinateSpace(.named("page"))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: view)
        for _ in 0..<200 where frames.title.isEmpty || frames.note.isEmpty {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(5))
        }
        window.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(20))
        return frames
    }
}
