import Foundation
import Observation
import PeelCore

@Observable
final class PackageLibrary {
    private(set) var receipts: [PackageReceipt]?
    /// macOS could not be asked what is installed, which is not the same as nothing being installed.
    private(set) var couldNotAsk = false
    /// The scan this page runs, which a newer one or the Stop button ends.
    let scanRun = ScanRun()
    var isScanning: Bool { scanRun.isRunning }
    private(set) var isWorking = false
    var selection: PackageReceipt.ID?
    var selectedURLs: Set<URL> = []
    /// When a receipt last changed as the last scan began, so a receipt written, forgotten, or put back elsewhere since
    /// is noticed: on an app's page, by an uninstall, from History, or by an installer.
    private var scannedChange: Date?
    private let list: @MainActor (Exclusions) async -> PackageScan
    private let trashService: @MainActor (Exclusions) -> TrashService
    private let dockTiles: DockTiles

    init(
        list: @escaping @MainActor (Exclusions) async -> PackageScan = { await PackageReceipts.list(exclusions: $0) },
        trashService: @escaping @MainActor (Exclusions) -> TrashService = { TrashService(exclusions: $0) },
        dockTiles: DockTiles = DockTiles()
    ) {
        self.list = list
        self.trashService = trashService
        self.dockTiles = dockTiles
    }

    func receipt(_ id: PackageReceipt.ID?) -> PackageReceipt? {
        receipts?.first { $0.id == id }
    }

    /// Takes out of the selection what waits for the helper while the helper can't act: its checkbox is off then, and
    /// a move would only refuse it, so it would stay selected, and counted, for every move after.
    func follow(canUseHelper: Bool) {
        let kept = Self.selection(selectedURLs, in: receipts ?? [], canUseHelper: canUseHelper)
        if kept != selectedURLs { selectedURLs = kept }
    }

    static func selection(_ selected: Set<URL>, in receipts: [PackageReceipt], canUseHelper: Bool) -> Set<URL> {
        selected.subtracting(receipts.flatMap(\.items).filter { $0.isLocked(canUseHelper: canUseHelper) }.map(\.url))
    }

    func refresh() async {
        let change = PackageActions.receiptsChanged()
        let list = list
        guard let scan = await scanRun.run({ await list(ExclusionsStore.shared.exclusions) }) else { return }
        scannedChange = change
        let result = scan.receipts
        keepSelection(
            in: result.map { $0.selectableRows(canUseHelper: true) },
            after: receipts?.map { $0.selectableRows(canUseHelper: true) } ?? []
        )
        receipts = result
        couldNotAsk = scan.couldNotAsk
        if let selection, !result.contains(where: { $0.id == selection }) {
            self.selection = nil
        }
    }

    /// Reads the receipts again when one changed since the last scan.
    func refreshIfReceiptsChanged() async {
        guard receipts != nil, !scanRun.isWaitedFor, !isWorking else { return }
        guard PackageActions.receiptsChanged() != scannedChange else { return }
        await refresh()
    }

    /// Moves what `request` asked about, items of `receipt`, to the Trash, and the tiles of the apps among them out of
    /// the Dock: what moved, and the apps whose tiles stayed. The list may show another receipt by then.
    func remove(
        _ request: RemovalRequest, of receipt: PackageReceipt, recording record: (TrashResult) async -> Void
    ) async -> (TrashResult, DockTiles.Stayed?) {
        isWorking = true
        defer { isWorking = false }
        let items = receipt.items.filter { request.urls.contains($0.url) }
        let privileged = Set(items.filter(\.requiresPrivileges).map(\.url))
        let service = trashService(ExclusionsStore.shared.exclusions)
        let result = await QuitGuard.shared.run {
            let result = await service.trash(
                items.map(\.url),
                usingHelperFor: privileged,
                lettingTheirProgramsRun: Set(
                    items.filter { $0.uninstallsItself?.letsItsProgramsRun == true }.map(\.url)
                )
            )
            // Written down before the rescan, which can take a while: History is the way back for what just moved.
            await record(result)
            return result
        }
        // An app's tile would stay in the Dock with a question mark, and History puts it back with the app.
        let apps = Self.appsThatMoved(in: result, among: receipt.apps)
        let stayed = apps.isEmpty ? nil : await dockTiles.takeOut(Array(apps.keys), foundAt: apps)
        await refresh()
        return (result, stayed)
    }

    /// The apps that moved with `result`, each with where it is now: an item that is an app, and any of `apps`, the
    /// package's, inside a folder that moved whole.
    static func appsThatMoved(in result: TrashResult, among apps: [InstalledApp]) -> [URL: URL] {
        result.places(of: result.trashed.map(\.originalURL).filter(\.isNamedAsAnApp) + apps.map(\.url))
    }

    func forget(_ receipts: [PackageReceipt], recording record: (TrashResult) async -> Void) async -> TrashResult {
        isWorking = true
        defer { isWorking = false }
        let result = await QuitGuard.shared.run {
            let result = await PackageActions.forget(receipts, exclusions: ExclusionsStore.shared.exclusions)
            await record(result)
            return result
        }
        await refresh()
        return result
    }

    /// How History names a removal of `receipts`: by their identifiers, or by how many there are past three.
    static func source(of receipts: [PackageReceipt]) -> (source: String, key: String?) {
        guard receipts.count > 3 else { return (receipts.map(\.identifier).joined(separator: ", "), nil) }
        return ("\(receipts.count) receipts", "receipts.\(receipts.count)")
    }

    func forget(_ receipt: PackageReceipt, recording record: (TrashResult) async -> Void) async -> TrashResult {
        isWorking = true
        defer { isWorking = false }
        let result = await QuitGuard.shared.run {
            let result = await PackageActions.forget(receipt, exclusions: ExclusionsStore.shared.exclusions)
            await record(result)
            return result
        }
        await refresh()
        return result
    }
}
