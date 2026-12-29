import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Synchronization
import Testing

@MainActor
struct IntelLibraryTests {
    private let runtime = IntelFinding(
        url: URL(filePath: "/org.example/one.jdk"), kind: .javaRuntime, name: "One", owner: nil
    )

    private final class Reads {
        var count = 0
        var library: IntelLibrary?
        var wereShownAsAScan: [Bool] = []
    }

    @Test func readsAgainWithoutShowingAScan() async {
        let reads = Reads()
        let unread = URL(filePath: "/org.example/Vendor")
        let library = IntelLibrary { _, _, _ in
            reads.count += 1
            reads.wereShownAsAScan.append(reads.library?.isScanning == true)
            return IntelScan(findings: [], unreadable: reads.count > 1 ? [unread] : [])
        }
        reads.library = library

        await library.readAgain(installedApps: [], knownSizes: [:])
        #expect(reads.count == 0, "nothing is read again before the page was read once")

        await library.refresh(installedApps: [], knownSizes: [:])
        await library.readAgain(installedApps: [], knownSizes: [:])

        #expect(library.scan?.unreadable == [unread])
        #expect(reads.wereShownAsAScan == [true, false], "a read again is announced to nobody")
    }

    @Test func eachJavaRuntimeIsAskedAboutOnceAndNeverWithinTheScan() async {
        let driver = IntelFinding(url: URL(filePath: "/org.example/printer"), kind: .driver, name: "Two", owner: nil)
        let found = Mutex([runtime, driver])
        let asked = Mutex<[URL]>([])
        let library = IntelLibrary(
            read: { _, _, _ in IntelScan(findings: found.withLock { $0 }) },
            askingWhatInstalled: { url in
                asked.withLock { $0.append(url) }
                return .package("org.example.jdk")
            }
        )

        await library.refresh(installedApps: [], knownSizes: [:])
        #expect(asked.withLock { $0.isEmpty }, "Rescan turns until the scan ends, so it would wait for pkgutil")

        await library.askWhatInstalledTheRuntimes()
        await library.readAgain(installedApps: [], knownSizes: [:])
        await library.askWhatInstalledTheRuntimes()
        #expect(asked.withLock { $0 } == [runtime.url])
        #expect(library.installers == [runtime.id: .package("org.example.jdk")])

        found.withLock { $0 = [driver] }
        await library.readAgain(installedApps: [], knownSizes: [:])
        #expect(library.installers.isEmpty)
    }

    @Test func anEarlierAnswerNeverReplacesALaterOne() async throws {
        let (waiting, answering) = AsyncStream<Void>.makeStream()
        let asked = Mutex(0)
        let library = IntelLibrary(askingWhatInstalled: { _ in
            guard asked.withLock({ $0 += 1; return $0 }) == 1 else { return .package("org.example.jdk") }
            for await _ in waiting {}
            return .noPackage
        })

        let first = Task { await library.askWhatInstalled(runtime) }
        try await until("the first question is out") { asked.withLock { $0 } == 1 }
        await library.askWhatInstalled(runtime)
        answering.finish()
        await first.value

        #expect(library.installers == [runtime.id: .package("org.example.jdk")])
    }

    @Test func anAnswerAboutARuntimeThatIsGoneIsLeftOut() async throws {
        let (waiting, answering) = AsyncStream<Void>.makeStream()
        let isAsked = Mutex(false)
        let found = Mutex([runtime])
        let library = IntelLibrary(
            read: { _, _, _ in IntelScan(findings: found.withLock { $0 }) },
            askingWhatInstalled: { _ in
                isAsked.withLock { $0 = true }
                for await _ in waiting {}
                return .noPackage
            }
        )
        await library.refresh(installedApps: [], knownSizes: [:])
        let asking = Task { await library.askWhatInstalled(runtime) }
        try await until("the question is out") { isAsked.withLock { $0 } }

        found.withLock { $0 = [] }
        await library.readAgain(installedApps: [], knownSizes: [:])
        answering.finish()
        await asking.value

        #expect(library.installers.isEmpty)
    }

    @Test func aQuestionThatWasStoppedLeavesNoAnswer() async throws {
        let (waiting, answering) = AsyncStream<Void>.makeStream()
        defer { answering.finish() }
        let isAsked = Mutex(false)
        let library = IntelLibrary(askingWhatInstalled: { _ in
            isAsked.withLock { $0 = true }
            for await _ in waiting {}
            return .notKnown
        })

        let asking = Task { await library.askWhatInstalled(runtime) }
        try await until("the question is out") { isAsked.withLock { $0 } }
        asking.cancel()
        await asking.value

        #expect(library.installers.isEmpty)
    }

    @Test(.untilItIsAHang, .holdsTheSkeletonShapes) func thePageAsksWhatInstalledARuntimeItLists() async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        let library = IntelLibrary(
            read: { [runtime] _, _, _ in IntelScan(findings: [runtime]) }, askingWhatInstalled: { _ in .noPackage }
        )
        await library.refresh(installedApps: [], knownSizes: [:])
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 900), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        defer { window.contentView = nil }

        window.contentView = NSHostingView(rootView: madeUp.list(of: library, defaults: defaults))

        try await until("the page asks") { library.installers == [runtime.id: .noPackage] }
    }

    @Test(.holdsTheIconCache) func anAppInsideAnotherHasItsIconBeforeItsRowShows() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let helper = folder.appending(path: "Owner.app/Contents/Helpers/Helper.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: helper.appending(path: "Contents"), withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: folder) }
        let found = IntelFinding(url: helper, kind: .insideApp, name: "Helper", owner: "Owner")
        let library = IntelLibrary { _, _, _ in IntelScan(findings: [found]) }

        await library.refresh(installedApps: [], knownSizes: [:])

        #expect(library.findings == [found])
        #expect(IconCache.icon(for: helper) !== IconCache.anyApp, "its row shows any app's icon first")
    }
}
