public import Foundation
internal import PeelPrivileged

/// The folders the person chose for Peel to look for apps in, beside the Applications folders: another disk, or a
/// folder of tools. Every reading of the installed apps looks in them, in the app and in `peel` alike.
public struct AppFolders: Sendable {
    public enum Refusal: Sendable, Hashable {
        /// A whole disk, the home folder, a Library or its Application Support, or one of macOS's own folders, which
        /// would make every reading of the apps slow.
        case tooBroad
        /// An Applications folder, or a folder inside one that Peel already reads (`AppCatalog.depth`).
        case alreadyLookedIn
        /// The Trash, or a folder in it, which holds what is on its way out.
        case inATrash
        /// A folder iCloud or another cloud keeps, whose listing can download what it holds.
        case inTheCloud
        /// The top of a disk that holds a copy of macOS or a Time Machine backup, whose apps aren't this Mac's.
        case holdsASystemOrABackup
    }

    /// A folder on the saved list Peel no longer reads, since a rule came after it was chosen.
    public struct LeftOut: Sendable, Hashable {
        public let folder: URL
        public let refusal: Refusal

        public init(folder: URL, refusal: Refusal) {
            self.folder = folder
            self.refusal = refusal
        }
    }

    /// The saved list in two: the folders to look in, and those their paths alone refuse.
    public struct Saved: Sendable, Equatable {
        public let folders: [URL]
        public let leftOut: [LeftOut]
    }

    /// What `judged(within:)` makes of the list.
    public struct Judged: Sendable, Equatable {
        /// The folders a reading of the apps looks in.
        public let taken: [URL]
        /// The folders whose disk did not answer in time. They stay on the list and are not read.
        public let notAnswered: [URL]
        public let leftOut: [LeftOut]
        /// The folders taken and those that did not answer: the list Settings shows, so either can be taken off.
        public let listed: [URL]
    }

    public let url: URL
    let home: URL

    public init(url: URL = AppFolders.defaultURL) {
        self.init(url: url, home: .homeDirectory)
    }

    init(url: URL, home: URL) {
        self.url = url
        self.home = home
    }

    public static var defaultURL: URL {
        url(inHome: .homeDirectory)
    }

    static func url(inHome home: URL) -> URL {
        PeelFolder.url(inHome: home).appending(path: "app-folders.json")
    }

    /// The folders chosen, or nil when the file is there and cannot be read: the apps in them are then not known.
    /// Nothing here asks a folder's disk, which `judged(within:)` does.
    public func load() -> Saved? {
        // Taking the lock makes its file, and a read leaves Peel's folder as it found it.
        guard !url.isMissing else { return Saved(folders: [], leftOut: []) }
        let paths = FileLock.whileReading(beside: url) { url.isMissing ? [] : saved() }
        guard let chosen = paths?.map({ URL(filePath: $0, directoryHint: .isDirectory) }) else { return nil }
        return Saved(
            folders: chosen.filter { !Self.isTooBroad(byPath: $0, home: home) },
            leftOut: chosen.filter { Self.isTooBroad(byPath: $0, home: home) }
                .map { LeftOut(folder: $0, refusal: .tooBroad) }
        )
    }

    /// Why the saved list can't be read, asked again once `load()` found it couldn't: nil when it can, or isn't there.
    public func whyUnreadable() -> FileProblem? {
        guard !url.isMissing else { return nil }
        return FileLock.whileReading(beside: url) { url.isMissing ? nil : readProblem() }
    }

    /// Judges each folder on the list on a thread of its own within `budget`: one on a network disk that stopped
    /// answering holds whatever asks it. Nil when the list cannot be read. One Peel reads anyway is in no part.
    @concurrent
    public func judged(within budget: TimeInterval = FileSize.budget) async -> Judged? {
        await judged(within: budget) { [home] in Self.refusal(of: $0, home: home) }
    }

    func judged(within budget: TimeInterval, judging judge: @escaping @Sendable (URL) -> Refusal?) async -> Judged? {
        guard let saved = load() else { return nil }
        let folders = saved.folders
        var leftOut = saved.leftOut
        var taken: [URL] = []
        var notAnswered: [URL] = []
        var listed: [URL] = []
        for (folder, answer) in zip(folders, await Self.answers(for: folders, within: budget, judging: judge)) {
            switch answer {
            case nil:
                notAnswered.append(folder)
                listed.append(folder)
            case .taken?:
                taken.append(folder)
                listed.append(folder)
            case .refused(.alreadyLookedIn)?:
                break
            case .refused(let refusal)?:
                leftOut.append(LeftOut(folder: folder, refusal: refusal))
            }
        }
        return Judged(taken: taken, notAnswered: notAnswered, leftOut: leftOut, listed: listed)
    }

    /// Why each of `folders` would not be taken, judged as `judged(within:)` judges the list. One whose disk does not
    /// answer in time is taken, and the reading of the apps after it is added judges it again.
    @concurrent
    public static func refusals(
        of folders: [URL], home: URL = .homeDirectory, within budget: TimeInterval = FileSize.budget
    ) async -> [LeftOut] {
        let answers = await answers(for: folders, within: budget) { refusal(of: $0, home: home) }
        return zip(folders, answers).compactMap { folder, answer in
            guard case .refused(let refusal)? = answer else { return nil }
            return LeftOut(folder: folder, refusal: refusal)
        }
    }

    private enum Answer: Sendable {
        case taken
        case refused(Refusal)
    }

    /// Each folder's answer, or nil for one that did not answer within `budget`.
    private static func answers(
        for folders: [URL], within budget: TimeInterval, judging judge: @escaping @Sendable (URL) -> Refusal?
    ) async -> [Answer?] {
        await withTaskGroup(of: (index: Int, answer: Answer?).self) { group in
            for (index, folder) in folders.enumerated() {
                group.addTask {
                    (index, await SlowRead.answer(within: budget) { _ in judge(folder).map(Answer.refused) ?? .taken })
                }
            }
            var answers = [Answer?](repeating: nil, count: folders.count)
            for await (index, answer) in group { answers[index] = answer }
            return answers
        }
    }

    @discardableResult
    public func add(_ folders: [URL]) -> ListChange {
        change { paths in
            for path in folders.map({ PathPattern.comparablePath(of: $0) }) where !paths.contains(path) {
                paths.append(path)
            }
        }
    }

    /// Sets a list that cannot be read aside, under another name, so the folders can be chosen again.
    @discardableResult
    public func startOver() -> StartOver {
        FileLock.whileHeld(beside: url) {
            guard !url.isMissing, saved() == nil else { return .notNeeded }
            return .settingAside(url)
        }
    }

    @discardableResult
    public func remove(_ folders: [URL]) -> ListChange {
        let removed = Set(folders.map { PathPattern.comparablePath(of: $0) })
        return change { paths in
            paths.removeAll { removed.contains(PathPattern.comparablePath(of: URL(filePath: $0))) }
        }
    }

    /// Why `folder` is not taken, compared without case since the disk folds it. It asks the folder's disk.
    static func refusal(of folder: URL, home: URL = .homeDirectory) -> Refusal? {
        refusal(of: folder, home: home) { $0.isInTheCloud }
    }

    static func refusal(of folder: URL, home: URL, isInTheCloud: (URL) -> Bool) -> Refusal? {
        // A link is read as where it leads, so that is what it is judged as too. `canonical` gives back a link it can't
        // follow, as to a disk that isn't connected, which is judged as itself.
        if folder.isSymbolicLink {
            let place = PathPattern.canonical(folder)
            if !place.isSymbolicLink, let refusal = refusal(of: place, home: home, isInTheCloud: isInTheCloud) {
                return refusal
            }
        }
        if isTooBroad(byPath: folder, home: home) { return .tooBroad }
        let names = PathComponents.of(folded(folder))
        if let refusal = refusal(ofTheTopOfADisk: folder, home: home) { return refusal }
        // macOS's own folders hold no app of anyone else's.
        // `/System/Volumes/Data` is every folder of the data volume again, under another name, so such a folder is
        // judged as what the kernel names it. What keeps that name is macOS's own.
        if names.first == "system" {
            let place = PathPattern.canonical(folder)
            guard PathComponents.of(folded(place)).first != "system" else { return .tooBroad }
            return refusal(of: place, home: home, isInTheCloud: isInTheCloud)
        }
        if TrashService.isAtOrInsideATrash(folder, home: home) { return .inATrash }
        // Listing a folder a cloud keeps can download what it holds.
        if isInTheCloud(folder) { return .inTheCloud }
        // A folder deeper than the reading of an Applications folder goes, or one it passes over, is taken.
        let lookedIn = AppCatalog.standardDirectories(home: home).contains { directory in
            let base = PathComponents.of(folded(directory))
            let levels = names.count - base.count
            guard levels >= 0, levels < AppCatalog.depth, names.starts(with: base) else { return false }
            return sequence(first: folder) { $0.deletingLastPathComponent() }.prefix(levels)
                .allSatisfy(AppCatalog.looksInside)
        }
        return lookedIn ? .alreadyLookedIn : nil
    }

    /// Why the top of a disk isn't taken: the startup disk and the home's disk are taken only in their folders, and
    /// one that holds a copy of macOS or a Time Machine backup (`man tmutil`) holds apps that aren't this Mac's. Nil
    /// for any other folder, and for a disk whose top can't be listed, which a reading of the apps then says.
    private static func refusal(ofTheTopOfADisk folder: URL, home: URL) -> Refusal? {
        let path = PathPattern.comparablePath(of: folder)
        var info = stat()
        var above = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              lstat((path as NSString).deletingLastPathComponent, &above) == 0, info.st_dev != above.st_dev
        else { return nil }
        var other = stat()
        for place in ["/", PathPattern.comparablePath(of: home)] where lstat(place, &other) == 0 {
            if other.st_dev == info.st_dev { return .tooBroad }
        }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return nil }
        // A copy of macOS holds System, or for its data Users; a Library alone may be the person's own.
        let marks: Set<String> = ["system", "users", "backups.backupdb", "backup_manifest.plist"]
        let holds = names.map { $0.lowercased() }.contains {
            marks.contains($0) || $0.hasSuffix(".previous") || $0.hasSuffix(".inprogress")
        }
        return holds ? .holdsASystemOrABackup : nil
    }

    /// Whether the path alone says `folder` is a whole disk, the home folder, a Library or its Application Support.
    private static func isTooBroad(byPath folder: URL, home: URL) -> Bool {
        let library = folded(home) + "/library"
        let broad = [
            "/", "/users", "/volumes", "/library", "/library/application support", folded(home), library,
            library + "/application support",
        ]
        return broad.contains(folded(folder))
    }

    private static func folded(_ url: URL) -> String {
        PathPattern.comparablePath(of: url).lowercased()
    }

    private func change(_ edit: (inout [String]) -> Void) -> ListChange {
        FileLock.whileHeld(beside: url) {
            guard var paths = saved() ?? (url.isMissing ? [] : nil) else { return .notSaved(readProblem()) }
            edit(&paths)
            do {
                try PeelFolder.write(try JSONEncoder().encode(paths), to: url)
                return .saved
            } catch {
                return .notSaved(FileProblem(error))
            }
        }
    }

    /// Why the list there can't be read, or nil when it can, for a caller that holds the lock.
    private func readProblem() -> FileProblem? {
        guard let data = BoundedRead.data(at: url) else { return BoundedRead.whyUnreadable(url) }
        return (try? JSONDecoder().decode([String].self, from: data)) == nil ? .damaged : nil
    }

    /// The paths as saved, or nil when the file cannot be read.
    private func saved() -> [String]? {
        BoundedRead.data(at: url).flatMap { try? JSONDecoder().decode([String].self, from: $0) }
    }
}
