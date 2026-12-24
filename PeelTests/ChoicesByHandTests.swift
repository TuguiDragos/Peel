import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct ChoicesByHandTests {
    /// Three apps on a made-up home, each with caches of its own.
    private struct Apps {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "ChoicesByHandTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        var home: URL { root.appending(path: "home", directoryHint: .isDirectory) }
        var environment: SearchEnvironment { SearchEnvironment(homeDirectory: home, rootDirectory: root) }
        let (tide, reef, dune): (InstalledApp, InstalledApp, InstalledApp)

        init() throws {
            let applications = root.appending(path: "home/Applications", directoryHint: .isDirectory)
            let apps = ["Tide", "Reef", "Dune"].map { name in
                InstalledApp(
                    url: applications.appending(path: "\(name).app", directoryHint: .isDirectory),
                    bundleIdentifier: "org.example-\(name.lowercased()).app", name: name
                )
            }
            (tide, reef, dune) = (apps[0], apps[1], apps[2])
            for app in apps {
                for folder in [app.url.appending(path: "Contents"), caches(of: app)] {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try Data(repeating: 1, count: 4_096).write(to: folder.appending(path: "x"))
                }
            }
        }

        func caches(of app: InstalledApp) -> URL {
            home.appending(path: "Library/Caches/\(app.bundleIdentifier ?? "")", directoryHint: .isDirectory)
        }

        func page(of app: InstalledApp, _ choices: ChoicesByHand) async -> RemovalPlan {
            let plan = RemovalPlan(
                app: app, choicesByHand: choices, environment: environment, jobsKeptRunning: { _ in [] }
            ) { [] }
            await plan.refresh(installedApps: [tide, reef, dune], canUseHelper: true)
            return plan
        }

        func page(of apps: [InstalledApp], _ choices: ChoicesByHand) async -> BulkRemovalPlan {
            let plan = BulkRemovalPlan(apps: apps, choicesByHand: choices, environment: environment) { [] }
            await plan.refresh(installedApps: [tide, reef, dune], canUseHelper: true)
            return plan
        }
    }

    private static func holds(_ plan: some RowSelection, _ file: URL) -> Bool {
        plan.selectedURLs.contains { PathPattern.comparablePath(of: $0) == PathPattern.comparablePath(of: file) }
    }

    private static func row(_ file: URL, among rows: Set<URL>) throws -> URL {
        try #require(rows.first { PathPattern.comparablePath(of: $0) == PathPattern.comparablePath(of: file) })
    }

    @Test func aFileThePersonDeselectedStaysSoAsTheBatchChanges() async throws {
        let apps = try Apps()
        defer { try? FileManager.default.removeItem(at: apps.root) }
        let choices = ChoicesByHand()
        let kept = apps.caches(of: apps.tide)
        let two = await apps.page(of: [apps.tide, apps.reef], choices)
        #expect(Self.holds(two, kept))
        two.setSelected(false, for: try Self.row(kept, among: two.selectable))

        let joined = await apps.page(of: [apps.tide, apps.reef, apps.dune], choices)
        #expect(!Self.holds(joined, kept), "it came back as another app joined")
        #expect(Self.holds(joined, apps.caches(of: apps.dune)))
        let left = await apps.page(of: [apps.tide, apps.dune], choices)
        #expect(!Self.holds(left, kept), "it came back as another app left")
    }

    @Test func aFileDeselectedOnThePageOfAnAppStaysSoOnEveryPageOfIt() async throws {
        let apps = try Apps()
        defer { try? FileManager.default.removeItem(at: apps.root) }
        let choices = ChoicesByHand()
        let kept = apps.caches(of: apps.tide)
        let alone = await apps.page(of: apps.tide, choices)
        #expect(Self.holds(alone, kept))
        alone.setSelected(false, for: try Self.row(kept, among: alone.selectable))

        #expect(!Self.holds(await apps.page(of: [apps.tide, apps.reef], choices), kept), "on the page of two apps")
        #expect(!Self.holds(await apps.page(of: apps.tide, choices), kept), "on its page, made again for a new build")
        #expect(Self.holds(await apps.page(of: apps.tide, ChoicesByHand()), kept), "nothing was chosen by hand here")
    }

    @Test func choicesHoldWhileTheAppIsSelectedOrShown() async throws {
        let apps = try Apps()
        defer { try? FileManager.default.removeItem(at: apps.root) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = AppLibrary(
            defaults: made.defaults, releaseNotesStore: ReleaseNotesStore(url: apps.root.appending(path: "notes.json")),
            appFolders: AppFolders(url: apps.root.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: apps.root.appending(path: "apps.json")), home: apps.home
        )
        library.selection = apps.tide.id
        let plan = await apps.page(of: apps.tide, library.choicesByHand)
        plan.setSelected(false, for: try Self.row(apps.caches(of: apps.tide), among: plan.selectable))

        library.picked = [apps.tide.id]
        library.selection = nil
        library.picked.insert(apps.reef.id)
        library.selection = apps.dune.id
        #expect(library.choicesByHand[apps.tide.id] != nil, "it is still selected in the list")

        library.picked = []
        #expect(library.choicesByHand[apps.tide.id] == nil)
    }
}
