public import Foundation

/// An uninstall of several apps at once. Each file is listed once, and a file shared only among the chosen apps
/// can go with them, unless one of them stays (`staying(selected:)`).
public struct BulkUninstallation: Sendable {
    public struct Item: Sendable, Hashable, Identifiable {
        public let url: URL
        public let size: Int64
        public let kind: SearchLocation.Kind?
        public let requiresPrivileges: Bool
        /// The chosen apps this item belongs to, by `InstalledApp.reference`.
        public let apps: [String]
        public let match: LeftoverMatch?
        /// The apps outside the selection that also claim this item, by `InstalledApp.reference`.
        public let sharedWithOthers: [String]
        /// Other copies of a chosen app, not chosen themselves, that use this item too.
        public var otherCopies: [URL] = []
        /// An excluded app, or an item with something excluded inside. Shown, never selected, never moved.
        public var isExcluded = false
        /// An app macOS protects, or an item found for one. The app stays, so none of it is a leftover to select.
        public var isKeptByMacOS = false
        /// False when the size could not be measured, so `size` is unknown rather than zero.
        public var isMeasured = true
        /// Needs administrator rights, and the helper can't move it. Shown, never selected, never moved.
        public var isBeyondTheHelper = false
        public var whyNobodyCanMoveTheApp: HoldBack?
        /// Only an administrator can move it, and nothing else holds it back, for every chosen app it belongs to.
        public var isLeftForAnAdministrator = false
        /// How an app removed elsewhere is removed instead, for it and its files: Peel by Remove Peel, an agent by its
        /// maker's uninstaller. Shown, never selected, never moved.
        public var removedElsewhere: RemovedElsewhere?
        /// An app's bundle already in the Trash. Shown, never selected, never counted.
        public var isInTheTrash = false
        /// An app's bundle that shares most of its storage with another copy (`Uninstallation.appSharesStorage`).
        public var sharesStorage = false
        /// The package an app's bundle sits inside (`InstalledApp.enclosingPackage`). Shown, never selected, never
        /// moved.
        public var enclosingPackage: URL?
        /// True for a preference file that is no property list (`PreferenceFile.isDamaged`).
        public var holdsDamagedSettings = false
        /// What keeps it in step with the other devices, when it is held back as `inTheCloud`.
        public var syncedBy: SyncKeeper?
        /// Where it leads, when it is a symbolic link (`Leftover.leadsTo`).
        public var leadsTo: URL?
        /// True for a job's file whose job launchd has loaded from it (`Leftover.isALoadedJob`).
        public var isALoadedJob = false
        /// The folder the scan walked down from to find it (`Leftover.foundBelow`).
        public var foundBelow: URL? = nil
        public var scanIdentity: ScanIdentity? = nil
        var sharedBlocks = SharedBlocks()

        public var id: URL { url }

        public var isApplication: Bool { match == nil }
        public var isRecommended: Bool {
            guard !isExcluded, removedElsewhere == nil, !isKeptByMacOS, !isBeyondTheHelper, !isInTheTrash,
                  enclosingPackage == nil
            else {
                return false
            }
            guard let match else { return true }
            return sharedWithOthers.isEmpty && otherCopies.isEmpty && match.confidence >= .likely
                && match.heldBack == nil
        }
    }

    public let uninstallations: [Uninstallation]
    public let items: [Item]
    public let privilegedURLs: Set<URL>
    /// How many rows only the helper can move and a person could select once it can act.
    public let rowsWaitingForTheHelper: Int
    /// What `selectable(canUseHelper:)` and `total(canUseHelper:)` answer, worked out once: the items never change.
    private let selectableWithTheHelper: Set<URL>
    private let selectableWithoutTheHelper: Set<URL>
    private let totalWithTheHelper: SizeTotal
    private let totalWithoutTheHelper: SizeTotal
    private let freedTogether: [FreedTogether]

    public var apps: [InstalledApp] { uninstallations.map(\.app) }
    public var needsFullDiskAccess: Bool {
        uninstallations.contains { $0.scan.needsFullDiskAccess }
    }
    public var unreadableLocations: [SearchLocation] {
        Self.places(uninstallations.flatMap { $0.scan.unreadableLocations })
    }
    /// The folders with more folders than Peel looks through, as any of the apps' pages names them.
    public var cutShortLocations: [SearchLocation] {
        Self.places(uninstallations.flatMap { $0.scan.cutShortLocations })
    }
    /// The crowded folders the page names: those that concern any of the apps.
    public var crowdedFoldersOfTheApps: [CrowdedFolder] {
        uninstallations.flatMap(\.scan.crowdedFoldersOfTheApp).eachOnce
    }

    private static func places(_ locations: [SearchLocation]) -> [SearchLocation] {
        Array(Set(locations)).sorted { $0.url.path(percentEncoded: false) < $1.url.path(percentEncoded: false) }
    }

    public init(uninstallations: [Uninstallation]) {
        let found = Self.merge(uninstallations)
        let freedTogether = FreedTogether.among(
            (found.filter(\.isApplication) + found.filter { !$0.isApplication }).map { ($0.url, $0.sharedBlocks) },
            goingWith: uninstallations.reduce(into: [:]) { copies, uninstallation in
                copies.merge(uninstallation.scan.copiesThatGo(with: uninstallation.app)) { first, _ in first }
            }
        )
        let items = Self.ordered(found, freedTogether)
        self.uninstallations = uninstallations
        self.items = items
        self.freedTogether = freedTogether
        privilegedURLs = Set(
            items.filter {
                $0.requiresPrivileges && !$0.isExcluded && $0.removedElsewhere == nil && !$0.isBeyondTheHelper
                    && !$0.isInTheTrash
                    && $0.enclosingPackage == nil && !($0.isApplication && $0.isKeptByMacOS)
            }.map(\.url)
        )
        selectableWithTheHelper = Self.selectable(among: items, canUseHelper: true)
        selectableWithoutTheHelper = Self.selectable(among: items, canUseHelper: false)
        totalWithTheHelper = Self.total(of: items, moving: selectableWithTheHelper, freedTogether)
        totalWithoutTheHelper = Self.total(of: items, moving: selectableWithoutTheHelper, freedTogether)
        rowsWaitingForTheHelper = privilegedURLs.intersection(selectableWithTheHelper).count
    }

    public func warns(moving urls: Set<URL>) -> Bool {
        uninstallations.contains { $0.warns(moving: urls) }
    }

    @concurrent
    public static func prepare(
        _ apps: [InstalledApp],
        installedApps: [InstalledApp],
        exclusions: Exclusions = .none,
        casks: [HomebrewPackage] = [],
        receipts: Set<String> = [],
        systemExtensions: AppExtensions.SystemExtensionsAnswer = AppExtensions.askingMacOS,
        environment: SearchEnvironment = .current
    ) async -> BulkUninstallation {
        await prepare(
            apps, installedApps: installedApps, exclusions: exclusions, casks: casks, receipts: receipts,
            systemExtensions: systemExtensions, environment: environment,
            scanner: LeftoverScanner(environment: environment, exclusions: exclusions)
        )
    }

    /// Prepares every app with `scanner`, which searches `environment` with `exclusions`. The apps look through the
    /// same places against the same rivals, so what does not depend on the app is read and worked out once.
    static func prepare(
        _ apps: [InstalledApp],
        installedApps: [InstalledApp],
        exclusions: Exclusions,
        casks: [HomebrewPackage],
        receipts: Set<String>,
        systemExtensions: AppExtensions.SystemExtensionsAnswer,
        environment: SearchEnvironment,
        scanner: LeftoverScanner
    ) async -> BulkUninstallation {
        // Asked once for every app: macOS may have installed an extension for an app inside one of them.
        let installed = await systemExtensions()
        let rivals = await scanner.rivals(installedApps: installedApps)
        let answers = PackageReceipts.Answers()
        var prepared: [Uninstallation] = []
        for app in apps where !Task.isCancelled {
            prepared.append(
                await Uninstallation.prepare(
                    app,
                    installedApps: installedApps,
                    exclusions: exclusions,
                    casks: casks,
                    receipts: receipts,
                    systemExtensions: { installed },
                    environment: environment,
                    scanner: scanner,
                    rivals: rivals,
                    answers: answers
                )
            )
        }
        return BulkUninstallation(uninstallations: prepared)
    }

    /// What is selected for the user at first. Nothing of an app that would stay, as on its own page, and that
    /// includes what it shares with another chosen app: it goes on using it.
    public func suggestedSelection(canUseHelper: Bool) -> Set<URL> {
        let staying = Set(
            uninstallations.filter { $0.appStays(canUseHelper: canUseHelper) }.map(\.app.reference)
        )
        return Set(items.filter { item in
            item.isRecommended && (canUseHelper || !item.requiresPrivileges)
                && !item.apps.contains(where: staying.contains)
        }.map(\.url))
    }

    /// What a checkbox can select, by the rule of an app's own page: nothing Peel leaves alone or with something
    /// excluded inside, nothing that needs the helper while it cannot act, no app macOS keeps, that sits inside
    /// another package, or that the helper can't move, and nothing of Peel.
    public func selectable(canUseHelper: Bool) -> Set<URL> {
        canUseHelper ? selectableWithTheHelper : selectableWithoutTheHelper
    }

    private static func selectable(among items: [Item], canUseHelper: Bool) -> Set<URL> {
        Set(items.filter { item in
            !item.isExcluded && item.removedElsewhere == nil && !item.isBeyondTheHelper
                && item.whyNobodyCanMoveTheApp == nil
                && !item.isInTheTrash && item.enclosingPackage == nil
                && !(item.isApplication && item.isKeptByMacOS) && item.match?.heldBack?.cannotBeMoved != true
                && (canUseHelper || !item.requiresPrivileges)
        }.map(\.url))
    }

    /// What the page lists, each item counted once.
    public var foundSize: SizeTotal { Self.total(of: items, moving: Set(items.map(\.url)), freedTogether) }

    /// The size of each of `urls` that was measured, as they move together (`Uninstallation.sizes(moving:)`).
    public func sizes(moving urls: Set<URL>) -> [URL: Int64] { Self.sizes(of: items, moving: urls, freedTogether) }

    public func size(ofApp app: Item, movedWith urls: Set<URL>?) -> Int64 {
        guard freedTogether.contains(where: { $0.first == app.url }) else { return app.size }
        return sizes(moving: urls.map { $0.union([app.url]) } ?? Set(items.map(\.url)))[app.url] ?? 0
    }

    /// The apps among `urls` whose size leaves out most of their storage: a copy that stays holds it, or one that goes
    /// with them counts it.
    public func sharingStorage(moving urls: Set<URL>) -> Set<URL> {
        urls.intersection(items.filter { $0.sharesStorage && !freedTogether.frees($0.url, moving: urls) }.map(\.url))
    }

    private static func sizes(
        of items: [Item], moving urls: Set<URL>, _ freedTogether: [FreedTogether]
    ) -> [URL: Int64] {
        [URL: Int64](measured: items.filter { urls.contains($0.url) }.map { ($0.url, $0.isMeasured ? $0.size : nil) })
            .adding(freedTogether)
    }

    public var itemsInsideOthers: ItemsInsideOthers {
        ItemsInsideOthers(items.map(\.url))
    }

    /// The size of what a checkbox can select now, counted by the same rule as an app's own page: rows Peel leaves
    /// alone, and those waiting for the helper, are not counted. An unmeasured row is never counted as zero: it makes
    /// the total incomplete.
    public func total(canUseHelper: Bool) -> SizeTotal {
        canUseHelper ? totalWithTheHelper : totalWithoutTheHelper
    }

    private static func total(of items: [Item], moving urls: Set<URL>, _ freedTogether: [FreedTogether]) -> SizeTotal {
        RemovalRequest(urls: urls, sizes: sizes(of: items, moving: urls, freedTogether)).total
    }

    /// The files of the app `reference` names (`InstalledApp.reference`): its leftovers, and what it shares with
    /// another chosen app. Two copies of an app share these, and each has a bundle of its own.
    public func files(of reference: String) -> Set<URL> {
        Set(items.filter { !$0.isApplication && $0.apps.contains(reference) }.map(\.url))
    }

    public func files(among urls: Set<URL>) -> (withTheirApp: Int, withoutIt: Int) {
        let staying = staying(selected: urls)
        let going = Set(uninstallations.filter { urls.contains($0.app.url) }.map(\.app.reference)).subtracting(staying)
        let files = items.filter { !$0.isApplication && urls.contains($0.url) }
        let along = files.count {
            $0.apps.contains(where: going.contains) && !$0.apps.contains(where: staying.contains)
        }
        return (along, files.count - along)
    }

    /// The chosen apps that stay, by `InstalledApp.reference`: each one with a copy whose bundle is not selected. That
    /// includes an app that cannot go (`Uninstallation.appStays(canUseHelper:)`), since its bundle never is, and
    /// leaves out a copy already in the Trash, which stays nowhere.
    public func staying(selected: Set<URL>) -> Set<String> {
        Set(
            uninstallations.filter { !$0.isAppInTheTrash && !selected.contains($0.app.url) }.map(\.app.reference)
        )
    }

    /// Returns the selection in the order it is moved: the apps first, then the files. Excluded items and Peel's
    /// are left out.
    public func removalOrder(of selection: Set<URL>) -> [URL] {
        let movable = items.filter { !$0.isExcluded && $0.removedElsewhere == nil && selection.contains($0.url) }
        return movable.filter(\.isApplication).map(\.url) + movable.filter { !$0.isApplication }.map(\.url)
    }

    /// Moves `selection`, the apps first: a file follows only once every selected app it belongs to has moved, so
    /// an app that stays keeps everything of its own, what it shares with another chosen app included.
    public func move(_ selection: Set<URL>, using service: TrashService) async -> TrashResult {
        let order = removalOrder(of: selection)
        let apps = Set(items.filter(\.isApplication).map(\.url))
        let owners = Dictionary(items.map { ($0.url, $0.apps) }, uniquingKeysWith: { first, _ in first })
        let references = Dictionary(
            uninstallations.map { ($0.app.url, $0.app.reference) },
            uniquingKeysWith: { first, _ in first }
        )
        return await service.trash(
            apps: order.filter(apps.contains),
            thenFiles: { stayed in
                let kept = Set(stayed.compactMap { references[$0] })
                return order.filter { !apps.contains($0) && !(owners[$0] ?? []).contains(where: kept.contains) }
            },
            usingHelperFor: privilegedURLs,
            lettingTheirProgramsRun: Set(
                uninstallations.filter { $0.uninstallsItself?.letsItsProgramsRun == true }.map(\.app.url)
            ),
            emptiedFoldersNamed: MakersFolders.names(of: uninstallations.map(\.app)),
            refusing: TrashService.refusingWhatChangedSinceTheScan(items)
        )
    }

    /// The folders of the apps or their makers that moving all of `selection` leaves empty, which go with it.
    public func foldersLeftEmpty(by selection: Set<URL>, in environment: SearchEnvironment = .current) -> [URL] {
        MakersFolders(environment: environment, names: MakersFolders.names(of: uninstallations.map(\.app)))
            .leftEmpty(moving: Array(selection))
    }

    /// What stays for an administrator once the apps are gone, by one app's rule (`Uninstallation`), used by no app
    /// outside the selection, and only once every chosen copy of each app it belongs to is gone.
    public func leftForAnAdministrator(after result: TrashResult) -> [LeftForAnAdministrator.Record] {
        let moved = Set(result.trashed.map(\.originalURL))
        let staying = Set(
            uninstallations.filter { !$0.isAppInTheTrash && !moved.contains($0.app.url) }.map(\.app.reference)
        )
        let names = Dictionary(
            uninstallations.map { ($0.app.reference, $0.app.name) },
            uniquingKeysWith: { first, _ in first }
        )
        return items.compactMap { item in
            guard item.isLeftForAnAdministrator, let kind = item.kind, kind != .elsewhere, let match = item.match,
                  item.sharedWithOthers.isEmpty, item.otherCopies.isEmpty, !item.apps.contains(where: staying.contains)
            else { return nil }
            return LeftForAnAdministrator.Record(
                path: PathPattern.comparablePath(of: item.url),
                kind: kind,
                apps: item.apps.map { .init(reference: $0, name: names[$0] ?? $0) },
                reason: match.reason,
                confidence: match.confidence
            )
        }
    }

    /// The chosen apps that stayed while files of their own were selected, which then stayed with them.
    public func appsThatKeptTheirFiles(after result: TrashResult, selection: Set<URL>) -> [InstalledApp] {
        let failed = Set(result.failures.map(\.url))
        return apps.filter { app in
            selection.contains(app.url) && failed.contains(app.url)
                && !files(of: app.reference).isDisjoint(with: selection)
        }
    }

    /// The chosen apps `urls` belong to: an app whose bundle is among them, and an app with a file of its own among
    /// them. A file names the app by its reference, which another copy of it shares, so only a bundle names a copy.
    public func apps(owning urls: some Sequence<URL>) -> [InstalledApp] {
        let paths = Set(urls.map(PathPattern.comparablePath))
        let owners = Set(items.filter { paths.contains(PathPattern.comparablePath(of: $0.url)) }.flatMap(\.apps))
        let copied = Set(Dictionary(grouping: apps, by: \.reference).filter { $0.value.count > 1 }.keys)
        return apps.filter { app in
            paths.contains(PathPattern.comparablePath(of: app.url))
                || (owners.contains(app.reference) && !copied.contains(app.reference))
        }
    }

    static func merge(_ uninstallations: [Uninstallation]) -> [Item] {
        let chosen = Set(uninstallations.map(\.app.reference))
        let chosenBundles = Set(uninstallations.map { PathPattern.comparablePath(of: $0.app.url) })
        var byURL: [URL: Item] = [:]
        var order: [URL] = []

        func add(_ item: Item) {
            if let existing = byURL[item.url] {
                byURL[item.url] = Item(
                    url: existing.url,
                    size: max(existing.size, item.size),
                    kind: existing.kind ?? item.kind,
                    requiresPrivileges: existing.requiresPrivileges || item.requiresPrivileges,
                    apps: existing.apps + item.apps.filter { !existing.apps.contains($0) },
                    match: existing.match.flatMap { known in item.match.map(known.combined) } ?? existing.match
                        ?? item.match,
                    sharedWithOthers: existing.sharedWithOthers.filter(item.sharedWithOthers.contains),
                    otherCopies: existing.otherCopies + item.otherCopies.filter { !existing.otherCopies.contains($0) },
                    isExcluded: existing.isExcluded || item.isExcluded,
                    isKeptByMacOS: existing.isKeptByMacOS || item.isKeptByMacOS,
                    isMeasured: existing.isMeasured || item.isMeasured,
                    isBeyondTheHelper: existing.isBeyondTheHelper || item.isBeyondTheHelper,
                    whyNobodyCanMoveTheApp: existing.whyNobodyCanMoveTheApp ?? item.whyNobodyCanMoveTheApp,
                    isLeftForAnAdministrator: existing.isLeftForAnAdministrator && item.isLeftForAnAdministrator,
                    removedElsewhere: existing.removedElsewhere ?? item.removedElsewhere,
                    isInTheTrash: existing.isInTheTrash || item.isInTheTrash,
                    enclosingPackage: existing.enclosingPackage ?? item.enclosingPackage,
                    holdsDamagedSettings: existing.holdsDamagedSettings || item.holdsDamagedSettings,
                    syncedBy: existing.syncedBy ?? item.syncedBy,
                    leadsTo: existing.leadsTo ?? item.leadsTo,
                    isALoadedJob: existing.isALoadedJob || item.isALoadedJob,
                    foundBelow: existing.foundBelow == item.foundBelow ? existing.foundBelow : nil,
                    scanIdentity: existing.scanIdentity ?? item.scanIdentity,
                    sharedBlocks: existing.sharedBlocks
                )
            } else {
                byURL[item.url] = item
                order.append(item.url)
            }
        }

        for uninstallation in uninstallations {
            let reference = uninstallation.app.reference
            // A chosen app's bundle is that app's row, whatever another chosen app's scan says of it.
            for leftover in uninstallation.scan.leftovers
            where !chosenBundles.contains(PathPattern.comparablePath(of: leftover.url)) {
                add(Item(
                    url: leftover.url,
                    size: leftover.size,
                    kind: leftover.kind,
                    requiresPrivileges: leftover.requiresPrivileges,
                    apps: [reference],
                    match: leftover.match,
                    sharedWithOthers: leftover.match.sharedWith.filter { !chosen.contains($0) },
                    otherCopies: leftover.match.otherCopies.filter {
                        !chosenBundles.contains(PathPattern.comparablePath(of: $0))
                    },
                    isExcluded: leftover.match.heldBack == .holdsAnExclusion,
                    isKeptByMacOS: uninstallation.app.isSystemProtected,
                    isMeasured: leftover.isMeasured,
                    isBeyondTheHelper: leftover.match.heldBack == .beyondTheHelper,
                    isLeftForAnAdministrator: leftover.isLeftForAnAdministrator,
                    removedElsewhere: uninstallation.removedElsewhere,
                    holdsDamagedSettings: leftover.holdsDamagedSettings,
                    syncedBy: leftover.syncedBy,
                    leadsTo: leftover.leadsTo,
                    isALoadedJob: leftover.isALoadedJob,
                    foundBelow: leftover.foundBelow,
                    scanIdentity: leftover.scanIdentity,
                    sharedBlocks: leftover.sharedBlocks
                ))
            }
            add(Item(
                url: uninstallation.app.url,
                size: uninstallation.appSize,
                kind: nil,
                requiresPrivileges: uninstallation.appRequiresPrivileges,
                apps: [reference],
                match: nil,
                sharedWithOthers: [],
                isExcluded: uninstallation.isExcluded,
                isKeptByMacOS: uninstallation.app.isSystemProtected,
                isMeasured: uninstallation.isAppMeasured,
                isBeyondTheHelper: uninstallation.isAppBeyondTheHelper,
                whyNobodyCanMoveTheApp: uninstallation.whyNobodyCanMoveTheApp,
                removedElsewhere: uninstallation.removedElsewhere,
                isInTheTrash: uninstallation.isAppInTheTrash,
                sharesStorage: uninstallation.appSharesStorage,
                enclosingPackage: uninstallation.app.enclosingPackage,
                sharedBlocks: uninstallation.appSharedBlocks
            ))
        }

        return order.compactMap { byURL[$0] }
    }

    private static func ordered(_ items: [Item], _ freedTogether: [FreedTogether]) -> [Item] {
        let together = sizes(of: items, moving: Set(items.map(\.url)), freedTogether)
        let shown = { (item: Item) in item.isApplication ? together[item.url] ?? 0 : item.size }
        return items.sorted { lhs, rhs in
            if lhs.isApplication != rhs.isApplication { return rhs.isApplication }
            // What could not be measured first, as on an app's own page: it is most likely the biggest.
            if lhs.isMeasured != rhs.isMeasured { return !lhs.isMeasured }
            if shown(lhs) != shown(rhs) { return shown(lhs) > shown(rhs) }
            return lhs.url.path(percentEncoded: false) < rhs.url.path(percentEncoded: false)
        }
    }
}

extension BulkUninstallation.Item: FoundByAScan {}
