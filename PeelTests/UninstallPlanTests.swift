import AppKit
@testable import Peel
@testable import PeelCore
import Synchronization
import Testing

extension NavigatorTests {
    @MainActor
    struct UninstallPlanTests {
        private nonisolated static let neither = UninstallQuestions(beforeQuitting: false, beforeMoving: false)

        /// Every case, written out: asks before moving, asks before quitting, the app is open, it has something to warn
        /// of, it goes and not only its files; then what happens to an open app, and what comes before the move.
        private nonisolated static let cases = """
            yes yes yes yes yes  asks          asks
            yes yes yes yes no   asks          asks
            yes yes yes no  yes  asks          asks
            yes yes yes no  no   asks          asks
            yes yes no  yes yes  nothingIsOpen asks
            yes yes no  yes no   nothingIsOpen asks
            yes yes no  no  yes  nothingIsOpen asks
            yes yes no  no  no   nothingIsOpen asks
            yes no  yes yes yes  quitsAtOnce   asks
            yes no  yes yes no   quitsAtOnce   asks
            yes no  yes no  yes  quitsAtOnce   asks
            yes no  yes no  no   quitsAtOnce   asks
            yes no  no  yes yes  nothingIsOpen asks
            yes no  no  yes no   nothingIsOpen asks
            yes no  no  no  yes  nothingIsOpen asks
            yes no  no  no  no   nothingIsOpen asks
            no  yes yes yes yes  asks          onlyWarns
            no  yes yes yes no   asks          movesAtOnce
            no  yes yes no  yes  asks          movesAtOnce
            no  yes yes no  no   asks          movesAtOnce
            no  yes no  yes yes  nothingIsOpen onlyWarns
            no  yes no  yes no   nothingIsOpen movesAtOnce
            no  yes no  no  yes  nothingIsOpen movesAtOnce
            no  yes no  no  no   nothingIsOpen movesAtOnce
            no  no  yes yes yes  quitsAtOnce   onlyWarns
            no  no  yes yes no   quitsAtOnce   movesAtOnce
            no  no  yes no  yes  quitsAtOnce   movesAtOnce
            no  no  yes no  no   quitsAtOnce   movesAtOnce
            no  no  no  yes yes  nothingIsOpen onlyWarns
            no  no  no  yes no   nothingIsOpen movesAtOnce
            no  no  no  no  yes  nothingIsOpen movesAtOnce
            no  no  no  no  no   nothingIsOpen movesAtOnce
            """.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }

        @Test(.untilItIsAHang, arguments: cases)
        func everyPressGoesTheWayThePersonLeftOn(_ row: [String]) async throws {
            try #require(row.count == 7 && Self.cases.count == 32)
            let questions = UninstallQuestions(beforeQuitting: row[1] == "yes", beforeMoving: row[0] == "yes")
            let isOpen = row[2] == "yes"
            let page = Page(open: isOpen ? try RunningApp() : nil)
            defer { page.leave() }
            page.hasAWarning = row[3] == "yes"
            if row[4] == "no" { page.request = RemovalRequest(urls: [Page.file], sizes: [:]) }

            page.press(asking: questions)
            if row[5] == "asks" {
                try await until("Peel asks to quit it") { page.quitting.isAsking || page.hasArrived }
                try #require(page.quitting.isAsking && page.open?.timesAskedToQuit == 0)
                page.quitting.isAsking = false
                page.quitting.quit()
            }
            try await until("the question, or the move") { page.quitting.isAsking || page.hasArrived }

            try #require(!page.quitting.isAsking, "it quits without a question")
            #expect(page.open?.timesAskedToQuit == (isOpen ? 1 : nil) && page.scans == (isOpen ? 1 : 0))
            let moves = row[6] == "movesAtOnce"
            #expect(page.moved == (moves ? [page.request] : []) && page.question.isRemoving == moves)
            #expect(page.question.isAsking == !moves && (moves || page.question.offersOptions == (row[6] == "asks")))
        }

        @Test(.untilItIsAHang, arguments: ["before the app is asked to quit", "while it quits", "while the page scans"])
        func aPageThatHasGoneMovesNothing(_ moment: String) async throws {
            let app = try RunningApp(quitsWhenAsked: moment != "while it quits")
            let page = Page(open: app)
            if moment == "before the app is asked to quit" { page.asLooking = page.leave }
            if moment == "while the page scans" { page.asScanning = { _ in page.leave() } }

            page.press(asking: Self.neither)
            switch moment {
            case "while it quits":
                try await until("the app is asked to quit") { app.timesAskedToQuit == 1 }
                page.leave()
                app.end()
                try await until("the app has quit") { app.isTerminated }
            case "while the page scans": try await until("the page scans") { page.scans == 1 }
            default: try await until("the page looks for open apps") { page.looks == 1 }
            }
            try await aLaterPressMoves()

            #expect(page.moved.isEmpty && !page.question.isRemoving && !page.quitting.isWaiting)
            #expect(app.timesAskedToQuit == (moment == "before the app is asked to quit" ? 0 : 1))
            try await until("a request from outside goes through") { Self.requestsGoThrough }
            app.end()
        }

        @Test(.untilItIsAHang) func aScanStoppedAfterTheAppQuitMovesNothing() async throws {
            let page = Page(open: try RunningApp())
            page.asScanning = { _ in page.scanRun.stop() }
            page.press(asking: Self.neither)
            try await until("the page scans") { page.scans == 1 }
            try await aLaterPressMoves()
            #expect(page.moved.isEmpty && !page.question.isRemoving)
            try await until("a request from outside goes through") { Self.requestsGoThrough }
        }

        private static var requestsGoThrough: Bool { Navigator.shared.mayApplyRequests(windowHasASheet: false) }

        /// Until the person has answered, or the move has begun, it would take the page away, and the removal with it.
        @Test(.untilItIsAHang, arguments: [true, false], [true, false])
        func aRequestFromOutsideWaitsFromThePressOn(asksToQuit: Bool, asksToMove: Bool) async throws {
            try await until("nothing holds it") { Self.requestsGoThrough }
            let page = Page(open: try RunningApp())
            var wentThrough: [String] = []
            func look(_ moment: String) {
                if Self.requestsGoThrough { wentThrough.append(moment) }
            }
            page.asLooking = { look("while the page looks for open apps") }
            page.asScanning = { _ in look("while the page scans") }
            var goesThroughAsItMoves: Bool?
            page.asMoving = { goesThroughAsItMoves = Self.requestsGoThrough }

            page.press(asking: UninstallQuestions(beforeQuitting: asksToQuit, beforeMoving: asksToMove))
            look("right after the press")
            if asksToQuit {
                try await until("Peel asks to quit the app") { page.quitting.isAsking }
                look("under the question about the app")
                page.quitting.isAsking = false
                look("between that question and the quit")
                page.quitting.quit()
            }
            try await until("the question, or the move") { page.hasArrived }

            if asksToMove {
                look("under the question about the move")
                page.question.isAsking = false
            }
            try await until("it goes through") { Self.requestsGoThrough }
            #expect(wentThrough.isEmpty)
            #expect(goesThroughAsItMoves == (asksToMove ? nil : true))
        }

        @Test(.untilItIsAHang) func aRequestFromOutsideGoesThroughOnceThePersonGivesUp() async throws {
            let app = try RunningApp(quitsWhenAsked: false), page = Page(open: app)
            defer { app.end() }
            for asksToQuit in [true, false] {
                page.press(asking: UninstallQuestions(beforeQuitting: asksToQuit, beforeMoving: true))
                try await until("the page waits") { asksToQuit ? page.quitting.isAsking : page.quitting.isWaiting }
                #expect(!Self.requestsGoThrough)

                page.quitting.isAsking = false
                page.quitting.giveUp()
                try await until("it goes through") { Self.requestsGoThrough }
                #expect(!page.hasArrived)
            }
        }

        /// Another scan of the page, asked for by something else, stops the one the press waits for.
        @Test(.untilItIsAHang) func thePressTakesWhatTheLastScanFound() async throws {
            let page = Page(open: try RunningApp())
            page.asScanning = { scan in
                guard scan < 3 else { return }
                if scan == 1 { Task { await page.scan() } }
                // Until the next scan stops this one.
                try? await Task.sleep(for: waitLimit)
            }
            page.press(asking: Self.neither)
            try await until("it moves") { !page.moved.isEmpty }
            #expect(page.scans == 3 && page.moved.first?.urls == [Page.found(by: 3)])
        }

        @Test(.untilItIsAHang) func anAppThatOpensItselfAgainIsAskedAbout() async throws {
            let page = Page(open: try RunningApp())
            page.press(asking: Self.neither)
            try await until("it moves") { page.moved.count == 1 }
            page.question.finish()

            let again = try RunningApp()
            page.open = again
            page.press(asking: Self.neither, again: true)
            try await until("Peel asks to quit it") { page.quitting.isAsking || page.moved.count > 1 }
            #expect(page.quitting.isAsking && again.timesAskedToQuit == 0)
            page.quitting.isAsking = false
            page.quitting.giveUp()

            page.press(asking: Self.neither)
            try await until("a new press quits it at once") { page.quitting.isAsking || page.moved.count > 1 }
            #expect(!page.quitting.isAsking && again.timesAskedToQuit == 1)
        }

        @Test(.untilItIsAHang) func anAppOpenedOnlyAfterThePressQuitsAsAtThePress() async throws {
            let page = Page()
            page.press(asking: Self.neither)
            try await until("it moves") { page.moved.count == 1 }
            page.question.finish()

            let app = try RunningApp()
            page.open = app
            page.press(asking: Self.neither, again: true)
            try await until("it moves") { page.quitting.isAsking || page.moved.count > 1 }
            #expect(!page.quitting.isAsking && app.timesAskedToQuit == 1)
        }

        /// Returns once a press made now has moved, by when one made before it would have too.
        private func aLaterPressMoves() async throws {
            let later = Page()
            later.press(asking: Self.neither)
            try await until("a later press moves") { !later.moved.isEmpty }
        }
    }

    private final class Page: UninstallPlan {
        static let app = URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory)
        static let file = URL(filePath: "/Users/me/Library/Preferences/org.example.app.plist")
        static func found(by scan: Int) -> URL { URL(filePath: "/Users/me/Library/Caches/found by scan \(scan)") }

        let question = RemovalQuestion()
        let scanRun = ScanRun()
        let quitting = QuitBeforeRemoving()
        var request = RemovalRequest(urls: [app], sizes: [:])
        var hasAWarning = false
        var open: RunningApp?
        var asLooking: () -> Void = {}
        var asScanning: (Int) async -> Void = { _ in }
        var asMoving: () -> Void = {}
        private(set) var looks = 0
        private(set) var scans = 0
        private(set) var moved: [RemovalRequest] = []
        var hasArrived: Bool { question.isAsking || !moved.isEmpty }

        init(open: RunningApp? = nil) {
            self.open = open
            question.isOnScreen = true
        }

        func warns(moving urls: Set<URL>) -> Bool { hasAWarning && urls.contains(Self.app) }

        func processesToQuit() async -> [NSRunningApplication] {
            looks += 1
            asLooking()
            return [open].compactMap(\.self).filter { !$0.isTerminated }
        }

        func scan() async {
            scans += 1
            let scan = scans
            guard await scanRun.run({ await self.asScanning(scan) }) != nil, scan > 1 else { return }
            request = RemovalRequest(urls: [Self.found(by: scan)], sizes: [:])
        }

        func press(asking questions: UninstallQuestions, again: Bool = false) {
            requestRemoval(quitting: quitting, again: again, asking: questions) {
                await self.scan()
            } move: { request in
                self.asMoving()
                self.moved.append(request)
            }
        }

        /// As the alerts of the page do when it goes.
        func leave() {
            question.isAsking = false
            question.isOnScreen = false
            quitting.giveUp()
        }
    }
}

/// A running app a test starts: `cat`, which ends once its input closes.
private nonisolated final class RunningApp: NSRunningApplication, @unchecked Sendable {
    private let process = Process()
    private let input = Pipe()
    private let quitsWhenAsked: Bool
    private let asked = Mutex(0)
    var timesAskedToQuit: Int { asked.withLock { $0 } }

    init(quitsWhenAsked: Bool = true) throws {
        self.quitsWhenAsked = quitsWhenAsked
        super.init()
        process.executableURL = URL(filePath: "/bin/cat")
        process.standardInput = input
        try process.run()
    }

    override var processIdentifier: pid_t { process.processIdentifier }
    override var isTerminated: Bool { !process.isRunning }
    override var bundleURL: URL? { nil }
    override var bundleIdentifier: String? { "org.example.app" }
    override var localizedName: String? { "Example" }

    override func terminate() -> Bool {
        asked.withLock { $0 += 1 }
        if quitsWhenAsked { end() }
        return true
    }

    func end() {
        try? input.fileHandleForWriting.close()
    }
}
