import AppKit
import Foundation
import Observation
import PeelCore

@Observable
final class InstallerLibrary {
    /// How long what a scan saw is shown before the page, appearing or with Peel coming forward, looks again: the
    /// shortest time a reason beside a row speaks of.
    static let scanAgainAfter: Duration = .seconds(60 * 60)

    private(set) var scan: InstallerScan?
    /// What the search in the list holds. A page's rows narrow with it, unless it names the page.
    var searchText = ""
    private let scanning: @Sendable ([InstalledApp], Exclusions) async -> InstallerScan
    @ObservationIgnored private var scannedAt: ContinuousClock.Instant?
    /// The scan this page runs, which a newer one or the Stop button ends.
    let scanRun = ScanRun()
    var isScanning: Bool { scanRun.isRunning }
    var isRemoving = false
    var selection: InstallerItem.Kind?
    var selectedURLs: Set<URL> = []

    init(
        scanning: @escaping @Sendable ([InstalledApp], Exclusions) async -> InstallerScan = {
            await Installers.scan(installedApps: $0, exclusions: $1)
        }
    ) {
        self.scanning = scanning
    }

    var sections: [InstallerItem.Kind] {
        InstallerItem.Kind.allCases.filter { !items(in: $0).isEmpty }
    }

    func items(in kind: InstallerItem.Kind) -> [InstallerItem] {
        scan?.items(in: kind) ?? []
    }

    /// The rows a kind's page shows while the list is searched.
    func shownItems(in kind: InstallerItem.Kind) -> [InstallerItem] {
        let items = items(in: kind)
        guard !searchText.isEmpty, !SearchText.matches(String(localized: kind.title), searchText) else { return items }
        return items.filter { $0.matches(searchText) }
    }

    var needsFullDiskAccess: Bool {
        scan?.needsFullDiskAccess ?? false
    }

    var unreadable: [URL] {
        scan?.unreadableLocations ?? []
    }

    var keptElsewhere: [URL] {
        scan?.keptElsewhere.map(\.url) ?? []
    }

    /// The folders kept elsewhere, each with the link Peel did not look through, which macOS 27 lists as rows.
    var notSearched: [LinkedPlace] {
        scan?.keptElsewhere ?? []
    }

    var crowded: [CrowdedFolder] {
        scan?.crowded ?? []
    }

    var unread: UnreadPlaces {
        UnreadPlaces(unreadable: unreadable, needsFullDiskAccess: needsFullDiskAccess, crowded: crowded)
    }

    func follow(canUseHelper: Bool) {
        let kept = Self.selection(selectedURLs, in: scan?.items ?? [], canUseHelper: canUseHelper)
        if kept != selectedURLs { selectedURLs = kept }
    }

    static func selection(_ selected: Set<URL>, in items: [InstallerItem], canUseHelper: Bool) -> Set<URL> {
        selected.subtracting(items.filter { $0.isLocked(canUseHelper: canUseHelper) }.map(\.url))
    }

    /// Scans unless the last scan ended less than `age` ago, one or a removal runs, or the last scan was stopped: a
    /// reason beside a row speaks of the last hour or of what runs now, so what a scan saw ages.
    func refreshUnlessScanned(within age: Duration, installedApps: [InstalledApp]) async {
        guard !scanRun.isWaitedFor, !isRemoving, !scanRun.wasStopped else { return }
        if let scannedAt, ContinuousClock.now - scannedAt < age { return }
        await refresh(installedApps: installedApps)
    }

    /// Takes off the page what has left the disk since the scan, moved by another page's removal or in Finder.
    func leaveOutWhatLeft() async {
        guard let asked = scan?.items.map(\.url), let present = await URL.present(among: asked) else { return }
        let gone = Set(asked).subtracting(present)
        // Read again, since a scan may have landed while the disk answered.
        guard let scan, scan.items.contains(where: { gone.contains($0.url) }) else { return }
        let left = scan.without(gone)
        self.scan = left
        selectedURLs.formIntersection(left.items.map(\.url))
        if let selection, left.items(in: selection).isEmpty {
            self.selection = nil
        }
    }

    func refresh(installedApps: [InstalledApp]) async {
        guard
            let result = await scanRun.run({ [scanning] in
                let found = await scanning(installedApps, ExclusionsStore.shared.exclusions)
                await IconCache.warm(files: found.items.map(\.url), side: AppIcon.inATable)
                return found
            })
        else { return }
        scannedAt = .now
        keepSelection(
            in: [result.items.selectableRows(canUseHelper: true)],
            after: scan.map { [$0.items.selectableRows(canUseHelper: true)] } ?? []
        )
        scan = result
        if let selection, result.items(in: selection).isEmpty {
            self.selection = nil
        }
    }

    private func selected(in kind: InstallerItem.Kind) -> [InstallerItem] {
        items(in: kind).filter { !$0.isReadOnly && selectedURLs.contains($0.url) }
    }
}

extension InstallerItem.Kind {
    var page: CarriedSelection.Page { Tool.installers.page(rawValue) }
}

extension InstallerLibrary: CarriesSelection {
    var carriedParts: [CarriedSelection.Part] {
        sections.compactMap { kind in
            let selected = selected(in: kind)
            guard !selected.isEmpty else { return nil }
            return CarriedSelection.Part(
                page: kind.page,
                title: String(localized: kind.title),
                source: kind.title.inEnglish,
                sourceKey: "installers.\(kind.rawValue)",
                sizes: Dictionary(selected.map { ($0.url, $0.size) }, uniquingKeysWith: { first, _ in first })
            )
        }
    }

    /// An app that runs and may still install a selected update when it quits, and would download it again.
    func appToQuit(for part: CarriedSelection.Part) -> String? {
        guard let kind = InstallerItem.Kind(rawValue: part.page.scope) else { return nil }
        return selected(in: kind).filter { part.sizes.keys.contains($0.url) }.compactMap(\.updatesApp).first { app in
            !NSRunningApplication.runningApplications(withBundleIdentifier: app.identifier).isEmpty
        }?.name
    }

    func move(_ part: CarriedSelection.Part, apps: AppLibrary) async -> TrashResult? {
        guard let kind = InstallerItem.Kind(rawValue: part.page.scope) else { return TrashResult() }
        guard appToQuit(for: part) == nil else { return nil }
        let selected = selected(in: kind).filter { part.sizes.keys.contains($0.url) }
        let privileged = Set(selected.filter(\.requiresPrivileges).map(\.url))
        return await TrashService(exclusions: ExclusionsStore.shared.exclusions).trash(
            selected.map(\.url), usingHelperFor: privileged,
            refusing: TrashService.refusingWhatChangedSinceTheScan(selected)
        )
    }

    func lists(_ moved: MovedItems) -> Bool {
        scan?.items.contains { moved.touches($0.url) } == true
    }

    func refresh(after parts: [CarriedSelection.Part], moved: MovedItems, apps: AppLibrary) async {
        await refresh(installedApps: apps.apps)
    }

    func choose(_ page: CarriedSelection.Page) {
        selection = InstallerItem.Kind(rawValue: page.scope)
    }
}

nonisolated extension InstallerItem.Kind {
    var title: LocalizedStringResource {
        switch self {
        case .appInstaller: "App Installers"
        case .macOSInstaller: "macOS Installers"
        case .firmware: "Device Firmware"
        case .deviceBackup: "iPhone and iPad Backups"
        case .incompleteDownload: "Unfinished Downloads"
        case .updateDownload: "Downloaded Updates"
        }
    }

    var explanation: LocalizedStringResource {
        switch self {
        case .appInstaller: "Disk images, packages, and archives holding an app or an installer, in Downloads and the other places installers are usually left. A disk image can also be one you made to keep files in."
        case .macOSInstaller: "A full copy of macOS, ready to install. Apple offers the newest release again to any Mac that can run it."
        case .firmware: "Firmware for restoring an iPhone, an iPad, or a Mac, downloaded again when a device needs it."
        case .deviceBackup: "Almost all the data and settings of a device, backed up to this Mac. Peel shows what is here and never touches it."
        case .incompleteDownload: "Downloads that never finished, still named .crdownload, .part, or .download."
        case .updateDownload: "Updates your apps downloaded. Some apps keep their last update even after they install it, so that the next one downloads only what changed. Without it, the next update is a full download."
        }
    }

    var systemImage: String {
        switch self {
        case .appInstaller: "arrow.down.app"
        case .macOSInstaller: "apple.logo"
        case .firmware: "iphone.gen3"
        case .deviceBackup: "externaldrive"
        case .incompleteDownload: "arrow.down.circle.dotted"
        case .updateDownload: "arrow.down.circle"
        }
    }
}
