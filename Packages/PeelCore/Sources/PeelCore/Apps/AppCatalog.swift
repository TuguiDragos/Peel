public import Foundation
internal import PeelPrivileged
import Synchronization

/// One reading of the folders apps are kept in.
public struct AppScan: Sendable, Equatable {
    public let apps: [InstalledApp]
    /// What is there and could not be read: a folder of apps or an app, whose apps are missing from `apps`.
    public let unreadable: [URL]
    /// Whether Full Disk Access would open what could not be read.
    public let needsFullDiskAccess: Bool
    /// The folders the person chose that the reading looked in or whose disk did not answer, beside the Applications
    /// folders, or nil when their list is there and could not be read.
    public let chosenFolders: [URL]?
    /// Why their list could not be read, when Peel knows.
    public let whyListOfFoldersUnreadable: FileProblem?
    /// The folders on that list it no longer reads, whose apps it doesn't list.
    public let foldersLeftOut: [AppFolders.LeftOut]

    init(
        apps: [InstalledApp], unreadable: [URL] = [], needsFullDiskAccess: Bool = false, chosenFolders: [URL]? = [],
        whyListOfFoldersUnreadable: FileProblem? = nil, foldersLeftOut: [AppFolders.LeftOut] = []
    ) {
        self.apps = apps
        self.unreadable = unreadable
        self.needsFullDiskAccess = needsFullDiskAccess
        self.chosenFolders = chosenFolders
        self.whyListOfFoldersUnreadable = whyListOfFoldersUnreadable
        self.foldersLeftOut = foldersLeftOut
    }

    /// Whether the list of folders the person chose could not be read, so the apps in those folders are missing from
    /// `apps` too. Settings > General > App Folders starts it over.
    public var listOfFoldersUnreadable: Bool { chosenFolders == nil }

    /// Whether every app could be read. Until then nothing can be called orphaned, since the files of an app Peel
    /// can't see would look so.
    public var readEverything: Bool { unreadable.isEmpty && !listOfFoldersUnreadable }
}

public enum AppCatalog {
    /// Where Peel looks for apps in `environment`: its Applications folders and the folders chosen in its home that
    /// `AppFolders.judged(within:)` takes.
    static func directories(in environment: SearchEnvironment = .current) async -> [URL] {
        let home = environment.homeDirectory
        let chosen = await AppFolders(url: AppFolders.url(inHome: home), home: home).judged()?.taken ?? []
        return standardDirectories(home: home, root: environment.rootDirectory) + chosen
    }

    static var standardDirectories: [URL] {
        standardDirectories(home: .homeDirectory)
    }

    static func standardDirectories(home: URL, root: URL = URL(filePath: "/", directoryHint: .isDirectory)) -> [URL] {
        [
            root.appending(path: "Applications", directoryHint: .isDirectory),
            home.appending(path: "Applications", directoryHint: .isDirectory),
        ]
    }

    public static func directories(adding folders: [URL]) -> [URL] {
        standardDirectories + folders
    }

    static var systemDirectories: [URL] {
        [
            "/System/Applications",
            "/System/Cryptexes/App/System/Applications",
            "/System/Library/CoreServices",
        ].map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// The apps that ship with macOS. They are not in the list of installed apps, but every scan needs them as
    /// rivals when it decides which app a file belongs to. The system volume is sealed, so they are read once.
    static let systemApps = Task { await shippedApps(in: systemDirectories) }

    /// The apps in `directories` of the sealed system, read with no budget: that disk is this Mac's own and always
    /// answers, and a list a busy Mac cut short would stand for the whole one until Peel quits.
    static func shippedApps(
        in directories: [URL], walking walk: @escaping Walk = { appBundles(in: $0, unless: $1) },
        reading readApp: @escaping @Sendable (URL) -> InstalledApp? = { Reading.of($0, home: .homeDirectory) }
    ) async -> [InstalledApp] {
        await scan(in: directories, within: nil, walking: walk, reading: readApp).apps
    }

    /// Returns the app in `apps` that `url` leads to, even when `url` is written in another case or goes
    /// through a link. The result is always the listed bundle, never the link.
    public static func app(at url: URL, among apps: [InstalledApp]) -> InstalledApp? {
        let real = PathPattern.comparablePath(of: PathPattern.canonical(url))
        return apps.first { PathPattern.comparablePath(of: PathPattern.canonical($0.url)) == real }
    }

    /// What asking to show an app finds: one of the listed apps, the app read from its bundle, or why it can't be read.
    public enum Requested: Sendable, Equatable {
        case listed(InstalledApp)
        case read(InstalledApp)
        case unreadable(AppInspector.Unreadable)
    }

    /// Answers a request to show the app at `url` on a thread of its own, within `budget`: a network volume that
    /// stopped answering would hold whoever asks, and its disk is then one that didn't answer.
    public static func requested(
        _ url: URL, among apps: [InstalledApp], within budget: TimeInterval = FileSize.budget
    ) async -> Requested {
        await requested(url, among: apps, within: budget, reading: read)
    }

    /// `reading` stands in for the disk, as one that never answers, which no test can make.
    static func requested(
        _ url: URL, among apps: [InstalledApp], within budget: TimeInterval,
        reading: @escaping @Sendable (URL, [InstalledApp]) -> Requested
    ) async -> Requested {
        await SlowRead.answer(within: budget) { _ in reading(url, apps) } ?? .unreadable(.didNotAnswer)
    }

    /// `url` followed on the disk, so a `..` after a link leads where the kernel goes, and looked up on it, since a
    /// trailing slash, another case, or a link can name a bundle already listed, which would then be its own rival.
    static func read(_ url: URL, among apps: [InstalledApp]) -> Requested {
        let bundle = url.standardizedFileURL
        if let listed = app(at: bundle, among: apps) { return .listed(listed) }
        if bundle.isNamedAsAnApp, let read = AppInspector.inspect(bundle) { return .read(read) }
        return .unreadable(AppInspector.whyUnreadable(url))
    }

    /// The app `url` is, or the one it sits inside, such as the app that holds a plug-in. When apps sit inside
    /// each other, the innermost one.
    public static func app(holding url: URL, among apps: [InstalledApp]) -> InstalledApp? {
        let path = PathPattern.comparablePath(of: url)
        return apps
            .map { (app: $0, path: PathPattern.comparablePath(of: $0.url)) }
            .filter { PathComponents.isPath(path, atOrInside: $0.path) }
            .max { $0.path.count < $1.path.count }?.app
    }

    /// The apps in the Applications folders and in the folders the person chose.
    public static func installedApps() async -> [InstalledApp] {
        await installedApps(in: directories())
    }

    public static func installedApps(in directories: [URL]) async -> [InstalledApp] {
        await scan(in: directories).apps
    }

    static func places(in environment: SearchEnvironment = .current) async -> [URL] {
        await directories(in: environment).concurrentMap(width: 4) { await bundles(in: $0) }.flatMap(\.self)
    }

    private static func bundles(in folder: URL) async -> [URL] {
        await SlowRead.answer(within: FileSize.budget) { appBundles(in: folder, unless: $0).bundles } ?? []
    }

    /// Reads the apps in the Applications folders and in the folders the person chose, and says which of those it
    /// looked in (`chosenFolders`, nil when their list cannot be read). `home` is the account each app is read for.
    @concurrent
    public static func scan(choices: AppFolders = AppFolders(), home: URL = .homeDirectory) async -> AppScan {
        await scan(choices: choices, home: home, within: FileSize.budget) { [home] in
            AppFolders.refusal(of: $0, home: home)
        }
    }

    /// A chosen folder whose disk does not answer within `budget` is not walked, and is among what could not be read.
    static func scan(
        choices: AppFolders, home: URL, within budget: TimeInterval,
        judging judge: @escaping @Sendable (URL) -> AppFolders.Refusal?
    ) async -> AppScan {
        let judged = await choices.judged(within: budget, judging: judge)
        let found = await scan(
            in: directories(adding: judged?.taken ?? []), within: FileSize.budget,
            walking: { appBundles(in: $0, unless: $1) }, reading: { Reading.of($0, home: home) }
        )
        return AppScan(
            apps: found.apps,
            unreadable: found.unreadable + (judged?.notAnswered ?? []),
            needsFullDiskAccess: found.needsFullDiskAccess,
            chosenFolders: judged?.listed,
            whyListOfFoldersUnreadable: judged == nil ? choices.whyUnreadable() : nil,
            foldersLeftOut: judged?.leftOut ?? []
        )
    }

    @concurrent
    public static func scan(in directories: [URL]) async -> AppScan {
        await scan(in: directories, within: FileSize.budget, walking: { appBundles(in: $0, unless: $1) })
    }

    /// Walks one folder for `scan(in:)`, until `isGivenUp` says nobody waits anymore. A parameter so a test can stand
    /// in for a folder that never answers.
    typealias Walk = @Sendable (_ folder: URL, _ isGivenUp: @escaping @Sendable () -> Bool) -> (
        bundles: [URL], unreadable: [URL]
    )

    /// Each folder is walked on a thread of its own and waited for within `budget`: a folder on a disk that sleeps, or
    /// one a file provider holds, can keep a directory read in the kernel for minutes. One that doesn't answer is
    /// among what could not be read, and the others are listed meanwhile. With no budget, each is waited for.
    @concurrent
    static func scan(
        in directories: [URL], within budget: TimeInterval?, walking walk: @escaping Walk,
        reading readApp: @escaping @Sendable (URL) -> InstalledApp? = { Reading.of($0, home: .homeDirectory) }
    ) async -> AppScan {
        let walks = await withTaskGroup(of: (index: Int, walk: (bundles: [URL], unreadable: [URL])?).self) { group in
            for (index, directory) in directories.enumerated() {
                group.addTask { (index, await SlowRead.answer(within: budget) { walk(directory, $0) }) }
            }
            return await group.reduce(into: Array(repeating: nil, count: directories.count)) { $0[$1.index] = $1.walk }
        }
        let answered = zip(directories, walks).compactMap { directory, walk in walk.map { (directory, $0) } }
        let unanswered = zip(directories, walks).filter { $0.1 == nil }.map(\.0)
        let bundles = Set(answered.flatMap(\.1.bundles))

        // A folder the person chose can be on a disk that lists from memory and then doesn't answer, so its apps are
        // read on threads of their own, and once one doesn't answer in time the rest of that folder isn't asked. The
        // Applications folders are on this Mac.
        let usual = Set(standardDirectories.map(PathPattern.comparablePath))
        let waited = directories.filter { !usual.contains(PathPattern.comparablePath(of: $0)) }
        func folder(of bundle: URL) -> URL? {
            let path = PathPattern.comparablePath(of: bundle)
            return waited.first { PathComponents.isPath(path, inside: PathPattern.comparablePath(of: $0)) }
        }
        var stalled: Set<URL> = []
        var unasked: [URL] = []
        let read = await withTaskGroup(of: (bundle: URL, app: InstalledApp?, answered: Bool).self) { group in
            var pending = bundles.makeIterator()
            func askNext() {
                while let bundle = pending.next() {
                    let waitedFor = folder(of: bundle)
                    if let waitedFor, stalled.contains(waitedFor) {
                        unasked.append(bundle)
                        continue
                    }
                    group.addTask {
                        guard !Task.isCancelled else { return (bundle, nil, true) }
                        guard waitedFor != nil else { return (bundle, readApp(bundle), true) }
                        let answer = await SlowRead.answer(within: budget) { _ in readApp(bundle) }
                        return answer.map { (bundle, $0, true) } ?? (bundle, nil, false)
                    }
                    return
                }
            }
            for _ in 0..<max(ProcessInfo.processInfo.activeProcessorCount, 2) {
                askNext()
            }
            var read: [(bundle: URL, app: InstalledApp?, answered: Bool)] = []
            while let result = await group.next() {
                if !result.answered, let waitedFor = folder(of: result.bundle) { stalled.insert(waitedFor) }
                read.append(result)
                askNext()
            }
            return read
        }
        guard !Task.isCancelled else { return AppScan(apps: [], unreadable: [], needsFullDiskAccess: false) }

        Reading.forget(inside: answered.map { followingALink($0.0) }, except: bundles)
        let closedApps = read.filter { $0.answered && $0.app == nil && AppInspector.isClosed($0.bundle) }.map(\.bundle)
        let silent = read.filter { !$0.answered }.map(\.bundle) + unasked
        let refused = answered.flatMap(\.1.unreadable) + closedApps
        let apps = sorted(read.compactMap(\.app))
        let agents = apps.compactMap {
            ManagedAgent.of(team: $0.teamIdentifier, identifier: $0.bundleIdentifier, installed: apps)
        }
        if agents.contains(where: \.dependsOnDeviceManagement) {
            await DeviceManagement.ask()
        }
        return AppScan(
            apps: apps,
            unreadable: (refused + unanswered + silent)
                .sorted { $0.path(percentEncoded: false) < $1.path(percentEncoded: false) },
            needsFullDiskAccess: FullDiskAccess.wouldOpen(anyOf: refused)
        )
    }

    /// Whether one of `apps` now runs another version than it is listed with, for the account at `home`. An app that
    /// updates itself outside its bundle changes nothing in the folders of apps, so no watch of them says so.
    @concurrent
    public static func runsAnotherVersion(oneOf apps: [InstalledApp], home: URL = .homeDirectory) async -> Bool {
        apps.contains { AppInspector.runningVersion(of: $0, home: home) != $0.runningVersion }
    }

    /// Whether what was read about `bundle` is kept, so the next reading of its folder does not read it again.
    static func remembers(_ bundle: URL) -> Bool {
        Reading.remembers(bundle)
    }

    /// A cache of what was read about each bundle. Reading a bundle costs its `Info.plist`, its signature, its
    /// Mach-O header, and a Spotlight query, and the catalog is read again when Peel comes forward and on every
    /// change in the app folders. Three `stat` calls and the watch of the folders tell whether a bundle changed. When
    /// it did not, only the date it was last opened is read again, which can change while the bundle stays the same.
    private enum Reading {
        private struct Identity: Hashable {
            let bundle: Date?
            let contents: Date?
            let info: Date?
            let size: Int64
            /// How many changes the watch had heard of by then: a file rewritten deep in a bundle moves no date above.
            let changes: Int
        }

        private struct Kept {
            var changes = 0
            var reading: (identity: Identity, app: InstalledApp)?

            var isCurrent: Bool { reading?.identity.changes == changes }
        }

        private static let known = Mutex<[String: Kept]>([:])

        static func of(_ bundle: URL, home: URL) -> InstalledApp? {
            let path = PathPattern.comparablePath(of: bundle)
            let kept = known.withLock { known in
                let kept = known[path] ?? Kept()
                known[path] = kept
                return kept
            }
            let identity = identity(of: bundle, after: kept.changes)
            if let remembered = kept.reading, remembered.identity == identity {
                let runningVersion = AppInspector.runningVersion(of: remembered.app, home: home)
                var app = remembered.app.withRunningVersion(runningVersion)
                if let use = AppInspector.use(of: bundle) {
                    app = app.withUse(lastUsedDate: use.lastUsedDate, isUseRecorded: use.isRecorded)
                    known.withLock { $0[path]?.reading = (identity, app) }
                }
                return app
            }
            guard let app = AppInspector.inspect(bundle, home: home) else { return nil }
            known.withLock { $0[path]?.reading = (identity, app) }
            return app
        }

        /// Has the app at `path`, or every app inside it, read again at the next reading.
        static func noteAChange(to path: String) {
            known.withLock { known in
                let isAnApp = PathComponents.isNamedAsAnApp(path)
                let bundles = isAnApp ? [path] : known.keys.filter { PathComponents.isPath($0, inside: path) }
                for bundle in bundles { known[bundle]?.changes += 1 }
            }
        }

        /// Forgets every bundle in `directories` that is not in `bundles`, such as an app that was removed or moved.
        /// What other folders hold stays: the system apps are read on their own.
        static func forget(inside directories: [URL], except bundles: Set<URL>) {
            let paths = Set(bundles.map(PathPattern.comparablePath))
            let folders = directories.map(PathPattern.comparablePath)
            known.withLock { known in
                for path in known.keys where !paths.contains(path)
                    && folders.contains(where: { PathComponents.isPath(path, atOrInside: $0) }) {
                    known[path]?.reading = nil
                }
            }
        }

        static func remembers(_ bundle: URL) -> Bool {
            known.withLock { $0[PathPattern.comparablePath(of: bundle)]?.isCurrent == true }
        }

        private static func identity(of bundle: URL, after changes: Int) -> Identity {
            let contents = AppBundleLayout(of: bundle).infoFolder
            let info = contents.appending(path: "Info.plist")
            let values = try? info.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            return Identity(
                bundle: written(at: bundle),
                contents: written(at: contents),
                info: values?.contentModificationDate,
                size: Int64(values?.fileSize ?? 0),
                changes: changes
            )
        }

        private static func written(at url: URL) -> Date? {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }
    }

    /// Which of `urls` are surely gone, read on a thread of its own within `FileSize.budget`, since an app shown from
    /// outside the folders can be on a disk that stopped answering: none, when it doesn't answer in time.
    public static func gone(
        _ urls: [URL],
        isMissing: @escaping @Sendable (URL) -> Bool = { $0.isMissing }
    ) async -> Set<URL> {
        guard !urls.isEmpty else { return [] }
        return await SlowRead.answer(within: FileSize.budget) { _ in Set(urls.filter(isMissing)) } ?? []
    }

    /// Sorts `apps` by name, then by path. This is the order the list is kept in, for any code that adds to it.
    public static func sorted(_ apps: [InstalledApp]) -> [InstalledApp] {
        apps.sorted(by: byName)
    }

    /// Whether `reading` lists the same apps as `listed`, each the same build in the same place, whatever each says
    /// about when it was last opened: that changes every time an app is opened, and says nothing about what is
    /// installed. Both are in the order `sorted` keeps.
    public static func listsTheSameApps(_ reading: [InstalledApp], as listed: [InstalledApp]) -> Bool {
        reading.map(\.apartFromItsUse) == listed.map(\.apartFromItsUse)
    }

    public static func changes(in directories: [URL]) async -> AsyncStream<Void> {
        await FolderWatch.changes(in: directories) { change in
            if let path = whatChanged(in: change) { Reading.noteAChange(to: path) }
            return isSeen(change)
        }
    }

    /// The app that `change` is inside or that came or went, or a folder of apps that did, so that nothing read about
    /// it stands. Not an app only written on, as macOS writes on one each time it is opened.
    static func whatChanged(in change: FolderWatch.Change) -> String? {
        let cameOrWent = change.cameOrWent || change.tellsOnlyWhereToLook
        var names = change.names[...]
        if let app = indexOfTheApp(in: change.names) {
            guard cameOrWent || app + 1 < names.count else { return nil }
            names = names.prefix(app + 1)
        } else {
            guard cameOrWent, !change.isAFile, names.count < depth else { return nil }
        }
        return ([change.folder] + names).joined(separator: "/")
    }

    private static func indexOfTheApp(in names: [String]) -> Int? {
        names.prefix(depth).firstIndex(where: PathComponents.isNamedAsAnApp)
    }

    /// Whether a reading can see `change`: an app, anything inside one, or a folder it walks.
    static func isSeen(_ change: FolderWatch.Change) -> Bool {
        guard !change.tellsOnlyWhereToLook else { return true }
        let names = change.names
        let app = indexOfTheApp(in: names)
        guard !names.prefix(app.map { $0 + 1 } ?? depth).contains(where: { $0.hasPrefix(".") }) else { return false }
        return app != nil || names.count <= depth && !change.isAFile
    }

    /// How many levels below each folder apps are looked for.
    static let depth = 3

    /// Whether `appBundles` looks inside `folder` when it meets it: it passes over hidden folders and packages, and
    /// follows no link.
    static func looksInside(_ folder: URL) -> Bool {
        guard !folder.isSymbolicLink else { return false }
        let values = try? folder.resourceValues(forKeys: [.isHiddenKey, .isPackageKey])
        return values?.isHidden != true && values?.isPackage != true
    }

    /// What is read for `directory`: the enumerator doesn't follow a link it starts from, answering "Not a directory".
    private static func followingALink(_ directory: URL) -> URL {
        directory.isSymbolicLink ? PathPattern.canonical(directory) : directory
    }

    /// The apps in `directory`, `depth` levels deep, and the folders in it that are there and could not be read. A
    /// folder that is not there, such as an Applications folder nobody made, holds no app.
    static func appBundles(
        in directory: URL, unless isStopped: () -> Bool = { false }
    ) -> (bundles: [URL], unreadable: [URL]) {
        var unreadable: [URL] = []
        guard !directory.isALinkThatLeadsNowhere else { return ([], []) }
        guard let enumerator = FileManager.default.enumerator(
            at: followingALink(directory),
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { url, error in
                if (error as? CocoaError)?.code != .fileReadNoSuchFile { unreadable.append(url) }
                return true
            }
        ) else { return ([], directory.isMissing ? [] : [directory]) }

        var bundles: [URL] = []
        for case let url as URL in enumerator {
            guard !isStopped() else { break }
            if url.isNamedAsAnApp {
                if AppInspector.isABundle(url) { bundles.append(url.standardizedFileURL) }
            } else if enumerator.level >= depth {
                enumerator.skipDescendants()
            }
        }
        return (bundles, unreadable)
    }

    /// The apps in `folder`, one that arrived in a Trash, found as the list finds them in a folder of apps, on a thread
    /// of its own within `FileSize.budget`. A link, a package, or a hidden folder holds none: a link leads to apps that
    /// are still where they were.
    @concurrent
    public static func apps(inAFolderThrownAway folder: URL) async -> [URL] {
        // `lstat` follows a link whose name ends in a slash, as a folder's URL is written.
        var info = stat()
        guard lstat(PathPattern.comparablePath(of: folder), &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              looksInside(folder)
        else { return [] }
        return await bundles(in: folder)
    }

    private static func byName(_ lhs: InstalledApp, _ rhs: InstalledApp) -> Bool {
        let order = lhs.name.localizedStandardCompare(rhs.name)
        if order != .orderedSame { return order == .orderedAscending }
        return lhs.url.path(percentEncoded: false) < rhs.url.path(percentEncoded: false)
    }
}
