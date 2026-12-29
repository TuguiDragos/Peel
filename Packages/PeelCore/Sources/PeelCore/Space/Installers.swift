import AppKit
public import Foundation
internal import PeelPrivileged

/// A large installer or backup that is easy to forget: an app's disk image, package, or archive, a macOS
/// installer, device firmware, a backup of an iPhone or iPad, a download a browser never finished, or an update an
/// app downloaded.
public struct InstallerItem: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case appInstaller
        case macOSInstaller
        case firmware
        case deviceBackup
        /// A download a browser never finished, still under the name it writes to until the end.
        case incompleteDownload
        /// An update an app downloaded with Sparkle, Squirrel, electron-updater, or Velopack, which some keep after
        /// they install it.
        case updateDownload
    }

    public let url: URL
    public let kind: Kind
    public let name: String
    /// Nil when measuring ran out of time or was refused. Unknown is not the same as empty.
    public let size: Int64?
    public let date: Date?
    /// The name of the installed app that this installer is for, when there is one.
    public let installedApp: String?
    /// True for a device backup: Peel shows it, but the app that made it is the one that should remove it.
    public let isReadOnly: Bool
    public let notes: [Note]
    /// True when moving the item needs administrator access, so the move goes through the helper. A macOS
    /// installer that Software Update downloaded is one: it belongs to root. One the helper would refuse is held
    /// back as `beyondTheHelper`.
    public var requiresPrivileges = false
    /// Why the item is left for the person to choose, from what measuring it saw: it was not measured or not read,
    /// or a wallet or a repository is inside.
    public var heldBack: HoldBack?
    /// What keeps it in step with the other devices, when it is held back as `inTheCloud`.
    public var syncedBy: SyncKeeper? = nil
    /// The programs that hold it open, when it is held back as `openInAProgram`.
    public var openBy: [String] = []
    /// What a downloaded update holds, as far as it tells, when the app it is for is known.
    public var update: Update? = nil
    /// The app a downloaded update is for, which has to quit before an update it may still install moves from under it.
    public var updatesApp: UpdatedApp? = nil
    /// What the item takes on disk, when moving it frees less than that: another file shares its storage, as a copy
    /// made on the same disk does.
    public var takesOnDisk: Int64? = nil
    /// The home folder, or the disk's root, it sits below with no link on the way, so a link put there since the scan
    /// stops the move.
    public var foundBelow: URL? = nil
    var sharedBlocks = SharedBlocks()

    public struct Update: Sendable, Hashable {
        public enum Standing: Sendable {
            case installed, notInstalledYet, older
        }

        public let app: String
        public let version: String?
        public let standing: Standing?

        public init(app: String, version: String? = nil, standing: Standing? = nil) {
            (self.app, self.version, self.standing) = (app, version, standing)
        }
    }

    public struct UpdatedApp: Sendable, Hashable {
        public let identifier: String
        public let name: String

        public init(identifier: String, name: String) {
            self.identifier = identifier
            self.name = name
        }
    }

    public var id: URL { url }

    /// False for a device backup and for what Peel never moves, whatever the helper can do.
    public var canBeMoved: Bool { !isReadOnly && heldBack?.cannotBeMoved != true }

    public func isLocked(canUseHelper: Bool) -> Bool {
        requiresPrivileges && heldBack?.cannotBeMoved != true && !canUseHelper
    }

    /// A fact shown beside the item's name. The app puts it into words.
    public enum Note: Sendable, Hashable {
        /// A macOS installer's version, as its bundle gives it.
        case version(String)
        /// A name a backup gives for its device or system, such as "iPhone" or "iOS 17.2", shown as is.
        case name(String)
        case encrypted
        /// A restore image in VirtualBuddy's library that none of its machines was installed from.
        case unusedByAnyVirtualMachine
    }
}

extension InstallerItem: FoundByAScan {
    public var scanIdentity: ScanIdentity? { nil }
}

extension InstallerItem {
    /// The item, noting what it takes on disk when moving it frees less than that.
    func taking(_ contents: FolderContents?) -> InstallerItem {
        var item = self
        guard let contents else { return item }
        if let size, size < contents.taken { item.takesOnDisk = contents.taken }
        item.sharedBlocks = contents.sharedBlocks
        return item
    }

    /// Whether `query` matches what the row shows: the name, the app it is for, its notes, and what an update holds.
    public func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let shown = [name, installedApp, update?.app, update?.version].compactMap(\.self)
            + notes.compactMap { note -> String? in
                switch note {
                case .version(let text), .name(let text): text
                case .encrypted, .unusedByAnyVirtualMachine: nil
                }
            }
        return shown.contains { SearchText.matches($0, query) }
    }
}

extension Collection where Element == InstallerItem {
    /// The items moving could take now: those a click can select, which leaves out a device backup.
    public func movableItems(canUseHelper: Bool) -> [InstallerItem] {
        let selectable = Set(selectableRows(canUseHelper: canUseHelper).selectable)
        return filter { selectable.contains($0.url) }
    }

    /// What moving the items could free now, as an orphan group counts it.
    public func movable(canUseHelper: Bool) -> SizeTotal {
        movableItems(canUseHelper: canUseHelper).total
    }

    /// The size of each item, nil where it is not known, as they all move together: what 2 copies of an installer hold
    /// together counts with the first.
    public var sizes: [URL: Int64?] {
        let together = FreedTogether.among(map { ($0.url, $0.sharedBlocks) })
        let measured = [URL: Int64](measured: map { ($0.url, $0.size) }).adding(together)
        return Dictionary(map { ($0.url, measured[$0.url]) }) { first, _ in first }
    }

    public var total: SizeTotal { SizeTotal(sizes.values) }

    /// What a kind's row and page show: what moving could free, none while nothing could move now, or what is there
    /// for a device backup, which Peel only shows.
    public func figure(of kind: InstallerItem.Kind, canUseHelper: Bool) -> SizeTotal? {
        guard kind != .deviceBackup else { return total }
        let movable = movable(canUseHelper: canUseHelper)
        return movable.isNothing ? nil : movable
    }

    public func selectableRows(canUseHelper: Bool) -> SelectableRows<URL> {
        let selectable = filter { $0.canBeMoved && !$0.isLocked(canUseHelper: canUseHelper) }
        return SelectableRows(
            rows: map(\.url),
            selectable: selectable.map(\.url),
            recommended: selectable.filter { $0.heldBack == nil }.map(\.url)
        )
    }
}

public struct InstallerScan: Sendable {
    public let items: [InstallerItem]
    /// The folders Peel looks in that it couldn't look inside, the device backups' among them: macOS's privacy
    /// protection or their own permissions kept it out, or a link there leads nowhere, as to a disk that isn't
    /// connected. What is in them is not known.
    public let unreadableLocations: [URL]
    public var needsFullDiskAccess = false
    /// The folders Peel moves from that are links to a folder kept elsewhere, which it doesn't follow.
    public var keptElsewhere: [LinkedPlace] = []
    /// The folders of the person's own that hold more than a scan reads, which were not read.
    public var crowded: [CrowdedFolder] = []

    public func items(in kind: InstallerItem.Kind) -> [InstallerItem] {
        items.filter { $0.kind == kind }
    }

    /// The scan without what is no longer on the disk.
    public func without(_ gone: Set<URL>) -> InstallerScan {
        InstallerScan(
            items: items.filter { !gone.contains($0.url) }, unreadableLocations: unreadableLocations,
            needsFullDiskAccess: needsFullDiskAccess, keptElsewhere: keptElsewhere, crowded: crowded
        )
    }
}

public enum Installers {
    /// Anything smaller than this isn't worth a row in a list about big downloads.
    public static let minimumSize: Int64 = 20 * 1_000_000
    /// The Storage pane of System Settings (General > Storage), where iOS Files deletes a device backup without the
    /// device.
    public static let storageSettingsURL = URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!

    /// `xip` is Apple's own archive format, which Xcode ships in. `zip` is not listed, since a zip file can hold
    /// anything: `installerInside(zip:)` decides about each one.
    static let installerExtensions: Set<String> = ["dmg", "iso", "pkg", "mpkg", "xip"]
    static let firmwareExtensions: Set<String> = ["ipsw"]
    /// What a browser adds to a download's name until it ends: Chromium's `.crdownload`
    /// (`chrome/browser/download/download_target_determiner.cc`), Firefox's `.part`
    /// (`netwerk/base/nsIBackgroundFileSaver.idl`), and Safari's `.download`, a package its Info.plist declares as the
    /// "Safari download" document type, with the file being written inside.
    static let incompleteDownloadExtensions: Set<String> = ["crdownload", "part", "download"]
    /// A download that changed within this time may still be going, whatever holds it open.
    static let stillDownloading: TimeInterval = 24 * 60 * 60
    /// An installer that arrived or changed within this time may be the one the person is installing from now.
    static let justArrived: TimeInterval = 60 * 60

    @concurrent
    public static func scan(
        installedApps: [InstalledApp],
        home: URL = .homeDirectory,
        root: URL = URL(filePath: "/", directoryHint: .isDirectory),
        exclusions: Exclusions = .none,
        minimumSize: Int64 = Installers.minimumSize
    ) async -> InstallerScan {
        let attached = await AttachedDiskImages.paths()
        return await scan(
            installedApps: installedApps,
            home: home,
            root: root,
            exclusions: exclusions,
            minimumSize: minimumSize,
            measure: LeftoverScanner.walk,
            openFiles: OpenFiles(attachedImages: attached)
        )
    }

    @concurrent
    static func scan(
        installedApps: [InstalledApp],
        home: URL,
        root: URL,
        exclusions: Exclusions,
        minimumSize: Int64,
        measure: LeftoverScanner.Measure,
        syncKeeper: (URL) -> SyncKeeper? = SyncedFolders().keeper(of:),
        openFiles: OpenFiles = OpenFiles()
    ) async -> InstallerScan {
        var items: [InstallerItem] = []
        var unreadable: [URL] = []
        var refusedByPrivacy = false
        var keptElsewhere: [URL] = []
        // Whether Peel can look inside `url`, where `place` leads, noting the place when it can't: macOS's privacy
        // protection or the place's own permissions keep it out, or a link there leads nowhere.
        func canLookInside(_ url: URL, for place: URL) -> Bool {
            switch FullDiskAccess.whyUnlistable(url) {
            case nil: return true
            case .privacy?: refusedByPrivacy = true
            case .permissions?: break
            case .other?: guard place.isSymbolicLink else { return false }
            }
            unreadable.append(place)
            return false
        }
        let places = ["Downloads", "Desktop", "Documents", "Public"].map {
            Folder(url: home.appending(path: $0, directoryHint: .isDirectory), isSharedWithEveryone: false)
        } + [Folder(url: root.appending(path: "Users/Shared", directoryHint: .isDirectory), isSharedWithEveryone: true)]
        let origins = DownloadOrigins.inHome(home).reader()
        var folders: [Folder] = []
        var listed: Set<String> = []
        var crowded: [CrowdedFolder] = []
        // A scan its page left asks nothing more: reading a folder macOS guards puts up macOS's question again.
        for place in places {
            guard !Task.isCancelled else { break }
            guard await !place.url.leadsToASilentDisk() else {
                unreadable.append(place.url)
                continue
            }
            // Listing a link as a URL answers "Not a directory", so a folder moved elsewhere is read where it leads,
            // and once if that is inside another place.
            let url = place.url.isSymbolicLink ? PathPattern.canonical(place.url) : place.url
            _ = canLookInside(url, for: place.url)
            for folder in [url] + (await subfolders(of: url, crowded: &crowded))
            where listed.insert(PathPattern.comparablePath(of: PathPattern.canonical(folder))).inserted {
                if folder != url { _ = canLookInside(folder, for: folder) }
                folders.append(Folder(url: folder, isSharedWithEveryone: place.isSharedWithEveryone))
            }
        }

        for folder in folders where !Task.isCancelled {
            for url in await entries(of: folder.url, crowded: &crowded) {
                // The extension is checked before measuring, since measuring a folder walks all of it.
                let suffix = url.pathExtension.lowercased()
                let isInstaller = installerExtensions.contains(suffix)
                let isArchive = suffix == "zip"
                let isIncomplete = incompleteDownloadExtensions.contains(suffix)
                guard isInstaller || isArchive || isIncomplete || firmwareExtensions.contains(suffix),
                      !exclusions.excludes(url), !exclusions.holds(url), !Task.isCancelled
                else { continue }
                let (size, known, seen, newestInside) = await measured(url, by: measure)
                guard isWorthARow(known, minimumSize) else { continue }
                let heldBack = heldBack(
                    url, seen: seen, in: folder, syncKeeper: syncKeeper, openFiles: openFiles
                )
                if isIncomplete {
                    items.append(
                        incompleteDownload(at: url, size: size, heldBack: heldBack, newestInside: newestInside)
                            .taking(known)
                    )
                } else if isArchive {
                    guard let inside = installerInside(zip: url) else { continue }
                    let installer = appInstaller(
                        at: url, size: size, heldBack: heldBack,
                        installedApps: origins.showsADownload(url) ? installedApps : [], named: inside
                    )
                    items.append(unlessItMayStillBeNeeded(installer.taking(known), origins: origins))
                } else if isInstaller {
                    // A name says only what a file is called: one nothing shows was downloaded may be the person's
                    // own disk image, named for the app its work was made with, so it is no installed app's installer.
                    let installer = appInstaller(
                        at: url, size: size, heldBack: heldBack,
                        installedApps: origins.showsADownload(url) ? installedApps : []
                    )
                    items.append(unlessItMayStillBeNeeded(installer.taking(known), origins: origins))
                } else {
                    items.append(firmware(
                        at: url, size: size,
                        heldBack: heldBack ?? (arrivedRecently(url, newestInside: nil) ? .arrivedRecently : nil)
                    ).taking(known))
                }
            }
        }

        guard !Task.isCancelled else {
            return InstallerScan(
                items: items, unreadableLocations: unreadable,
                needsFullDiskAccess: refusedByPrivacy && FullDiskAccess.mayBeMissing(),
                keptElsewhere: keptElsewhere.map { LinkedPlace($0, home: home) }, crowded: crowded.eachOnce
            )
        }
        // The folders Peel reads apps from come first, and each folder is looked in once.
        let shared = root.appending(path: "Users/Shared", directoryHint: .isDirectory).path(percentEncoded: false)
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: root)
        let appFolders = await AppCatalog.directories(in: environment).map {
            let path = $0.path(percentEncoded: false)
            return Folder(url: $0, isSharedWithEveryone: PathComponents.isPath(path, atOrInside: shared))
        }
        var lookedIn: Set<String> = []
        items += await macOSInstallers(
            in: (appFolders + folders).filter { lookedIn.insert(PathPattern.comparablePath(of: $0.url)).inserted },
            exclusions: exclusions,
            minimumSize: minimumSize,
            measure: measure,
            syncKeeper: syncKeeper,
            openFiles: openFiles
        )
        items += await firmwareFiles(
            home: home,
            exclusions: exclusions,
            minimumSize: minimumSize,
            measure: measure,
            syncKeeper: syncKeeper,
            openFiles: openFiles,
            canLookInside: { canLookInside($0, for: $0) },
            keptElsewhere: &keptElsewhere,
            crowded: &crowded
        )
        items += await updateDownloads(
            home: home,
            installedApps: installedApps,
            exclusions: exclusions,
            minimumSize: minimumSize,
            measure: measure,
            syncKeeper: syncKeeper,
            openFiles: openFiles,
            keptElsewhere: &keptElsewhere,
            crowded: &crowded
        )
        items += await installersKeptByApps(
            home: home,
            installedApps: installedApps,
            exclusions: exclusions,
            minimumSize: minimumSize,
            measure: measure,
            syncKeeper: syncKeeper,
            openFiles: openFiles,
            keptElsewhere: &keptElsewhere,
            crowded: &crowded
        )

        let backupPlace = home.appending(path: "Library/Application Support/MobileSync/Backup", directoryHint: .isDirectory)
        // Backups are only shown, so a folder of them kept elsewhere through a link is read where it leads.
        if await backupPlace.leadsToASilentDisk() {
            unreadable.append(backupPlace)
        } else if case let folder = backupPlace.isSymbolicLink ? PathPattern.canonical(backupPlace) : backupPlace,
                  canLookInside(folder, for: backupPlace) {
            items += await backups(in: folder, measure: measure, crowded: &crowded)
            let names = (try? FolderEntries.names(at: folder.path(percentEncoded: false))) ?? []
            unreadable += await SlowRead.silentEntries(among: names, in: folder).sorted().map {
                backupPlace.appending(path: $0)
            }
        }

        let reach = HelperReach(environment: environment)
        items = items.map { item in
            var item = item
            let path = PathPattern.comparablePath(of: item.url)
            item.foundBelow = [home, root].first { base in
                PathComponents.isPath(path, inside: PathPattern.comparablePath(of: base))
                    && !TrashService.hasALinkOnTheWay(item.url, below: base)
            }
            if item.heldBack == .inTheCloud { item.syncedBy = syncKeeper(item.url) }
            if item.heldBack == .openInAProgram { item.openBy = openFiles.holders(of: item.url) }
            guard item.heldBack?.cannotBeMoved != true else { return item }
            if let nobody = FileAccess.whyNobodyCanMove(item.url) {
                item.heldBack = nobody
            } else if item.requiresPrivileges, reach.isBeyond(item.url) {
                item.heldBack = .beyondTheHelper
            }
            return item
        }
        return InstallerScan(
            // By what each takes: a copy that shares its storage frees nothing alone. An unknown size sorts first,
            // since an item that ran out of time is most likely one of the biggest.
            items: items.sorted { ($0.takesOnDisk ?? $0.size ?? .max) > ($1.takesOnDisk ?? $1.size ?? .max) },
            unreadableLocations: unreadable,
            needsFullDiskAccess: refusedByPrivacy && FullDiskAccess.mayBeMissing(),
            keptElsewhere: keptElsewhere.map { LinkedPlace($0, home: home) },
            crowded: crowded.eachOnce
        )
    }

    /// A folder the scan looks in, and whether it belongs to every account on this Mac rather than to this one.
    struct Folder {
        let url: URL
        let isSharedWithEveryone: Bool
    }

    /// The folders directly inside `place` that the scan looks in too, where a browser or a chat app keeps its
    /// downloads. Never a link, a package, a folder whose contents are only in the cloud (listing it downloads
    /// them), a repository, a project, or another disk mounted there: what is in those is work, belongs to them, or
    /// is no part of the place, and listing a network disk makes macOS ask.
    private static func subfolders(of place: URL, crowded: inout [CrowdedFolder]) async -> [URL] {
        let disk = device(of: place)
        return await entries(of: place, crowded: &crowded).filter { url in
            guard url.isRealFolder, device(of: url) == disk, !FileSize.isDataless(url),
                  (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) != true
            else { return false }
            // One too full to read is looked in all the same, which names it among what was not read.
            guard case .names(let names) = ScanReads.listing(of: url) else { return true }
            return !names.contains { FileSize.repositoryMarkers.contains($0) || ProjectArtifacts.isMarker($0) }
        }
    }

    /// The disk `url` is on, read without opening it: a folder another disk is mounted on answers that disk.
    private static func device(of url: URL) -> dev_t? {
        var info = stat()
        return lstat(url.path(percentEncoded: false), &info) == 0 ? info.st_dev : nil
    }

    /// What `folder`, one of the person's own, holds, but for what Finder hides and what is on a disk that does not
    /// answer. A folder holding more than a scan reads is counted rather than read, and noted in `crowded`.
    private static func entries(of folder: URL, crowded: inout [CrowdedFolder]) async -> [URL] {
        switch ScanReads.listing(of: folder) {
        case .names(let names):
            let silent = await SlowRead.silentEntries(among: names, in: folder)
            return names.lazy.filter { !$0.hasPrefix(".") && !silent.contains($0) }.map { folder.appending(path: $0) }
                .filter { (try? $0.resourceValues(forKeys: [.isHiddenKey]).isHidden) != true }
        case .holdsTooMany(let count):
            crowded.append(CrowdedFolder(url: folder, entries: count))
            return []
        case .missing, .unreadable:
            return []
        }
    }

    /// Why an item is left for the person to choose: it syncs to other devices, measuring it saw a reason, a program
    /// has it open, or it belongs to every account on this Mac.
    private static func heldBack(
        _ url: URL, seen: HoldBack?, in folder: Folder, syncKeeper: (URL) -> SyncKeeper?, openFiles: OpenFiles
    ) -> HoldBack? {
        if syncKeeper(url) != nil { return .inTheCloud }
        if let seen { return seen }
        return openFiles.heldBack(url) ?? (folder.isSharedWithEveryone ? .sharedWithEveryone : nil)
    }

    /// Holds back an app installer the person may still need: an encrypted disk image holds what they put in it, one
    /// that is no installed app's and says nowhere where it was downloaded from may be the only copy, and one that
    /// arrived or changed within `justArrived` may be the one they are installing from.
    private static func unlessItMayStillBeNeeded(
        _ installer: InstallerItem, origins: DownloadOrigins.Reader
    ) -> InstallerItem {
        guard installer.heldBack == nil else { return installer }
        var installer = installer
        if isEncryptedImage(installer.url) {
            installer.heldBack = .encryptedImage
        } else if installer.installedApp == nil, origins.address(of: installer.url) == nil {
            installer.heldBack = .mayBeTheOnlyCopy
        } else if arrivedRecently(installer.url, newestInside: nil) {
            installer.heldBack = .arrivedRecently
        }
        return installer
    }

    /// Whether `url` arrived in its folder or changed within `justArrived`, or when that can't be told. A package
    /// changes when what is inside it does (`newestInside`).
    private static func arrivedRecently(_ url: URL, newestInside: Date?) -> Bool {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .addedToDirectoryDateKey])
        let latest = [values?.contentModificationDate, values?.addedToDirectoryDate, newestInside]
            .compactMap(\.self).max()
        return latest.map { Date.now.timeIntervalSince($0) < justArrived } ?? true
    }

    /// Whether `url` is an encrypted disk image: one of any kind that `hdiutil create -encryption` makes begins with
    /// `encrcdsa`.
    static func isEncryptedImage(_ url: URL) -> Bool {
        AttachedDiskImages.mayBeAttached(url) && BoundedRead.prefix(of: url, count: 8) == Data("encrcdsa".utf8)
    }

    /// What measuring `url` gave: what moving it frees and what was seen, both nil when not known, why what it saw
    /// leaves the item for the person to choose, and the newest write it saw.
    private static func measured(
        _ url: URL,
        by measure: LeftoverScanner.Measure
    ) async -> (size: Int64?, known: FolderContents?, heldBack: HoldBack?, newestChange: Date?) {
        let contents = await measure(url)
        let known = contents.flatMap { $0.couldNotBeRead ? nil : $0 }
        return (known?.size, known, HoldBack.seen(in: contents), contents?.newestChange)
    }

    /// True when what an item takes on disk reaches `minimumSize`, whatever moving it frees: a copy sharing its storage
    /// with the file it was made from is as big as that file. An unknown size could be any size, so it is kept.
    private static func isWorthARow(_ known: FolderContents?, _ minimumSize: Int64) -> Bool {
        known.map { $0.taken >= minimumSize } ?? true
    }

    /// Makes the item for an app installer. For an archive, `name` is what is inside it, which is matched
    /// instead of the file name: a download can be called anything, such as `download (3).zip`.
    static func appInstaller(
        at url: URL,
        size: Int64?,
        heldBack: HoldBack?,
        installedApps: [InstalledApp],
        named name: String? = nil
    ) -> InstallerItem {
        let match = installedApp(named: name ?? url.deletingPathExtension().lastPathComponent, in: installedApps)
        return InstallerItem(
            url: url,
            kind: .appInstaller,
            name: url.lastPathComponent,
            size: size,
            date: creationDate(of: url),
            installedApp: match?.name,
            isReadOnly: false,
            notes: [],
            requiresPrivileges: FileAccess.requiresPrivilegesToRemove(url),
            heldBack: heldBack
        )
    }

    /// Words that can follow the app's name in an installer's file name, as `words(in:)` gives them joined: an
    /// architecture, a platform, or a word such as "setup" or "final".
    private static let afterTheName: Set<String> = ["arm64", "x64", "x8664", "amd64", "intel", "universal", "mac", "macos", "osx", "darwin", "installer", "setup", "full", "final"]

    /// Returns the installed app that the installer at `url` is for. The app's name must be the whole name in
    /// the file name, because the user may delete their only copy of an installer marked "already installed":
    /// `Xcodes-1.4.dmg` is not Xcode's, and `Archiver-4.dmg` is not Arc's.
    static func installedApp(for url: URL, in installedApps: [InstalledApp]) -> InstalledApp? {
        installedApp(named: url.deletingPathExtension().lastPathComponent, in: installedApps)
    }

    private static func installedApp(named stem: String, in installedApps: [InstalledApp]) -> InstalledApp? {
        let normalized = Naming.normalized(stem)
        guard Naming.isLongEnough(normalized) else { return nil }
        let matches = installedApps.compactMap { app -> (app: InstalledApp, length: Int)? in
            let lengths = app.names
                .filter { Naming.isSignificant($0) && names(stem, and: $0) }
                .map { Naming.normalized($0).count }
            return lengths.max().map { (app, $0) }
        }
        return matches.max { $0.length < $1.length }?.app
    }

    /// Returns the name of the app or installer a zip archive holds, when that is all it holds: every entry is one
    /// `<Name>.app` at the top, or one disk image or package, or sits inside it, apart from the metadata `ditto`
    /// writes (`__MACOSX`, `._` files). An archive of documents, or an installer with anything beside it, is not an
    /// installer.
    static func installerInside(zip url: URL) -> String? {
        guard let names = ZipDirectory.names(at: url) else { return nil }
        var inside: String?
        for name in names {
            guard let first = PathComponents.of(name).first else { continue }
            if first == "__MACOSX" || first.hasPrefix("._") { continue }
            guard inside == nil || inside == first else { return nil }
            inside = first
        }
        guard let inside, inside.count > 4 else { return nil }
        let suffix = (inside as NSString).pathExtension.lowercased()
        let isAnApp = PathComponents.isNamedAsAnApp(inside) && names.contains { name in
            let parts = PathComponents.of(name)
            return parts.count > 1 && parts[0] == inside
        }
        guard isAnApp || installerExtensions.contains(suffix) else { return nil }
        return (inside as NSString).deletingPathExtension
    }

    /// True when the file name `stem` is the app's `name`, alone or followed by a version, an architecture, or a
    /// word installers add. Any other word after the name makes it another product: `Notion Calendar` is not
    /// Notion, and `Signal RGB` is not Signal.
    static func names(_ stem: String, and name: String) -> Bool {
        let app = Naming.normalized(name)
        guard Naming.normalized(stem) != app else { return true }
        let words = words(in: stem)
        // The app's name covers the first words whole, however they are spelled.
        guard !words.isEmpty, let count = (1...words.count).first(where: { words.prefix($0).joined() == app }) else {
            return false
        }
        let rest = words.dropFirst(count)
        guard let first = rest.first else { return true }
        if first.first?.isNumber == true { return true }
        if first == "v", rest.dropFirst().first?.first?.isNumber == true { return true }
        return (1...rest.count).contains { afterTheName.contains(rest.prefix($0).joined()) }
    }

    /// The words of a file name, lowercased: split at each character that is neither a letter nor a digit, where a
    /// lowercase letter meets an uppercase one, and where letters meet digits.
    static func words(in name: String) -> [String] {
        var words: [String] = []
        var word = ""
        var previous: Character?
        for character in name {
            guard character.isLetter || character.isNumber else {
                if !word.isEmpty { words.append(word.lowercased()) }
                word = ""
                previous = nil
                continue
            }
            if let previous, previous.isLowercase && character.isUppercase || previous.isNumber != character.isNumber {
                words.append(word.lowercased())
                word = ""
            }
            word.append(character)
            previous = character
        }
        if !word.isEmpty { words.append(word.lowercased()) }
        return words
    }

    static func macOSInstallers(
        in folders: [Folder],
        exclusions: Exclusions,
        minimumSize: Int64,
        measure: LeftoverScanner.Measure,
        syncKeeper: (URL) -> SyncKeeper?,
        openFiles: OpenFiles
    ) async -> [InstallerItem] {
        var items: [InstallerItem] = []
        // The scan names a folder too full to read where it reads it first.
        var crowded: [CrowdedFolder] = []
        for folder in folders {
            guard await !folder.url.leadsToASilentDisk() else { continue }
            for url in await entries(of: folder.url, crowded: &crowded)
            where url.isNamedAsAnApp && isMacOSInstaller(url) {
                guard !Task.isCancelled else { return items }
                guard !exclusions.excludes(url), !exclusions.holds(url) else { continue }
                let (size, known, seen, newest) = await measured(url, by: measure)
                guard isWorthARow(known, minimumSize) else { continue }
                let info = AppInspector.infoDictionary(in: url.appending(path: "Contents", directoryHint: .isDirectory))
                let version = AppInspector.stated(info?["CFBundleShortVersionString"])
                items.append(InstallerItem(
                    url: url,
                    kind: .macOSInstaller,
                    name: url.deletingPathExtension().lastPathComponent,
                    size: size,
                    date: creationDate(of: url),
                    installedApp: nil,
                    isReadOnly: false,
                    notes: version.map { [.version($0)] } ?? [],
                    requiresPrivileges: FileAccess.requiresPrivilegesToRemove(url),
                    heldBack: heldBack(
                        url, seen: seen, in: folder, syncKeeper: syncKeeper, openFiles: openFiles
                    ) ?? (arrivedRecently(url, newestInside: newest) ? .arrivedRecently : nil)
                ).taking(known))
            }
        }
        return items
    }

    /// Apple names each macOS installer `Install macOS <name>`, and those before macOS Sierra `Install OS X <name>`
    /// (support.apple.com/101578).
    private static func isMacOSInstaller(_ url: URL) -> Bool {
        ["Install macOS", "Install OS X"].contains { url.lastPathComponent.hasPrefix($0) }
    }

    /// The folders macOS names for its iOS Files in storage (`iOSFilesStorageExtension`).
    static func firmwareFiles(
        home: URL,
        exclusions: Exclusions,
        minimumSize: Int64,
        measure: LeftoverScanner.Measure,
        syncKeeper: (URL) -> SyncKeeper?,
        openFiles: OpenFiles,
        canLookInside: (URL) -> Bool,
        keptElsewhere: inout [URL],
        crowded: inout [CrowdedFolder]
    ) async -> [InstallerItem] {
        let finders = ["iPhone", "iPad", "iPod", "Apple TV"].map {
            home.appending(path: "Library/iTunes/\($0) Software Updates", directoryHint: .isDirectory)
        }
        let configurators = ProtectedData.appleConfiguratorsGroups.map {
            home.appending(path: "Library/Group Containers/\($0)/Library/Caches/Firmware", directoryHint: .isDirectory)
        }
        var items: [InstallerItem] = []
        for folder in finders + configurators {
            // A place Peel reaches through a link is kept elsewhere: named when it is there, and not read.
            if folder.isBehindALink(in: home) {
                keptElsewhere += await LinkedPlace.places(among: [folder], home: home)
                continue
            }
            // A scan its page left opens no folder macOS asks about.
            guard !Task.isCancelled, canLookInside(folder) else { continue }
            for url in await files(in: folder, crowded: &crowded)
            where firmwareExtensions.contains(url.pathExtension.lowercased()) {
                guard !Task.isCancelled else { return items }
                guard !exclusions.excludes(url), !exclusions.holds(url) else { continue }
                let (size, known, seen, _) = await measured(url, by: measure)
                guard isWorthARow(known, minimumSize) else { continue }
                let place = Folder(url: folder, isSharedWithEveryone: false)
                let heldBack = heldBack(url, seen: seen, in: place, syncKeeper: syncKeeper, openFiles: openFiles)
                items.append(firmware(
                    at: url, size: size,
                    heldBack: heldBack ?? (arrivedRecently(url, newestInside: nil) ? .arrivedRecently : nil)
                ).taking(known))
            }
        }
        return items
    }

    /// Sparkle's `<identifier>/org.sparkle-project.Sparkle`, with `.sparkle` after an identifier that ends like a
    /// bundle (`SPULocalCacheDirectory.m`), Squirrel's `<identifier>.ShipIt` (`SQRLShipItLauncher.m`), and
    /// electron-updater's folder. A folder Developer lists is left to Developer.
    static func updateDownloads(
        home: URL,
        installedApps: [InstalledApp],
        exclusions: Exclusions,
        minimumSize: Int64,
        measure: LeftoverScanner.Measure,
        syncKeeper: (URL) -> SyncKeeper?,
        openFiles: OpenFiles,
        keptElsewhere: inout [URL],
        crowded: inout [CrowdedFolder]
    ) async -> [InstallerItem] {
        let caches = home.appending(path: "Library/Caches", directoryHint: .isDirectory)
        // A place Peel reaches through a link is kept elsewhere: named unless a place named holds it, and not read.
        func entries(of place: URL) async -> [URL] {
            guard place.isBehindALink(in: home) else { return await files(in: place, crowded: &crowded) }
            let path = PathPattern.comparablePath(of: place)
            let isNamed = keptElsewhere.contains {
                PathComponents.isPath(path, atOrInside: PathPattern.comparablePath(of: $0))
            }
            if !isNamed { keptElsewhere += await LinkedPlace.places(among: [place], home: home) }
            return []
        }
        let developers = Set(DeveloperCaches.definitions.flatMap(\.folders).filter { $0.base == .home }.map {
            $0.path.lowercased()
        })
        let installed = { (identifier: String) in installedApps.first { $0.bundleIdentifier == identifier } }
        let updaters = Dictionary(
            installedApps.compactMap { app in app.updaterFolder.map { ($0.lowercased(), app) } }
        ) { first, _ in first }
        var found: [UpdateFolder] = []
        // A folder an installed app's settings name, or one named as electron-builder names them all.
        let addIfElectronUpdaters = { (url: URL) in
            let name = url.lastPathComponent.lowercased()
            let app = updaters[name]
            guard app != nil || name.hasSuffix("-updater"), ElectronUpdater.holdsADownload(url) else { return }
            found.append(UpdateFolder(url: url, updater: .electronUpdater, identifier: app?.bundleIdentifier, app: app))
        }
        for url in await entries(of: caches) where url.isRealFolder {
            let name = url.lastPathComponent
            guard !developers.contains("library/caches/" + name.lowercased()) else { continue }
            if name.hasSuffix(Squirrel.folderSuffix) {
                let identifier = String(name.dropLast(Squirrel.folderSuffix.count))
                found.append(
                    UpdateFolder(url: url, updater: .squirrel, identifier: identifier, app: installed(identifier))
                )
            }
            let sparkle = url.appending(path: "org.sparkle-project.Sparkle", directoryHint: .isDirectory)
            let identifier = name.removingSuffix(".sparkle")
            // Peel's own update is Peel's to install, when the person chooses Install Update.
            if sparkle.isRealFolder, !Identifier.isPeels(identifier) {
                found.append(
                    UpdateFolder(url: sparkle, updater: .sparkle, identifier: identifier, app: installed(identifier))
                )
            }
            addIfElectronUpdaters(url)
        }
        let velopacks = Dictionary(
            installedApps.compactMap { app in app.velopackID.map { ($0.lowercased(), app) } }
        ) { first, _ in first }
        for url in await entries(of: home.appending(path: Velopack.place, directoryHint: .isDirectory))
        where url.isRealFolder && Velopack.holdsAnUpdate(url) {
            let app = velopacks[url.lastPathComponent.lowercased()]
            found.append(UpdateFolder(url: url, updater: .velopack, identifier: app?.bundleIdentifier, app: app))
        }
        let former = home.appending(path: ElectronUpdater.formerPlace, directoryHint: .isDirectory)
        for url in await entries(of: former) where url.isRealFolder {
            guard !developers.contains("\(ElectronUpdater.formerPlace)/\(url.lastPathComponent)".lowercased()) else {
                continue
            }
            addIfElectronUpdaters(url)
        }
        let place = Folder(url: caches, isSharedWithEveryone: false)
        let elsewhere = found.contains { $0.identifier == nil } ? appsRunning(openFiles) : [:]
        var items: [InstallerItem] = []
        for var folder in found {
            guard !Task.isCancelled else { return items }
            guard !exclusions.excludes(folder.url), !exclusions.holds(folder.url), !folder.isAnExcludedApps(exclusions)
            else { continue }
            let (size, known, seen, _) = await measured(folder.url, by: measure)
            guard isWorthARow(known, minimumSize) else { continue }
            let update = DownloadedUpdate.newest(in: folder.url, keptBy: folder.updater)
            let fromElsewhere = folder.identifier == nil ? elsewhere[folder.key] : nil
            if folder.identifier == nil {
                // A folder no app names may still hold the update of one.
                let inside = folder.updater == .electronUpdater ? update?.app : nil
                folder.identifier = fromElsewhere?.identifier ?? inside
                folder.app = folder.identifier.flatMap(installed)
                guard !folder.isAnExcludedApps(exclusions) else { continue }
            }
            let running = folder.identifier.map(NSRunningApplication.runningApplications(withBundleIdentifier:)) ?? []
            let listed = installedApps.filter { folder.identifier != nil && $0.bundleIdentifier == folder.identifier }
            let copies = (listed.map(\.url) + running.map(\.bundleURL) + [fromElsewhere?.url]).compactMap(\.self)
            let isItsOwn = update?.app?.lowercased() == folder.nameOfItsApp?.lowercased()
            let standing = isItsOwn ? update?.standing(beside: copies, keptBy: folder.updater) : nil
            // No app installs when it quits what it has installed already, or what is older.
            let mayStillBeInstalled = standing == nil || standing == .notInstalledYet
            let isRunning = !running.isEmpty || fromElsewhere != nil
            let name = folder.app?.name ?? fromElsewhere?.name ?? running.first.flatMap {
                AppInspector.name(ofRunningAppAt: $0.bundleURL, calledByItself: $0.localizedName)
            }
            items.append(InstallerItem(
                url: folder.url,
                kind: .updateDownload,
                name: folder.url.lastPathComponent,
                size: size,
                date: (try? folder.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                installedApp: nil,
                isReadOnly: false,
                notes: [],
                requiresPrivileges: FileAccess.requiresPrivilegesToRemove(folder.url),
                heldBack: heldBack(
                    folder.url, seen: seen, in: place, syncKeeper: syncKeeper, openFiles: openFiles
                )
                    ?? (isRunning && mayStillBeInstalled ? .appIsRunning : nil)
                    ?? (standing == .notInstalledYet ? .notInstalledYet : nil),
                update: (name ?? update?.name).map {
                    InstallerItem.Update(app: $0, version: isItsOwn ? update?.version.text : nil, standing: standing)
                },
                updatesApp: !mayStillBeInstalled ? nil : folder.identifier.flatMap { identifier in
                    name.map { InstallerItem.UpdatedApp(identifier: identifier, name: $0) }
                }
            ).taking(known))
        }
        return items
    }

    /// A folder an app's updater keeps, and the app, when its name or an installed app tells it.
    private struct UpdateFolder {
        let url: URL
        let updater: DownloadedUpdate.Updater
        var identifier: String?
        var app: InstalledApp?

        var key: String { Self.key(url.lastPathComponent, updater) }

        /// What the update inside calls its app: Velopack's id, else the bundle identifier.
        var nameOfItsApp: String? { updater == .velopack ? url.lastPathComponent : identifier }

        static func key(_ name: String, _ updater: DownloadedUpdate.Updater) -> String {
            (updater == .velopack ? "velopack/" : "") + name.lowercased()
        }

        /// An excluded app's update stays with the app, whatever the updater named its folder.
        func isAnExcludedApps(_ exclusions: Exclusions) -> Bool {
            app.map(exclusions.excludes) ?? identifier.map(exclusions.excludes(bundleIdentifier:)) ?? false
        }
    }

    /// The apps running now, listed or not, by the folder each names for its updates: electron-updater's in
    /// `app-update.yml`, and Velopack's, its id.
    private static func appsRunning(_ openFiles: OpenFiles) -> [String: (identifier: String?, name: String, url: URL)] {
        var apps: [String: (identifier: String?, name: String, url: URL)] = [:]
        for app in openFiles.runningApps() {
            let contents = app.appending(path: "Contents", directoryHint: .isDirectory)
            let electron = ElectronUpdater.configuration(in: contents)
                .flatMap(ElectronUpdater.downloadsFolder(fromConfiguration:))
                .map { UpdateFolder.key($0, .electronUpdater) }
            guard let key = electron ?? Velopack.id(in: contents).map({ UpdateFolder.key($0, .velopack) }) else {
                continue
            }
            let identifier = AppInspector.stated(AppInspector.infoDictionary(in: contents)?["CFBundleIdentifier"])
            apps[key] = (identifier, app.deletingPathExtension().lastPathComponent, app)
        }
        return apps
    }

    /// Installers and system images in `~/Library/Application Support`, up to three levels down, never inside a
    /// package, a virtual machine, or what macOS keeps there for its own services, the device backups and Contacts
    /// among them, and the images Parallels Desktop and VMware Fusion keep for making virtual machines. A package or a
    /// disk image is matched by its name to an installed app, or else by the folder it sits in.
    static func installersKeptByApps(
        home: URL,
        installedApps: [InstalledApp],
        exclusions: Exclusions,
        minimumSize: Int64,
        measure: LeftoverScanner.Measure,
        syncKeeper: (URL) -> SyncKeeper?,
        openFiles: OpenFiles,
        keptElsewhere: inout [URL],
        crowded: inout [CrowdedFolder]
    ) async -> [InstallerItem] {
        let support = home.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        var items: [InstallerItem] = []
        // Parallels Desktop's cask names its downloads folder, and Broadcom's guide VMware Fusion's folder of images:
        // what they keep there is for making machines, no app's installer.
        var folders: [(url: URL, depth: Int, owner: String?)] = [
            (support, 1, nil),
            (home.appending(path: "Library/Parallels/Downloads", directoryHint: .isDirectory), 3, nil),
            (home.appending(path: "Virtual Machines.localized/VMWIsoImages", directoryHint: .isDirectory), 3, nil),
        ]
        let virtualBuddy = support.appending(path: "VirtualBuddy", directoryHint: .isDirectory)
        let virtualBuddysImages = PathPattern.comparablePath(of: virtualBuddy.appending(path: "_Downloads"))
        let imagesInUse = await virtualBuddy.leadsToASilentDisk()
            ? nil : VirtualBuddyLibrary.imagesInUse(in: virtualBuddy)
        // A place Peel reaches through a link is kept elsewhere: named when it is there, and not read. A folder inside
        // a place is looked into only when it is real.
        let linked = folders.map(\.url).filter { $0.isBehindALink(in: home) }
        keptElsewhere += await LinkedPlace.places(among: linked, home: home)
        folders.removeAll { linked.contains($0.url) }
        while let (folder, depth, owner) = folders.popLast() {
            for url in await files(in: folder, crowded: &crowded) {
                guard !Task.isCancelled else { return items }
                let kind = url.pathExtension.lowercased()
                guard installerExtensions.contains(kind) || firmwareExtensions.contains(kind) else {
                    if depth < 3, url.isRealFolder, !FileSize.isDataless(url),
                       (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) != true,
                       !KeptOnlyHere.namesAVirtualMachine(url.lastPathComponent),
                       depth > 1 || !SystemFolders.keeps(url.lastPathComponent, in: .applicationSupport) {
                        folders.append((url, depth + 1, owner ?? url.lastPathComponent))
                    }
                    continue
                }
                guard !exclusions.excludes(url), !exclusions.holds(url) else { continue }
                let (size, known, seen, _) = await measured(url, by: measure)
                guard isWorthARow(known, minimumSize) else { continue }
                let place = Folder(url: folder, isSharedWithEveryone: false)
                let heldBack = heldBack(
                    url, seen: seen, in: place, syncKeeper: syncKeeper, openFiles: openFiles
                )
                // The folder an app keeps names the app a package or a disk image there installs. A system image, an
                // `.iso` or an `.ipsw`, installs no app.
                let installsAnApp = kind != "iso" && !firmwareExtensions.contains(kind)
                let named = installsAnApp && installedApp(for: url, in: installedApps) == nil ? owner : nil
                guard firmwareExtensions.contains(kind) else {
                    items.append(appInstaller(
                        at: url, size: size, heldBack: heldBack ?? .keptByAnApp, installedApps: installedApps,
                        named: named
                    ).taking(known))
                    continue
                }
                let isUnused = PathPattern.comparablePath(of: folder) == virtualBuddysImages
                    && imagesInUse.map { !$0.contains(PathPattern.comparablePath(of: url)) } == true
                items.append(firmware(
                    at: url, size: size, heldBack: heldBack ?? .keptByAnApp,
                    notes: isUnused ? [.unusedByAnyVirtualMachine] : []
                ).taking(known))
            }
        }
        return items
    }

    /// Makes the item for an unfinished download. A package changes when the file growing inside it does
    /// (`newestInside`).
    static func incompleteDownload(
        at url: URL, size: Int64?, heldBack: HoldBack?, newestInside: Date?
    ) -> InstallerItem {
        let own = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let changed = [own, newestInside].compactMap(\.self).max()
        return InstallerItem(
            url: url,
            kind: .incompleteDownload,
            name: url.lastPathComponent,
            size: size,
            date: changed,
            installedApp: nil,
            isReadOnly: false,
            notes: [],
            requiresPrivileges: FileAccess.requiresPrivilegesToRemove(url),
            heldBack: heldBack ?? whyADownloadStays(url, changed: changed)
        )
    }

    /// A `.part` file is a browser's only beside the empty file Firefox makes under the final name before it starts
    /// (`DownloadCore.sys.mjs`): torrent clients and other programs that resume downloads use `.part` too.
    static func whyADownloadStays(_ url: URL, changed: Date?) -> HoldBack? {
        guard let changed, Date.now.timeIntervalSince(changed) >= stillDownloading else { return .changedRecently }
        guard url.pathExtension.lowercased() == "part" else { return nil }
        return isEmptyFile(url.deletingPathExtension()) ? nil : .mayStillBeResumed
    }

    private static func isEmptyFile(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { return false }
        return info.st_mode & S_IFMT == S_IFREG && info.st_size == 0
    }

    static func firmware(
        at url: URL, size: Int64?, heldBack: HoldBack?, notes: [InstallerItem.Note] = []
    ) -> InstallerItem {
        InstallerItem(
            url: url,
            kind: .firmware,
            name: url.lastPathComponent,
            size: size,
            date: creationDate(of: url),
            installedApp: nil,
            isReadOnly: false,
            notes: notes,
            requiresPrivileges: FileAccess.requiresPrivilegesToRemove(url),
            heldBack: heldBack
        )
    }

    /// Lists the device backups in `folder`, with what each says about itself: the device, its system, the
    /// date of the last backup, and whether it is encrypted.
    static func backups(
        in folder: URL, measure: LeftoverScanner.Measure, crowded: inout [CrowdedFolder]
    ) async -> [InstallerItem] {
        var items: [InstallerItem] = []
        for entry in await files(in: folder, crowded: &crowded) {
            let url = entry.isSymbolicLink ? PathPattern.canonical(entry) : entry
            guard url.isRealFolder, !Task.isCancelled else { continue }
            let info = plist(at: url.appending(path: "Info.plist"))
            let manifest = plist(at: url.appending(path: "Manifest.plist"))
            // `Info.plist` keeps an icon and a store record for each app, so it can be too big to read. The manifest's
            // `Lockdown` names the device too.
            let lockdown = manifest?["Lockdown"] as? [String: Any]
            let type = info?["Product Type"] as? String ?? lockdown?["ProductType"] as? String
            var notes: [InstallerItem.Note] = []
            if let product = info?["Product Name"] as? String ?? type {
                notes.append(.name(product))
            }
            if let version = info?["Product Version"] as? String ?? lockdown?["ProductVersion"] as? String {
                // The product type is a model code, such as `iPad13,4`, which tells iPadOS apart from iOS.
                let system = type?.hasPrefix("iPad") == true ? "iPadOS" : "iOS"
                notes.append(.name("\(system) \(version)"))
            }
            if manifest?["IsEncrypted"] as? Bool == true {
                notes.append(.encrypted)
            }
            items.append(InstallerItem(
                url: url,
                kind: .deviceBackup,
                name: info?["Device Name"] as? String ?? lockdown?["DeviceName"] as? String ?? url.lastPathComponent,
                size: await measured(url, by: measure).size,
                date: info?["Last Backup Date"] as? Date ?? manifest?["Date"] as? Date ?? creationDate(of: url),
                installedApp: nil,
                isReadOnly: true,
                notes: notes
            ))
        }
        return items
    }

    /// The same as `entries`, for a place an app or macOS keeps files in.
    private static func files(in folder: URL, crowded: inout [CrowdedFolder]) async -> [URL] {
        let path = folder.path(percentEncoded: false), disks = OwnDisks.held
        // Without a count from the file system, the names are read a few at a time.
        // Foundation would ask each disk mounted there, which may never answer.
        guard let count = FolderEntries.count(at: path), disks.mounted(in: disks.end(of: path)).isEmpty else {
            return await entries(of: folder, crowded: &crowded)
        }
        guard count <= ScanReads.entryLimit else {
            crowded.append(CrowdedFolder(url: folder, entries: count))
            return []
        }
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .creationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let silent = await SlowRead.silentEntries(among: files.map(\.lastPathComponent), in: folder)
        return silent.isEmpty ? files : files.filter { !silent.contains($0.lastPathComponent) }
    }

    private static func plist(at url: URL) -> [String: Any]? {
        guard let data = BoundedRead.data(at: url) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    private static func creationDate(of url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.creationDateKey]).creationDate
    }
}
