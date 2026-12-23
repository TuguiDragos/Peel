import AppKit
import Observation
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct ScanStateTests {
    @Observable
    final class Found {
        var rows: [Int]?
    }

    /// Whether the skeleton of a scan draws anything, and whether it has its place yet.
    @Observable
    final class Standing {
        var drawsNothing = false
        var isPlaced = true
    }

    private final class Made {
        var times = 0
    }

    /// A page in a window of its own, whose scan answers once the test says what it found.
    private final class Page {
        let found = Found()
        let around = Made()
        let skeletons = Made()
        private let madeUp: MadeUpDefaults
        private let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )

        init(scan: ScanRun? = nil, named name: String? = nil) throws {
            madeUp = try MadeUpDefaults()
            window.contentView = NSHostingView(
                // In a stack, as in the columns of the window, where the identity of a view reaches what follows it.
                rootView: VStack { Column(found: found, scan: scan, around: around, skeletons: skeletons) }
                    .environment(\.skeletonPage, name)
                    .environment(HomeModel(helper: .notAsking(), defaults: madeUp.defaults))
            )
        }

        isolated deinit { madeUp.forget() }

        func views<Kind: NSView>(_ kind: Kind.Type) -> [Kind] { window.views(kind) }

        var showsItsSkeleton: Bool { !views(SkeletonLightView.self).isEmpty }
        var rowsShown: Int? { showsItsSkeleton ? nil : views(NSTableView.self).first?.numberOfRows }
    }

    private struct Column: View {
        let found: Found
        let scan: ScanRun?
        let around: Made
        let skeletons: Made

        var body: some View {
            List {
                ForEach(found.rows ?? [], id: \.self) { Text(verbatim: "Row \($0)") }
            }
            .scanState(
                found.rows == nil ? .scanning(.walk) : .content, scan: scan,
                rows: found.rows?.map { AnyHashable($0) }
            ) {
                EmptyView()
            } skeleton: {
                SkeletonList { SkeletonText("Row") }
                    .onAppear { skeletons.times += 1 }
            }
            .background {
                Color.clear.onAppear { around.times += 1 }
            }
        }
    }

    @Test(.untilItIsAHang) func whatStandsAroundAListIsMadeOnceThroughItsScan() async throws {
        let page = try Page()
        try await until("the skeleton shows", pause: .milliseconds(10)) { page.showsItsSkeleton }

        page.found.rows = [1, 2, 3]

        try await until("the list shows what was found", pause: .milliseconds(10)) { page.rowsShown == 3 }
        #expect(page.around.times == 1)
        #expect(page.skeletons.times == 1)
    }

    @Test(.untilItIsAHang) func aPageShowsNothingInTheFirstHalfSecondOfItsScan() async throws {
        let began = ContinuousClock.now
        let page = try Page()
        #expect(!page.showsItsSkeleton)
        #expect(page.rowsShown == nil)

        try await until("the skeleton shows", pause: .milliseconds(10)) { page.showsItsSkeleton }

        #expect(ContinuousClock.now - began >= .milliseconds(500))
    }

    @Test(.untilItIsAHang) func whatAScanFoundTakesThePlaceOfTheSkeletonAtOnce() async throws {
        let page = try Page()
        try await until("the skeleton shows", pause: .milliseconds(10)) { page.showsItsSkeleton }

        page.found.rows = [1, 2, 3]

        #expect(!page.showsItsSkeleton)
        #expect(page.rowsShown == 3)
    }

    @Test(.untilItIsAHang) func whatAQuickScanFoundShowsWithNoSkeletonBeforeIt() async throws {
        let page = try Page()
        #expect(!page.showsItsSkeleton)

        page.found.rows = [1, 2, 3]

        #expect(page.rowsShown == 3)
        #expect(page.skeletons.times == 0)
    }

    @Test(.untilItIsAHang) func theSkeletonStaysUntilThePageHasWhatTheScanFound() async throws {
        let scan = ScanRun()
        let page = try Page(scan: scan)
        let (answers, answer) = AsyncStream<Void>.makeStream()
        let scanning = Task { await scan.run { for await _ in answers {} } }
        try await until("the skeleton shows", pause: .milliseconds(10)) { page.showsItsSkeleton }

        answer.finish()
        _ = await scanning.value

        #expect(!scan.isRunning)
        #expect(page.showsItsSkeleton)
        page.found.rows = [1]
        #expect(!page.showsItsSkeleton)
        #expect(page.rowsShown == 1)
    }

    @Test(.untilItIsAHang) func aPageThatWaitsBeforeItsScanBeginsShowsItsSkeletonToo() async throws {
        let scan = ScanRun()
        let page = try Page(scan: scan)

        try await until("the skeleton shows", pause: .milliseconds(10)) { page.showsItsSkeleton }

        #expect(!scan.isRunning)
    }

    @Test(.untilItIsAHang) func aPageThatListedNothingTheLastTimeWaitsWithABar() async throws {
        let name = "org.example.page-\(UUID().uuidString)"
        SkeletonShapes.remember([[], []], of: name)
        let page = try Page(named: name)
        #expect(page.views(NSProgressIndicator.self).isEmpty)

        try await until("the bar shows", pause: .milliseconds(10)) { !page.views(NSProgressIndicator.self).isEmpty }

        #expect(page.skeletons.times == 0)
        page.found.rows = [1]
        #expect(page.views(NSProgressIndicator.self).isEmpty)
        #expect(page.rowsShown == 1)
    }

    private final class MessageView: NSView {}

    /// A message as wide and as tall as `size`, which a test can find.
    private struct Message: NSViewRepresentable {
        func makeNSView(context: Context) -> MessageView { MessageView() }
        func updateNSView(_ view: MessageView, context: Context) {}
    }

    /// A page that found nothing the last time, and does again.
    private struct Empty: View {
        let found: Found
        let size: CGSize

        var body: some View {
            List {}
                .scanState(found.rows == nil ? .scanning(.walk) : .message, rows: nil) {
                    Message()
                        .frame(width: size.width, height: size.height)
                } skeleton: {
                    SkeletonList { SkeletonText("Row") }
                }
        }
    }

    @Test(.untilItIsAHang, arguments: [1, 2], [300, 366, 480, 706])
    func theBarStandsOnTheMiddleOfTheMessageThatTakesItsPlace(scale: Double, width: Double) async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let name = "org.example.page-\(UUID().uuidString)"
        SkeletonShapes.remember([[], []], of: name)
        let found = Found()
        let window = ScaledWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 704), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.scale = scale
        window.contentView = NSHostingView(
            rootView: Empty(found: found, size: CGSize(width: 220, height: 160))
                .environment(\.skeletonPage, name)
                .environment(HomeModel(helper: .notAsking(), defaults: madeUp.defaults))
        )
        let place = { (view: NSView) in view.convert(view.bounds, to: nil) }
        try await until("the bar shows", pause: .milliseconds(10)) { !window.views(NSProgressIndicator.self).isEmpty }
        let bar = place(try #require(window.views(NSProgressIndicator.self).first))

        found.rows = []

        let message = place(try #require(window.views(MessageView.self).first))
        #expect(window.views(NSProgressIndicator.self).isEmpty)
        #expect(abs(bar.width - min(320, width - 32)) * scale <= 0.5)
        #expect(abs(bar.midX - message.midX) * scale <= 0.5)
        #expect(abs(bar.midY - message.midY) * scale <= 0.5)
    }

    private final class Sign {
        let state = Standing()
        private let madeUp: MadeUpDefaults
        private let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )

        private struct Shown: View {
            let state: Standing

            var body: some View {
                ScanSign(work: .walk, scan: nil, drawsNothing: state.drawsNothing, isPlaced: state.isPlaced) {
                    SkeletonLight(hasScrollBar: false) { SkeletonText("Row") }
                }
            }
        }

        init(isPlaced: Bool = true) throws {
            madeUp = try MadeUpDefaults()
            state.isPlaced = isPlaced
            window.contentView = NSHostingView(
                rootView: Shown(state: state).environment(HomeModel(helper: .notAsking(), defaults: madeUp.defaults))
            )
        }

        isolated deinit { madeUp.forget() }

        func views<Kind: NSView>(_ kind: Kind.Type) -> [Kind] { window.views(kind) }
        var opacityOfTheSkeleton: Double? { window.views(SkeletonLightView.self).first.map(window.opacity(of:)) }
    }

    @Test func theBarTakesThePlaceOfTheSkeletonAtOnce() throws {
        let sign = try Sign()
        #expect(!sign.views(SkeletonLightView.self).isEmpty)

        sign.state.drawsNothing = true

        #expect(!sign.views(NSProgressIndicator.self).isEmpty)
        #expect(sign.views(SkeletonLightView.self).isEmpty)
    }

    @Test func aSkeletonComesInOnceItStandsInItsPlace() async throws {
        let sign = try Sign(isPlaced: false), placed = try Sign()
        // By then a skeleton that began to come in before it stood in its place would be in too.
        try await until("the one that stood in its place is in", pause: .milliseconds(10)) {
            sign.opacityOfTheSkeleton == 0 && placed.opacityOfTheSkeleton == 1
        }

        sign.state.isPlaced = true

        #expect(try #require(sign.opacityOfTheSkeleton) < 1)
        try await until("the skeleton is in", pause: .milliseconds(10)) { sign.opacityOfTheSkeleton == 1 }
    }

    @Test(.untilItIsAHang) func thePageBesideAListIsBackAtOnceWhenTheRescanAnswers() async throws {
        let scan = ScanRun()
        let page = SkeletonLight(hasScrollBar: false) { Color.gray }.dimmed(whileRescanning: scan)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: page)
        let opacity = { window.views(SkeletonLightView.self).first.map(window.opacity(of:)) }
        let (answers, answer) = AsyncStream<Void>.makeStream()
        let scanning = Task { await scan.run { for await _ in answers {} } }
        try await until("the page dims", pause: .milliseconds(10)) {
            opacity().map { abs($0 - Busy.dimmed) < 0.001 } == true
        }

        answer.finish()
        _ = await scanning.value

        #expect(opacity() == 1)
    }

    @Test func aScanAskedForHereCanBeStoppedFromThePressOnAndOneOfThePageOnceItIsLong() async throws {
        let scan = ScanRun()
        let asking = Task { await scan.run { try? await Task.sleep(for: .seconds(600)) } }
        try await until("the scan runs") { scan.isRunning }

        #expect(RescanButton.offersStop(of: scan, askedHere: true, isDisabled: false))
        #expect(!RescanButton.offersStop(of: scan, askedHere: false, isDisabled: false))
        #expect(!RescanButton.offersStop(of: scan, askedHere: true, isDisabled: true))

        try await until("the scan is long") { scan.saysItRuns }
        #expect(RescanButton.offersStop(of: scan, askedHere: false, isDisabled: false))

        scan.stop()
        _ = await asking.value
        #expect(!RescanButton.offersStop(of: scan, askedHere: true, isDisabled: false))
    }
}
