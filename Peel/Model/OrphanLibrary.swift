import Foundation
import Observation
import PeelCore

/// A page of Orphaned Files: what only an administrator can move, or a group.
enum OrphanPage: Hashable {
    case forAnAdministrator
    case group(OrphanGroup.ID)
}

@Observable
final class OrphanLibrary {
    private(set) var scan: OrphanScan?
    /// The scan this page runs, which a newer one or the Stop button ends.
    let scanRun = ScanRun()
    var isScanning: Bool { scanRun.isRunning }
    var isRemoving = false
    var selection: OrphanPage?
    /// The group This Belongs To is open for, from the list's menu or the group's page.
    var groupToGive: OrphanGroup?
    var selectedURLs: Set<URL> = []

    struct Basis: Equatable {
        let apps: AppLibrary.Listing
        let evidence: Int
    }

    /// What the scan was checked against. The page scans again when it changes.
    private(set) var scannedAgainst: Basis?
    /// The groups the person said belong to an app or a command-line tool, by identifier, or nil when that list can't
    /// be read.
    private(set) var owners: [String: OrphanOwner]?
    /// Why that list can't be read, when Peel knows.
    private(set) var whyOwnersUnreadable: FileProblem?
    /// The commands in the tool folders a group can be given to, as the last scan read them.
    private(set) var offeredCommands: [CommandLineTools.Command] = []

    typealias Found = (scan: OrphanScan, tools: InstalledTools)
    typealias Scanning = @Sendable (
        [InstalledApp], [HomebrewPackage], [String: OrphanOwner], Exclusions
    ) async -> Found
    private let scanFor: Scanning
    private let homebrew: HomebrewLibrary
    private let savedOwners: OrphanOwners

    init(
        homebrew: HomebrewLibrary, owners: OrphanOwners = OrphanOwners(),
        scanning scanFor: @escaping Scanning = OrphanLibrary.scan
    ) {
        self.homebrew = homebrew
        self.scanFor = scanFor
        savedOwners = owners
        readOwners()
    }

    /// Until Homebrew was asked about the apps, files of an installed one would be listed and then go.
    func canScan(_ library: AppLibrary) -> Bool {
        library.hasLoaded && homebrew.hasLookedForEvidence
    }

    func basis(of library: AppLibrary) -> Basis {
        Basis(apps: library.listing, evidence: homebrew.evidenceRevision)
    }

    func group(of page: OrphanPage?) -> OrphanGroup? {
        guard case .group(let id) = page else { return nil }
        return scan?.groups.first { $0.id == id }
    }

    /// Chooses the group that lists `file`, or else the one `identifier` falls in. Before a scan lists either, the
    /// scan that follows settles it.
    func chooseGroup(listing file: URL?, orOf identifier: String) {
        let group = file.flatMap { scan?.group(listing: $0) } ?? scan?.group(holding: identifier)
        selection = .group(group?.id ?? identifier)
    }

    /// What a selection that names no page of `scan` becomes: the group its identifier falls in, or nothing.
    static func settled(_ selection: OrphanPage, in scan: OrphanScan) -> OrphanPage? {
        guard case .group(let id) = selection else { return nil }
        return scan.group(holding: id).map { .group($0.id) }
    }

    /// The pages the list shows, in the order the scan found them.
    var pages: [OrphanPage] {
        guard let scan else { return [] }
        return (scan.forAnAdministrator.isEmpty ? [] : [.forAnAdministrator]) + scan.groups.map { .group($0.id) }
    }

    /// Takes out of the selection what waits for the helper while the helper can't act: its checkbox is off then, and
    /// a move would only refuse it, so it would stay selected, and counted, for every move after.
    func follow(canUseHelper: Bool) {
        let kept = Self.selection(selectedURLs, in: scan?.groups ?? [], canUseHelper: canUseHelper)
        if kept != selectedURLs { selectedURLs = kept }
    }

    static func selection(_ selected: Set<URL>, in groups: [OrphanGroup], canUseHelper: Bool) -> Set<URL> {
        guard !canUseHelper else { return selected }
        return selected.subtracting(groups.flatMap(\.items).filter { $0.isLocked(canUseHelper: false) }.map(\.url))
    }

    func selected(in group: OrphanGroup) -> [OrphanItem] {
        group.items.filter { selectedURLs.contains($0.url) }
    }

    private static func scan(
        for installedApps: [InstalledApp], casks: [HomebrewPackage], owners: [String: OrphanOwner],
        exclusions: Exclusions
    ) async -> Found {
        let remembered = await AppMemory().remember(installedApps)
        // What is currently running is better evidence than anything worked out from what is installed: a helper or an
        // agent can keep a folder that no app bundle claims.
        let running = RunningCopies.current
        // Read right before the scan, so a group given to a tool follows the tool.
        let tools = await InstalledTools.read()
        let scan = await OrphanScanner(exclusions: exclusions) { casks }.scan(
            installedApps: installedApps,
            remembered: remembered,
            running: running,
            owners: owners,
            tools: tools,
            leftForAnAdministrator: await LeftForAnAdministrator().load()
        )
        if !scan.appsOnOtherDisks.isEmpty {
            await AppMemory().remember(scan.appsOnOtherDisks)
        }
        return (scan: scan, tools: tools)
    }

    func refresh(from library: AppLibrary) async {
        // An app that could not be read is missing from the list, and its files would look orphaned, so nothing is
        // listed until every app can be read.
        let basis = basis(of: library)
        guard basis.apps.readEverything else {
            scan = nil
            selection = nil
            selectedURLs = []
            scannedAgainst = basis
            return
        }
        // Until the apps are read, no folder has an owner, so every folder would look orphaned. The callers
        // check this too; checking here keeps a new caller from getting it wrong.
        guard !library.apps.isEmpty, homebrew.hasLookedForEvidence else { return }
        let installedApps = library.apps, casks = homebrew.caskEvidence
        readOwners()
        let owners = owners ?? [:], scanFor = scanFor
        guard let found = await scanRun.run({
            await scanFor(installedApps, casks, owners, ExclusionsStore.shared.exclusions)
        }), library.readEverything else { return }
        // The owners this scan began with may have grown while it ran.
        let result = found.scan.leavingOut(given: self.owners ?? [:], installedApps: library.apps, tools: found.tools)
        offeredCommands = found.tools.offeredCommands
        keepSelection(
            in: result.groups.map { $0.selectableRows(canUseHelper: true) },
            after: scan?.groups.map { $0.selectableRows(canUseHelper: true) } ?? []
        )
        scan = result
        scannedAgainst = basis
        if let selection, !pages.contains(selection) {
            self.selection = Self.settled(selection, in: result)
        }
    }

    /// Takes `group` out of the list, as the person said it belongs to `owner`. Nothing moves, and the group stays
    /// listed when the choice could not be saved.
    func give(_ group: OrphanGroup, to owner: OrphanOwner) -> ListChange {
        let change = savedOwners.give(group.identifier, to: owner)
        readOwners()
        guard change == .saved else { return change }
        if let scan {
            self.scan = scan.without(group.id)
        }
        selectedURLs.subtract(group.items.map(\.url))
        if selection == .group(group.id) { selection = nil }
        return .saved
    }

    /// Lists `groups` again, forgetting what each was given to.
    func forget(_ groups: [String], from library: AppLibrary) async -> ListChange {
        let change = savedOwners.take(groups)
        guard change == .saved else {
            readOwners()
            return change
        }
        await refresh(from: library)
        return .saved
    }

    func startOwnersOver() async -> StartOver {
        let answer = await savedOwners.startOver()
        readOwners()
        return answer
    }

    /// Scans again too once the list can be read, since what it names was listed meanwhile.
    func readOwnersAgainIfUnread(from library: AppLibrary) async {
        guard owners == nil else { return }
        readOwners()
        if owners != nil, scan != nil { await refresh(from: library) }
    }

    private func readOwners() {
        owners = savedOwners.load()
        whyOwnersUnreadable = owners == nil ? savedOwners.whyUnreadable() : nil
    }
}

extension OrphanGroup {
    var page: CarriedSelection.Page { Tool.orphans.page(identifier) }
}

extension OrphanLibrary: CarriesSelection {
    var carriedParts: [CarriedSelection.Part] {
        Self.parts(of: scan?.groups ?? [], selecting: selectedURLs)
    }

    static func parts(of groups: [OrphanGroup], selecting selectedURLs: Set<URL>) -> [CarriedSelection.Part] {
        groups.compactMap { group in
            let selected = group.items.filter { selectedURLs.contains($0.url) }
            guard !selected.isEmpty else { return nil }
            return CarriedSelection.Part(
                page: group.page,
                title: group.title,
                source: group.title,
                sourceKey: nil,
                sizes: Dictionary(selected.map { ($0.url, $0.size) }, uniquingKeysWith: { first, _ in first })
            )
        }
    }

    func move(_ part: CarriedSelection.Part, apps: AppLibrary) async -> TrashResult? {
        guard let group = scan?.groups.first(where: { $0.page == part.page }) else { return TrashResult() }
        let exclusions = ExclusionsStore.shared.exclusions, casks = homebrew.caskEvidence
        return await OrphanRemoval.trash(
            selected(in: group).filter { part.sizes.keys.contains($0.url) },
            installedApps: apps.apps,
            remembered: await AppMemory().load(),
            tools: await InstalledTools.read(),
            scanner: OrphanScanner(exclusions: exclusions) { casks },
            using: TrashService(exclusions: exclusions),
            mayUseHelper: true
        )
    }

    func lists(_ moved: MovedItems) -> Bool {
        guard let scan else { return false }
        return scan.groups.contains { $0.items.contains { moved.touches($0.url) } }
            || scan.forAnAdministrator.contains { moved.touches($0.item.url) }
    }

    func refresh(after parts: [CarriedSelection.Part], moved: MovedItems, apps: AppLibrary) async {
        await refresh(from: apps)
    }

    func choose(_ page: CarriedSelection.Page) {
        selection = .group(page.scope)
    }
}
