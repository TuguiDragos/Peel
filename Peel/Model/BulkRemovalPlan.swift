import AppKit
import Foundation
import Observation
import PeelCore

/// Several apps reviewed and removed in one go.
@Observable
final class BulkRemovalPlan: UninstallPlan {
    let apps: [InstalledApp]
    private(set) var bulk: BulkUninstallation?
    /// The scan this page runs, which a newer one or the Stop button ends.
    let scanRun = ScanRun()
    var isScanning: Bool { scanRun.isRunning }
    /// The question before a removal, and the removal it starts.
    let question = RemovalQuestion()
    var isRemoving: Bool { question.isRemoving }
    /// Every installed app as of the last scan, to tell a chosen app's processes from another installed app's.
    private var installedApps: [InstalledApp] = []
    var selectedURLs: Set<URL> = [] {
        didSet { staying = bulk?.staying(selected: selectedURLs) ?? [] }
    }
    private var choices = UninstallSelection()
    private let choicesByHand: ChoicesByHand
    /// Whether the helper can act, as last heard, so a scan that lands after it changed selects by what is true now.
    private var canUseHelper = false
    /// Settings > Applications > Open the page of an app with everything selected, as the last scan found it.
    private var selectsEverything = false
    /// Worked out once per scan, because the page reads each of these on every change, and its list builds every
    /// row again for each one.
    private(set) var applications: [BulkUninstallation.Item] = []
    /// The files Peel would select if their apps go, as an app's own page lists them under Recommended.
    private(set) var recommendedFiles: [BulkUninstallation.Item] = []
    /// The files nothing selects for the person, as an app's own page lists them under Review Before Removing.
    private(set) var filesToReview: [BulkUninstallation.Item] = []
    private(set) var foundSize = SizeTotal([])
    private(set) var itemsInsideOthers = ItemsInsideOthers([])
    /// The chosen apps already in the Trash, which neither go nor stay: only what they left behind can move.
    private(set) var appsInTheTrash: Set<URL> = []
    /// The chosen apps the Dock holds a tile for, read once per scan, so Rescan shows it as it is now.
    private(set) var appsInTheDock: Set<URL> = []
    /// What Peel selects for the person, worked out again whenever the helper changes.
    private(set) var suggested: Set<URL> = []
    var selectable: Set<URL> { choices.selectable }
    private var measuredSizes: [URL: Int64] = [:]
    /// The bundle identifiers of the chosen apps that stay (`BulkUninstallation.staying(selected:)`), worked out
    /// again whenever the selection changes.
    private(set) var staying: Set<String> = []

    private let systemExtensions: AppExtensions.SystemExtensionsAnswer
    private let environment: SearchEnvironment
    private let defaults: UserDefaults

    init(
        apps: [InstalledApp],
        choicesByHand: ChoicesByHand = ChoicesByHand(),
        environment: SearchEnvironment = .current,
        defaults: UserDefaults = PeelPreferences.store,
        systemExtensions: @escaping AppExtensions.SystemExtensionsAnswer = AppExtensions.askingMacOS
    ) {
        self.apps = apps
        self.choicesByHand = choicesByHand
        self.environment = environment
        self.defaults = defaults
        self.systemExtensions = systemExtensions
    }

    /// The other copies of `app` that stay installed, which share its privacy permissions.
    func otherCopies(of app: InstalledApp) -> [URL] {
        bulk?.uninstallations.first { $0.app.url == app.url }?.otherCopies ?? []
    }

    /// Whether `app` itself would stay at an uninstall (`Uninstallation.appStays(canUseHelper:)`), as on its own page.
    func appStays(_ app: InstalledApp) -> Bool {
        bulk?.uninstallations.first { $0.app.url == app.url }?.appStays(canUseHelper: canUseHelper) ?? true
    }

    var items: [BulkUninstallation.Item] { bulk?.items ?? [] }

    func appsInTheTrash(withFilesAmong urls: Set<URL>) -> [InstalledApp] {
        guard let bulk, !appsInTheTrash.isEmpty else { return [] }
        return apps.filter { appsInTheTrash.contains($0.url) && !bulk.files(of: $0.reference).isDisjoint(with: urls) }
    }

    /// What a confirmation would ask about now: the selection, with the sizes this scan measured.
    var request: RemovalRequest {
        RemovalRequest(
            urls: selectedURLs,
            sizes: [URL: Int64](measured: selectedURLs.map { ($0, measuredSizes[$0]) }),
            sharingStorage: Set(items.filter(\.sharesStorage).map(\.url))
        )
    }

    var total: SizeTotal { bulk?.total(canUseHelper: canUseHelper) ?? SizeTotal(known: 0, isComplete: true) }

    var privilegedURLs: Set<URL> { bulk?.privilegedURLs ?? [] }

    var rowsWaitingForTheHelper: Int { bulk?.rowsWaitingForTheHelper ?? 0 }

    var unreadableLocations: [SearchLocation] { bulk?.unreadableLocations ?? [] }
    var cutShortLocations: [SearchLocation] { bulk?.cutShortLocations ?? [] }
    var crowdedFolders: [CrowdedFolder] { bulk?.crowdedFoldersOfTheApps ?? [] }

    /// What the alert asks: an app's own words when one runs, as its page says them, whether it goes or only its files
    /// do, and for several, the plural when all of them go.
    static func quitTitle(running: [InstalledApp], going: Set<URL>) -> LocalizedStringResource {
        if running.count == 1, let app = running.first {
            return going.contains(app.url) ? "Quit \(app.name) before removing it." : "Quit \(app.name) before removing its files."
        }
        return running.allSatisfy { going.contains($0.url) } ? "Quit these apps before removing them." : "Quit these apps first."
    }

    /// The title of the alert about the apps `processesToQuit` last found open.
    private(set) var quitTitle: LocalizedStringResource = "Quit these apps first."

    func processesToQuit() async -> [NSRunningApplication] {
        let (apps, processes) = await toQuit()
        if !processes.isEmpty { quitTitle = Self.quitTitle(running: apps, going: selectedURLs) }
        return processes
    }

    func warns(moving urls: Set<URL>) -> Bool {
        bulk?.warns(moving: urls) == true
    }

    /// The chosen apps with anything of theirs selected that have a process to quit, and those processes, helpers
    /// included, each once: two copies of an app share their helpers. Files never move out from under a running app,
    /// so an app that stays still quits before a file of its own moves. What quits is what `RunningCopies.toQuit` says,
    /// with the jobs of all these apps left running, since the move stops them.
    private func toQuit() async -> (apps: [InstalledApp], processes: [NSRunningApplication]) {
        let running = RunningCopies.current
        let owners = owningSelected.filter { app in
            !RunningCopies.belonging(to: app, among: running, installedApps: installedApps).isEmpty
        }
        guard !owners.isEmpty else { return ([], []) }
        let jobs = await RunningCopies.keptRunningByJobs(inside: owners.map(\.url))
        var seen: Set<pid_t> = []
        var apps: [InstalledApp] = []
        var processes: [NSRunningApplication] = []
        for app in owners {
            let own = await RunningCopies.toQuit(
                beforeMoving: app, among: running, installedApps: installedApps, keptByJobs: { _ in jobs }
            )
            if !own.isEmpty { apps.append(app) }
            processes += own.filter { seen.insert($0.identifier).inserted }
                .compactMap { NSRunningApplication(processIdentifier: $0.identifier) }
        }
        return (apps, processes)
    }

    private var owningSelected: [InstalledApp] {
        let owners = Set(items.filter { selectedURLs.contains($0.url) }.flatMap(\.apps))
        return apps.filter { owners.contains($0.reference) }
    }

    /// The revision of the exclusions the last scan read, nil before the first.
    private(set) var exclusionsRevision: Int?

    func refresh(
        installedApps: [InstalledApp],
        canUseHelper: Bool,
        casks: [HomebrewPackage] = [],
        receipts: Set<String> = []
    ) async {
        self.canUseHelper = canUseHelper
        let apps = apps
        let systemExtensions = systemExtensions
        let environment = environment
        guard let (result, revision, inTheDock) = await scanRun.run({
            let revision = ExclusionsStore.shared.revision
            async let inTheDock = DockTiles().holding(apps.map(\.url))
            return (await BulkUninstallation.prepare(
                apps,
                installedApps: installedApps,
                exclusions: ExclusionsStore.shared.exclusions,
                casks: casks,
                receipts: receipts,
                systemExtensions: systemExtensions,
                environment: environment
            ), revision, await inTheDock)
        }) else { return }
        exclusionsRevision = revision
        self.installedApps = installedApps
        selectsEverything = ApplicationsSetting.selectsEverything.isOn(in: defaults)
        appsInTheDock = inTheDock
        show(result)
    }

    private func show(_ result: BulkUninstallation) {
        let isNew = bulk == nil
        bulk = result
        applications = result.items.filter(\.isApplication)
        recommendedFiles = result.items.filter { !$0.isApplication && $0.isRecommended }
        filesToReview = result.items.filter { !$0.isApplication && !$0.isRecommended }
        foundSize = result.foundSize
        itemsInsideOthers = result.itemsInsideOthers
        appsInTheTrash = Set(result.uninstallations.filter(\.isAppInTheTrash).map(\.app.url))
        measuredSizes = [URL: Int64](measured: result.items.map { ($0.url, $0.isMeasured ? $0.size : nil) })
        suggested = result.suggestedSelection(canUseHelper: canUseHelper)
        let selected = choices.update(
            selectedURLs, in: result, canUseHelper: canUseHelper, suggestingEverything: selectsEverything
        )
        selectedURLs = isNew ? choices.start(with: selected, changedBy: choicesByHand.byApp, in: result) : selected
    }

    /// Asks macOS again about the chosen apps' system extensions, which the person turns on and off in System
    /// Settings, and brings the page in line with the answer without scanning their files again.
    func followSystemExtensions() async {
        guard let apps = bulk?.uninstallations.map(\.app) else { return }
        let installed = await systemExtensions()
        var carried: [URL: CarriedSystemExtensions] = [:]
        for app in apps {
            carried[app.url] = await AppExtensions.installed(carriedBy: app) { installed }
        }
        guard let current = bulk else { return }
        var updated = current.uninstallations
        for index in updated.indices {
            if let answer = carried[updated[index].app.url] { updated[index].installedSystemExtensions = answer }
        }
        guard updated.map(\.installedSystemExtensions) != current.uninstallations.map(\.installedSystemExtensions),
              question.mayScan() else { return }
        show(BulkUninstallation(uninstallations: updated))
    }

    /// Brings the selection in line with the helper as it is now, without scanning again.
    func follow(canUseHelper: Bool) {
        self.canUseHelper = canUseHelper
        guard let bulk else { return }
        suggested = bulk.suggestedSelection(canUseHelper: canUseHelper)
        selectedURLs = choices.update(
            selectedURLs, in: bulk, canUseHelper: canUseHelper, suggestingEverything: selectsEverything
        )
    }

    /// Deselecting an app's bundle keeps the app, so its files leave the selection with it
    /// (`UninstallSelection.personChanged(from:to:in:)`).
    func select(_ selection: Set<URL>) {
        guard let bulk else { return selectedURLs = selection }
        selectedURLs = choices.personChanged(from: selectedURLs, to: selection, in: bulk)
        for (app, chosen) in choices.chosenByHand(selectedURLs, in: bulk) { choicesByHand[app] = chosen }
    }

    /// Moves what `request` asked about with `service`, whatever has been selected since.
    func move(_ request: RemovalRequest, using service: TrashService) async -> TrashResult {
        guard let bulk else { return TrashResult() }
        let result = await bulk.move(request.urls, using: service)
        choicesByHand.forget(Set(result.trashed.map(\.originalURL)))
        return result
    }

    /// Records `result` in History, what moved named by the apps it belonged to and what stayed by its own apps.
    func record(
        _ result: TrashResult,
        sizes: [URL: Int64],
        sharingStorage: Set<URL>,
        unasked: Bool = false,
        in history: RemovalHistoryStore
    ) async {
        var removal = RemovalInProgress()
        let moved = bulk?.apps(owning: result.trashed.map(\.originalURL)) ?? []
        let stayed = bulk?.apps(owning: result.failures.map(\.url)) ?? []
        var trashed = result
        trashed.failures = []
        let parts = [
            (trashed, part(naming: moved)),
            (TrashResult(failures: result.failures), part(naming: stayed)),
        ]
        for (result, part) in parts {
            await history.record(result, part: part, sizes: sizes, sharingStorage: sharingStorage, in: &removal)
        }
        let gone = Set(result.trashed.map(\.originalURL))
        await history.finish(removal, unasked: unasked ? apps.filter { gone.contains($0.url) }.map(\.name) : [])
    }

    /// Up to three app names, or a count in English that History shows in the user's language through the key.
    func part(naming named: [InstalledApp]) -> RemovalPart {
        let named = named.isEmpty ? apps : named
        let tool = Tool.applications.rawValue
        guard named.count > 3 else {
            return RemovalPart(source: named.map(\.name).joined(separator: ", "), sourceKey: nil, tool: tool)
        }
        // Written in English, not looked up: the catalog would give the language Peel runs in, and past three the
        // English is always plural.
        return RemovalPart(source: "\(named.count) apps", sourceKey: "apps.\(named.count)", tool: tool)
    }
}
