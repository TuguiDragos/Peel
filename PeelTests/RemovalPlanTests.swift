import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Synchronization
import Testing

@MainActor
struct RemovalPlanTests {
    private let thisApp = InstalledApp(
        url: Bundle.main.bundleURL, bundleIdentifier: Bundle.main.bundleIdentifier, name: "Peel"
    )

    @Test func asksAnAppToQuitUnlessLaunchdKeepsItRunning() async {
        let open = RemovalPlan(app: thisApp) { _ in [] }
        let kept = RemovalPlan(app: thisApp) { _ in [getpid()] }

        #expect(await open.processesToQuit().contains(.current))
        #expect(await !kept.processesToQuit().contains(.current))
    }

    @Test func scansAgainOnceWhoRemovesTheAppChangedWhilePeelWasAway() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "RemovalPlanTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "Example.app", directoryHint: .isDirectory)
        let helper = url.appending(path: "Contents/MacOS/Helper.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: helper, withIntermediateDirectories: true)
        let app = InstalledApp(url: url, bundleIdentifier: "org.example.app", name: "Example", teamIdentifier: "ABCDE12345")
        let election = Mutex(AppExtension.Election.on)
        let madeUp = SearchEnvironment(homeDirectory: root.appending(path: "home"), rootDirectory: root)
        let plan = RemovalPlan(app: app, environment: madeUp, jobsKeptRunning: { _ in [] }) {
            [AppExtension(
                identifier: "org.example.guard", name: "Example Guard", kind: .systemExtension, point: nil, owner: nil,
                url: nil, election: election.withLock { $0 }, teamIdentifier: "ABCDE12345", reportedState: nil,
                installedFor: helper.path(percentEncoded: false)
            )]
        }
        await plan.refresh(installedApps: [app], canUseHelper: false)
        #expect(plan.removedElsewhere != nil)
        #expect(!plan.selectedURLs.contains(url))
        #expect(await !plan.whoRemovesTheAppChanged())

        election.withLock { $0 = .off }
        #expect(await plan.whoRemovesTheAppChanged())
        await plan.refresh(installedApps: [app], canUseHelper: false)

        #expect(plan.removedElsewhere == nil)
        #expect(plan.selectedURLs.contains(url))
    }

    @Test(.untilItIsAHang, .holdsTheSkeletonShapes) func theScanOfAnAppStartsWithItsPage() async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        let page = try await madeUp.pageOfOneThing(.appPage)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 706, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        defer { window.contentView = nil }

        window.contentView = NSHostingView(rootView: page.view)
        window.layoutIfNeeded()
        for _ in 0..<3 { await MainLoopPass.ends() }

        #expect(page.scan?.isRunning == true || page.hasAnswer())
    }

    @Test func theIconOfAnAppIsDrawnBeforeItsRowShows() async {
        let nowhere = URL(filePath: "/org.example", directoryHint: .isDirectory)
        let environment = SearchEnvironment(homeDirectory: nowhere, rootDirectory: nowhere)
        let apps = ["Tide", "Ebb"].map { name in
            InstalledApp(
                url: nowhere.appending(path: "\(name).app", directoryHint: .isDirectory),
                bundleIdentifier: "org.example.\(name.lowercased())", name: name
            )
        }
        let drawn = Mutex<[[URL]]>([])
        let draw: @Sendable ([URL]) async -> Void = { urls in
            try? await Task.sleep(for: .milliseconds(1))
            if !Task.isCancelled { drawn.withLock { $0.append(urls) } }
        }

        let one = RemovalPlan(app: apps[0], environment: environment, systemExtensions: { [] }, drawingIcons: draw)
        await one.refresh(installedApps: apps, canUseHelper: false)
        #expect(one.scan != nil)
        #expect(drawn.withLock { $0 } == [[apps[0].url]])

        let both = BulkRemovalPlan(apps: apps, environment: environment, systemExtensions: { [] }, drawingIcons: draw)
        await both.refresh(installedApps: apps, canUseHelper: false)
        #expect(both.bulk != nil)
        #expect(drawn.withLock { $0 }.last == apps.map(\.url))
    }

    @Test func aPageSaysWhatTheListKnewUntilItsFirstScanAsks() async {
        let app = InstalledApp(
            url: URL(filePath: "/org.example/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app", name: "Example"
        )
        let nowhere = URL(filePath: "/org.example", directoryHint: .isDirectory)
        let plan = RemovalPlan(
            app: app, removedElsewhere: .byRemovePeel,
            environment: SearchEnvironment(homeDirectory: nowhere, rootDirectory: nowhere), jobsKeptRunning: { _ in [] }
        ) { [] }
        #expect(plan.removedElsewhere == .byRemovePeel && plan.willOnlyBeRead)

        await plan.refresh(installedApps: [app], canUseHelper: false)

        #expect(plan.removedElsewhere == nil && !plan.willOnlyBeRead)
    }

    @Test func aPageOpensWithEverythingSelectedOnlyWhenThePersonAsksForIt() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "RemovalPlanTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home", directoryHint: .isDirectory)
        // A folder that is certainly of the app, and one only named like it, which Peel leaves to the person.
        for path in ["Example.app/Contents", "home/Library/Caches/org.example.app", "home/Library/Example"] {
            let folder = root.appending(path: path, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("some".utf8).write(to: folder.appending(path: "file"))
        }
        let app = InstalledApp(
            url: root.appending(path: "Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app", name: "Example"
        )
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let madeUp = SearchEnvironment(homeDirectory: home, rootDirectory: root)
        let plan = {
            RemovalPlan(app: app, environment: madeUp, defaults: made.defaults, jobsKeptRunning: { _ in [] }) { [] }
        }
        let several = {
            BulkRemovalPlan(apps: [app], environment: madeUp, defaults: made.defaults) { [] }
        }

        let (one, both) = (plan(), several())
        await one.refresh(installedApps: [app], canUseHelper: false)
        await both.refresh(installedApps: [app], canUseHelper: false)
        #expect(one.selectable.count == 3 && one.selectedURLs.count == 2)
        #expect(both.selectable.count == 3 && both.selectedURLs.count == 2)

        made.defaults.set(true, forKey: ApplicationsSetting.selectsEverything.key)
        let (oneWithAll, bothWithAll) = (plan(), several())
        await oneWithAll.refresh(installedApps: [app], canUseHelper: false)
        await bothWithAll.refresh(installedApps: [app], canUseHelper: false)
        #expect(oneWithAll.selectedURLs == oneWithAll.selectable && oneWithAll.selectable.count == 3)
        #expect(bothWithAll.selectedURLs == bothWithAll.selectable && bothWithAll.selectable.count == 3)
    }

    @Test func searchesTheHomeItIsGiven() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "RemovalPlanTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "Example.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url.appending(path: "Contents"), withIntermediateDirectories: true)
        let home = root.appending(path: "home", directoryHint: .isDirectory)
        let leftover = home.appending(path: "Library/Caches/org.example.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        try Data("cache".utf8).write(to: leftover.appending(path: "cache"))
        let app = InstalledApp(url: url, bundleIdentifier: "org.example.app", name: "Example")
        let madeUp = SearchEnvironment(homeDirectory: home, rootDirectory: root)
        let plan = RemovalPlan(app: app, environment: madeUp, jobsKeptRunning: { _ in [] }) { [] }

        await plan.refresh(installedApps: [app], canUseHelper: false)

        let found = plan.scan?.leftovers.map { PathPattern.comparablePath(of: $0.url) } ?? []
        #expect(found.contains(PathPattern.comparablePath(of: leftover)))
    }
}
