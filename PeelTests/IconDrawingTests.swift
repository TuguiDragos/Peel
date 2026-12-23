import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

/// An image that keeps each question it is asked.
nonisolated private final class AskedImage: NSImage, @unchecked Sendable {
    struct Question: Hashable {
        let side: CGFloat
        let scale: CGFloat
        let look: NSAppearance.Name
    }

    nonisolated(unsafe) private(set) var questions: [Question] = []

    override func cgImage(
        forProposedRect frame: UnsafeMutablePointer<NSRect>?, context: NSGraphicsContext?,
        hints: [NSImageRep.HintKey: Any]?
    ) -> CGImage? {
        questions.append(Question(
            side: frame?.pointee.width ?? 0,
            scale: (hints?[.ctm] as? NSAffineTransform)?.transformStruct.m11 ?? 0,
            look: NSAppearance.currentDrawing().name
        ))
        return super.cgImage(forProposedRect: frame, context: context, hints: hints)
    }
}

@MainActor
struct IconDrawingTests {
    private static func image() -> AskedImage {
        let image = AskedImage(size: NSSize(width: 32, height: 32))
        image.addRepresentation(NSCustomImageRep(size: image.size, flipped: false) { frame in
            NSColor.orange.setFill()
            frame.fill()
            return true
        })
        return image
    }

    /// Were SwiftUI to ask otherwise, what was drawn beforehand would serve no row.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func anIconIsDrawnForTheQuestionItsRowAsks(look: NSAppearance.Name) async throws {
        let byARow = Self.image()
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 60, height: 60), styleMask: .borderless, backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: look)
        window.contentView = NSHostingView(rootView: Image(nsImage: byARow)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: AppIcon.inATable, height: AppIcon.inATable))
        try await until("the row draws its icon") {
            window.displayIfNeeded()
            return !byARow.questions.isEmpty
        }

        let beforehand = Self.image()
        IconDrawing(
            sides: [AppIcon.inATable], scales: [window.backingScaleFactor], look: window.effectiveAppearance
        ).draw(beforehand)
        #expect(Set(byARow.questions) == Set(beforehand.questions))
    }

    @Test func aLongListDrawsItsFirstRowsAndOneOfEachKindAfterThem() {
        let folder = URL(filePath: "/org.example", directoryHint: .isDirectory)
        let first = (0..<80).map { folder.appending(path: "Report \($0).pdf") }
        let later = ["Map.PDF", "Map.png", "Score.png", "Tide.app", "Notes"].map { folder.appending(path: $0) }
        let shown = IconCache.shownFirst(of: first + later)
        #expect(shown == first + [later[1], later[4]])
    }
}
