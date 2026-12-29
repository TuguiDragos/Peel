import Foundation
import PeelCore

/// What `peel uninstall` would do, worked out before anything moves. `--dry-run` prints this plan and a real run
/// moves it, so the two always agree.
struct UninstallPlan {
    struct Item {
        let url: URL
        /// Nil when the size isn't known, as for a folder that didn't answer in time. It is never shown as zero.
        let size: Int64?
        /// Why the item stays, or nil when it moves: the removal guard's answer for the item on disk.
        let refusal: TrashFailure.Reason?
        /// Where it leads, when it is a symbolic link (`Leftover.leadsTo`).
        var leadsTo: URL?
        /// True for a job's file whose job launchd has loaded from it (`Leftover.isALoadedJob`).
        var isALoadedJob = false
        /// The folder the scan walked down from to find it (`Leftover.foundBelow`).
        var foundBelow: URL?
        var scanIdentity: ScanIdentity?
    }

    let app: URL
    /// The bundle first, then the leftovers.
    let items: [Item]
    /// How many recommended leftovers need administrator access. The command line never asks for it, so they stay.
    /// None while the app itself stays, in the Peel app too: then its files aren't leftovers.
    let needsAdministrator: Int
    /// How many leftovers are listed but not recommended, other than those the app's own uninstaller removes, the job
    /// that runs once the app has moved needs, or only an administrator can move.
    let needsReview: Int
    /// How many leftovers stay for an administrator (`Uninstallation.leftForAnAdministrator`), none while the app
    /// itself stays.
    var leftForAnAdministrator = 0
    var letsItsProgramsRun = false
    var makersFolderNames: Set<String> = []
    var appsSharingStorage: Set<URL> = []

    var moving: [Item] { appStays == nil ? items.filter { $0.refusal == nil } : [] }
    var staying: [Item] { items.filter { $0.refusal != nil } }
    var total: SizeTotal {
        SizeTotal(movingItemsAt: Dictionary(moving.map { ($0.url, $0.size) }) { first, _ in first })
    }

    /// Why the app itself stays, or nil when it moves. When the app stays, nothing else may move: the files of an
    /// app that is still installed aren't leftovers.
    var appStays: TrashFailure.Reason? { items.first { $0.url == app }?.refusal }

    /// Worked out anew at each read, so a caller reads it once.
    var itemsInsideOthers: ItemsInsideOthers { ItemsInsideOthers(items.map(\.url)) }

    /// The same among the moving items alone: each goes with the moving item it sits inside.
    var movingInsideOthers: ItemsInsideOthers { ItemsInsideOthers(moving.map(\.url)) }

    /// Whether the plan's table has a third column: an item stays, goes with another, or is a job launchd has loaded.
    var saysMoreThanSizeAndPath: Bool {
        let moving = moving
        let goingWith = movingInsideOthers
        return moving.count < items.count || moving.contains { goingWith.holder(of: $0.url) != nil }
            || items.contains(where: \.isALoadedJob)
    }

    /// What the plan's table says of `item` beside its size and path.
    func fate(of item: Item, goingWith: ItemsInsideOthers) -> String {
        let fate = whyItStays(item).map { "stays: \($0.summary)" }
            ?? goingWith.holder(of: item.url).map { "moves with \(Output.path($0))" } ?? "moves"
        return item.isALoadedJob ? fate + ", loaded in launchd" : fate
    }

    func whyItStays(_ item: Item) -> (word: String, summary: String)? {
        if let refusal = item.refusal { return (refusal.name, refusal.summary) }
        return appStays == nil ? nil : ("app-stays", "its app stays")
    }

    /// Builds the plan with the bundle first. macOS refuses to move another developer's app without the App
    /// Management permission, and if that refusal came last, the app would stay installed with its settings already
    /// in the Trash.
    static func make(
        _ uninstallation: Uninstallation,
        keepLeftovers: Bool,
        refusal: (URL) -> TrashFailure.Reason?
    ) -> UninstallPlan {
        let app = uninstallation.app.url
        // An app already in the Trash doesn't move again, and what it left behind still can.
        let leavesTheAppOut = uninstallation.isAppInTheTrash || uninstallation.appStays(canUseHelper: false)
        let bundle: Set<URL> = leavesTheAppOut ? [] : [app]
        let selection = keepLeftovers ? bundle : uninstallation.suggestedSelection(canUseHelper: false)
        let ordered = [app] + uninstallation.removalOrder(of: selection).filter { $0 != app }
        let leftovers = Dictionary(
            uninstallation.scan.leftovers.map { ($0.url, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        let refusals = Dictionary(uniqueKeysWithValues: selection.compactMap { url in refusal(url).map { (url, $0) } })
        let moving = selection.subtracting(refusals.keys)
        let sizes = uninstallation.sizes(moving: moving)
        let items = ordered.filter(selection.contains).map { url in
            let leftover = leftovers[url]
            return Item(
                url: url, size: sizes[url] ?? uninstallation.sizes(moving: [url])[url], refusal: refusals[url],
                leadsTo: leftover?.leadsTo,
                isALoadedJob: leftover?.isALoadedJob ?? false, foundBelow: leftover?.foundBelow,
                scanIdentity: leftover?.scanIdentity
            )
        }
        let rest = keepLeftovers ? [] : uninstallation.scan.leftovers
        let appStays = uninstallation.appStays(canUseHelper: true)
            || items.contains { $0.url == app && $0.refusal != nil }
        let forAnAdministrator = appStays ? [] : Set(uninstallation.leftForAnAdministrator.map(\.url))
        return UninstallPlan(
            app: app,
            items: items,
            needsAdministrator: appStays ? 0 : rest.count(where: { $0.match.isRecommended && $0.requiresPrivileges }),
            needsReview: rest.count(where: {
                !$0.match.isRecommended && $0.match.heldBack?.needsNoReview != true
                    && !forAnAdministrator.contains($0.url)
            }),
            leftForAnAdministrator: forAnAdministrator.count,
            letsItsProgramsRun: uninstallation.uninstallsItself?.letsItsProgramsRun == true,
            makersFolderNames: uninstallation.makersFolderNames,
            appsSharingStorage: uninstallation.sharingStorage(moving: moving)
        )
    }

    /// The removal `move(using:)` goes into, with what was measured, so one cut short comes back into History named and
    /// sized as `record(_:from:)` would have written it.
    func recordedAs(_ source: String) -> RecordedRemoval {
        RecordedRemoval(
            batch: UUID(), part: RemovalPart(source: source, sourceKey: nil, tool: "applications"), sizes: sizes,
            sharingStorage: appsSharingStorage
        )
    }

    private var sizes: [URL: Int64] {
        [URL: Int64](measured: items.map { ($0.url, $0.size) })
    }

    /// Writes `result` into History, with what the removal guard refused before the move beside what the move
    /// reports, as `Cleanup` does, so `peel history --refused` and the app's Not Moved list it. False when History
    /// could not be written.
    func record(
        _ result: TrashResult,
        from source: String,
        in log: RemovalLog = RemovalLog(),
        refusals: RefusalLog = RefusalLog()
    ) async -> Bool {
        var result = result
        result.failures += staying.compactMap { item in item.refusal.map { TrashFailure(url: item.url, reason: $0) } }
        return await Removals.record(
            result,
            from: source,
            sizes: sizes,
            sharingStorage: appsSharingStorage,
            tool: "applications",
            in: log,
            refusals: refusals
        )
    }

    /// Moves the bundle to the Trash on its own, then the rest only if the bundle really moved. When the app itself
    /// stays, nothing moves. An app already in the Trash isn't in the plan, and its files move on their own.
    func move(using service: TrashService) async -> TrashResult {
        let urls = moving.map(\.url)
        let files = urls.filter { $0 != app }
        return await service.trash(
            apps: urls.filter { $0 == app },
            thenFiles: { stayed in stayed.isEmpty ? files : [] },
            usingHelperFor: [],
            lettingTheirProgramsRun: letsItsProgramsRun ? [app] : [],
            emptiedFoldersNamed: makersFolderNames,
            refusing: TrashService.refusingWhatChangedSinceTheScan(moving)
        )
    }
}

extension UninstallPlan.Item: FoundByAScan {}
