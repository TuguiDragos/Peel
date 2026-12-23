import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

/// While Peel works on a page it is dimmed once, as a whole: each control in it is off, and looks as it did.
@MainActor
@Suite(.holdsTheSkeletonShapes)
struct PageAtRestTests {
    enum Page: String, CaseIterable {
        case developer, plugin, project, package, orphans, administrator, installers, backups, spaceArea, appPage
        case severalApps, homebrew, reset
    }

    @Observable
    final class Rest {
        var isOn = false
        var hasArrived = false
    }

    /// Tells that a change of the environment has reached the controls.
    struct Watch: View {
        let rest: Rest
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Color.clear.frame(width: 1, height: 1).onChange(of: isEnabled) { rest.hasArrived = !isEnabled }
        }
    }

    private struct Resting: View {
        let rest: Rest
        let page: AnyView

        var body: some View {
            page
                .background { Watch(rest: rest) }
                .rests(while: rest.isOn)
                // macOS 26 moves no animation on in a window out of sight.
                .transaction { $0.disablesAnimations = true }
        }
    }

    @Test(.untilItIsAHang, arguments: Page.allCases)
    func aPageAtRestIsThePageAtOneLevel(page: Page) async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        try madeUp.fillTheHome()
        let made = try await madeUp.pageOfOneThing(page), rest = Rest()
        let window = ScaledWindow(
            contentRect: NSRect(x: 0, y: 0, width: 706, height: 1_300), styleMask: [.borderless], backing: .buffered,
            defer: true
        )
        defer { window.contentView = nil }
        window.contentView = NSHostingView(rootView: VStack(spacing: 0) { Resting(rest: rest, page: made.view) }
            .background(.white).environment(\.colorScheme, .light))
        // What the page lists: macOS 26 does not draw it with a bar over its foot, in a window out of sight.
        let list = { window.views(NSScrollView.self).first?.documentView }
        var before: DrawnPage?
        try await until("\(page) holds still", pause: .milliseconds(60)) {
            guard made.hasAnswer(), let drawn = list().flatMap({ try? DrawnPage($0) }) else { return false }
            defer { before = drawn }
            return drawn == before
        }
        let was = try #require(before)
        #expect(was.isDrawn, "\(page)")

        let work = MadeUpPages.Gate()
        let scanning = made.scan.map { scan in Task { await scan.run { await work.pass() } } }
        rest.isOn = made.scan == nil
        // The page of an app dims its rows, under a head that stays, and every other page all of itself.
        let dimsItsRows = page == .appPage || page == .severalApps
        var level = 1.0, atRest: DrawnPage?
        try await until("\(page) rests", pause: .milliseconds(60)) {
            guard made.scan?.saysItRuns ?? rest.hasArrived, let list = list(), let now = try? DrawnPage(list) else {
                return false
            }
            defer { atRest = now }
            level = opacity(around: list)
            return (made.scan == nil || (dimsItsRows ? now != was : level < 1)) && now == atRest
        }
        #expect(abs(level - (made.scan == nil || dimsItsRows ? 1 : Busy.dimmed)) < 0.001, "\(page) at \(level)")
        let now = try #require(atRest)
        let off = was.places(unlike: now, at: dimsItsRows ? Busy.dimmed : 1)
        #expect(off.isEmpty, "\(page): \(off.prefix(24).map { "\($0)" }.joined(separator: "; "))")
        work.open()
        _ = await scanning?.value
    }

    /// How much of `view` shows through what stands around it, which SwiftUI keeps on layers between the views.
    private func opacity(around view: NSView) -> Double {
        sequence(first: view.layer) { $0?.superlayer }.reduce(1) { $0 * Double($1?.opacity ?? 1) }
    }
}

/// The pixels of a view in a window that never shows.
struct DrawnPage: Equatable {
    private let columns: Int
    private let lines: Int
    private let scale: Double
    private let bytes: Data

    @MainActor
    init(_ view: NSView) throws {
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = try #require(rep.cgImage)
        // The colors of the display, in which macOS dims.
        let space = try #require(image.colorSpace)
        let context = try #require(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(.white)
        context.fill(whole)
        context.draw(image, in: whole)
        (columns, lines, scale) = (image.width, image.height, Double(image.width) / view.bounds.width)
        bytes = Data(bytes: try #require(context.data), count: image.width * image.height * 4)
    }

    var isDrawn: Bool { (0..<lines).contains { line($0) != blank } }

    private var blank: Data { Data(repeating: 255, count: columns * 4) }

    private func line(_ number: Int) -> Data { bytes[(number * columns * 4)..<((number + 1) * columns * 4)] }

    /// Where `other` is not this over white at the opacity `level`, from the first line that changed down, in points,
    /// what stands close together in one rectangle.
    func places(unlike other: DrawnPage, at level: Double = 1) -> [CGRect] {
        guard (columns, lines) == (other.columns, other.lines) else { return [.infinite] }
        var places: [CGRect] = [], hasChanged = false
        let blank = blank
        for number in 0..<lines {
            let (was, now) = (line(number), other.line(number))
            if was == now, !hasChanged || level == 1 || was == blank { continue }
            // The same words drawn again can come a level apart.
            hasChanged = hasChanged || zip(was, now).contains { abs(Int($0) - Int($1)) > 2 }
            guard hasChanged else { continue }
            for (at, (was, now)) in zip(was, now).enumerated() {
                guard abs((1 - level) * 255 + Double(was) * level - Double(now)) > 2.5 else { continue }
                let point = CGRect(x: Double(at / 4), y: Double(number), width: 1, height: 1)
                    .applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
                if let near = places.lastIndex(where: { $0.insetBy(dx: -8, dy: -3).intersects(point) }) {
                    places[near] = places[near].union(point)
                } else {
                    places.append(point)
                }
            }
        }
        return places
    }
}
