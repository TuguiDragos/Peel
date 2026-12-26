internal import FileProvider
public import Foundation
import Synchronization
internal import PeelPrivileged

/// A file in iCloud Drive, or a document saved as a package, that also has a local copy. Freeing the local copy
/// deletes nothing: the file stays in iCloud, Finder still shows it, and it downloads again when it is opened. So
/// freeing does not go through the Trash, since there is nothing to put back.
public struct CloudFile: Sendable, Hashable, Identifiable {
    public let url: URL
    public let name: String
    /// The folder under `Mobile Documents` it belongs to, in readable form: "iCloud Drive", "Pages".
    public let container: String
    /// What removing the local copy frees: less than the file's length when it is stored compressed, and nothing
    /// when a clone shares its blocks.
    public let size: Int64
    public let modified: Date?
    /// The picture on one of the displays' desktop, which macOS keeps open while it is shown, so its download cannot be
    /// removed then.
    public var isDesktopPicture = false
    /// Why Peel doesn't recommend removing this download, or nil.
    public var heldBack: HoldBack?

    public var id: URL { url }

    public var isRecommended: Bool {
        !isDesktopPicture && heldBack == nil
    }
}

extension Collection where Element == CloudFile {
    public var selectableRows: SelectableRows<URL> {
        SelectableRows(rows: map(\.url), selectable: map(\.url), recommended: filter(\.isRecommended).map(\.url))
    }
}

/// What one scan of iCloud Drive found, and whether the scan stopped early or could not read the folder.
public struct CloudScan: Sendable {
    public var files: [CloudFile] = []
    /// Why the list isn't all there is, and nil when it is.
    public var cutShort: CutShort?
    /// iCloud Drive could not be read, and nothing was found in the folders of the home it keeps either: what happens
    /// without Full Disk Access.
    public var couldNotRead = false
    /// How many downloads were left out because another copy on this Mac shares their space: each takes at least
    /// `CloudStorage.minimumSize` on disk, yet removing it would free less.
    public var sharedDownloads = 0
    public var folders: [CloudFolder] = []
    /// iCloud Drive was never set up for this account: the folder iCloud keeps in the home isn't there.
    public var isNotSetUp = false
    /// The folders of the home iCloud Drive keeps that macOS would not let Peel read: Desktop, Documents.
    public var unreadableFolders: [String] = []
    /// The folders inside, and the documents saved as packages, that could not be read, so nothing in them is listed.
    public var notRead: [URL] = []
    /// iCloud Drive's own folder could not be read, so the list holds only what is in the folders of the home it keeps.
    public var readOnlyTheHomesFolders = false
    public var needsFullDiskAccess = false

    public enum CutShort: Sendable, Equatable {
        /// The walk ran out of time or was stopped before it read everything.
        case ranOutOfTime
        /// The walk read everything and kept the biggest files, `CloudStorage.maximumFiles` of them.
        case listIsFull
    }
}

/// A file that was not freed, and why.
public struct CloudRefusal: Sendable, Hashable, Identifiable {
    public enum Reason: Sendable, Hashable {
        /// Nothing is at its path anymore.
        case gone
        /// It was edited after the scan.
        case editedSinceScan
        /// Its download is no longer on this Mac.
        case notDownloaded
        /// A newer version waits in iCloud than the one on this Mac.
        case olderVersion
        /// iCloud doesn't have all of it yet.
        case notUploaded
        /// It has versions in conflict iCloud hasn't settled.
        case inConflict
        /// Its syncing is paused.
        case syncPaused
        /// iCloud couldn't upload it. The value is what macOS said.
        case uploadFailed(String)
        /// Excluded in Settings since the scan, or the exclusions are not known, so it is left as a move to the
        /// Trash would be.
        case excluded
        /// Something holds the file, so macOS could not lock it to free its copy: the programs of this account that
        /// hold it open, when Peel finds any.
        case inUse(by: [String])
        /// Keep Downloaded came on for it since the scan, so iCloud would download it again.
        case keptDownloaded
        /// iCloud marked it as a download it keeps.
        case notRemovable
        /// It, or a file inside it, has several names on this Mac, so its download can't be removed
        /// (`NSFileProviderManager.h`: an eviction fails with `EMLINK`).
        case hasSeveralNames
        /// Peel couldn't read all of it as it was freed, so whether it changed since the scan isn't known.
        case couldNotBeRead
        /// macOS refused to free the file. The value is the error message it gave.
        case failed(String)
    }

    public let url: URL
    public let reason: Reason

    public var id: URL { url }
}

/// What freeing the local copies did.
public struct CloudFreeing: Sendable {
    public var freed: [CloudFile] = []
    public var refused: [CloudRefusal] = []
}

public enum CloudStorage {
    /// A file that frees less than this isn't worth a row in a list about space.
    public static let minimumSize: Int64 = 1_000_000
    /// The most files listed. The walk goes on past it, keeping the biggest files it finds, so a big file read late
    /// is not left out for smaller ones read first.
    public static let maximumFiles = 5_000
    /// How long each walk may take, in seconds: of `Mobile Documents`, and of each folder of the home iCloud Drive
    /// keeps, so a Documents folder of many small files costs the others nothing. A folder iCloud manages can stall a
    /// directory read for minutes, and a walk also reads the sync state of every file.
    public static let budget: TimeInterval = 20

    /// True only for a file whose local copy is current and already safely in iCloud. A file not yet uploaded,
    /// in conflict, with sync paused, or with an upload error is left alone: freeing it could remove the only copy.
    static func isSafeToFree(
        status: URLUbiquitousItemDownloadingStatus?,
        isUploaded: Bool?,
        isUploading: Bool?,
        hasConflicts: Bool?,
        isSyncPaused: Bool? = nil,
        uploadingError: (any Error)? = nil
    ) -> Bool {
        notSafeToFree(
            status: status, isUploaded: isUploaded, isUploading: isUploading, hasConflicts: hasConflicts,
            isSyncPaused: isSyncPaused, uploadingError: uploadingError
        ) == nil
    }

    /// Why iCloud's answer makes a download unsafe to remove, or nil when it is safe: the download is the current
    /// version, iCloud has all of it, nothing is in conflict, and syncing is neither paused nor failing.
    static func notSafeToFree(
        status: URLUbiquitousItemDownloadingStatus?,
        isUploaded: Bool?,
        isUploading: Bool?,
        hasConflicts: Bool?,
        isSyncPaused: Bool?,
        uploadingError: (any Error)?
    ) -> CloudRefusal.Reason? {
        if let uploadingError { return .uploadFailed(uploadingError.localizedDescription) }
        if isSyncPaused == true { return .syncPaused }
        if hasConflicts == true { return .inConflict }
        if isUploaded != true || isUploading == true { return .notUploaded }
        return switch status {
        case .current: nil
        case .downloaded: .olderVersion
        default: .notDownloaded
        }
    }

    static func notSafeToFree(_ values: URLResourceValues) -> CloudRefusal.Reason? {
        notSafeToFree(
            status: values.ubiquitousItemDownloadingStatus,
            isUploaded: values.ubiquitousItemIsUploaded,
            isUploading: values.ubiquitousItemIsUploading,
            hasConflicts: values.ubiquitousItemHasUnresolvedConflicts,
            isSyncPaused: values.ubiquitousItemIsSyncPaused,
            uploadingError: values.ubiquitousItemUploadingError
        )
    }

    /// What the walk reads of every entry: whether it is a file or a package, and when it changed.
    static let entryKeys: Set<URLResourceKey> = [.isRegularFileKey, .isPackageKey, .contentModificationDateKey]

    /// iCloud's six answers, which `notSafeToFree(_:)` reads. They cost most of an entry, so the walk asks them only of
    /// what may be listed.
    static let cloudKeys: Set<URLResourceKey> = [
        .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey,
        .ubiquitousItemHasUnresolvedConflictsKey, .ubiquitousItemIsSyncPausedKey, .ubiquitousItemUploadingErrorKey,
    ]

    /// The resource keys `free(_:)` reads again for each file.
    static let keys = entryKeys.union(cloudKeys)

    static func isSafeToFree(_ values: URLResourceValues) -> Bool {
        notSafeToFree(values) == nil
    }

    @concurrent
    public static func downloaded(
        home: URL = .homeDirectory,
        minimumSize: Int64 = CloudStorage.minimumSize,
        exclusions: Exclusions = .none,
        desktopPictures: Set<URL> = [],
        within budget: TimeInterval = CloudStorage.budget
    ) async -> CloudScan {
        await downloaded(
            home: home, minimumSize: minimumSize, exclusions: exclusions, desktopPictures: desktopPictures,
            within: budget, isDataless: FileSize.isDataless(_:)
        )
    }

    @concurrent
    static func downloaded(
        home: URL,
        minimumSize: Int64,
        exclusions: Exclusions,
        desktopPictures: Set<URL>,
        within budget: TimeInterval,
        while isAsked: @escaping @Sendable () -> Bool = AppDataQuestion.isOnScreen,
        isSafe: @escaping @Sendable (URLResourceValues) -> Bool = isSafeToFree(_:),
        isDataless: @escaping @Sendable (URL) -> Bool
    ) async -> CloudScan {
        let collector = Collector()
        let scan = ScanCount.current
        func walk(_ folder: URL?) async -> Bool {
            await SlowRead.answer(within: budget, while: isAsked) { isGivenUp in
                collect(
                    home: home,
                    minimumSize: minimumSize,
                    exclusions: exclusions,
                    desktopPictures: desktopPictures,
                    keptInTheHome: folder,
                    into: collector,
                    countingFor: scan,
                    isSafe: isSafe,
                    isDataless: isDataless,
                    unless: isGivenUp
                )
                return true
            } != nil
        }
        var isWhole = await walk(nil)
        let kept = await SlowRead.answer(within: budget, while: isAsked) { _ in foldersKeptInTheHome(home: home) }
        if kept == nil { isWhole = false }
        for folder in kept ?? [] {
            let finished = await walk(folder)
            isWhole = isWhole && finished
        }
        let collected = collector.collected
        let wasRefused = collected.couldNotRead || !collected.unreadableFolders.isEmpty
        return CloudScan(
            files: collected.files.sorted { $0.size > $1.size },
            cutShort: isWhole ? collected.cutShort : .ranOutOfTime,
            couldNotRead: collected.couldNotRead && collected.files.isEmpty,
            sharedDownloads: collected.sharedDownloads,
            folders: folders(of: collected.files, home: home),
            isNotSetUp: !isSetUp(home: home),
            unreadableFolders: collected.unreadableFolders,
            notRead: collected.notRead,
            readOnlyTheHomesFolders: collected.couldNotRead && !collected.files.isEmpty,
            needsFullDiskAccess: wasRefused
                && FullDiskAccess.wouldOpen(anyOf: [home.appending(path: "Library/Mobile Documents")] + (kept ?? []))
        )
    }

    /// The folders of the home iCloud Drive keeps: Desktop and Documents, which System Settings turns on together.
    /// macOS leaves them where they are and puts a link to each in iCloud Drive, where Finder shows it
    /// (`NSFileProviderKnownFolders.h`), so the link says so, and a walk of iCloud Drive doesn't go through it.
    static func foldersKeptInTheHome(home: URL) -> [URL] {
        let drive = home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
        return ["Desktop", "Documents"].compactMap { name in
            let link = drive.appending(path: name).path(percentEncoded: false)
            let folder = home.appending(path: name, directoryHint: .isDirectory)
            guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: link) else { return nil }
            // Compared as items, so the home written another way in the link still names its own folder.
            return ItemKey(URL(filePath: destination, relativeTo: drive)) == ItemKey(folder) ? folder : nil
        }
    }

    /// What the walk has gathered so far, written by the thread that walks and read once it stops or the
    /// budget runs out.
    final class Collector: Sendable {
        struct Collected {
            var files: [CloudFile] = []
            var cutShort: CloudScan.CutShort?
            var couldNotRead = false
            var sharedDownloads = 0
            var unreadableFolders: [String] = []
            var notRead: [URL] = []
        }

        private let state = Mutex(Collected())
        private let maximum: Int

        init(maximum: Int = CloudStorage.maximumFiles) {
            self.maximum = maximum
        }

        var collected: Collected { state.withLock { $0 } }

        /// Adds `file` to the list. Once the list is full, `file` takes the place of the smallest one when it is
        /// bigger, and the list says it is not all there is. The list is a min heap by size, so the smallest is
        /// always first.
        func add(_ file: CloudFile) {
            state.withLock { collected in
                if collected.files.count < maximum {
                    collected.files.append(file)
                    Self.siftUp(&collected.files, from: collected.files.count - 1)
                    return
                }
                if collected.cutShort == nil { collected.cutShort = .listIsFull }
                guard let smallest = collected.files.first, file.size > smallest.size else { return }
                collected.files[0] = file
                Self.siftDown(&collected.files, from: 0)
            }
        }

        private static func siftUp(_ files: inout [CloudFile], from start: Int) {
            var child = start
            while child > 0 {
                let parent = (child - 1) / 2
                guard files[child].size < files[parent].size else { return }
                files.swapAt(child, parent)
                child = parent
            }
        }

        private static func siftDown(_ files: inout [CloudFile], from start: Int) {
            var parent = start
            while true {
                let left = 2 * parent + 1, right = left + 1
                var smallest = parent
                if left < files.count, files[left].size < files[smallest].size { smallest = left }
                if right < files.count, files[right].size < files[smallest].size { smallest = right }
                guard smallest != parent else { return }
                files.swapAt(parent, smallest)
                parent = smallest
            }
        }

        func ranOutOfTime() {
            state.withLock { $0.cutShort = .ranOutOfTime }
        }

        func unreadable() {
            state.withLock { $0.couldNotRead = true }
        }

        func unreadable(_ folder: URL) {
            let name = FileManager.default.displayName(atPath: folder.path(percentEncoded: false))
            state.withLock { $0.unreadableFolders.append(name) }
        }

        func notRead(_ url: URL) {
            state.withLock { $0.notRead.append(url) }
        }

        func leftOutAsShared() {
            state.withLock { $0.sharedDownloads += 1 }
        }
    }

    /// Walks iCloud Drive, or `folder` of the home that it keeps, and adds each file worth freeing to `collector`,
    /// until `isGivenUp` says to stop. Only iCloud can say a file is safely there, so a test says it through `isSafe`.
    static func collect(
        home: URL,
        minimumSize: Int64,
        exclusions: Exclusions,
        desktopPictures: Set<URL> = [],
        keptInTheHome folder: URL? = nil,
        into collector: Collector,
        countingFor scan: ScanCount?,
        isSafe: (URLResourceValues) -> Bool = isSafeToFree(_:),
        isPinned: (URL) -> Bool = isPinned(_:),
        isDataless: (URL) -> Bool = FileSize.isDataless(_:),
        unless isGivenUp: () -> Bool
    ) {
        let cloud = home.appending(path: "Library/Mobile Documents", directoryHint: .isDirectory)
        let root = folder ?? cloud
        guard !exclusions.excludes(root) else { return }
        let rootPath = PathPattern.comparablePath(of: root)
        let pictures = Set(desktopPictures.map(PathPattern.comparablePath))
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(entryKeys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { url, error in
                // What is missing is no refusal: a root that isn't there means iCloud Drive was never set up, and
                // a folder inside went away during the walk. Without Full Disk Access nothing under the root can
                // be read.
                let isMissing =
                    (error as NSError).domain == NSCocoaErrorDomain
                    && (error as NSError).code == NSFileReadNoSuchFileError
                guard !isMissing else { return true }
                if PathPattern.comparablePath(of: url) != rootPath {
                    collector.notRead(url)
                } else if let folder {
                    collector.unreadable(folder)
                } else {
                    collector.unreadable()
                }
                return true
            }
        ) else {
            collector.unreadable()
            return
        }

        func key(_ url: URL) -> String {
            let path = url.path(percentEncoded: false)
            return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }
        var container = folder == nil ? "" : containerName(of: cloud.appending(path: "com~apple~CloudDocs"), under: cloud)
        var isICloudDrive = folder != nil
        // The folders Keep Downloaded is on for, itself or through a folder above.
        var pinnedFolders: Set<String> = []
        let isAllPinned = folder.map(isPinned) == true
        for case let url as URL in enumerator {
            guard !isGivenUp() else {
                collector.ranOutOfTime()
                return
            }
            scan?.add(1)
            // Each folder directly in Mobile Documents is one container, named once for everything inside it.
            if folder == nil, enumerator.level == 1 {
                container = containerName(of: url, under: root)
                isICloudDrive = url.lastPathComponent == "com~apple~CloudDocs"
            }
            // Of an app's container Finder shows only `Documents`; the rest is the app's own data.
            let isAppsOwnData = enumerator.level == 2 && !isICloudDrive
                && url.lastPathComponent.caseInsensitiveCompare("Documents") != .orderedSame
            if isAppsOwnData || exclusions.excludes(url) || isDataless(url) {
                // `skipDescendants()` after a file would skip the next folder.
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard let values = try? url.resourceValues(forKeys: entryKeys) else { continue }
            let isInAPinnedFolder = isAllPinned || pinnedFolders.contains(key(url.deletingLastPathComponent()))
            guard values.isRegularFile == true || values.isPackage == true else {
                if isInAPinnedFolder || isPinned(url) { pinnedFolders.insert(key(url)) }
                continue
            }
            // A file is measured first, which is cheap; a package, measured by a walk of its own, is asked first.
            let isFile = values.isRegularFile == true
            func isSafeNow() -> Bool { (try? url.resourceValues(forKeys: cloudKeys)).map(isSafe) == true }
            if !isFile, !isSafeNow() { continue }
            let measured = isFile
                ? (
                    size: ReclaimableSpace.of(url), taken: ReclaimableSpace.allocated(url),
                    modified: values.contentModificationDate
                )
                : package(url, values, exclusions: exclusions, countingFor: scan, unless: isGivenUp)
            guard let measured else {
                if isGivenUp() {
                    collector.ranOutOfTime()
                    return
                }
                if !exclusions.holds(url) { collector.notRead(url) }
                continue
            }
            guard measured.size >= minimumSize else {
                if measured.taken >= minimumSize, !isFile || isSafeNow() { collector.leftOutAsShared() }
                continue
            }
            if isFile, !isSafeNow() { continue }

            let file = CloudFile(
                url: url,
                name: shownName(of: url),
                container: container,
                size: measured.size,
                modified: measured.modified,
                isDesktopPicture: pictures.contains(PathPattern.comparablePath(of: url)),
                heldBack: isInAPinnedFolder || isPinned(url) ? .keptDownloaded
                    : holdsSecrets(url, below: root) ? .opensOnlyOnline
                    : isICloudDrive ? nil : .inAnAppsICloudFolder
            )
            collector.add(file)
        }
    }

    /// Whether iCloud Drive was ever set up for the account of `home`: iCloud makes `~/Library/Mobile Documents` then.
    public static func isSetUp(home: URL = .homeDirectory) -> Bool {
        home.appending(path: "Library/Mobile Documents", directoryHint: .isDirectory).isRealFolder
    }

    /// Whether `url`, or a folder it sits in below `root`, is named as a password database or a wallet's keys are.
    static func holdsSecrets(_ url: URL, below root: URL) -> Bool {
        let names = PathComponents.of(url.path(percentEncoded: false))
            .dropFirst(PathComponents.of(root.path(percentEncoded: false)).count)
        return names.contains { FileSize.isPasswordDatabase($0) }
            || names.dropLast().contains { FileSize.isWallet($0, isAFile: false) }
            || names.last.map { FileSize.isWallet($0) } == true
    }

    /// Whether Keep Downloaded is on for `url` in Finder: FileProvider keeps it as the extended attribute
    /// `com.apple.fileprovider.pinned`, whose stored name carries flags after a `#` (`xattr_name_with_flags(3)`).
    static func isPinned(_ url: URL) -> Bool {
        let path = url.path(percentEncoded: false)
        let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return false }
        var names = [CChar](repeating: 0, count: size)
        guard listxattr(path, &names, size, XATTR_NOFOLLOW) == size else { return false }
        let pinned = "com.apple.fileprovider.pinned"
        return names.split(separator: 0).contains { name in
            let text = String(decoding: name.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            return text == pinned || text.hasPrefix(pinned + "#")
        }
    }

    /// Whether Keep Downloaded is on for `url` or for a folder it sits in.
    static func isKeptDownloaded(_ url: URL, isPinned: (URL) -> Bool) -> Bool {
        var place = url
        while place.pathComponents.count > 1 {
            if isPinned(place) { return true }
            place = place.deletingLastPathComponent()
        }
        return false
    }

    /// Frees the local copies of `files`, one at a time. Each file is checked again first, against `exclusions` as
    /// they are now as well: the list may have been on screen for hours, and a file edited since then may exist in
    /// its newest form only on the local disk.
    @discardableResult
    @concurrent
    public static func free(_ files: [CloudFile], exclusions: Exclusions) async -> CloudFreeing {
        await free(files, exclusions: exclusions, whyNotSafe: notSafeToFree(_:))
    }

    @concurrent
    static func free(
        _ files: [CloudFile],
        exclusions: Exclusions,
        whyNotSafe: @escaping @Sendable (URLResourceValues) -> CloudRefusal.Reason?,
        evict: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.evictUbiquitousItem(at: $0) },
        isPinned: @escaping @Sendable (URL) -> Bool = isPinned(_:)
    ) async -> CloudFreeing {
        let isStopped = Atomic(false)
        let counted = MoveCount.current
        let quality = QualityOfService(Task.currentPriority)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // iCloud can keep one file for minutes, and a thread of Swift's pool held that long holds up every
                // other scan, so this runs on a thread of its own, as a walk does.
                let thread = Thread {
                    continuation.resume(returning: freeInTurn(
                        files, exclusions: exclusions, whyNotSafe: whyNotSafe, evict: evict, isPinned: isPinned,
                        counted: counted, isStopped: { isStopped.load(ordering: .relaxed) }
                    ))
                }
                thread.qualityOfService = quality
                thread.stackSize = 512 * 1_024
                thread.start()
            }
        } onCancel: {
            isStopped.store(true, ordering: .relaxed)
        }
    }

    private static func freeInTurn(
        _ files: [CloudFile],
        exclusions: Exclusions,
        whyNotSafe: (URLResourceValues) -> CloudRefusal.Reason?,
        evict: (URL) throws -> Void,
        isPinned: (URL) -> Bool,
        counted: MoveCount?,
        isStopped: () -> Bool
    ) -> CloudFreeing {
        var done = CloudFreeing()
        for file in files {
            // A stop lets the file iCloud is answering for finish, and nothing after it starts.
            if isStopped() { break }
            guard exclusions.isKnown, !exclusions.excludes(file.url) else {
                done.refused.append(CloudRefusal(url: file.url, reason: .excluded))
                continue
            }
            var url = file.url
            url.removeAllCachedResourceValues()
            let values: URLResourceValues
            do {
                values = try url.resourceValues(forKeys: keys)
            } catch {
                let why = url.isMissing ? .gone : reason(for: error, at: file.url)
                done.refused.append(CloudRefusal(url: file.url, reason: why))
                continue
            }
            if let notSafe = whyNotSafe(values) {
                done.refused.append(CloudRefusal(url: file.url, reason: notSafe))
                continue
            }
            if values.isPackage == true, exclusions.holds(url) {
                done.refused.append(CloudRefusal(url: file.url, reason: .excluded))
                continue
            }
            let modified: Date?
            if values.isRegularFile == true {
                modified = values.contentModificationDate
            } else if values.isPackage == true {
                // Something excluded inside was refused above, so a package that gives no answer couldn't be read.
                guard let measured = package(url, values, exclusions: exclusions, unless: { false }) else {
                    done.refused.append(CloudRefusal(url: file.url, reason: .couldNotBeRead))
                    continue
                }
                modified = measured.modified
            } else {
                modified = nil
            }
            // A date that can't be read, now or at the scan, never says the file is as it was.
            guard let modified, modified == file.modified else {
                done.refused.append(CloudRefusal(url: file.url, reason: .editedSinceScan))
                continue
            }
            // A row the scan already held back for this is the person's choice.
            if file.heldBack != .keptDownloaded, isKeptDownloaded(file.url, isPinned: isPinned) {
                done.refused.append(CloudRefusal(url: file.url, reason: .keptDownloaded))
                continue
            }
            do {
                try evict(file.url)
                done.freed.append(file)
                counted?.add(1)
            } catch {
                done.refused.append(CloudRefusal(url: file.url, reason: reason(for: error, at: file.url)))
            }
        }
        return done
    }

    /// The name Finder shows. An app is named as `AppInspector` names it, since asking the system for the name of
    /// an app Launch Services doesn't know there registers it.
    static func shownName(of url: URL) -> String {
        url.isNamedAsAnApp
            ? AppInspector.displayName(of: url)
            : FileManager.default.displayName(atPath: url.path(percentEncoded: false))
    }

    /// Why freeing a file failed, from what `NSFileProviderError.h` says of an eviction, and macOS's own message for
    /// anything else. A program holding the file answers `NSFileLockingError` or `EBUSY`.
    static func reason(
        for error: any Error, at url: URL? = nil, holders: (URL) -> [String] = { OpenFiles().holders(of: $0) }
    ) -> CloudRefusal.Reason {
        let error = error as NSError
        switch (error.domain, error.code) {
        case (NSCocoaErrorDomain, CocoaError.fileLocking.rawValue), (NSPOSIXErrorDomain, Int(EBUSY)):
            return .inUse(by: url.map(holders) ?? [])
        case (NSFileProviderErrorDomain, NSFileProviderError.Code.unsyncedEdits.rawValue):
            return .notUploaded
        case (NSFileProviderErrorDomain, NSFileProviderError.Code.nonEvictable.rawValue):
            return .notRemovable
        case (NSPOSIXErrorDomain, Int(EMLINK)):
            return .hasSeveralNames
        case (NSFileProviderErrorDomain, NSFileProviderError.Code.nonEvictableChildren.rawValue):
            return error.underlyingErrors.first.map { reason(for: $0, at: url, holders: holders) } ?? .notRemovable
        default:
            return .failed(error.localizedDescription)
        }
    }

    /// A document saved as a package, which iCloud keeps as one item: what removing its download frees, what it takes
    /// on disk, and the newest date of anything inside, since editing a file inside leaves the package's own date as
    /// it was. Nil for a package with something excluded inside, one that could not be read whole, or a walk that
    /// was stopped.
    static func package(
        _ url: URL,
        _ values: URLResourceValues,
        exclusions: Exclusions,
        countingFor scan: ScanCount? = nil,
        unless isStopped: () -> Bool
    ) -> (size: Int64, taken: Int64, modified: Date?)? {
        guard !exclusions.holds(url), let contents = FileSize.walk(url, countingFor: scan, unless: isStopped),
              !contents.couldNotBeRead
        else { return nil }
        let modified = [values.contentModificationDate, contents.newestChange].compactMap(\.self).max()
        return (contents.size, contents.taken, modified)
    }

    /// "iCloud Drive" for `com~apple~CloudDocs`; for an app's folder the name macOS shows, else the identifier's last
    /// part, so `iCloud~com~acme~App` reads "App".
    static func containerName(of url: URL, under root: URL) -> String {
        let rootNames = PathComponents.of(PathPattern.comparablePath(of: root))
        let names = PathComponents.of(PathPattern.comparablePath(of: url))
        guard names.count > rootNames.count, names.starts(with: rootNames) else { return "" }
        let folder = names[rootNames.count]

        if folder == "com~apple~CloudDocs" {
            // Finder's name for the folder, in the user's language (iCloud云盘 in Simplified Chinese), for search.
            let shown = FileManager.default.displayName(
                atPath: root.appending(path: folder).path(percentEncoded: false)
            )
            return shown == folder ? "iCloud Drive" : shown
        }
        let container = root.appending(path: folder, directoryHint: .isDirectory)
        if let shown = try? container.resourceValues(forKeys: [.ubiquitousItemContainerDisplayNameKey])
            .ubiquitousItemContainerDisplayName, !shown.isEmpty {
            return shown
        }
        var name = folder.replacingOccurrences(of: "~", with: ".")
        if let range = name.range(of: "iCloud.") { name = String(name[range.upperBound...]) }
        // Only the last part is kept. The rest, such as the team prefix in "F3LWYJ7GM7.com.apple.garageband10",
        // means nothing to the user.
        let parts = name.split(separator: ".")
        return parts.last.map(String.init) ?? folder
    }
}
