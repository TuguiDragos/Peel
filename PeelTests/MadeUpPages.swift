import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

/// The pages of Peel over models of their own, whose scans find made-up things of every kind once a gate opens. Nothing
/// of the Mac is changed, and its apps and disks are only read.
@MainActor
final class MadeUpPages {
    nonisolated final class Gate: Sendable {
        private let waiting: AsyncStream<Void>
        private let opening: AsyncStream<Void>.Continuation

        init() {
            (waiting, opening) = AsyncStream<Void>.makeStream()
        }

        func open() { opening.finish() }
        func pass() async { for await _ in waiting {} }
    }

    private let folder: URL
    private let madeUp: MadeUpDefaults
    private let helper = HelperModel.notAsking()
    private let home: HomeModel
    private let apps: AppLibrary
    private let homebrew: HomebrewLibrary
    private let exclusions: ExclusionsStore
    private let outcome = RemovalOutcome()
    private var brews: [StandInBrew] = []
    /// What measures the models of the Space pages after the first waits at: they come once the page shows its areas.
    private var modelsGates: [Gate] = []
    private var hasShownSpace = false

    init(homebrew: HomebrewLibrary = HomebrewLibrary()) async throws {
        self.homebrew = homebrew
        folder = FileManager.default.temporaryDirectory.appending(
            path: "MadeUpPages-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        madeUp = try MadeUpDefaults()
        home = HomeModel(helper: helper, defaults: madeUp.defaults)
        exclusions = ExclusionsStore(store: ExclusionStore(url: folder.appending(path: "exclusions.json")))
        apps = Self.library(in: folder, defaults: madeUp.defaults)
        await apps.load()
        await helper.checkConnection()
        await homebrew.loadKnownCasks(for: [])
    }

    func forget() {
        madeUp.forget()
        for brew in brews { brew.goAway() }
        for gate in modelsGates { gate.open() }
        try? FileManager.default.removeItem(at: folder)
    }

    private static func library(in folder: URL, defaults: UserDefaults, gate: Gate? = nil) -> AppLibrary {
        AppLibrary(
            defaults: defaults, releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json")), home: folder,
            scanning: { choices, home in
                let found = await AppCatalog.scan(choices: choices, home: home)
                guard let gate else { return found }
                await gate.pass()
                return AppScan(
                    apps: found.apps, unreadable: [URL(filePath: "/Applications/Closed")],
                    foldersLeftOut: [AppFolders.LeftOut(folder: URL(filePath: "/Volumes/Away"), refusal: .tooBroad)]
                )
            }
        )
    }

    /// Has the next reading of the apps find one of them with an update waiting.
    private func rememberAnUpdate() {
        guard let app = apps.apps.first(where: { $0.bundleIdentifier != nil && !$0.isPeelItself }) else { return }
        let found = UpdateStatus.updateAvailable(version: "99.0")
        var memory = UpdateMemories()
        memory.keep(
            UpdateMemory(status: found, schedule: .next(after: found, following: nil), checked: .now, describing: app),
            for: app
        )
        madeUp.defaults.set(memory.data, forKey: SettingsKey.updateMemory)
    }

    struct Made {
        let view: AnyView
        /// Starts the scan of the page, where its own view does not.
        var begin = {}
        /// Whether the page has what its scan found.
        let hasAnswer: () -> Bool
    }

    func page(_ page: SkeletonMatrixTests.Page, gate: Gate) -> Made {
        let history = history(empty: page != .history, gate: page == .history ? gate : nil)
        let made = made(page, history: history, gate: gate)
        return Made(view: AnyView(inPeel(made.view, history: history)), begin: made.begin, hasAnswer: made.hasAnswer)
    }

    /// A page of apps beside a list where `row` is chosen, or none, as after a move took the chosen one.
    func pageOfApps(
        _ page: SkeletonMatrixTests.Page, history: RemovalHistoryStore, choosing row: InstalledApp.ID?
    ) -> some View {
        let open = Gate()
        open.open()
        apps.selection = row
        return inPeel(made(page, history: history, gate: open).view, history: history)
    }

    func inPeel(_ view: some View, history: RemovalHistoryStore? = nil) -> some View {
        let history = history ?? self.history(empty: true)
        let carrier = SelectionCarrier(tools: [:], apps: apps, history: history, outcome: outcome)
        return view
            .environment(history).environment(carrier).environment(outcome).environment(apps)
            .environment(helper).environment(home).environment(homebrew).environment(exclusions)
            .environment(PeelUpdater()).environment(BackgroundItemLibrary()).environment(ListColumn())
            .environment(LifetimeStats())
    }

    /// The page of one thing a list found, with the scan it rests for: none for a page that rests while Peel changes
    /// something.
    struct OneThing {
        var view: AnyView
        let scan: ScanRun?
        let hasAnswer: () -> Bool

        init(_ view: some View, scan: ScanRun?, hasAnswer: @escaping () -> Bool = { true }) {
            (self.view, self.scan, self.hasAnswer) = (AnyView(view), scan, hasAnswer)
        }
    }

    func pageOfOneThing(_ page: PageAtRestTests.Page) async throws -> OneThing {
        var made = try await oneThing(page)
        made.view = AnyView(inPeel(made.view))
        return made
    }

    private func oneThing(_ page: PageAtRestTests.Page) async throws -> OneThing {
        let open = Gate()
        open.open()
        switch page {
        case .developer:
            let library = DeveloperLibrary { _ in [] }
            var tool = DeveloperEnvironment(
                id: "tool", name: "Tool", systemImage: "hammer", appBundleIdentifiers: [],
                locations: Self.tools.prefix(4).flatMap(\.locations)
            )
            tool.cacheCommands = ["tool cache clean"]
            tool.modelCommands = ["tool list", "tool rm <model>"]
            return OneThing(DeveloperDetailView(environment: tool).environment(library), scan: library.scanRun)
        case .plugin:
            let library = PluginLibrary()
            let plugin = Plugin(
                url: Self.library("Audio/Plug-Ins/Components/Echo.component"), name: "Echo",
                bundleIdentifier: "org.example.echo", version: "1.2", category: .audioUnits,
                isInstalledForAllUsers: true, size: 4_096_000, requiresPrivileges: false, refusal: nil
            )
            return OneThing(PluginDetailView(plugin: plugin).environment(library), scan: library.scanRun)
        case .project:
            let library = ProjectLibrary(defaults: madeUp.defaults)
            let built = Array(Self.projects.artifacts.prefix(3))
            let group = ProjectGroup(project: built[0].project, name: "project0", artifacts: built)
            return OneThing(ProjectDetailView(group: group).environment(library), scan: library.scanRun)
        case .package:
            let library = PackageLibrary()
            let receipt = Self.receipts.receipts[4]
            return OneThing(PackageDetailView(receipt: receipt).environment(library), scan: library.scanRun)
        case .orphans:
            let library = OrphanLibrary(homebrew: homebrew)
            let group = Self.orphans(in: folder).groups[0]
            return OneThing(OrphanDetailView(group: group).environment(library), scan: library.scanRun)
        case .administrator:
            let library = OrphanLibrary(homebrew: homebrew)
            let items = Self.orphans(in: folder).forAnAdministrator
            return OneThing(AdministratorItemsView(items: items).environment(library), scan: library.scanRun)
        case .installers, .backups:
            let found = Self.installers(in: folder)
            let library = InstallerLibrary { _, _ in found }
            await library.refresh(installedApps: [])
            let kind = page == .backups ? InstallerItem.Kind.deviceBackup : .appInstaller
            return OneThing(InstallerDetailView(kind: kind).environment(library), scan: library.scanRun)
        case .spaceArea:
            let plan = Self.plan, area = Self.areas[0]
            let library = SpaceLibrary(makingPlans: { _, _, _ in plan })
            return OneThing(SpaceDetailView(item: area).environment(library), scan: library.scanRun) {
                library.plans[area.id] != nil
            }
        case .appPage:
            let plan = RemovalPlan(app: app("Atlas"), environment: environment, jobsKeptRunning: { _ in [] }) { [] }
            return OneThing(AppDetailView(plan: plan), scan: plan.scanRun) { plan.scan != nil && !plan.isScanning }
        case .severalApps:
            let plan = BulkRemovalPlan(apps: [app("Atlas"), app("Beacon")], environment: environment) { [] }
            return OneThing(MultipleAppsView(plan: plan), scan: plan.scanRun) { plan.bulk != nil && !plan.isScanning }
        case .homebrew:
            let library = homebrew(answeringAt: open)
            try await until("Homebrew answers") { library.packages != nil }
            let package = try #require(library.packages?.first { $0.homepage != nil })
            return OneThing(HomebrewDetailView(package: package).environment(library), scan: nil)
        case .reset:
            let environment = environment
            let plan = ResetPlan(app: app("Atlas"), announcing: { _ in }) { app, installed, exclusions in
                await AppReset.prepare(app, installedApps: installed, exclusions: exclusions, environment: environment)
            }
            return OneThing(ResetSheet(plan: plan, changedFiles: .constant(false)), scan: nil) {
                plan.reset != nil && !plan.scanRun.isRunning
            }
        }
    }

    private func made(_ page: SkeletonMatrixTests.Page, history: RemovalHistoryStore, gate: Gate) -> Made {
        switch page {
        case .applications:
            rememberAnUpdate()
            let library = Self.library(in: folder, defaults: madeUp.defaults, gate: gate)
            return Made(
                view: AnyView(AppList(searchText: "").environment(library)), begin: { Task { await library.load() } },
                hasAnswer: { !library.apps.isEmpty }
            )
        case .history:
            return Made(view: AnyView(HistoryList()), hasAnswer: { history.hasLoaded })
        case .backgroundItems:
            let items = Self.backgroundItems
            let library = BackgroundItemLibrary { _, _, _ in await gate.pass(); return items }
            return Made(view: AnyView(BackgroundItemList().environment(library)), hasAnswer: { library.items != nil })
        case .developer:
            let tools = Self.tools
            let library = DeveloperLibrary { _ in await gate.pass(); return tools }
            return Made(view: AnyView(DeveloperList().environment(library)), hasAnswer: { library.environments != nil })
        case .extensions:
            let extensions = Self.extensions
            let library = ExtensionLibrary { _ in await gate.pass(); return extensions }
            return Made(view: AnyView(ExtensionList().environment(library)), hasAnswer: { library.extensions != nil })
        case .fileSearch:
            let found = Self.foundFiles
            let library = FileSearchLibrary(run: { _, _, _ in await gate.pass(); return found })
            library.criteria.name = "report"
            return Made(view: AnyView(FileSearchList().environment(library)), hasAnswer: { library.results != nil })
        case .homebrew:
            let library = homebrew(answeringAt: gate)
            return Made(view: AnyView(HomebrewList().environment(library)), hasAnswer: { library.packages != nil })
        case .installers:
            let installers = Self.installers(in: folder)
            let library = InstallerLibrary { _, _ in await gate.pass(); return installers }
            return Made(view: AnyView(InstallerList().environment(library)), hasAnswer: { library.scan != nil })
        case .intel:
            let findings = Self.findings
            let library = IntelLibrary { _, _, _ in await gate.pass(); return findings }
            return Made(view: AnyView(IntelList().environment(library)), hasAnswer: { library.scan != nil })
        case .orphans:
            let orphans = Self.orphans(in: folder)
            let library = OrphanLibrary(homebrew: homebrew) { _, _, _, _ in
                await gate.pass()
                return (orphans, InstalledTools())
            }
            return Made(view: AnyView(OrphanList().environment(library)), hasAnswer: { library.scan != nil })
        case .packages:
            let receipts = Self.receipts
            let library = PackageLibrary { _ in await gate.pass(); return receipts }
            return Made(view: AnyView(PackageList().environment(library)), hasAnswer: { library.receipts != nil })
        case .plugins:
            let plugins = Self.plugins
            let library = PluginLibrary(scan: { _ in await gate.pass(); return plugins })
            return Made(view: AnyView(PluginList().environment(library)), hasAnswer: { library.plugins != nil })
        case .projects:
            let projects = Self.projects
            madeUp.defaults.set(["/Users/you/Developer"], forKey: "projectFolders")
            let library = ProjectLibrary(
                defaults: madeUp.defaults, markingForBackups: { _, _ in [:] }, readingBackupMarks: { _ in [:] },
                scanning: { _, _ in await gate.pass(); return projects }
            )
            return Made(view: AnyView(ProjectList().environment(library)), hasAnswer: { library.groups != nil })
        case .space:
            let areas = Self.areas, snapshots = Self.snapshots, model = Self.model, link = Self.link(in: folder)
            let later = hasShownSpace ? Gate() : nil
            hasShownSpace = true
            modelsGates += [later].compactMap(\.self)
            let grown = Dictionary(uniqueKeysWithValues: [areas[0], areas[2]].map {
                ($0.id, SpaceGrowth.Size(bytes: 0, rule: ""))
            })
            var growth = SpaceGrowth()
            growth.record(grown, at: .now.addingTimeInterval(-3 * 24 * 60 * 60))
            madeUp.defaults.set(growth.data, forKey: "space.growth")
            let library = SpaceLibrary(listingModels: { _ in true }, measuringModels: { _ in
                await later?.pass()
                return [model]
            }, scanning: { _, _ in
                await gate.pass()
                var report = SpaceReport(items: areas, needsFullDiskAccess: true)
                report.keptElsewhere = [link]
                report.sizes = grown.mapValues { _ in .init(bytes: 3_000_000_000, rule: "") }
                return report
            }, listingSnapshots: { [snapshots] }, defaults: madeUp.defaults)
            return Made(view: AnyView(SpaceList().environment(library)), hasAnswer: { library.report != nil })
        case .spaceArea:
            let plan = Self.plan, area = Self.areas[0]
            let library = SpaceLibrary(makingPlans: { _, _, _ in await gate.pass(); return plan })
            return Made(
                view: AnyView(SpaceDetailView(item: area).environment(library)),
                hasAnswer: { library.plans[area.id] != nil }
            )
        case .cloud:
            let downloads = Self.downloads
            let library = CloudLibrary(home: folder, scan: { _, _, _ in await gate.pass(); return downloads })
            return Made(view: AnyView(CloudView().environment(library)), hasAnswer: { library.files != nil })
        case .appPage:
            let plan = RemovalPlan(app: app("Atlas"), environment: environment, jobsKeptRunning: { _ in [] }) {
                await gate.pass()
                return []
            }
            return Made(view: AnyView(AppDetailView(plan: plan)), hasAnswer: { plan.scan != nil })
        case .severalApps:
            let plan = BulkRemovalPlan(apps: [app("Atlas"), app("Beacon")], environment: environment) {
                await gate.pass()
                return []
            }
            return Made(view: AnyView(MultipleAppsView(plan: plan)), hasAnswer: { plan.bulk != nil })
        case .reset:
            let environment = environment
            let plan = ResetPlan(app: app("Atlas"), announcing: { _ in }) { app, installed, exclusions in
                await gate.pass()
                return await AppReset.prepare(
                    app, installedApps: installed, exclusions: exclusions, environment: environment
                )
            }
            return Made(
                view: AnyView(ResetSheet(plan: plan, changedFiles: .constant(false))), hasAnswer: { plan.reset != nil }
            )
        }
    }

    /// The sidebar, with Home chosen.
    func sidebar() -> some View {
        ToolSidebar(tool: .constant(.home), page: .constant(nil), width: .constant(ToolSidebar.minimumWidth))
            .environment(home).environment(exclusions).environment(homebrew).environment(PeelUpdater())
            .environment(history(empty: true, gate: nil))
    }

    /// The page beside the list of `tool`, with a choice made there and nothing read.
    func pageChosenFromAnUnreadList(of tool: Tool) -> some View {
        let library = Self.library(in: folder, defaults: madeUp.defaults), space = SpaceLibrary()
        library.selection = URL(filePath: "/System/Applications/Calculator.app", directoryHint: .isDirectory)
        space.selection = Self.areas[0].id
        return ToolPage(tool: tool)
            .environment(library).environment(space).environment(OrphanLibrary(homebrew: homebrew))
            .environment(ProjectLibrary())
            .environment(InstallerLibrary()).environment(ExtensionLibrary()).environment(BackgroundItemLibrary())
            .environment(PackageLibrary()).environment(DeveloperLibrary()).environment(DuplicateLibrary())
            .environment(FileSearchLibrary()).environment(PluginLibrary()).environment(IntelLibrary())
            .environment(homebrew).environment(helper).environment(exclusions)
            .environment(history(empty: true, gate: nil))
    }

    // MARK: A Homebrew of its own

    /// Reads a made-up Homebrew whose packages wait at `gate`.
    private func homebrew(answeringAt gate: Gate) -> HomebrewLibrary {
        let opened = folder.appending(path: "opened-\(UUID().uuidString)")
        let formula = { (name: String, more: String) in
            #"{"name":"\#(name)","installed":[{"version":"1.0","installed_on_request":true}],"versions":{"stable":"2.0"},"dependencies":[],"\#(more)}"#
        }
        let formulae = [
            formula("atlas", #"outdated":true,"homepage":"https://example.org/atlas""#),
            formula("beacon", #"outdated":true,"pinned":true"#),
            formula("cinder", #"outdated":false,"deprecated":true"#),
        ] + (0..<12).map { formula("ember\($0)", #"outdated":false"#) }
        let casks = [
            #"{"token":"drift","installed":"1.0","version":"1.0","outdated":false,"artifacts":[{"app":["Drift Peel Test.app"],"target":"/Applications/Drift Peel Test.app"}]}"#,
        ] + (0..<8).map { #"{"token":"fathom\#($0)","installed":"1.0","version":"1.0","outdated":false,"artifacts":[]}"# }
        let answer = #"{"formulae":[\#(formulae.joined(separator: ","))],"casks":[\#(casks.joined(separator: ","))]}"#
        let waits = "until [ -e '\(opened.path(percentEncoded: false))' ]; do sleep 0.02; done"
        guard let brew = try? StandInBrew(info: "\(waits); echo '\(answer)'") else { return HomebrewLibrary() }
        brews.append(brew)
        return Homebrew.$standIn.withValue(brew.url) {
            let library = HomebrewLibrary(exclusions: { .none }, defaults: madeUp.defaults)
            Task { await library.refresh(includingReclaimable: true) }
            Task {
                await gate.pass()
                try? Data().write(to: opened)
            }
            return library
        }
    }

    // MARK: Two apps and what they left in a home of their own

    private var environment: SearchEnvironment {
        SearchEnvironment(homeDirectory: folder.appending(path: "home"), rootDirectory: folder.appending(path: "root"))
    }

    func app(_ name: String) -> InstalledApp {
        InstalledApp(
            url: folder.appending(path: "\(name).app", directoryHint: .isDirectory),
            bundleIdentifier: Self.identifier(of: name), name: name, teamIdentifier: nil
        )
    }

    /// Each app has a maker of its own, or the files of one could belong to the other too.
    private static func identifier(of app: String) -> String { "org.example-\(app.lowercased()).app" }

    /// Two apps, each with files that are certainly its own and some only named like it.
    func fillTheHome() throws {
        for name in ["Atlas", "Beacon"] {
            let identifier = Self.identifier(of: name)
            let certain = [
                "Application Support/\(identifier)", "Caches/\(identifier)", "Logs/\(identifier)", "WebKit/\(identifier)",
                "HTTPStorages/\(identifier)", "Saved Application State/\(identifier).savedState",
                "Preferences/\(identifier).plist", "Application Scripts/\(identifier)",
            ]
            let named = (0..<5).map { "Application Support/Example \($0)/\(name)" }
            for path in certain + named {
                let file = folder.appending(path: "home/Library/\(path)" + (path.hasSuffix(".plist") ? "" : "/file"))
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try Data(repeating: 1, count: 4_096).write(to: file)
            }
            try FileManager.default.createDirectory(
                at: app(name).url.appending(path: "Contents/MacOS"), withIntermediateDirectories: true
            )
        }
    }

    func history(empty: Bool, gate: Gate? = nil) -> RemovalHistoryStore {
        RemovalHistoryStore(
            log: RemovalLog(url: folder.appending(path: empty ? "none.json" : "removals.json")),
            refusals: RefusalLog(url: folder.appending(path: empty ? "none-refused.json" : "refusals.json")),
            knowsTheExclusions: { true },
            reading: { log in
                await gate?.pass()
                return await log.loadForgettingWhatIsBack()
            },
            defaults: madeUp.defaults
        )
    }

    /// A few removals and refusals, and a cask Homebrew deleted, in the files History reads.
    func fillHistory() async {
        let history = history(empty: false)
        for index in 0..<4 {
            var removal = RemovalInProgress()
            let item = folder.appending(path: "Trash/Item \(index)")
            let moved = TrashedItem(originalURL: folder.appending(path: "Item \(index)"), trashedURL: item, date: .now)
            let kept = TrashFailure(url: folder.appending(path: "Kept \(index)"), reason: .locked)
            await history.record(
                TrashResult(trashed: [moved], failures: index == 1 ? [kept] : []),
                part: RemovalPart(source: "Example \(index)", sourceKey: nil, tool: Tool.developer.rawValue),
                sizes: [moved.originalURL: 4_096], in: &removal
            )
            await history.finish(removal)
        }
        let deletions = HomebrewDeletionLog(
            url: HomebrewDeletionLog.url(beside: folder.appending(path: "removals.json"))
        )
        _ = await deletions.add(.uninstall, package: "drift", finished: true, output: "")
    }

    // MARK: What the scans find

    private static func library(_ path: String) -> URL { URL(filePath: "/Users/you/Library/" + path) }

    private static let crowded = [CrowdedFolder(url: library("Application Support"), entries: nil)]

    private static var backgroundItems: BackgroundItems.Scan {
        func job(
            _ label: String, _ kind: BackgroundItem.Kind, owner: String? = nil, orphan: Bool = false,
            disabled: Bool = false
        ) -> BackgroundItem {
            BackgroundItem(
                label: "org.example.\(label)", kind: kind, source: kind == .agent ? .userLibrary : .systemLibrary,
                plistURL: library("LaunchAgents/org.example.\(label).plist"), program: "/usr/local/bin/\(label)",
                runsAtLoad: true, keepsAlive: false, ownerBundleIdentifier: owner.map { "org.example.\($0)" },
                ownerName: owner, ownerURL: nil, isOrphan: orphan, state: .loaded, isDisabled: disabled
            )
        }
        var gone = job("gone", .agent)
        gone.isFileGone = true
        let agents = [
            job("sync", .agent, owner: "Tide"), job("update", .agent, disabled: true), job("left", .agent, orphan: true),
            gone,
        ]
        return BackgroundItems.Scan(
            items: agents + (0..<8).map { job("daemon\($0)", .daemon, owner: $0 == 3 ? nil : "Reef") },
            unanswered: BackgroundItems.Unanswered(lists: [.daemon])
        )
    }

    private static var tools: [DeveloperEnvironment] {
        (0..<18).map { index in
            let place = DeveloperEnvironment.Location(
                url: library("Caches/tool\(index)"), kind: .cache, size: 4_096_000, source: "https://example.com"
            )
            return DeveloperEnvironment(
                id: "tool\(index)", name: "Tool \(index)", systemImage: "hammer", appBundleIdentifiers: [],
                locations: index == 4 ? [] : [place]
            )
        }
    }

    private static var extensions: ExtensionScan {
        let elections: [AppExtension.Election] = [.on, .asItCame, .waitingForApproval, .off]
        return ExtensionScan(
            extensions: (0..<9).map { index in
                AppExtension(
                    identifier: "org.example.part\(index)", name: "Part \(index)", kind: .appExtension,
                    point: "com.apple.share-services", owner: index == 2 ? nil : "Example",
                    url: URL(filePath: "/Applications/Example.app/Contents/PlugIns/Part\(index).appex"),
                    election: elections[index % elections.count], teamIdentifier: nil, reportedState: nil
                )
            },
            unanswered: [.systemExtension]
        )
    }

    private static var foundFiles: FileSearchResults {
        var files = (0..<9).map { index in
            FoundFile(
                url: URL(filePath: "/Users/you/Documents/Report \(index).pdf"), size: 4_096_000, length: 4_096_000,
                modificationDate: .distantPast, requiresPrivileges: false
            )
        }
        files.append(FoundFile(
            url: URL(filePath: "/Library/Example/Report.pdf"), size: 4_096, length: 4_096,
            modificationDate: .distantPast, requiresPrivileges: true
        ))
        var results = FileSearchResults(files: files, isTruncated: true)
        results.leftOut = [.excluded: 2, .protected: 1, .syncs: 3]
        results.syncedBy = [.app(.syncthing, marker: URL(filePath: "/Users/you/Documents/.stfolder"))]
        results.unindexedDisks = ["Backup"]
        results.staleDisks = ["Archive"]
        results.needsFullDiskAccess = true
        return results
    }

    private static func installers(in folder: URL) -> InstallerScan {
        var scan = InstallerScan(
            items: InstallerItem.Kind.allCases.enumerated().map { index, kind in
                InstallerItem(
                    url: URL(filePath: "/Users/you/Downloads/Item \(index).dmg"), kind: kind, name: "Item \(index)",
                    size: 40_960_000, date: nil, installedApp: nil, isReadOnly: false, notes: []
                )
            },
            unreadableLocations: [library("Application Support/Example")]
        )
        scan.crowded = crowded
        scan.keptElsewhere = [link(in: folder)]
        return scan
    }

    /// A folder reached through a link, on the disk of the test.
    private static func link(in folder: URL) -> LinkedPlace {
        let link = folder.appending(path: "Linked")
        try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder.appending(path: "Elsewhere"))
        return LinkedPlace(link, home: folder)
    }

    private static var findings: IntelScan {
        let kinds = [.app] + IntelFinding.Kind.allCases
        var scan = IntelScan(findings: kinds.enumerated().map { index, kind in
            IntelFinding(
                url: URL(filePath: "/Applications/Example \(index).app"), kind: kind, name: "Example \(index)",
                owner: kind == .insideApp ? "Reef" : nil, size: 4_096_000
            )
        })
        scan.unreadable = [library("Application Support/Example")]
        return scan
    }

    private static func orphans(in folder: URL) -> OrphanScan {
        func group(_ name: String, saw app: Bool, unsure: Bool = false) -> OrphanGroup {
            var group = OrphanGroup(identifier: "org.example.\(name)", items: [OrphanItem(
                url: library("Application Support/org.example.\(name)"), kind: .applicationSupport, size: 4_096_000,
                modificationDate: nil, requiresPrivileges: false
            )])
            if app {
                group.rememberedApp = RememberedApp(
                    bundleIdentifier: "org.example.\(name)", name: name.capitalized, teamIdentifier: nil,
                    lastSeen: .distantPast, lastPath: "/Applications/\(name).app"
                )
            }
            if unsure { group.confidence = OrphanConfidence(level: .unsure, reasons: [.nothingClaimsIt]) }
            return group
        }
        let kept = OrphanItem(
            url: URL(filePath: "/Library/Example/org.example.kept"), kind: .applicationSupport, size: 4_096_000,
            modificationDate: nil, requiresPrivileges: true
        )
        return OrphanScan(
            groups: (0..<9).map { group("left\($0)", saw: $0 % 2 == 0, unsure: $0 == 3) }, unreadableLocations: [],
            keptElsewhere: [link(in: folder)], crowdedFolders: crowded,
            forAnAdministrator: [AdministratorItem(item: kept, apps: ["Tide"])],
            foldersOfThisAccountAlone: [URL(filePath: "/Users/you")]
        )
    }

    private static var receipts: PackageScan {
        PackageScan(receipts: (0..<11).map { index in
            var receipt = PackageReceipt(
                identifier: "org.example.package\(index)", version: "1.\(index)", installDate: nil,
                volume: URL(filePath: "/"),
                items: index < 3 ? [] : [PackageReceipt.Item(
                    url: URL(filePath: "/Library/Example/\(index)"), size: 4_096_000, requiresPrivileges: false
                )]
            )
            receipt.nothingLeftOnDisk = index < 3
            receipt.name = index % 4 == 0 ? "Example \(index)" : nil
            return receipt
        } + [
            // One `pkgutil` names and does not describe.
            PackageReceipt(
                identifier: "org.example.undescribed", version: nil, installDate: nil, volume: URL(filePath: "/"),
                items: [], isFileListKnown: false
            ),
        ])
    }

    private static var plugins: PluginScan {
        let categories = [.audioUnits] + Plugin.Category.allCases
        var scan = PluginScan(plugins: categories.indices.map { index in
            Plugin(
                url: library("Audio/Plug-Ins/Components/Echo \(index).component"), name: "Echo \(index)",
                bundleIdentifier: nil, version: index % 3 == 0 ? nil : "1.\(index)",
                category: categories[index], isInstalledForAllUsers: false, size: 4_096,
                requiresPrivileges: false, refusal: nil
            )
        })
        scan.unreadable = [library("Audio")]
        return scan
    }

    private static var projects: ProjectArtifacts.Scan {
        var scan = ProjectArtifacts.Scan()
        scan.artifacts = (0..<9).map { index in
            let project = URL(filePath: "/Users/you/Developer/project\(index)", directoryHint: .isDirectory)
            return ProjectArtifact(
                url: project.appending(path: "node_modules"), project: project, name: "node_modules", tool: "npm",
                size: Int64(9 - index) * 4_096_000, lastActivity: index == 3 ? nil : .distantPast,
                hasGenericName: false, isEnvironment: false
            )
        }
        scan.unreadableLocations = [URL(filePath: "/Users/you/Developer/closed")]
        scan.crowded = crowded
        scan.refusedRoots = [(URL(filePath: "/Volumes/Away/Projects"), .systemFolder)]
        return scan
    }

    private static var areas: [SpaceItem] {
        func area(_ id: String, _ category: SpaceItem.Category, _ handling: SpaceItem.Handling) -> SpaceItem {
            SpaceItem(
                id: id, category: category, urls: [library(id)], size: SizeTotal(known: 4_096_000, isComplete: true),
                handling: handling
            )
        }
        return [
            area("user-caches", .library, .trash), area("logs", .library, .trash),
            area("rust-toolchains", .development, .readOnly), area("docker", .virtualMachines, .readOnly),
            area("podcasts", .media, .readOnly), area("icloud", .cloud, .readOnly),
        ]
    }

    private static var model: DeveloperEnvironment.Location {
        DeveloperEnvironment.Location(
            url: library("Models/org.example.model"), kind: .models, size: 67_600_000, source: "https://example.org"
        )
    }

    /// More than the strip gives a line each, the last of a kind that no line names.
    private static var snapshots: DiskSnapshots {
        let kinds: [LocalSnapshot.Kind] = [.timeMachine, .timeMachine, .systemUpdate, .timeMachine, .other]
        return DiskSnapshots(volume: LocalSnapshots.volume, snapshots: kinds.enumerated().map { index, kind in
            LocalSnapshot(
                name: "org.example.snapshot\(index)", kind: kind, date: kind == .timeMachine ? .distantPast : nil,
                isPurgeable: index == 1 ? false : nil
            )
        })
    }

    private static var plan: SpaceRemoval.Plan {
        let inside = (0..<14).map { library("Caches/org.example.cache\($0)") }
        var plan = SpaceRemoval.Plan(
            removable: inside, inUse: [(library("Caches/open"), ["Reef"])], leftToDeveloper: [library("Caches/pip")],
            sizes: Dictionary(uniqueKeysWithValues: inside.map { ($0, 4_096_000) })
        )
        plan.heldBack = [inside[2]: .writtenRecently, inside[5]: .holdsDocuments]
        plan.unreadable = [library("Caches/closed")]
        plan.needsTheHelper = [inside[7]]
        plan.refused = [library("Caches/kept"): .protectedLocation]
        return plan
    }

    private static var downloads: CloudScan {
        let files = (0..<8).map { index in
            CloudFile(
                url: URL(filePath: "/org.example/Folder \(index)/Plan.pdf"), name: "Plan.pdf",
                container: "Folder \(index)", size: 2_000_000, modified: nil, isDesktopPicture: index == 5
            )
        }
        return CloudScan(
            files: files, cutShort: .ranOutOfTime, sharedDownloads: 2,
            folders: files.map {
                CloudFolder(url: $0.url.deletingLastPathComponent(), names: [$0.container], files: [$0])
            },
            unreadableFolders: ["Documents"], notRead: [URL(filePath: "/org.example/Closed")]
        )
    }
}
