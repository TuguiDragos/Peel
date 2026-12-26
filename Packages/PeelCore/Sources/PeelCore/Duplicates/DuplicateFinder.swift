import Darwin
public import Foundation
internal import PeelPrivileged
import Synchronization
import UniformTypeIdentifiers

public struct DuplicateFinder: Sendable {
    private static let suggestedFolders = ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music"]
    /// Folders in the home folder that hold app data or files managed by the Music and TV libraries.
    /// The folders of the home that apps keep, each with why it isn't scanned.
    private static let managedFolders: [(folder: String, refusal: Refusal)] = [
        ("Library", .library), ("Music/Music", .mediaFolder(.music)), ("Music/iTunes", .mediaFolder(.music)),
        ("Movies/TV", .mediaFolder(.tv)),
    ]


    private let homeDirectory: URL
    private let exclusions: Exclusions
    private let digestMemory: DigestMemory?
    private let isDataless: @Sendable (URL) -> Bool
    private let setAside: (@Sendable (URL) -> Refusal?)?
    private let budget: TimeInterval

    /// Without a `digestMemory`, every file is read and no digest is saved, so tests never touch the user's
    /// saved digests.
    public init(
        homeDirectory: URL = .homeDirectory,
        exclusions: Exclusions = .none,
        digestMemory: DigestMemory? = nil
    ) {
        self.init(homeDirectory: homeDirectory, exclusions: exclusions, digestMemory: digestMemory) {
            FileSize.isDataless($0)
        }
    }

    /// `isDataless` stands in for a folder a file provider keeps only in the cloud, and `setAside` for what the disk
    /// says of a chosen folder before the walk, as a disk that never answers, which no test can make.
    init(
        homeDirectory: URL,
        exclusions: Exclusions,
        digestMemory: DigestMemory?,
        isDataless: @escaping @Sendable (URL) -> Bool,
        setAside: (@Sendable (URL) -> Refusal?)? = nil,
        budget: TimeInterval = FileSize.budget
    ) {
        self.exclusions = exclusions
        self.homeDirectory = homeDirectory.resolvingSymlinksInPath()
        self.digestMemory = digestMemory
        self.isDataless = isDataless
        self.setAside = setAside
        self.budget = budget
    }

    /// Asked of the home's disk alone, since the app opens with them: a link among them can lead to a silent one.
    public var defaultFolders: [URL] {
        Self.suggestedFolders
            .filter { homeDirectory.appending(path: $0, directoryHint: .notDirectory).isThere }
            .map { homeDirectory.appending(path: $0, directoryHint: .isDirectory) }
    }

    /// The apps of macOS that keep their media in a folder of the home.
    public enum MediaApp: Sendable, Hashable {
        case music, tv
    }

    /// Why a chosen folder is not scanned. `refusal(of:)` answers the first three for any folder, which is what
    /// `canScan` refuses; a scan adds the last two for a chosen folder it finds so.
    public enum Refusal: Sendable, Hashable {
        /// A place Peel protects, or a folder inside one, such as a photo library or a keychain.
        case protected
        /// The home's Library, or a folder in it, where apps keep their data.
        case library
        /// The folder where the Music or TV app keeps its media, or a folder in it.
        case mediaFolder(MediaApp)
        /// An app or another package, or a folder inside one: what is inside belongs to it.
        case inAPackage
        /// Outside the home folder, `/Users/Shared`, and the disks in `/Volumes`.
        case outsideTheHome
        /// On a disk mounted to be read only.
        case readOnlyDisk
        /// A repository, or a folder inside one, which the scan leaves alone.
        case insideARepository
        /// A folder Peel can't reach, and why.
        case unreachable(FolderReach)
    }

    /// Whether `folder` may be scanned: a folder in the home folder, in `/Users/Shared`, or on another writable
    /// volume. App data and system locations are refused. A folder that syncs to other devices, such as iCloud
    /// Drive or one another app keeps in step, is scanned, and each copy found in it is held back: a removal there
    /// reaches every device, so the scan shows such copies and never moves them.
    public func canScan(_ folder: URL) -> Bool {
        refusal(of: folder) == nil
    }

    /// Why `folder` may not be scanned, or nil. iCloud Drive and the folder where file providers keep their files
    /// are in the home's Library and protected data to the guard, which refuses each copy inside when the scan
    /// asks it; the scan shows those copies and never moves them, so neither rule refuses such a folder here.
    public func refusal(of folder: URL) -> Refusal? {
        let resolved = folder.resolvingSymlinksInPath()
        let path = Self.path(of: resolved)
        let home = Self.path(of: homeDirectory)
        if Self.isOrIsInsideAPackage(resolved) { return .inAPackage }
        let syncs = Self.isInACloudFolder(path)
        if !syncs, ProtectedData.refuses(path, home: home) { return .protected }
        if path.isInside(home) {
            if !syncs, let managed = Self.managedFolders.first(where: { path.isInside(home + "/" + $0.folder) }) {
                return managed.refusal
            }
        } else if !path.isInside("/Users/Shared"), !PathComponents.isPath(path, inside: "/Volumes") {
            return .outsideTheHome
        }
        let isReadOnly = (try? resolved.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
        return isReadOnly ? .readOnlyDisk : nil
    }

    /// `refusal(of:)` for each of `folders`, each asked on a thread of its own within the budget a measure has, so a
    /// folder on a network volume that stopped answering is refused as one that didn't answer and holds no thread.
    public func refusals(of folders: [URL]) async -> [Refusal?] {
        await judged(folders, by: refusal(of:)).map(\.reason)
    }

    /// What the list of folders shows of a chosen one: its name as Finder writes it, and why a scan would set it aside.
    public struct Look: Sendable {
        /// Nil when its disk did not answer.
        public let name: String?
        public let reason: Refusal?
    }

    public func look(at folder: URL) async -> Look {
        await SlowRead.answer(about: PathPattern.comparablePath(of: folder), within: budget) {
            Look(
                name: FileManager.default.displayName(atPath: folder.path(percentEncoded: false)),
                reason: reasonToSetAside(folder)
            )
        } ?? Look(name: nil, reason: .unreachable(.didNotAnswer))
    }

    /// What a scan learns of a chosen folder before its walk: why it is set aside, or the path it leads to.
    private struct Judged: Sendable {
        let reason: Refusal?
        let resolved: String
    }

    /// Asks `question` about each of `folders` on a thread of its own, within `budget`: one that doesn't answer in
    /// time, as a network volume that stopped answering, is one that didn't answer.
    private func judged(_ folders: [URL], by question: @escaping @Sendable (URL) -> Refusal?) async -> [Judged] {
        var judged: [Judged] = []
        for folder in folders {
            let answer = await SlowRead.answer(within: budget) { _ in
                let reason = question(folder)
                return Judged(
                    reason: reason, resolved: Self.path(of: reason == nil ? folder.resolvingSymlinksInPath() : folder)
                )
            }
            judged.append(answer ?? Judged(reason: .unreachable(.didNotAnswer), resolved: Self.path(of: folder)))
        }
        return judged
    }

    /// Why a scan would set `folder` aside, or nil: what `refusal(of:)` refuses, a folder that is not there, or a
    /// repository. It is what the scan asks of each chosen folder, and what the list of folders says beside one.
    public func reasonToSetAside(_ folder: URL) -> Refusal? {
        refusal(of: folder)
            ?? FolderReach.problem(with: folder).map(Refusal.unreachable)
            ?? (Self.isInsideARepository(folder, home: homeDirectory) ? .insideARepository : nil)
    }

    /// Whether `path` is in iCloud Drive, or in the folder where file providers keep their files.
    private static func isInACloudFolder(_ path: String) -> Bool {
        let names = PathComponents.of(path.lowercased())
        return zip(names, names.dropFirst()).contains { folder, inside in
            folder == "library" && ["mobile documents", "cloudstorage"].contains(inside)
        }
    }

    /// Runs a walk as `BlockingWork`, so a folder that never answers holds no thread of the scan's task: it throws
    /// once the task is canceled, and the walk, asking `isGivenUp`, stops.
    static func walk<T: Sendable>(
        _ walk: @escaping @Sendable (_ isGivenUp: @escaping @Sendable () -> Bool) throws(CancellationError) -> T
    ) async throws(CancellationError) -> T {
        let answer: Result<T, CancellationError>? = await BlockingWork.run { isGivenUp in
            do throws(CancellationError) { return .success(try walk(isGivenUp)) } catch { return .failure(error) }
        }
        guard case .success(let value)? = answer else { throw CancellationError() }
        return value
    }

    /// Whether `url`, or a folder it sits in, is what the scan never walks into: a package, a library, or a document
    /// its app keeps as a package.
    static func isOrIsInsideAPackage(_ url: URL) -> Bool {
        var folder = url.standardizedFileURL
        while folder.pathComponents.count > 1 {
            if folder.isAPackage || isAUserLibrary(folder) || isAnAppsDocument(folder) { return true }
            folder = folder.deletingLastPathComponent()
        }
        return false
    }

    /// Whether `url` is a photo, music, or video library. Its files belong to the library's app, so none of them
    /// is offered as a copy, whatever its bytes.
    static func isAUserLibrary(_ url: URL) -> Bool {
        ProtectedData.extensions.contains(url.pathExtension.lowercased())
    }

    /// Whether `url` is a document its app keeps as a package. Launch Services knows one as a package only while its
    /// app is installed, so these are named here, each from its maker, and a file inside one is never offered alone.
    static func isAnAppsDocument(_ url: URL) -> Bool {
        appDocuments.contains(url.pathExtension.lowercased())
    }

    private static let appDocuments: Set<String> = [
        // Logic Pro, "a package or a project folder": support.apple.com/guide/logicpro/lgcpce128e82
        "logicx",
        // MainStage, "concert package": support.apple.com/101568
        "mainstage",
        // Scrivener, "packages of files": scrivener.tenderapp.com/help/kb/macos/password-protecting-your-work
        "scriv",
        // DEVONthink, "databases are packages": its help, Repairing a defective database
        "dtbase2",
        // Capture One, "a .cocatalog package": support.captureone.com/hc/en-us/articles/11019291187997
        "cocatalog",
        // Lightroom Classic's preview caches beside a catalog:
        // helpx.adobe.com/lightroom-classic/desktop/kb/preference-file-and-other-file-locations.html
        "lrdata",
        // Parallels Desktop, "Show package content": kb.parallels.com/4680
        "pvm",
        // VMware Fusion, "a bundle format (also known as a package)": knowledge.broadcom.com/external/article/303392
        "vmwarevm",
        // UTM, conforming to `com.apple.package`: Platform/macOS/Info.plist in github.com/utmapp/UTM
        "utm",
        // VirtualBuddy, a "VirtualBuddy VM" package: VirtualBuddy/Info.plist in github.com/insidegui/VirtualBuddy
        "vbvm",
        // Viable, "its new .vimi bundles", from its maker:
        // eclecticlight.co/2023/08/15/macos-virtualisation-on-apple-silicon-major-changes-in-viable-beta-9
        "vimi",
    ]

    /// Finds folders whose whole contents are identical, then identical files. Files are compared by size, then
    /// by their first and last bytes, then by a SHA-256 of the whole file.
    @concurrent
    public func scan(
        _ options: DuplicateScanOptions,
        progress: @escaping @Sendable (DuplicateScanProgress) -> Void = { _ in }
    ) async throws(CancellationError) -> DuplicateScan {
        // Nothing is read before the exclusions are known, or what the person excluded would be read with the rest.
        guard exclusions.isKnown else {
            return DuplicateScan(groups: [], unreadableLocations: [], exclusionsNotKnown: true)
        }
        let environment = SearchEnvironment(homeDirectory: homeDirectory, rootDirectory: URL(filePath: "/"))
        let removalGuard = RemovalGuard(environment: environment, exclusions: exclusions)
        let toolsFolders = await DeveloperCaches.FoldersLeftToDeveloper.read(home: homeDirectory)
        let appsFolders = AppsOwnFolders()
        // A folder kept is searched too, or its copies of what is elsewhere would never be found.
        let chosenPaths = Set(options.folders.map(Self.path(of:)))
        let chosen = options.folders + options.keptFolders.filter { !chosenPaths.contains(Self.path(of: $0)) }
        // Each chosen folder is asked about on a thread of its own: one on a network volume that stopped answering is
        // set aside once the budget is spent, and holds none of the threads every task shares.
        let judged = zip(chosen, await judged(chosen, by: setAside ?? { reasonToSetAside($0) })).map { ($0, $1) }
        guard !Task.isCancelled else { throw CancellationError() }
        let skipped = judged.compactMap { folder, judged in
            judged.reason.map { DuplicateScan.FolderSetAside(url: folder, reason: $0) }
        }
        let searched = judged.filter { $0.1.reason == nil }
        let scannable = searched.map(\.0)
        let resolved = Dictionary(judged.map { (Self.path(of: $0.0), $0.1.resolved) }) { first, _ in first }
        let kept = Set(options.keptFolders.map { resolved[Self.path(of: $0)] ?? Self.path(of: $0) })
        let neverProjects = Self.neverProjects(resolved: searched.map(\.1.resolved), home: homeDirectory)
        // Saved even when the scan is stopped: the digests computed by then are still correct.
        let known = digestMemory?.load()
        defer { if let known { digestMemory?.save(known) } }

        // Folders are compared only when no file kind is chosen: a kind, such as images, applies to files alone.
        let folderGroups = options.kind == .any
            ? try await FolderDuplicates(
                managed: Self.managedPaths(home: homeDirectory),
                exclusions: exclusions,
                neverProjects: neverProjects,
                isKeptByATool: { toolsFolders.holdsWhatAToolKeeps($0) || toolsFolders.toolKeeping($0) != nil },
                appsFolders: appsFolders,
                keptFolders: kept,
                isDataless: isDataless
            ).groups(
                in: scannable,
                minimumSize: options.minimumSize,
                keepOrder: KeepOrder(home: homeDirectory),
                removalGuard: removalGuard,
                known: known,
                progress: progress
            )
            : []
        let spokenFor = Set(folderGroups.flatMap { $0.folders.map { Self.path(of: $0.url) } })

        let collected = try await Self.walk { isGivenUp throws(CancellationError) in
            try collect(
                options,
                in: scannable,
                spokenFor: spokenFor,
                neverProjects: neverProjects,
                isGivenUp: isGivenUp,
                progress: progress
            )
        }
        // Each file is read once, under the first of its names, and an excluded name is never read.
        var names: [FileIdentity.Link: [Candidate]] = [:]
        var files: [Candidate] = []
        for candidate in collected.candidates where exclusions.isKnown && !exclusions.excludes(candidate.url) {
            if names[candidate.identity.link] == nil { files.append(candidate) }
            names[candidate.identity.link, default: []].append(candidate)
        }
        let sameSize = Dictionary(grouping: files, by: \.identity.size).values.filter { $0.count > 1 }.flatMap { $0 }

        let comparing = ReportThrottle()
        let unread = FileDigest.Unread()
        let sampled = await FileDigest.many(
            sameSize,
            digest: {
                FileDigest.sample(of: $0.url, identity: $0.identity, known: known, isGivenUp: $1, unread: unread)
            }
        ) { completed in
            if comparing.allows(isLast: completed == sameSize.count) {
                progress(.comparing(filesCompared: completed, filesToCompare: sameSize.count))
            }
        }
        guard !Task.isCancelled else { throw CancellationError() }
        let synced = SyncedFolders()
        let everyName = names
        // The guard asks the disk about every copy, so it is asked away from the scan's task, as the walk is.
        let sampledGroups = try await Self.walk { isGivenUp throws(CancellationError) in
            try Self.movable(
                Self.grouped(sampled),
                names: everyName,
                refusal: removalGuard.refusal(of:),
                syncKeeper: { Self.isInACloudFolder(Self.path(of: $0)) ? .cloud : synced.keeper(of: $0) },
                isGivenUp: isGivenUp
            )
        }
        let finalGroups = sampledGroups.filter { !FileDigest.isSampled(size: $0[0].item.identity.size) }

        let toVerify = sampledGroups.filter { FileDigest.isSampled(size: $0[0].item.identity.size) }
            .flatMap { $0.map(\.item) }
        let reading = ReadProgress(
            bytesToRead: FileDigest.bytesToRead(toVerify.map { (url: $0.url, identity: $0.identity) }, known: known),
            report: progress
        )
        let verified = await FileDigest.many(toVerify) { candidate, isGivenUp in
            FileDigest.full(
                of: candidate.url, identity: candidate.identity, known: known, isGivenUp: isGivenUp,
                onRead: reading.add, unread: unread
            )
        }
        guard !Task.isCancelled else { throw CancellationError() }

        // What each copy keeps and frees is read from the disk too.
        let unreadable = collected.unreadableLocations
        let made = try await Self.walk { [listing = FullDiskAccess.listing] isGivenUp throws(CancellationError) in
            var groups: [DuplicateGroup] = []
            var folders: [URL: ParentAccess] = [:]
            let keeper = { (copy: URL) in
                toolsFolders.toolKeeping(copy).map(CopyKeeper.developerTool)
                    ?? appsFolders.app(atOrAbove: copy.deletingLastPathComponent()).map(CopyKeeper.app)
            }
            for members in finalGroups + Self.grouped(verified) {
                guard !isGivenUp() else { throw CancellationError() }
                if let group = makeGroup(members, keptBy: keeper, kept: kept, folders: &folders) {
                    groups.append(group)
                }
            }
            let wouldOpen = FullDiskAccess.wouldOpen(anyOf: unreadable, listing: listing)
            return (groups: groups, needsFullDiskAccess: wouldOpen)
        }
        return DuplicateScan(
            groups: made.groups.sorted {
                ($0.reclaimableSize, $0.size, $1.id) > ($1.reclaimableSize, $1.size, $0.id)
            },
            folderGroups: folderGroups,
            unreadableLocations: unreadable,
            skippedLocations: skipped,
            needsFullDiskAccess: made.needsFullDiskAccess,
            unreadFiles: unread.all
        )
    }

    struct Candidate: Sendable {
        let url: URL
        let identity: FileIdentity
        /// Set by `movable` for a copy that is kept in its group but never moved.
        var heldBack: HoldBack? = nil
        /// What keeps a copy held back as `inTheCloud` in step with the other devices.
        var syncedBy: SyncKeeper? = nil
        /// What keeps a copy held back as `holdsWhatAToolKeeps`.
        var keptBy: CopyKeeper? = nil
    }

    typealias HashedCandidate = (item: Candidate, digest: ContentDigest)

    private struct ContentKey: Hashable {
        let size: Int64
        let digest: ContentDigest
    }

    private final class UnreadableLocations {
        var urls: [URL] = []
    }

    private func collect(
        _ options: DuplicateScanOptions,
        in folders: [URL],
        spokenFor: Set<String>,
        neverProjects: Set<String>,
        isGivenUp: () -> Bool,
        progress: (DuplicateScanProgress) -> Void
    ) throws(CancellationError) -> (candidates: [Candidate], unreadableLocations: [URL]) {
        // The kind of a file is asked for only when a kind was chosen: working it out costs a lookup per
        // entry, and the walk sees every file in the chosen folders.
        var keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isHiddenKey]
        if options.kind != .any { keys.insert(.contentTypeKey) }
        let excludedFolders = Self.managedPaths(home: homeDirectory)
        let unreadable = UnreadableLocations()
        var walked: [Candidate] = []
        var projects = Set<String>()
        var visited = 0

        for folder in folders {
            guard !isGivenUp() else { throw CancellationError() }
            let root = folder.resolvingSymlinksInPath()
            // A chosen folder is never an entry of its own walk, so one offered whole, or inside one, is skipped here.
            guard !spokenFor.contains(Self.path(of: root)), !Self.isInside(spokenFor, root) else { continue }
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsPackageDescendants],
                errorHandler: { url, _ in
                    unreadable.urls.append(url)
                    return true
                }
            ) else { continue }

            // The enumerator's answer and each look at it get an autorelease pool of their own, or what Foundation
            // reads for every entry would pile up in memory until the walk ends.
            while let url = autoreleasepool(invoking: { enumerator.nextObject() as? URL }) {
                visited += 1
                if visited.isMultiple(of: 256) {
                    guard !isGivenUp() else { throw CancellationError() }
                    progress(.collecting(filesFound: walked.count, lookedAt: visited))
                }
                autoreleasepool {
                    if ProjectArtifacts.isMarker(url.lastPathComponent) {
                        let parent = Self.path(of: url.deletingLastPathComponent())
                        if !neverProjects.contains(parent) { projects.insert(parent) }
                    }
                    guard let values = try? url.resourceValues(forKeys: keys) else { return }
                    // What is hidden is left out once it has said whether its folder is a project, since some tools'
                    // build files begin with a dot.
                    if values.isHidden == true {
                        if values.isDirectory == true { enumerator.skipDescendants() }
                        return
                    }
                    if values.isDirectory == true {
                        // The enumerator does not treat a library or an app's document as a package when its app is
                        // not installed, so they are skipped here: the guard would refuse every copy inside a library,
                        // and a file taken from a document breaks it. A folder already offered whole covers
                        // everything inside it, so its files are not offered again.
                        if url.lastPathComponent == "node_modules" || excludedFolders.contains(Self.path(of: url))
                            || spokenFor.contains(Self.path(of: url))
                            || exclusions.excludes(url) || Self.isRepository(url) || Self.isAUserLibrary(url)
                            || Self.isAnAppsDocument(url) || isDataless(url) {
                            enumerator.skipDescendants()
                        }
                        return
                    }
                    var info = stat()
                    guard
                        values.isRegularFile == true,
                        lstat(url.path(percentEncoded: false), &info) == 0,
                        info.st_mode & S_IFMT == S_IFREG,
                        info.st_flags & UInt32(SF_DATALESS) == 0,
                        ReclaimableSpace.held(info) >= options.minimumSize,
                        options.kind == .any || values.contentType.map(options.kind.includes) == true
                    else { return }
                    walked.append(Candidate(url: url, identity: FileIdentity(info)))
                }
            }
        }
        guard !isGivenUp() else { throw CancellationError() }
        let outsideProjects = projects.isEmpty ? walked : walked.filter { !Self.isInside(projects, $0.url) }
        progress(.collecting(filesFound: outsideProjects.count, lookedAt: visited))
        return (outsideProjects, unreadable.urls)
    }

    /// The groups as they may move: each file under the first of its `names`, in the order the walk found them,
    /// that `refusal` allows, else under the first that syncs to other devices, held back, and a group only while
    /// two files are left. `refusal`, the guard, which opens the file and the folders above it, is asked only here,
    /// of files whose first and last bytes already match another's. A name the guard refuses that syncs is kept
    /// whatever the guard's own reason: the guard would refuse the move either way, and that it syncs is what the
    /// person needs to know.
    static func movable(
        _ groups: [[HashedCandidate]],
        names: [FileIdentity.Link: [Candidate]],
        refusal: (URL) -> GuardRefusal?,
        syncKeeper: (URL) -> SyncKeeper?,
        isGivenUp: () -> Bool
    ) throws(CancellationError) -> [[HashedCandidate]] {
        var asked = 0
        var movable: [[HashedCandidate]] = []
        for group in groups {
            var kept: [HashedCandidate] = []
            for member in group {
                var synced: Candidate?
                for name in names[member.item.identity.link] ?? [member.item] {
                    asked += 1
                    if asked.isMultiple(of: 256) {
                        guard !isGivenUp() else { throw CancellationError() }
                    }
                    if refusal(name.url) == nil {
                        kept.append((item: name, digest: member.digest))
                        synced = nil
                        break
                    }
                    if synced == nil, let keeper = syncKeeper(name.url) {
                        var held = name
                        held.heldBack = .inTheCloud
                        held.syncedBy = keeper
                        synced = held
                    }
                }
                if let synced { kept.append((item: synced, digest: member.digest)) }
            }
            if kept.count > 1 { movable.append(kept) }
        }
        return movable
    }

    static func isInside(_ folders: Set<String>, _ url: URL) -> Bool {
        var url = url.deletingLastPathComponent()
        while true {
            let current = path(of: url)
            if folders.contains(current) { return true }
            let parent = url.deletingLastPathComponent()
            guard current != "/", !current.isEmpty, path(of: parent) != current else { return false }
            url = parent
        }
    }

    private static func grouped(_ hashed: [HashedCandidate]) -> [[HashedCandidate]] {
        Dictionary(grouping: hashed) { ContentKey(size: $0.item.identity.size, digest: $0.digest) }
            .values.filter { $0.count > 1 }.map(Array.init)
    }

    /// The group of `members`, the copy Peel suggests keeping first, or nil when fewer than two can be compared or
    /// none could move. A copy with Finder tags, a Finder comment, or a resource fork the others lack stays: the first
    /// with each such set, unless a copy that stays already keeps it. `folders` keeps what each folder allows, asked
    /// once: on a network disk each question is a round trip.
    private func makeGroup(
        _ members: [HashedCandidate], keptBy keeper: (URL) -> CopyKeeper?, kept: Set<String>,
        folders: inout [URL: ParentAccess]
    ) -> DuplicateGroup? {
        let order = KeepOrder(home: homeDirectory)
        // A copy whose extras can't be read isn't known to be like the others.
        var copies = members.compactMap { member in FileExtras.of(member.item.url).map { (member.item, $0) } }
            .map { item, extras in
                let frees = ReclaimableSpace.of(item.url)
                return (
                    item: item, extras: extras, frees: frees,
                    rank: order.rank(of: item.url, identity: item.identity, frees: frees)
                )
            }
            .sorted { $0.rank < $1.rank }
        guard copies.count > 1 else { return nil }
        // A copy in a folder a developer tool or an app keeps, such as a model in its store or an image in a vault, is
        // one it looks for by name.
        for index in copies.indices where copies[index].item.heldBack == nil {
            guard let keeper = keeper(copies[index].item.url) else { continue }
            copies[index].item.heldBack = .holdsWhatAToolKeeps
            copies[index].item.keptBy = keeper
        }
        for index in copies.indices where copies[index].item.heldBack == nil {
            let url = copies[index].item.url, folder = url.deletingLastPathComponent()
            if folders[folder] == nil { folders[folder] = ParentAccess(folder) }
            copies[index].item.heldBack = Self.isInside(kept, url)
                ? .inAFolderYouKeep : folders[folder]?.whyItStays(url)
        }
        if Set(copies.map(\.extras)).count > 1 {
            var kept = Set(copies.filter { $0.item.heldBack != nil }.map(\.extras))
            for index in copies.indices where !copies[index].extras.isEmpty {
                guard kept.insert(copies[index].extras).inserted else { continue }
                copies[index].item.heldBack = .keepsWhatTheOthersLack
            }
        }
        let files = copies
            .map { candidate, _, frees, _ in
                DuplicateFile(
                    url: candidate.url,
                    size: candidate.identity.size,
                    reclaimableSize: frees,
                    allocatedSize: ReclaimableSpace.allocated(candidate.url),
                    identity: candidate.identity,
                    heldBack: candidate.heldBack,
                    syncedBy: candidate.heldBack == .inTheCloud ? candidate.syncedBy : nil,
                    keptBy: candidate.heldBack == .holdsWhatAToolKeeps ? candidate.keptBy : nil
                )
            }
        let group = DuplicateGroup(id: members[0].digest.hexadecimal, files: files)
        return group.isWorthListing ? group : nil
    }

    /// Which copy is kept, from the home folder: its Downloads, and the disk it is on.
    struct KeepOrder: Sendable {
        private let downloads: String
        private let homeDevice: dev_t?

        init(home: URL) {
            downloads = DuplicateFinder.path(of: home.appending(path: "Downloads"))
            var info = stat()
            homeDevice = stat(home.path(percentEncoded: false), &info) == 0 ? info.st_dev : nil
        }

        /// Ranks a copy for keeping, lower being better: on the disk the home folder is on, outside `/Users/Shared`
        /// and Downloads, without a copy suffix, freeing less when it moves (`frees`), so moving the others frees
        /// the most, created earlier, less deeply nested, then with a shorter name. The path breaks any tie left.
        func rank(of url: URL, identity: FileIdentity, frees: Int64) -> (Int, Int64, Int, Int, Int, String) {
            let path = DuplicateFinder.path(of: url)
            let name = url.deletingPathExtension().lastPathComponent
            let flags = [
                identity.link.device != homeDevice, FileAccess.isSharedWithEveryone(url), path.isInside(downloads),
                DuplicateFinder.hasCopySuffix(name),
            ]
            return (
                // Each flag outweighs those after it.
                flags.reduce(0) { $0 * 2 + ($1 ? 1 : 0) },
                frees,
                identity.creationTime,
                url.pathComponents.count,
                name.count,
                path
            )
        }
    }

    /// Folders never treated as a project, even with a build file in them: the chosen folders, the home folder,
    /// and the folders every account starts with. Treated as a project, one of these would leave all its files
    /// out of the scan.
    static func neverProjects(resolved chosen: [String], home: URL) -> Set<String> {
        let home = path(of: home)
        return Set(chosen + [home] + ProtectedData.accountFolders.map { home + "/" + $0 })
    }

    static func managedPaths(home: URL) -> Set<String> {
        let home = path(of: home)
        return Set(managedFolders.map { home + "/" + $0.folder })
    }

    /// Whether `name` carries what Finder, a browser, the Keep Both option or AppKit (`"%@ copy"` in its `Common`
    /// table) adds to a copy: " copy", " copy 2", " (3)", or " 2", in any letter case, with "copy" in any language
    /// listed in `copyWords`, "%@ (kopie)", the forms joined to the name, and the forms before it. It works word by
    /// word rather than with a regular expression, to stay fast: it runs for every file in every group.
    static func hasCopySuffix(_ name: String) -> Bool {
        var words = name.split(separator: " ", omittingEmptySubsequences: false)
        if words.count == 1 {
            return endsInAJoinedCopy(name)
        }
        if words.count > 2, words[0].lowercased() == "copie", words[1].lowercased() == "de" { return true }
        if words[0].lowercased() == "копия" { return true }
        guard let last = words.popLast() else { return false }
        if isNumber(last) {
            guard last.count > 2, let word = words.last else { return true }
            return words.count > 1 && copyWords.contains(word.lowercased()) || endsInAJoinedCopy(word)
        }
        if last.count > 2, last.first == "(", last.last == ")" {
            let inside = last.dropFirst().dropLast()
            return isNumber(inside) || copyWords.contains(inside.lowercased())
        }
        return copyWords.contains(last.lowercased()) || endsInAJoinedCopy(last)
    }

    private static func endsInAJoinedCopy(_ word: some StringProtocol) -> Bool {
        let word = word.lowercased()
        return joinedCopyEndings.contains { word.count > $0.count && word.hasSuffix($0) }
    }

    /// What AppKit and Finder join to a name with no space between them, in Japanese, Chinese, and Polish.
    private static let joinedCopyEndings = ["のコピー", "_副本", "副本", "-kopia"]

    private static let copyWords: Set<String> = [
        "copy", "kopie", "copie", "copia", "cópia", "kopia", "копия", "копія", "kopyası", "のコピー", "副本", "拷貝", "복사본",
    ]

    /// True when `text` is one or more decimal digits, in any script.
    private static func isNumber(_ text: Substring) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { $0.properties.numericType == .decimal }
    }

    /// The entries that mark the top of a Git, Mercurial, or Subversion working copy.
    private static let repositoryMarks = [".git", ".hg", ".svn"]

    static func isRepository(_ directory: URL) -> Bool {
        repositoryMarks.contains { mark in
            var info = stat()
            return lstat(directory.appending(path: mark).path(percentEncoded: false), &info) == 0
        }
    }

    /// Whether `folder` is a repository or sits inside one, checking each folder above it up to the root, or up to
    /// the home folder, which is never asked: dotfiles kept in a repository there make no folder in it a project.
    /// The walk checks only the folders it finds, and the enumerator never yields the folder it starts from, so a
    /// chosen folder is checked here.
    static func isInsideARepository(_ folder: URL, home: URL) -> Bool {
        var url = folder.resolvingSymlinksInPath()
        let stop = Self.path(of: home.resolvingSymlinksInPath())
        while true {
            let path = Self.path(of: url)
            guard path != stop else { return false }
            if isRepository(url) { return true }
            guard path != "/", !path.isEmpty else { return false }
            let parent = url.deletingLastPathComponent()
            guard Self.path(of: parent) != path else { return false }
            url = parent
        }
    }

    static func path(of url: URL) -> String {
        PathPattern.comparablePath(of: url)
    }
}

final class ReadProgress: Sendable {
    private let bytesRead = Mutex<Int64>(0)
    private let bytesToRead: Int64
    private let report: @Sendable (DuplicateScanProgress) -> Void
    private let throttle = ReportThrottle()

    init(bytesToRead: Int64, report: @escaping @Sendable (DuplicateScanProgress) -> Void) {
        self.bytesToRead = bytesToRead
        self.report = report
    }

    func add(_ count: Int) {
        // Reports outside the lock: the report updates the interface, and every other read would wait for it.
        let total = bytesRead.withLock { total in
            total += Int64(count)
            return total
        }
        guard throttle.allows(isLast: total >= bytesToRead) else { return }
        report(.verifying(bytesRead: total, bytesToRead: bytesToRead))
    }
}

/// Lets a progress report through at most once every 50 ms, and always the last one, since each report is work
/// on the main actor.
final class ReportThrottle: Sendable {
    private let lastLetThrough = Mutex<ContinuousClock.Instant?>(nil)

    func allows(isLast: Bool) -> Bool {
        let now = ContinuousClock.now
        return lastLetThrough.withLock { last in
            guard isLast || last.map({ now - $0 >= .milliseconds(50) }) ?? true else { return false }
            last = now
            return true
        }
    }
}

private extension String {
    func isInside(_ base: String) -> Bool {
        PathComponents.isPath(self, atOrInside: base)
    }
}
