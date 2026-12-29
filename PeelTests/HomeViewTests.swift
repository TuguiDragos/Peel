import AppKit
@testable import Peel
import PeelCore
import ServiceManagement
import SwiftUI
import Testing

@MainActor
struct HomeViewTests {
    @Test func theHalvesStandWhereTheyStayFromTheFirstFrame() async throws {
        let page = try await HomePage()
        defer { page.forget() }
        let window = Self.window(showing: page.view.environment(\.titleBarHeight, 52))

        let first = try #require(Self.firstLineOfInk(in: window))
        for _ in 0..<3 { await Task.yield() }
        let settled = try #require(Self.firstLineOfInk(in: window))

        #expect(first == settled)
    }

    @Test func homeDrawsNothingUntilTheWindowsTitleBarIsKnown() async throws {
        let page = try await HomePage()
        defer { page.forget() }
        let window = Self.window(showing: page.view.environment(\.titleBarHeight, nil))

        let first = Self.firstLineOfInk(in: window)
        for _ in 0..<3 { await Task.yield() }

        #expect(first == nil)
        #expect(Self.firstLineOfInk(in: window) == nil)
    }

    @Test func theHalvesDoNotMoveWhenTheTitleBarComesWithAChangeOfState() async throws {
        let page = try await HomePage()
        defer { page.forget() }
        let bar = Bar()
        let window = Self.window(showing: BarHost(bar: bar, page: page.view))
        #expect(Self.firstLineOfInk(in: window) == nil)

        bar.height = 52
        page.home.record(appManagement: .missing, refusedApp: "Example")
        let first = Self.firstLineOfInk(in: window)
        let still = Self.firstLineOfInk(in: Self.window(showing: page.view.environment(\.titleBarHeight, 52)))

        #expect(first != nil)
        #expect(first == still, "the halves were drawn on their way from where they stand without the title bar")
    }

    /// The strip of tape is tilted, so a longer word reaches higher over the card it names.
    @Test func theRoomOverTheFirstCardGrowsWithTheWordOnItsTape() async throws {
        func measured(_ word: String) async throws -> (room: CGFloat, tape: CGSize) {
            let tape = TapeHeader(title: Text(verbatim: word), angle: HomePermissionsContent.tapeAngle)
            let room = RoomForATape(angle: HomePermissionsContent.tapeAngle) { tape }
            return (try await OwnSize.of(room).height, try await OwnSize.of(tape))
        }
        func clear(_ measured: (room: CGFloat, tape: CGSize)) -> CGFloat {
            let tilt = HomePermissionsContent.tapeAngle * .pi / 180
            return measured.room - measured.tape.width / 2 * sin(tilt) - measured.tape.height / 2 * cos(tilt)
        }
        let short = try await measured("Required"), long = try await measured("Рекомендуется")

        #expect(abs(short.room - 42) <= 1, "\(short.room) points")
        #expect(long.room > short.room + 10, "\(long.room) points")
        #expect(abs(clear(short) - clear(long)) <= 1)
    }

    @Observable final class Bar {
        var height: CGFloat?
    }

    private struct BarHost: View {
        let bar: Bar
        let page: AnyView

        var body: some View {
            page.environment(\.titleBarHeight, bar.height)
        }
    }

    /// Home with what it shows read before it is drawn, so nothing it shows changes after its first frame.
    private struct HomePage {
        let view: AnyView
        let home: HomeModel
        private let madeUp: MadeUpDefaults
        private let folder: URL

        init() async throws {
            madeUp = try MadeUpDefaults()
            folder = FileManager.default.temporaryDirectory.appending(path: "org.example.home-\(UUID().uuidString)")
            let helper = HelperModel.notAsking()
            await helper.checkConnection()
            let home = HomeModel(
                helper: helper,
                loginItem: LoginItem(read: { .notRegistered }) { _ in LoginItem.Answer(status: .notRegistered) },
                defaults: madeUp.defaults,
                readsFinderExtension: (isEnabled: { true }, runsFromAnotherCopy: { false }),
                readsModelName: { nil }
            )
            await home.refresh()
            await home.readFreeSpace()
            self.home = home
            view = AnyView(
                HomeView()
                    .environment(home)
                    .environment(helper)
                    .environment(LifetimeStats(defaults: madeUp.defaults, history: folder.appending(path: "removals.json")))
                    .environment(RemovalHistoryStore(
                        log: RemovalLog(url: folder.appending(path: "removals.json")),
                        refusals: RefusalLog(url: folder.appending(path: "refusals.json")),
                        knowsTheExclusions: { true }
                    ))
                    .environment(ExclusionsStore(store: ExclusionStore(url: folder.appending(path: "exclusions.json"))))
                    .background(.white)
            )
        }

        func forget() {
            madeUp.forget()
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// A window with the title bar Peel's window has, 52 points, never shown on a screen.
    private static func window(showing page: some View) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_087, height: 704), styleMask: [.titled], backing: .buffered,
            defer: false
        )
        window.toolbar = NSToolbar(identifier: "org.example.home")
        window.toolbarStyle = .unified
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = NSHostingView(rootView: page)
        return window
    }

    private static func firstLineOfInk(in window: NSWindow) -> Double? {
        guard let view = window.contentView, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let image = rep.cgImage else { return nil }
        let columns = image.width, lines = image.height
        var bytes = [UInt8](repeating: 255, count: columns * lines * 4)
        let line: Int? = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: columns, height: lines, bitsPerComponent: 8,
                bytesPerRow: columns * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: lines))
            return (0..<lines).first { y in
                (0..<columns).contains { x in
                    let index = (y * columns + x) * 4
                    return min(buffer[index], buffer[index + 1], buffer[index + 2]) < 200
                }
            }
        }
        return line.map { Double($0) * view.bounds.height / Double(lines) }
    }
}
