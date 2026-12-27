import CryptoKit
import Darwin
import Foundation
import PeelPrivileged

/// Finds folders whose whole contents are identical. It lists the folders itself instead of reusing the file
/// scan, which keeps one candidate per inode and so cannot tell what a folder holds. Anything the walk cannot
/// look at leaves its folder, and every folder above it, out of the comparison.
struct FolderDuplicates: Sendable {
    private static let depthLimit = 64

    private let exclusions: Exclusions
    private let managed: Set<String>
    private let neverProjects: Set<String>
    private let isKeptByATool: @Sendable (URL) -> Bool
    private let appsFolders: AppsOwnFolders
    /// The folders the person keeps, as `DuplicateFinder.path(of:)` writes them.
    private let keptFolders: Set<String>
    private let isDataless: @Sendable (URL) -> Bool
    private let synced = SyncedFolders()

    init(
        managed: Set<String> = [],
        exclusions: Exclusions = .none,
        neverProjects: Set<String> = [],
        isKeptByATool: @escaping @Sendable (URL) -> Bool = { _ in false },
        appsFolders: AppsOwnFolders = AppsOwnFolders(),
        keptFolders: Set<String> = [],
        isDataless: @escaping @Sendable (URL) -> Bool = { FileSize.isDataless($0) }
    ) {
        self.managed = managed
        self.exclusions = exclusions
        self.neverProjects = neverProjects
        self.isKeptByATool = isKeptByATool
        self.appsFolders = appsFolders
        self.keptFolders = keptFolders
        self.isDataless = isDataless
    }

    /// Built by one walk, then read and filled in by the comparison that waited for it, never by two at once.
    private final class Folder: @unchecked Sendable {
        let url: URL
        let identity: FileIdentity
        /// A package, such as an app, a hidden folder, or a folder inside one of them: compared as part of the
        /// folder around it, and never offered on its own. Nothing here checks whether an app is running, and the
        /// file scan leaves hidden items out on purpose, since a hidden folder is a tool's settings or data.
        let isNeverOffered: Bool
        var files: [(name: String, identity: FileIdentity)] = []
        var children: [(name: String, folder: Folder)] = []
        var isWhole = true
        var isProject = false
        var fileCount = 0
        var size: Int64 = 0
        /// Its files' lengths less their holes: `held` for the files listed here, `totalHeld` with every folder inside.
        var held: Int64 = 0
        var totalHeld: Int64 = 0
        var shape: SHA256.Digest?
        var heldBack: HoldBack?

        var isAnApps: Bool {
            AppWithItsOwnFolder.keeping(url.lastPathComponent) { mark in
                let names = mark.split(separator: "/", maxSplits: 1).map(String.init)
                let child = children.first { $0.name == names[0] }?.folder
                guard names.count > 1 else { return child != nil || files.contains { $0.name == names[0] } }
                return child?.files.contains { $0.name == names[1] } == true
            } != nil
        }

        init(url: URL, identity: FileIdentity, isNeverOffered: Bool) {
            self.url = url
            self.identity = identity
            self.isNeverOffered = isNeverOffered
        }
    }

    private struct ShapeKey: Hashable {
        let shape: SHA256.Digest
        let fileCount: Int
        let size: Int64
    }

    func groups(
        in roots: [URL],
        minimumSize: Int64,
        keepOrder: DuplicateFinder.KeepOrder,
        removalGuard: RemovalGuard,
        known: KnownDigests? = nil,
        progress: @escaping @Sendable (DuplicateScanProgress) -> Void
    ) async throws(CancellationError) -> [DuplicateFolderGroup] {
        let candidates = try await DuplicateFinder.walk { isGivenUp throws(CancellationError) in
            let listed = try self.listed(roots, isGivenUp: isGivenUp, progress: progress)
            return try self.candidates(in: listed, minimumSize: minimumSize, isGivenUp: isGivenUp)
        }
        guard !candidates.isEmpty else { return [] }

        let files = Self.files(in: candidates)
        let comparing = ReportThrottle()
        let sampled = await FileDigest.many(
            files,
            digest: { FileDigest.sample(of: $0.url, identity: $0.identity, known: known, isGivenUp: $1) }
        ) { completed in
            if comparing.allows(isLast: completed == files.count) {
                progress(.comparing(filesCompared: completed, filesToCompare: files.count))
            }
        }
        guard !Task.isCancelled else { throw CancellationError() }
        let samples = Self.table(sampled)
        let alike = grouped(candidates, by: samples).flatMap(\.folders)

        let toRead = Self.files(in: alike).filter { FileDigest.isSampled(size: $0.identity.size) }
        let reading = ReadProgress(
            bytesToRead: FileDigest.bytesToRead(toRead, known: known),
            report: progress
        )
        let read = await FileDigest.many(toRead) { file, isGivenUp in
            FileDigest.full(
                of: file.url, identity: file.identity, known: known, isGivenUp: isGivenUp, onRead: reading.add
            )
        }
        guard !Task.isCancelled else { throw CancellationError() }
        var contents = samples.filter { !FileDigest.isSampled(size: $0.key.size) }
        contents.merge(Self.table(read)) { _, verified in verified }

        let groups = grouped(alike, by: contents)
        // The guard asks the disk about every folder, so it is asked away from the scan's task, as the listing is.
        return try await DuplicateFinder.walk { isGivenUp throws(CancellationError) in
            try build(groups, keepOrder: keepOrder, removalGuard: removalGuard, isGivenUp: isGivenUp)
        }
    }

    /// Whether `folder` still holds exactly what the scan compared, listed again the same way. The exclusions and
    /// managed folders are not needed: a folder that held an excluded or managed item was never offered.
    static func holdsTheSameContents(_ folder: DuplicateFolder) -> Bool {
        let finder = FolderDuplicates(neverProjects: folder.neverProjects)
        return finder.listedAgain(folder.url).flatMap { finder.identity(of: $0) }?.hexadecimal == folder.contents
    }

    /// What each of `folders` holds, its bytes read again with no memory, and its entries then, status change times
    /// included; a folder anything in which can't be read is left out. Every folder is listed first and the files of
    /// all of them read in one round, so a folder that holds one large file doesn't hold up the others. The files' own
    /// digests come with it.
    static func readAgain(
        _ folders: [DuplicateFolder], onRead: @escaping @Sendable (Int) -> Void
    ) async -> (
        folders: [URL: (contents: SHA256.Digest, entries: SHA256.Digest)],
        files: [(identity: FileIdentity, digest: ContentDigest)]
    ) {
        typealias Listed = (url: URL, finder: FolderDuplicates, tree: Folder, entries: SHA256.Digest)
        let listed = await folders.concurrentMap(width: 4) { folder -> Listed? in
            await BlockingWork.run(onTheDiskOf: folder.url) { isGivenUp in
                let finder = FolderDuplicates(neverProjects: folder.neverProjects)
                guard let tree = finder.listedAgain(folder.url, isGivenUp: isGivenUp),
                      let entries = finder.identity(of: tree, exactly: true)
                else { return nil }
                return (folder.url, finder, tree, entries)
            } ?? nil
        }.compactMap(\.self)
        let read = await FileDigest.many(Self.files(in: listed.map(\.tree)), on: \.url) { file, isGivenUp in
            FileDigest.full(of: file.url, identity: file.identity, isGivenUp: isGivenUp, onRead: onRead)
        }
        let table = Self.table(read)
        var answers: [URL: (contents: SHA256.Digest, entries: SHA256.Digest)] = [:]
        for folder in listed {
            var known: [ObjectIdentifier: SHA256.Digest?] = [:]
            answers[folder.url] = folder.finder.content(of: folder.tree, using: table, known: &known).map {
                ($0, folder.entries)
            }
        }
        return (answers, read.map { ($0.item.identity, $0.digest) })
    }

    /// `folder`'s entries as they are now, status change times included.
    static func entries(of folder: DuplicateFolder) -> SHA256.Digest? {
        let finder = FolderDuplicates(neverProjects: folder.neverProjects)
        return finder.listedAgain(folder.url).flatMap { finder.identity(of: $0, exactly: true) }
    }

    private func listedAgain(_ url: URL, isGivenUp: () -> Bool = { false }) -> Folder? {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        return try? list(
            url, identity: FileIdentity(info), depth: 0, isNeverOffered: false, isGivenUp: isGivenUp, onListing: {}
        )
    }

    private func identity(of folder: Folder, exactly: Bool = false) -> SHA256.Digest? {
        guard folder.isWhole else { return nil }
        var hasher = SHA256()
        for (name, identity) in folder.files.sorted(by: { $0.name < $1.name }) {
            hasher.update(data: Self.field("f", name, exactly ? identity.allNumbers : identity.numbers))
        }
        for (name, child) in folder.children.sorted(by: { $0.name < $1.name }) {
            guard let digest = identity(of: child, exactly: exactly) else { return nil }
            hasher.update(data: Self.field("d", name, Array(digest)))
        }
        return hasher.finalize()
    }

    private func listed(
        _ roots: [URL],
        isGivenUp: () -> Bool,
        progress: (DuplicateScanProgress) -> Void
    ) throws(CancellationError) -> [Folder] {
        var listed: [Folder] = []
        var visited = Set<String>()
        var found = 0
        let listing = ReportThrottle()
        for root in roots.map({ $0.resolvingSymlinksInPath() })
        where visited.insert(DuplicateFinder.path(of: root)).inserted {
            var info = stat()
            guard lstat(root.path(percentEncoded: false), &info) == 0, info.st_mode & S_IFMT == S_IFDIR else {
                continue
            }
            let folder = try list(
                root, identity: FileIdentity(info), depth: 0, isNeverOffered: false, isGivenUp: isGivenUp
            ) {
                found += 1
                if listing.allows(isLast: false) { progress(.listing(foldersFound: found)) }
            }
            listed.append(folder)
        }
        progress(.listing(foldersFound: found))
        return listed
    }

    private func list(
        _ url: URL,
        identity: FileIdentity,
        depth: Int,
        isNeverOffered: Bool,
        isGivenUp: () -> Bool,
        onListing: () -> Void
    ) throws(CancellationError) -> Folder {
        let folder = Folder(url: url, identity: identity, isNeverOffered: isNeverOffered)
        guard !isGivenUp() else { throw CancellationError() }
        onListing()
        // The listing and each entry get an autorelease pool of their own, or what Foundation reads for every entry
        // would pile up in memory until the walk ends.
        guard depth < Self.depthLimit, let contents = autoreleasepool(invoking: { entries(of: url, depth: depth) })
        else {
            folder.isWhole = false
            return folder
        }
        guard !contents.isProject else {
            folder.isProject = true
            return folder
        }
        // What a folder another app keeps in step holds would go from the other devices too.
        guard !synced.marksAFolder(contents.entries) else {
            folder.isWhole = false
            return folder
        }

        let device = identity.link.device
        for entry in contents.entries {
            switch autoreleasepool(invoking: { look(at: entry, on: device, isNeverOffered: isNeverOffered) }) {
            case .folder(let name, let identity, let isNeverOffered):
                let child = try list(
                    entry,
                    identity: identity,
                    depth: depth + 1,
                    isNeverOffered: isNeverOffered,
                    isGivenUp: isGivenUp,
                    onListing: onListing
                )
                guard !child.isProject else {
                    folder.isWhole = false
                    continue
                }
                folder.isWhole = folder.isWhole && child.isWhole
                folder.children.append((name, child))
            case .file(let name, let identity, let held):
                folder.files.append((name, identity))
                folder.held = folder.held.addingCapped(held)
            case .leftOut:
                folder.isWhole = false
            }
        }
        return folder
    }

    /// What `url` holds, or nil when it can't be listed or holds more than a scan reads, which leaves it, and every
    /// folder around it, out of the comparison. Its files are still compared one by one.
    private func entries(of url: URL, depth: Int) -> (entries: [URL], isProject: Bool)? {
        guard case .names(let names) = ScanReads.listing(of: url) else { return nil }
        let entries = names.map { url.appending(path: $0) }
        let isProject = depth > 0 && !neverProjects.contains(DuplicateFinder.path(of: url))
            && entries.contains { ProjectArtifacts.isMarker($0.lastPathComponent) }
        return (entries, isProject)
    }

    private enum Entry {
        case folder(name: String, identity: FileIdentity, isNeverOffered: Bool)
        case file(name: String, identity: FileIdentity, held: Int64)
        /// Something the comparison leaves out, and with it the folder around it.
        case leftOut
    }

    /// What `entry`, in a folder on `device`, is to the comparison: a folder on another device is another disk mounted
    /// there, no part of the folder chosen, which the walk of files leaves out too.
    private func look(at entry: URL, on device: dev_t, isNeverOffered: Bool) -> Entry {
        var info = stat()
        guard lstat(entry.path(percentEncoded: false), &info) == 0, !exclusions.excludes(entry) else { return .leftOut }
        switch info.st_mode & S_IFMT {
        case S_IFDIR:
            guard info.st_dev == device, !managed.contains(DuplicateFinder.path(of: entry)),
                  entry.lastPathComponent != "node_modules",
                  !DuplicateFinder.isAUserLibrary(entry),
                  !DuplicateFinder.isRepository(entry),
                  !isDataless(entry)
            else { return .leftOut }
            return .folder(
                name: entry.lastPathComponent,
                identity: FileIdentity(info),
                isNeverOffered: isNeverOffered || Self.isHidden(entry, info) || entry.isAPackage
                    || DuplicateFinder.isAnAppsDocument(entry)
            )
        case S_IFREG:
            guard info.st_flags & UInt32(SF_DATALESS) == 0, !entry.isInTheCloud else { return .leftOut }
            return .file(name: entry.lastPathComponent, identity: FileIdentity(info), held: ReclaimableSpace.held(info))
        default:
            return .leftOut
        }
    }

    /// A digest of the names and sizes in `folder`, so folders that cannot hold the same bytes are told apart
    /// without reading a file. It also fills in the folder's file count, size, and `totalHeld`.
    private func shape(of folder: Folder) -> SHA256.Digest {
        if let shape = folder.shape { return shape }
        var hasher = SHA256()
        var fileCount = folder.files.count
        var size = folder.files.map(\.identity.size).cappedSum
        var held = folder.held
        for (name, identity) in folder.files.sorted(by: { $0.name < $1.name }) {
            hasher.update(data: Self.field("f", name, Self.number(identity.size)))
        }
        for (name, child) in folder.children.sorted(by: { $0.name < $1.name }) {
            let digest = shape(of: child)
            fileCount += child.fileCount
            size = size.addingCapped(child.size)
            held = held.addingCapped(child.totalHeld)
            hasher.update(data: Self.field("d", name, Array(digest)))
        }
        folder.fileCount = fileCount
        folder.size = size
        folder.totalHeld = held
        let digest = hasher.finalize()
        folder.shape = digest
        return digest
    }

    private func touchesAnAppsFolder(_ folder: Folder) -> Bool {
        holdsAnAppsFolder(folder) || appsFolders.app(atOrAbove: folder.url) != nil
    }

    private func holdsAnAppsFolder(_ folder: Folder) -> Bool {
        folder.children.contains { $0.folder.isAnApps || holdsAnAppsFolder($0.folder) }
    }

    /// Whether `url` is, holds, or sits inside a folder the person keeps: offered whole, it would take a copy they
    /// keep. Its files are compared one by one instead.
    private func touchesAFolderYouKeep(_ url: URL) -> Bool {
        guard !keptFolders.isEmpty else { return false }
        let path = DuplicateFinder.path(of: url)
        return keptFolders.contains { PathComponents.isPath($0, atOrInside: path) }
            || DuplicateFinder.isInside(keptFolders, url)
    }

    /// Returns every whole, non-empty folder whose shape matches another's. A folder reached twice (through a
    /// link, or as a chosen folder inside another) counts once, known by its inode as a file is. `minimumSize`
    /// is a floor on the bytes a folder holds, as it is for a file.
    private func candidates(
        in roots: [Folder], minimumSize: Int64, isGivenUp: () -> Bool
    ) throws(CancellationError) -> [Folder] {
        var byShape: [ShapeKey: [Folder]] = [:]
        var seen = Set<FileIdentity.Link>()

        func visit(_ folder: Folder) {
            if folder.isWhole, !folder.isNeverOffered, folder.fileCount > 0, folder.totalHeld >= minimumSize,
               seen.insert(folder.identity.link).inserted {
                let key = ShapeKey(shape: shape(of: folder), fileCount: folder.fileCount, size: folder.size)
                byShape[key, default: []].append(folder)
            }
            for (_, child) in folder.children {
                visit(child)
            }
        }
        for root in roots {
            guard !isGivenUp() else { throw CancellationError() }
            // Fills in every folder's totals, which `visit` reads before it asks for a shape.
            _ = shape(of: root)
            visit(root)
        }
        var candidates: [Folder] = []
        for alike in byShape.values where alike.count > 1 {
            guard !isGivenUp() else { throw CancellationError() }
            // Offered whole, it would take what a tool or an app looks for there by name.
            let offered = alike.filter {
                !touchesAFolderYouKeep($0.url) && !isKeptByATool($0.url) && !touchesAnAppsFolder($0)
            }
            if offered.count > 1 { candidates += offered }
        }
        return candidates
    }

    private func grouped(
        _ folders: [Folder],
        by contents: [FileIdentity: ContentDigest]
    ) -> [(digest: SHA256.Digest, folders: [Folder])] {
        var byContent: [SHA256.Digest: [Folder]] = [:]
        var known: [ObjectIdentifier: SHA256.Digest?] = [:]
        for folder in folders {
            guard let digest = content(of: folder, using: contents, known: &known) else { continue }
            byContent[digest, default: []].append(folder)
        }
        return byContent.filter { $0.value.count > 1 }.map { (digest: $0.key, folders: $0.value) }
    }

    /// A digest of everything in `folder`, or nil when a file in it was not read. `known` keeps each folder's
    /// answer, since the folders inside a candidate are often candidates too.
    private func content(
        of folder: Folder,
        using contents: [FileIdentity: ContentDigest],
        known: inout [ObjectIdentifier: SHA256.Digest?]
    ) -> SHA256.Digest? {
        if let answer = known[ObjectIdentifier(folder)] { return answer }
        let answer = digest(of: folder, using: contents, known: &known)
        known[ObjectIdentifier(folder)] = answer
        return answer
    }

    private func digest(
        of folder: Folder,
        using contents: [FileIdentity: ContentDigest],
        known: inout [ObjectIdentifier: SHA256.Digest?]
    ) -> SHA256.Digest? {
        var hasher = SHA256()
        guard let extras = FileExtras.of(folder.url) else { return nil }
        hasher.update(data: Self.number(extras.count) + extras)
        for (name, identity) in folder.files.sorted(by: { $0.name < $1.name }) {
            guard let digest = contents[identity], let extras = FileExtras.of(folder.url.appending(path: name)) else {
                return nil
            }
            hasher.update(data: Self.field("f", name, digest.bytes + Self.number(extras.count) + extras))
        }
        for (name, child) in folder.children.sorted(by: { $0.name < $1.name }) {
            guard let digest = content(of: child, using: contents, known: &known) else { return nil }
            hasher.update(data: Self.field("d", name, Array(digest)))
        }
        return hasher.finalize()
    }

    /// Builds the groups to offer, keeping only the topmost folder of each identical tree, so two copies of one
    /// tree make one row, not a row for every folder in it.
    private func build(
        _ groups: [(digest: SHA256.Digest, folders: [Folder])],
        keepOrder: DuplicateFinder.KeepOrder,
        removalGuard: RemovalGuard,
        isGivenUp: () -> Bool
    ) throws(CancellationError) -> [DuplicateFolderGroup] {
        // The shallowest groups go first. A group whose folders all sit inside offered ones can never be a row, nor
        // change which folders are inside an offered one, so the guard is not asked about it.
        let shallowestFirst = groups.map { (depth: Self.depth(of: $0.folders), group: $0) }
            .sorted { $0.depth < $1.depth }.map(\.group)
        var allowed: [(digest: SHA256.Digest, folders: [Folder])] = []
        var offered: Set<String> = []
        for group in shallowestFirst where !group.folders.allSatisfy({ DuplicateFinder.isInside(offered, $0.url) }) {
            guard !isGivenUp() else { throw CancellationError() }
            let folders = group.folders.filter { removalGuard.allowsRemoval(of: $0.url) }
            for folder in folders {
                folder.heldBack = ParentAccess(folder.url.deletingLastPathComponent()).whyItStays(folder.url)
            }
            // A pair none of which can leave would hide the identical folders inside it, which may.
            guard folders.count > 1, folders.contains(where: { $0.heldBack == nil }) else { continue }
            allowed.append((group.digest, folders))
            offered.formUnion(folders.map { DuplicateFinder.path(of: $0.url) })
        }

        return allowed.compactMap { group -> DuplicateFolderGroup? in
            let topmost = group.folders.filter { !DuplicateFinder.isInside(offered, $0.url) }
            guard topmost.count > 1 else { return nil }
            let ranked = topmost.map { folder in
                let frees = Self.reclaimable(folder)
                let rank = keepOrder.rank(of: folder.url, identity: folder.identity, frees: frees)
                return (folder: folder, frees: frees, rank: rank)
            }
            let folders = ranked.sorted { $0.rank < $1.rank }.compactMap { duplicate($0.folder, frees: $0.frees) }
            let listed = DuplicateFolderGroup(id: group.digest.hexadecimal, folders: folders)
            return listed.isWorthListing ? listed : nil
        }
        .sorted { ($0.reclaimableSize, $0.size, $1.id) > ($1.reclaimableSize, $1.size, $0.id) }
    }

    private func duplicate(_ folder: Folder, frees: Int64) -> DuplicateFolder? {
        guard let contents = identity(of: folder), let entries = identity(of: folder, exactly: true) else { return nil }
        return DuplicateFolder(
            url: folder.url,
            fileCount: folder.fileCount,
            size: folder.size,
            reclaimableSize: frees,
            contents: contents.hexadecimal,
            entries: entries.hexadecimal,
            neverProjects: neverProjects,
            heldBack: folder.heldBack
        )
    }

    /// Whether the entry is hidden the way Finder hides it: a leading dot, or the hidden flag.
    private static func isHidden(_ url: URL, _ info: stat) -> Bool {
        url.lastPathComponent.hasPrefix(".") || info.st_flags & UInt32(UF_HIDDEN) != 0
    }

    private static func reclaimable(_ folder: Folder) -> Int64 {
        folder.files.map { ReclaimableSpace.of(folder.url.appending(path: $0.name)) }.cappedSum
            .addingCapped(folder.children.map { reclaimable($0.folder) }.cappedSum)
    }

    private static func files(in folders: [Folder]) -> [(url: URL, identity: FileIdentity)] {
        var seen = Set<FileIdentity>()
        var files: [(url: URL, identity: FileIdentity)] = []

        func visit(_ folder: Folder) {
            for (name, identity) in folder.files where seen.insert(identity).inserted {
                files.append((folder.url.appending(path: name), identity))
            }
            for (_, child) in folder.children {
                visit(child)
            }
        }
        for folder in folders {
            visit(folder)
        }
        return files
    }

    private static func table(
        _ digests: [(item: (url: URL, identity: FileIdentity), digest: ContentDigest)]
    ) -> [FileIdentity: ContentDigest] {
        Dictionary(digests.map { ($0.item.identity, $0.digest) }, uniquingKeysWith: { first, _ in first })
    }

    private static func depth(of folders: [Folder]) -> Int {
        folders.map { PathComponents.of(DuplicateFinder.path(of: $0.url)).count }.min() ?? 0
    }

    /// Encodes one entry as a tag, the name's length, the name, and `tail`. The length comes first so a name
    /// cannot be misread as the end of one entry and the start of the next.
    private static func field(_ tag: String, _ name: String, _ tail: [UInt8]) -> [UInt8] {
        var bytes = Array(tag.utf8)
        let name = Array(name.utf8)
        bytes += number(name.count)
        bytes += name
        bytes += tail
        return bytes
    }

    private static func number(_ value: some FixedWidthInteger) -> [UInt8] {
        withUnsafeBytes(of: UInt64(truncatingIfNeeded: value).littleEndian, Array.init)
    }
}

private extension FileIdentity {
    /// The numbers `holdsTheSameContents` compares.
    var numbers: [UInt8] {
        [UInt64(truncatingIfNeeded: link.device), UInt64(link.inode), UInt64(bitPattern: size),
         UInt64(truncatingIfNeeded: modificationTime), UInt64(truncatingIfNeeded: creationTime)]
            .flatMap { withUnsafeBytes(of: $0.littleEndian, Array.init) }
    }

    var allNumbers: [UInt8] {
        numbers + withUnsafeBytes(of: UInt64(truncatingIfNeeded: statusChangeTime).littleEndian, Array.init)
    }
}
