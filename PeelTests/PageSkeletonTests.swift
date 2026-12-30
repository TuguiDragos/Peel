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

    @Test func noTwoRowsOfASkeletonHaveOneIdentity() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        SkeletonShapes.remember([[3, 2], [2, 2, 2], [0]], of: "org.example.page", in: made.defaults)
        let rows = (0..<3).flatMap { SkeletonShapes.part($0, of: "org.example.page", fresh: [], in: made.defaults) }
        #expect(rows.count == 6)
        #expect(Set(rows.map(\.id)).count == 6)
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

    private func row(at y: Double, width: Double = 400) -> CGRect { CGRect(x: 0, y: y, width: width, height: 30) }

    @Test(.untilItIsAHang) func theSkeletonShownMovesOntoTheOneInThePage() async throws {
        let placement = SkeletonPlacement()
        placement.place(inThePage: row(at: 300), pixel: 0.5)
        placement.place(shown: row(at: 180), pixel: 0.5)
        try await until("it moves by what is between them") { placement.top == 120 }
        #expect(!placement.isPlaced)
        placement.place(shown: row(at: 300), pixel: 0.5)
        try await until("it stands there") { placement.isPlaced }
        #expect(placement.top == 120)
    }

    @Test(.untilItIsAHang) func theSkeletonShownMovesOnlyByWholePixels() async throws {
        let placement = SkeletonPlacement()
        placement.place(inThePage: row(at: 236), pixel: 1)
        placement.place(shown: row(at: 235.5), pixel: 1)
        try await until("it stands there") { placement.isPlaced }
        #expect(placement.top == 0)
    }

    @Test(.untilItIsAHang) func theSkeletonShownFollowsThePageAndNeverRisesAboveItsTop() async throws {
        let placement = SkeletonPlacement()
        placement.place(inThePage: row(at: 300), pixel: 1)
        placement.place(shown: row(at: 200), pixel: 1)
        try await until("it moves") { placement.top == 100 }
        placement.place(shown: row(at: 300), pixel: 1)
        placement.place(inThePage: row(at: 260), pixel: 1)
        try await until("it follows the page") { placement.top == 60 }
        placement.place(shown: row(at: 260), pixel: 1)
        placement.place(inThePage: row(at: 0), pixel: 1)
        try await until("it rises to the top") { placement.top == 0 }
    }

    @Test(.untilItIsAHang) func theSkeletonShownLeavesThePagesScrollBarItsRoom() async throws {
        let placement = SkeletonPlacement()
        placement.place(inThePage: row(at: 300, width: 385), pixel: 1)
        placement.place(shown: row(at: 300), pixel: 1)
        try await until("it leaves the room") { placement.trailing == 15 }
    }

    @Test(.untilItIsAHang) func aListThatTellsItsPlaceLateDoesNotSendTheSkeletonBackAndForth() async throws {
        let placement = SkeletonPlacement()
        placement.place(inThePage: row(at: 300), pixel: 1)
        var tops = [0.0, 0.0]
        for _ in 0..<40 {
            let oneMoveBefore = tops[tops.count - 2]
            placement.place(shown: row(at: 180 + oneMoveBefore), pixel: 1)
            tops.append(placement.top)
        }
        try #require(Set(tops).count == 1, "it moved while its window was laid out: \(tops)")

        placement.place(shown: row(at: 180), pixel: 1)
        try await until("it moves once the layout is over") { placement.top == 120 }
    }

    @Test func clicksAndVoiceOverGoThroughTheLightToThePage() {
        let light = SkeletonLightView(rootView: AnyView(Color.gray))
        light.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
        light.layoutSubtreeIfNeeded()
        #expect(light.hitTest(NSPoint(x: 50, y: 50)) == nil)
        #expect(!light.isAccessibilityElement())
        #expect(light.accessibilityChildren() == nil)
    }

    @Test func theLightIsAsWideOverANarrowColumnAsOverAWidePage() throws {
        func light(over width: Double) throws -> Double {
            let view = SkeletonLightView(rootView: AnyView(Color.gray))
            view.frame = CGRect(x: 0, y: 0, width: width, height: 100)
            view.layoutSubtreeIfNeeded()
            let wave = try #require(view.layer?.mask?.sublayers?.first?.sublayers?.first as? CAGradientLayer)
            let places = try #require(wave.locations).map(\.doubleValue)
            return (places[3] - places[1]) * wave.bounds.width
        }
        #expect(try abs(light(over: 365) - light(over: 720)) < 0.5)
    }

    @Observable
    final class Column {
        var showsItsPage = false
    }

    private struct Split<Page: View>: View {
        let column: Column
        let page: Page

        var body: some View {
            NavigationSplitView {
                EmptyView()
            } detail: {
                if column.showsItsPage { page }
            }
        }
    }

    @Test(.untilItIsAHang) func theListOfASkeletonIsAsLongAsTheListOfItsPage() async throws {
        let rows = SkeletonRow.rows(Array(repeating: 0, count: 60))
        let list = SkeletonList { ForEach(rows) { SkeletonToolRow(row: $0) } }
        func table(in view: NSView?) -> NSTableView? {
            view as? NSTableView ?? view?.subviews.lazy.compactMap { table(in: $0) }.first
        }
        func length(of page: some View) async throws -> Double {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 900, height: 620), styleMask: [.titled], backing: .buffered,
                defer: true
            )
            let column = Column()
            window.contentViewController = NSHostingController(rootView: Split(column: column, page: page))
            window.setContentSize(NSSize(width: 900, height: 620))
            window.layoutIfNeeded()
            column.showsItsPage = true
            var length = 0.0
            try await until("the rows are measured", pause: .milliseconds(10)) {
                window.layoutIfNeeded()
                let before = length
                length = Double(table(in: window.contentView)?.frame.height ?? 0)
                return length > 60 * 24 + 100 && length == before
            }
            return length
        }

        #expect(try await length(of: SkeletonLight(hasScrollBar: true) { list }) == length(of: list))
    }

    /// The light of a skeleton `left` points into a window, seen or not, with no scroll bar beside it: a Mac can change
    /// how it shows scroll bars while a test runs.
    private func light(at left: Double, width: Double, in window: NSWindow, isSeen: Bool = true) -> SkeletonLightView {
        let view = SkeletonLightView(rootView: AnyView(Color.gray), isSeen: { _ in isSeen })
        view.hasScrollBar = false
        view.frame = CGRect(x: left, y: 0, width: width, height: 300)
        window.contentView?.addSubview(view)
        view.layoutSubtreeIfNeeded()
        return view
    }

    private func crossing(of view: SkeletonLightView) -> CABasicAnimation? {
        view.layer?.mask?.sublayers?.first?.sublayers?.first?.animation(forKey: "across") as? CABasicAnimation
    }

    @Test func theLightCrossesEverySkeletonAtOneSpeedOnceItIsIn() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_000, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        for width in [366.0, 713] {
            let before = CACurrentMediaTime()
            let move = try #require(crossing(of: light(at: 0, width: width, in: window)))
            let from = try #require(move.fromValue as? Double), to = try #require(move.toValue as? Double)
            #expect(abs((to - from) / move.duration - SkeletonLightView.speed) < 0.001)
            #expect((before...CACurrentMediaTime()).contains(move.beginTime - SkeletonLightView.pause))
        }
    }

    @Test func theLightGoesOnFromWhereItIsWhenItsSkeletonIsLaidOutAgain() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        let view = light(at: 0, width: 400, in: window)
        let began = try #require(crossing(of: view)).beginTime

        view.setFrameSize(NSSize(width: 385, height: 300))
        view.layoutSubtreeIfNeeded()

        #expect(crossing(of: view)?.beginTime == began)
    }

    @Test func theLightEndsItsCrossingWhenItIsSeenNoLongerAndGoesOnWhenItIsSeenAgain() async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        final class Person { var sees = true }
        let person = Person()
        let view = SkeletonLightView(rootView: AnyView(Color.gray), isSeen: { _ in person.sees })
        view.hasScrollBar = false
        view.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        window.contentView?.addSubview(view)
        view.layoutSubtreeIfNeeded()
        let began = try #require(crossing(of: view))
        try await Task.sleep(for: .seconds(SkeletonLightView.pause + 0.1))

        person.sees = false
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)
        let ends = try #require(crossing(of: view))
        #expect(ends.repeatCount == 1)
        #expect(isTheSameLight(ends, as: began))

        person.sees = true
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        let again = try #require(crossing(of: view))
        #expect(again.repeatCount == .infinity)
        #expect(isTheSameLight(again, as: began))
    }

    @Test func theLightOfAPageRestsUnderASheetWhichMayHaveOneOfItsOwn() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        let view = light(at: 0, width: 400, in: window)
        #expect(crossing(of: view) != nil)

        NotificationCenter.default.post(name: NSWindow.willBeginSheetNotification, object: window)
        #expect(crossing(of: view) == nil)

        NotificationCenter.default.post(name: NSWindow.didEndSheetNotification, object: window)
        #expect(crossing(of: view)?.repeatCount == .infinity)
    }

    @Test func theLightStaysWhereItIsWhenTheWidthOfItsSkeletonChanges() async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        let view = light(at: 0, width: 200, in: window)
        let before = try #require(crossing(of: view))
        // Past its first crossing, where a new width would move a light counted from its beginning.
        try await Task.sleep(for: .seconds(SkeletonLightView.pause + before.duration + 0.05))

        view.setFrameSize(NSSize(width: 330, height: 300))
        view.layoutSubtreeIfNeeded()

        let after = try #require(crossing(of: view))
        #expect(after.duration > before.duration)
        #expect(after.beginTime > before.beginTime)
        #expect(isTheSameLight(after, as: before))
    }

    /// Whether `after` begins where a crossing of `before` did, so the light is in one place in both.
    private func isTheSameLight(_ after: CABasicAnimation, as before: CABasicAnimation) -> Bool {
        let crossings = (after.beginTime - before.beginTime) / before.duration
        return abs(crossings - crossings.rounded()) < 0.001
    }

    @Test func theLightHoldsStillWhereItIsNotSeenAndUnderReduceMotion() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        let seen = light(at: 0, width: 400, in: window)
        #expect(crossing(of: seen) != nil)

        seen.isStill = true

        #expect(crossing(of: seen) == nil)
        #expect(crossing(of: light(at: 0, width: 400, in: window, isSeen: false)) == nil)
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

    @Test func aSymbolInASkeletonIsAsWideAsItIsTall() throws {
        let symbol = Image(systemName: "doc").font(.system(size: 40)).drawnInSkeleton(as: .circle)
        let shape = try Rendered(of: symbol.redacted(reason: .placeholder), width: 100)
        let inked = (0..<shape.lines).flatMap { y in (0..<shape.columns).filter { shape.gray($0, y) < 250 } }
        let tall = try #require(bands(in: shape) { $0 < 250 }.first).count
        let wide = try #require(inked.max()) - #require(inked.min()) + 1
        #expect(abs(wide - tall) <= 1)
    }

    /// Where a heading and the row under it stand in a list.
    private final class Stands {
        var heading: CGRect?
        var row: CGRect?
        var between: Double? {
            guard let heading, let row else { return nil }
            return row.minY - heading.maxY
        }
    }

    /// Where the light is not: it brightens them as it passes, with everything else in the skeleton.
    @Test func theLinesAndTheBoxesOfAPageLookTheSameInItsSkeletonInTheDark() throws {
        func drawn(_ view: some View, inASkeleton: Bool) throws -> Rendered {
            try Rendered(
                inAWindowOf: view
                    .redacted(reason: inASkeleton ? .placeholder : [])
                    .opacity(inASkeleton ? SkeletonLightView.restInTheDark : 1)
                    .background(.black)
                    .environment(\.colorScheme, .dark),
                width: 200
            )
        }
        let rows = List {
            ForEach(0..<3, id: \.self) { _ in Color.clear.frame(height: 30) }
                .listRows()
        }
        .scrollContentBackground(.hidden)
        .frame(height: 140)
        #expect(try drawn(RowLine.divider, inASkeleton: true).looksLike(drawn(RowLine.divider, inASkeleton: false)))
        #expect(try drawn(rows, inASkeleton: true).looksLike(drawn(rows, inASkeleton: false)))

        let notice = Notice(title: Text(verbatim: "Words"), detail: nil) { EmptyView() }
        let grays = try [true, false].map { inASkeleton in
            // Inside the box, before its symbol.
            try drawn(notice, inASkeleton: inASkeleton).gray(2 * 26, 2 * 32)
        }
        #expect(grays[1] > 10 && abs(grays[0] - grays[1]) <= 1, "\(grays)")
    }

    @Test(.untilItIsAHang) func aSkeletonUnderAHeaderKeepsItsRowsAsFarFromTheirHeadingAsThePage() async throws {
        func rows(_ stands: Stands) -> some View {
            Section {
                Text(verbatim: "Row")
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { stands.row = $0 }
            } header: {
                Text(verbatim: "Heading")
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { stands.heading = $0 }
            }
        }
        func between(_ list: some View, _ stands: Stands) async throws -> Double {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
                defer: true
            )
            window.contentView = NSHostingView(rootView: list)
            try await until("the rows are laid out", pause: .milliseconds(10)) {
                window.layoutIfNeeded()
                return stands.between != nil
            }
            return try #require(stands.between)
        }
        let inThePage = Stands(), inTheSkeleton = Stands()
        let page = List {
            Text(verbatim: "Header")
            rows(inThePage)
        }
        let skeleton = SkeletonList { rows(inTheSkeleton) }
            .environment(\.skeletonBeginning, SkeletonBeginning(placement: SkeletonPlacement(), isShown: true))

        #expect(try await between(skeleton, inTheSkeleton) == between(page, inThePage))
    }

    @Test func aRowInASkeletonIsAsTallAsTheRowItStandsFor() async throws {
        func row(_ icon: RemovalRow.Icon, note: LocalizedStringResource?) async throws -> Double {
            try await OwnSize.of(
                RemovalRow(
                    url: URL(filePath: "/Library/Caches/org.example.atlas"), icon: icon, detail: note, kind: "Caches",
                    size: 4_096, selection: NothingSelected(), isSelected: false
                ).frame(width: 600)
            ).height
        }
        func inASkeleton(fileIcon: Bool, note: Bool) async throws -> Double {
            let kind = SkeletonRemovalRow.kind(fileIcon: fileIcon, note: note)
            let row = SkeletonRemovalRow(row: SkeletonRow.rows([kind])[0], isFirst: false, hasNoteColumn: true)
            return try await OwnSize.of(row.redacted(reason: .placeholder).frame(width: 600)).height
        }
        let app = RemovalRow.Icon.file(URL(filePath: "/System/Applications/Calculator.app"))

        #expect(try await inASkeleton(fileIcon: true, note: true) == row(app, note: "Caches"))
        #expect(try await inASkeleton(fileIcon: true, note: false) == row(app, note: nil))
        #expect(try await inASkeleton(fileIcon: false, note: true) == row(.symbol("folder"), note: "Caches"))
        #expect(try await inASkeleton(fileIcon: false, note: false) == row(.symbol("folder"), note: nil))
        #expect(try await row(app, note: nil) > row(.symbol("folder"), note: nil))
    }

    private final class NothingSelected: RowSelection {
        var selectedURLs: Set<URL> = []
    }

    @Test(arguments: SkeletonNotice.allCases, [300, 480, 720])
    func aNoticeInASkeletonTakesTheRoomOfTheNoticeItStandsFor(kind: SkeletonNotice, width: Double) async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let helper = HelperModel.notAsking()
        await helper.checkConnection()
        let notice = SkeletonNotices(rows: SkeletonRow.rows([kind.rawValue]))
            .frame(width: width)
            .environment(helper)
            .environment(HomeModel(helper: helper, defaults: madeUp.defaults))
        let shown = try await OwnSize.of(notice)
        let skeleton = try await OwnSize.of(notice.redacted(reason: .placeholder))
        #expect(shown.height > 30)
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
