import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct PageSkeletonTests {
    @Test func aPageNeverSeenTakesTheShapeItIsGiven() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let rows = SkeletonShapes.part(0, of: "org.example.page", fresh: [0, 1, 0], in: made.defaults)
        #expect(rows.map(\.kind) == [0, 1, 0])
    }

    @Test func aPageTakesTheShapeItWentAwayWith() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        SkeletonShapes.remember([[1, 2], [0]], of: "org.example.page", in: made.defaults)
        #expect(SkeletonShapes.part(0, of: "org.example.page", fresh: [0], in: made.defaults).map(\.kind) == [1, 2])
        #expect(SkeletonShapes.part(1, of: "org.example.page", fresh: [0], in: made.defaults).map(\.kind) == [0])
        #expect(SkeletonShapes.part(2, of: "org.example.page", fresh: [0], in: made.defaults).isEmpty)
    }

    @Test func aPartKeepsTheKindsOfItsFirstRowsOnly() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        SkeletonShapes.remember([Array(repeating: 3, count: 250)], of: "org.example.page", in: made.defaults)
        let kept = SkeletonShapes.part(0, of: "org.example.page", fresh: [], in: made.defaults)
        #expect(kept.count == SkeletonShapes.most)
        #expect(SkeletonShapes.counted([250, 5]).map(\.count) == [SkeletonShapes.most, 5])
    }

    @Test(arguments: [0, 6_000_000, 623_400, 448_900_000, 999_960_000, 2_280_000_000, 100_200_000_000] as [Int64])
    func aFigureInASkeletonHasTheDigitsItStandsForAndSaysNoneOfThem(size: Int64) throws {
        for isComplete in [true, false] {
            let figure = SizeTotal(known: size, isComplete: isComplete)
            let drawn = try #require(SkeletonFigure.of(SkeletonFigure.kept(figure)))
            #expect(String(drawn.known).allSatisfy { "08".contains($0) })
            #expect(drawn.text.map { $0.isNumber ? "8" : $0 } == figure.text.map { $0.isNumber ? "8" : $0 })
        }
    }

    @Test func aSearchFieldWaitsOnlyForAPageThatListedNothing() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        #expect(SkeletonShapes.listed(0..<1, of: .orphans, in: made.defaults))
        SkeletonShapes.remember([[], [0]], of: Tool.orphans.rawValue, in: made.defaults)
        #expect(!SkeletonShapes.listed(0..<1, of: .orphans, in: made.defaults))
        #expect(SkeletonShapes.listed(0..<2, of: .orphans, in: made.defaults))
    }

    @Test func anAppsPageTakesItsOwnShapeBeforeTheLastAppsShape() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        SkeletonShapes.remember([[1]], of: "kind.one", kind: "kind", in: made.defaults)
        SkeletonShapes.remember([[2, 2]], of: "kind.two", kind: "kind", in: made.defaults)
        #expect(SkeletonShapes.part(0, of: ["kind.one", "kind"], fresh: [], in: made.defaults).map(\.kind) == [1])
        #expect(SkeletonShapes.part(0, of: ["kind.new", "kind"], fresh: [], in: made.defaults).map(\.kind) == [2, 2])
    }

    @Test func onlyTheAppsShownMostRecentlyKeepAShapeOfTheirOwn() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        for app in 0...SkeletonShapes.appsKept {
            SkeletonShapes.remember([[app]], of: "kind.\(app)", kind: "kind", in: made.defaults)
        }
        let last = SkeletonShapes.appsKept
        #expect(SkeletonShapes.part(0, of: ["kind.0", "kind"], fresh: [], in: made.defaults).map(\.kind) == [last])
        #expect(SkeletonShapes.part(0, of: ["kind.1", "kind"], fresh: [], in: made.defaults).map(\.kind) == [1])
    }

    @Test func anAppsPageIsNamedByAFingerprintAlone() {
        let page = SkeletonShapes.page("appPage", ofApp: "org.example.writer")
        #expect(!page.contains("example"))
        #expect(page == SkeletonShapes.page("appPage", ofApp: "org.example.writer"))
        #expect(page != SkeletonShapes.page("appPage", ofApp: "org.example.reader"))
    }

    @Test func theSkeletonShownMovesOntoTheOneInThePage() {
        let placement = SkeletonPlacement()
        placement.place(inThePage: CGRect(x: 0, y: 300, width: 400, height: 30), pixel: 0.5)
        placement.place(shown: CGRect(x: 0, y: 180, width: 400, height: 30), pixel: 0.5)
        #expect(placement.top == 120)
        #expect(!placement.isPlaced)
        placement.place(shown: CGRect(x: 0, y: 300, width: 400, height: 30), pixel: 0.5)
        #expect(placement.top == 120)
        #expect(placement.isPlaced)
    }

    @Test func theSkeletonShownMovesOnlyByWholePixels() {
        let placement = SkeletonPlacement()
        placement.place(inThePage: CGRect(x: 0, y: 236, width: 400, height: 30), pixel: 1)
        placement.place(shown: CGRect(x: 0, y: 235.5, width: 400, height: 30), pixel: 1)
        #expect(placement.top == 0)
        #expect(placement.isPlaced)
    }

    @Test func theSkeletonShownFollowsThePageAndNeverRisesAboveItsTop() {
        let placement = SkeletonPlacement()
        placement.place(inThePage: CGRect(x: 0, y: 300, width: 400, height: 30), pixel: 1)
        placement.place(shown: CGRect(x: 0, y: 200, width: 400, height: 30), pixel: 1)
        placement.place(shown: CGRect(x: 0, y: 300, width: 400, height: 30), pixel: 1)
        placement.place(inThePage: CGRect(x: 0, y: 260, width: 400, height: 30), pixel: 1)
        #expect(placement.top == 60)
        placement.place(shown: CGRect(x: 0, y: 260, width: 400, height: 30), pixel: 1)
        placement.place(inThePage: CGRect(x: 0, y: 0, width: 400, height: 30), pixel: 1)
        #expect(placement.top == 0)
    }

    @Test func theSkeletonShownLeavesThePagesScrollBarItsRoom() {
        let placement = SkeletonPlacement()
        placement.place(inThePage: CGRect(x: 0, y: 300, width: 385, height: 30), pixel: 1)
        placement.place(shown: CGRect(x: 0, y: 300, width: 400, height: 30), pixel: 1)
        #expect(placement.trailing == 15)
    }

    @Test func clicksAndVoiceOverGoThroughTheLightToThePage() {
        let light = SkeletonLightView(rootView: AnyView(Color.gray))
        light.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
        light.layoutSubtreeIfNeeded()
        #expect(light.hitTest(NSPoint(x: 50, y: 50)) == nil)
        #expect(!light.isAccessibilityElement())
        #expect(light.accessibilityChildren() == nil)
    }

    @Test func eachLineOfWordsInASkeletonIsABarOfItsCapitalsOnItsBaseline() throws {
        let words = "Read the folders and then the files in them and those inside the shared ones too"
        let text = try Rendered(of: Text(verbatim: words).font(.body), width: 160)
        let bars = try Rendered(of: SkeletonText(words).font(.body), width: 160)
        let lines = bands(in: text) { $0 < 128 }
        let darkest = (0..<bars.lines).flatMap { y in (0..<bars.columns).map { bars.gray($0, y) } }.min() ?? 255
        let barLines = bands(in: bars) { $0 < (255 + darkest) / 2 }
        #expect(lines.count > 1)
        try #require(barLines.count == lines.count)
        for (bar, line) in zip(barLines, lines) {
            let baseline = try #require(text.baseline(of: Array(0..<text.columns), in: line) { $0 < 128 })
            #expect(abs(Double(bar.upperBound) / bars.scale - baseline) <= 1 / bars.scale)
            #expect(abs(Double(bar.count) / bars.scale - Font.body.capHeight) <= 1 / bars.scale)
        }
    }

    @Test func aBarIsAsTallAsTheCapitalsOfTheFontItsWordsSetOnThemselves() throws {
        let words = Text(verbatim: "Read the folders").font(.caption).barInSkeleton(.caption)
        let bars = try Rendered(of: words.redacted(reason: .placeholder), width: 300)
        let darkest = (0..<bars.lines).flatMap { y in (0..<bars.columns).map { bars.gray($0, y) } }.min() ?? 255
        let bar = try #require(bands(in: bars) { $0 < (255 + darkest) / 2 }.first)
        #expect(abs(Double(bar.count) / bars.scale - Font.caption.capHeight) <= 1 / bars.scale)
    }

    @Test func aButtonInASkeletonIsAShapeAsWideAsTheButton() async throws {
        for words in ["Show Folders", "Turn On Full Disk Access", "Open Peel Settings"] {
            let button = Button {} label: { Text(verbatim: words) }.buttonStyle(.bordered)
            let shown = try await OwnSize.of(button)
            let shape = try await OwnSize.of(
                button.drawnInSkeleton(cornerRadius: .infinity).redacted(reason: .placeholder)
            )
            #expect(shape == shown, "\(words)")
        }
    }

    @Test func aNoticeInASkeletonTakesTheRoomOfTheNoticeItStandsFor() async throws {
        let notice = SkeletonNotice(kind: SkeletonNotice.kind(buttons: 3, isPadded: true)).frame(width: 300)
        let shown = try await OwnSize.of(notice)
        let skeleton = try await OwnSize.of(notice.redacted(reason: .placeholder))
        #expect(shown.height > 40)
        #expect(skeleton == shown)
    }

    /// The runs of rows that hold ink, from the top.
    private func bands(in rendered: Rendered, isInk: (Int) -> Bool) -> [Range<Int>] {
        var bands: [Range<Int>] = []
        var start: Int?
        for y in 0..<rendered.lines {
            let inked = (0..<rendered.columns).contains { isInk(rendered.gray($0, y)) }
            if inked, start == nil { start = y }
            if !inked, let first = start {
                bands.append(first..<y)
                start = nil
            }
        }
        if let first = start { bands.append(first..<rendered.lines) }
        return bands
    }
}
