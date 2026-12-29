public import Foundation
import AppKit
internal import PeelPrivileged

public struct DeveloperEnvironment: Sendable, Hashable, Identifiable {
    public enum ContentKind: String, Sendable, Hashable {
        case buildData
        case downloads
        case cache
        /// Logs of what a tool did. Nothing makes them again, and no tool needs them to work.
        case logs
        /// Symbols Xcode copied from a device, which its crash reports need to be read. Most come back only when a
        /// device running that system version connects, and none comes back by itself.
        case deviceSupport
        case archives
        /// Model weights and datasets: large and slow to fetch again, and only here when the person made or
        /// imported them.
        case models
        /// Installed sets of packages: virtual environments, editor plug-ins, language servers, and the browsers a test
        /// tool installs, which it does not fetch again by itself.
        case environments
        /// What a tool keeps for the person to install again: installers, store packages, virtual machine boxes.
        case keptDownloads
        /// What an editor kept for a project that is no longer on this Mac, its chat history included. Nothing makes
        /// it again.
        case projectState

        /// Whether Peel never recommends this kind: what a tool can't simply make again.
        public var isKeptByDefault: Bool {
            switch self {
            case .buildData, .downloads, .cache, .logs: false
            case .deviceSupport, .archives, .models, .environments, .keptDownloads, .projectState: true
            }
        }
    }

    /// What an Xcode archive's own `Info.plist` says of the app inside it.
    public struct Archive: Sendable, Hashable {
        public let version: String?
        public let build: String?

        /// The version as Xcode's Organizer writes it, `2.1 (45)`, or whichever of the two the archive names.
        public var label: String? {
            switch (version, build) {
            case let (version?, build?): "\(version) (\(build))"
            case let (version, build): version ?? build
            }
        }
    }

    /// What the `info.plist` Xcode writes in a DerivedData folder says of the workspace the folder was built for.
    public struct Workspace: Sendable, Hashable {
        public let name: String
        public let lastUsed: Date?

        /// True when the workspace was opened within the last week, or when Xcode wrote no date for it.
        public var mayStillBeInUse: Bool {
            lastUsed.map { $0 > Date.now.addingTimeInterval(-ProjectArtifacts.recentlyActive) } ?? true
        }
    }

    public struct Location: Sendable, Hashable, Identifiable, FoundByAScan {
        public let url: URL
        public let kind: ContentKind
        /// Nil when measuring ran out of time or was refused. Unknown is not the same as empty.
        public let size: Int64?
        /// Where the tool documents the folder.
        public let source: String
        /// True when macOS would not let Peel open the folder, rather than it not answering in time.
        public var couldNotBeRead = false
        /// True when what couldn't be opened was closed by its permissions, which Full Disk Access doesn't open.
        public var closedByPermissions = false
        public var archive: Archive?
        public var workspace: Workspace?
        /// The name of the project an editor kept this for, which is no longer on this Mac.
        public var project: String?
        /// False for a folder among the tool's own that nothing shows the tool made. It is listed and never selected.
        public var isTheTools = true
        /// The newest write inside, from the walk that measured it. It is shown and never decides what is selected.
        public var lastWritten: Date?
        /// Why it stays: it cannot move, holds a secret or another repository, or was written in the last minutes.
        public var heldBack: HoldBack?
        public var syncedBy: SyncKeeper?
        /// True for a file, which a pattern can name as well as a folder, as GPT4All's models.
        public var isAFile = false
        /// The folder the tool's place sits in, so a link on the way since the scan stops the move.
        public var foundBelow: URL?

        public var id: URL { url }
        public var scanIdentity: ScanIdentity? { nil }

        /// Why its size isn't known, or nil once it is measured.
        public var whyNotMeasured: HoldBack? {
            guard size == nil else { return nil }
            if closedByPermissions { return .closedByPermissions }
            return couldNotBeRead ? .couldNotBeRead : .notMeasured
        }

        /// Whether Peel recommends this location, which Select Recommended selects and `peel caches --remove` moves:
        /// only content that tools make or fetch again, or logs, and only once measured.
        public var isRecommended: Bool { keptBecause == nil }

        /// Why Peel doesn't recommend this location, or nil when it does, which the page and `peel caches` both say:
        /// why it can't move or a secret seen inside, then what isn't known, which may hide anything, then the rest.
        public var keptBecause: Kept? {
            if let heldBack, heldBack.isASecret || heldBack.cannotBeMoved { return .heldBack(heldBack) }
            if let whyNotMeasured { return .heldBack(whyNotMeasured) }
            if let heldBack { return .heldBack(heldBack) }
            if kind.isKeptByDefault { return .keptByDefault }
            if !isTheTools { return .notTheTools }
            if let workspace, workspace.mayStillBeInUse { return .workspaceMayBeInUse(lastUsed: workspace.lastUsed) }
            return nil
        }

        public enum Kept: Sendable, Equatable {
            /// Its kind is kept unless chosen: what a tool can't simply make again.
            case keptByDefault
            case heldBack(HoldBack)
            /// Nothing shows its tool made it.
            case notTheTools
            /// Build data of an Xcode workspace opened in the last week, or with no date.
            case workspaceMayBeInUse(lastUsed: Date?)
        }
    }

    public let id: String
    public let name: String
    public let systemImage: String
    /// The apps that use these locations. The Developer page moves nothing while one of them is running.
    public let appBundleIdentifiers: [String]
    public let locations: [Location]
    /// The beginnings of the identifiers of more apps that use these locations, each carrying its version after them.
    public var appIdentifierPrefixes: [String] = []
    /// The programs of the tool, by name, that use these locations with no app around them, such as `ollama serve`.
    public var programs: [String] = []
    /// Where the installer keeps the versions of the tool, so what runs from there is the tool, whatever its name.
    public var versionFolders: [URL] = []
    /// The tool's own commands to list its models and remove one, given to copy while its program is on this Mac.
    public var modelCommands: [String] = []
    /// The tool's own commands to clean its cache, given to copy while its program is on this Mac.
    public var cacheCommands: [String] = []
    /// The folders the tool keeps elsewhere through a link, which Peel doesn't follow: moving the link frees nothing,
    /// and what it leads to is the tool's own on that disk.
    public var keptElsewhere: [URL] = []

    public var total: SizeTotal {
        SizeTotal(locations.map(\.size))
    }

    /// What Select Recommended would select: the part of `total` Peel recommends.
    public var recommendedTotal: SizeTotal {
        SizeTotal(locations.filter(\.isRecommended).map(\.size))
    }

    public var selectableRows: SelectableRows<URL> {
        SelectableRows(
            rows: locations.map(\.url),
            selectable: locations.filter { $0.heldBack?.cannotBeMoved != true }.map(\.url),
            recommended: locations.filter(\.isRecommended).map(\.url)
        )
    }

    /// The name of one of the environment's apps, or programs, that is running, which is the one to ask the user to
    /// quit, or nil when none runs. Nothing it writes in moves while one runs, from the app or `peel`. Asked each time,
    /// since an app can be opened at any moment.
    public var runningApp: String? {
        let finderName = { (app: NSRunningApplication) in
            AppInspector.name(ofRunningAppAt: app.bundleURL, calledByItself: app.localizedName)
        }
        let named = appBundleIdentifiers.lazy.compactMap { identifier in
            NSRunningApplication.runningApplications(withBundleIdentifier: identifier).lazy.compactMap(finderName).first
        }.first
        if let named { return named }
        if !appIdentifierPrefixes.isEmpty {
            let running = NSWorkspace.shared.runningApplications.filter { running in
                guard let identifier = running.bundleIdentifier else { return false }
                return appIdentifierPrefixes.contains(where: identifier.hasPrefix)
            }
            // The services inside an app carry its prefix too, and the person can quit only the app.
            let app = running.first { $0.activationPolicy == .regular } ?? running.first
            if let name = app.flatMap(finderName) { return name }
        }
        guard !programs.isEmpty || !versionFolders.isEmpty, let running = RunningProgram.ofEveryProcess()
        else { return nil }
        let names = RunningProgram.names(of: running)
        if let named = programs.first(where: names.contains) { return named }
        guard !versionFolders.isEmpty else { return nil }
        return running.values.contains { isAVersion(URL(filePath: $0)) } ? name : nil
    }

    /// What to quit before the rows at `urls` move. A tool that runs holds its own version, so an older one can go.
    public func toQuit(beforeMoving urls: Set<URL>) -> String? {
        urls.allSatisfy(isAVersion) ? nil : runningApp
    }

    private func isAVersion(_ url: URL) -> Bool {
        let path = PathPattern.comparablePath(of: url)
        return versionFolders.contains { PathComponents.isPath(path, inside: PathPattern.comparablePath(of: $0)) }
    }
}

public enum DeveloperCaches {
    struct Definition {
        let id: String
        let name: String
        let systemImage: String
        let appBundleIdentifiers: [String]
        var folders: [Folder]
        /// The tool's own folder inside a folder its vendor shares with other products, such as
        /// `Library/Caches/Google/AndroidStudio*`. Space leaves only that part of the vendor's folder to Developer.
        var ownFolders: [String] = []
        /// The beginnings of the identifiers of apps that carry their version in it (`com.adobe.PremierePro.25`).
        var appIdentifierPrefixes: [String] = []
        var programs: [String] = []
        var versionFolders: [String] { folders.filter { !$0.launchers.isEmpty }.map(\.path) }
        /// The Homebrew formulae that install the tool, whose programs keep these folders too.
        var homebrewFormulae: [String] = []
        var modelCommands: ToolCommands?
        var cacheCommands: ToolCommands?

        /// Whether the tool has no app of its own, as `brew` and `pip` have none, so no list of apps says it is here.
        var hasNoApp: Bool { appBundleIdentifiers.isEmpty && appIdentifierPrefixes.isEmpty }
    }

    /// A tool's own commands, which keep its store in step. The Developer page gives them to copy, never runs them,
    /// and only while `program` is in a folder commands run from.
    struct ToolCommands {
        let program: String
        let lines: [String]
        /// Where the tool documents them, read at a commit.
        let sources: [String]
    }

    /// A folder a tool keeps, relative to the home folder or to the user's cache folder, and what it holds.
    struct Folder {
        enum Base {
            case home
            /// The folder macOS gives each user for caches, `getconf DARWIN_USER_CACHE_DIR`.
            case userCache
            /// The folder macOS gives each user for temporary files, `getconf DARWIN_USER_TEMP_DIR`. What a program
            /// still has open there is never listed: it is in use, not left behind.
            case userTemporary
        }

        let path: String
        let kind: DeveloperEnvironment.ContentKind
        /// Where the tool documents the folder: a page, or the file inside Xcode that names it.
        let source: String
        /// A store the tool can turn on inside the folder, which projects then link into. While an entry by that
        /// name is there, a link included, the folder is listed without a checkmark: moving it breaks them.
        let storeInside: String?
        /// How far inside the folder its rows are: 0 lists it whole, 1 lists each folder in it, as Xcode keeps one per
        /// system version, and 2 each folder two levels down, as Xcode keeps each archive in a folder for its day.
        let rowsDepth: Int
        /// The ending every row's name has, such as `.xcarchive`, or nil for any.
        let rowEnding: String?
        /// The file that marks each row's folder, as Jan marks a model's with `model.yml`, or nil. The rows are then
        /// the folders holding it, at any depth up to three, and what holds none is not listed.
        let rowsHolding: String?
        /// The beginning of the names among its places that are none of its rows, as GPT4All leaves its unfinished
        /// `incomplete-` downloads out of its models.
        let leavesOut: String?
        /// The name of the one file a tool writes here, and writes again as `<name>.1`, `<name>.2` and so on once it is
        /// taken, as wget names its log: only a regular file named so is one of the folder's places.
        let numberedFile: String?
        /// True for Xcode's DerivedData, whose rows are the tool's own only when `derivedDataRow(at:)` shows it.
        let rowsAreDerivedData: Bool
        /// True for an editor's `workspaceStorage`, whose rows are listed only when `goneProject(at:)` names one.
        let rowsAreProjectState: Bool
        /// True for a store kept in a folder for each format (`v3`, `v11`), as pnpm keeps one for each format its
        /// releases wrote: each such folder is a row, and a place already named for a format is one.
        let rowsAreFormats: Bool
        /// The setting that moves the folder elsewhere: Xcode's, or one in the tool's own configuration file.
        let movedBy: Relocation?
        let base: Base
        /// The links, relative to the home folder, a tool's installer puts on the path to the version it runs. When
        /// set, the folder's rows are the versions it keeps beside that one (`olderVersions(in:home:)`).
        let launchers: [String]
        /// Where a Git clone here comes from when it is the tool's own, as `ToolSettings.gitAddress` writes it. A clone
        /// of anything else, which the person may have added under the same name, is listed and never selected.
        let clonedFrom: String?
        /// True for a folder a running program may use without holding it open, which is listed and not selected
        /// while something wrote to it within `HoldBack.stillInUse`.
        let holdsBackRecentWrites: Bool
        /// True for a server's folder named `<kind>.<port>.<number>` at each start: the newest of its kind on a port a
        /// process of this account listens on is the running server's.
        let namesItsPort: Bool
        /// True for completions zsh loads from the folder as it needs them, without holding it open: while a zsh of
        /// this account runs, the folder is listed and not selected.
        let isLoadedByZsh: Bool
        /// How the tool picks the build it runs among the folder's entries named with `prefix`: the first by name,
        /// descending, that holds one of `binaries`. When set, the rows are the other builds.
        let runsTheFirst: (prefix: String, binaries: [String])?
        /// The beginning of the names of the files the tool writes directly in the folder with the unstaged changes of
        /// the person, as pre-commit writes `patch<time>-<pid>`: while one is there, the folder is not recommended.
        let setsAsideChanges: String?

        init(
            _ path: String, _ kind: DeveloperEnvironment.ContentKind, source: String, storeInside: String? = nil,
            rowsDepth: Int = 0, rowEnding: String? = nil, rowsHolding: String? = nil, leavesOut: String? = nil,
            numberedFile: String? = nil,
            rowsAreDerivedData: Bool = false, rowsAreProjectState: Bool = false, rowsAreFormats: Bool = false,
            movedBy: Relocation? = nil, base: Base = .home,
            launchers: [String] = [], clonedFrom: String? = nil, holdsBackRecentWrites: Bool = false,
            namesItsPort: Bool = false, isLoadedByZsh: Bool = false,
            runsTheFirst: (prefix: String, binaries: [String])? = nil, setsAsideChanges: String? = nil
        ) {
            self.runsTheFirst = runsTheFirst
            self.setsAsideChanges = setsAsideChanges
            self.path = path
            self.kind = kind
            self.source = source
            self.storeInside = storeInside
            self.rowsDepth = rowsDepth
            self.rowEnding = rowEnding
            self.rowsHolding = rowsHolding
            self.leavesOut = leavesOut
            self.numberedFile = numberedFile
            self.rowsAreDerivedData = rowsAreDerivedData
            self.rowsAreProjectState = rowsAreProjectState
            self.rowsAreFormats = rowsAreFormats
            self.movedBy = movedBy
            self.base = base
            self.launchers = launchers
            self.clonedFrom = clonedFrom
            self.holdsBackRecentWrites = holdsBackRecentWrites
            self.namesItsPort = namesItsPort
            self.isLoadedByZsh = isLoadedByZsh
        }

        /// Why the folder at `url` is not recommended for the changes the tool set aside in it, or for not being known
        /// to hold none, read from its listing without opening anything; nil when it holds none.
        func changesSetAside(at url: URL) -> HoldBack? {
            guard let setsAsideChanges else { return nil }
            switch ScanReads.listing(of: url) {
            case .names(let names):
                return names.contains { $0.hasPrefix(setsAsideChanges) } ? .holdsChangesSetAside : nil
            case .missing: return nil
            case .unreadable: return .couldNotBeRead
            case .holdsTooMany: return .tooManyToLookThrough
            }
        }

        /// Whether what is at `url` is the tool's own, as far as where it was cloned from says.
        func isTheTools(at url: URL) -> Bool {
            clonedFrom.map { ToolSettings.cloneAddress(of: url) == $0 } ?? true
        }

        /// The versions in `folder` beside the ones its launchers run, or none when a launcher is not the installer's
        /// link into it: a launcher of the person's own may run any version, so none can be called old.
        func olderVersions(in folder: URL, home: URL) -> [URL] {
            let base = PathComponents.of(PathPattern.comparablePath(of: folder))
            var running: Set<String> = []
            for launcher in launchers {
                let link = home.appending(path: launcher)
                let path = link.path(percentEncoded: false)
                guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else {
                    if link.isMissing { continue }
                    return []
                }
                let target = URL(filePath: destination, relativeTo: link.deletingLastPathComponent())
                    .standardizedFileURL
                let names = PathComponents.of(PathPattern.comparablePath(of: target))
                guard names.count > base.count, names.starts(with: base) else { return [] }
                running.insert(names[base.count])
            }
            guard !running.isEmpty else { return [] }
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles]
            )) ?? []
            return entries.filter { entry in
                (try? entry.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true
            }.map { folder.appending(path: $0.lastPathComponent) }
                .filter { !running.contains(PathComponents.of(PathPattern.comparablePath(of: $0)).last ?? "") }
        }

        /// The builds in `folder` beside the one the tool runs (`runsTheFirst`), or the folder whole while none it runs
        /// is there to tell them apart.
        func buildsBesideTheOneItRuns(in folder: URL) -> [URL] {
            guard let runsTheFirst, let entries = Self.subfolders(of: folder) else { return [folder] }
            let builds = entries.filter { $0.lastPathComponent.utf8.starts(with: runsTheFirst.prefix.utf8) }
                .sorted { $1.lastPathComponent.utf8.lexicographicallyPrecedes($0.lastPathComponent.utf8) }
            var info = stat()
            let running = builds.first { build in
                runsTheFirst.binaries.contains { binary in
                    stat(build.appending(path: binary).path(percentEncoded: false), &info) == 0
                }
            }
            guard let running else { return [folder] }
            return builds.filter { $0 != running }
        }

        /// Where the folder is: at `path` in its base, and where the setting that moves it says.
        func root(in environment: SearchEnvironment) -> URL? {
            switch base {
            case .home: environment.homeDirectory
            case .userCache: environment.userCacheDirectory
            case .userTemporary: environment.userTemporaryDirectory
            }
        }

        func placeByName(in root: URL) -> URL {
            let names = path.split(separator: "/").prefix { !$0.contains { "*?[".contains($0) } }
            return root.appending(path: names.joined(separator: "/"))
        }

        func takes(_ place: URL) -> Bool {
            !(leavesOut.map { place.lastPathComponent.hasPrefix($0) } ?? false)
                && (numberedFile.map { Self.isNumberedFile(place, named: $0) } ?? true)
        }

        /// Whether `place` is a regular file named `name`, or `name`, a dot and a number with nothing after it.
        private static func isNumberedFile(_ place: URL, named name: String) -> Bool {
            let last = place.lastPathComponent
            let number = last.hasPrefix(name + ".") ? last.dropFirst(name.count + 1) : ""
            let isNumbered = !number.isEmpty && number.allSatisfy { $0.isASCII && $0.isNumber }
            guard last == name || isNumbered else { return false }
            var info = stat()
            return lstat(place.path(percentEncoded: false), &info) == 0 && info.st_mode & S_IFMT == S_IFREG
        }

        func rows(in folder: URL) -> [URL] {
            if rowsAreFormats { return Self.formats(in: folder) }
            guard rowsDepth > 0 || rowsHolding != nil else { return [folder] }
            // A folder whose rows can't be listed, or that holds more than a scan reads, is one row of its own, so its
            // measure says why, as for a folder listed whole: read as no rows, it went unsaid.
            guard let top = Self.subfolders(of: folder) else { return folder.isRealFolder ? [folder] : [] }
            if let rowsHolding { return Self.folders(holding: rowsHolding, among: top) }
            var level = top
            var whole: [URL] = []
            for _ in 1..<rowsDepth {
                level = level.flatMap { url in
                    guard let inside = Self.subfolders(of: url) else {
                        if url.isRealFolder { whole.append(url) }
                        return [URL]()
                    }
                    return inside
                }
            }
            guard let rowEnding else { return level + whole }
            return level.filter { $0.lastPathComponent.hasSuffix(rowEnding) } + whole
        }

        /// The store of each format in `folder`, or `folder` itself when its name is a format's. A folder that can't be
        /// listed is one row, as in `rows(in:)`.
        private static func formats(in folder: URL) -> [URL] {
            guard !Relocation.isAVersion(folder.lastPathComponent) else { return [folder] }
            guard let top = subfolders(of: folder) else { return folder.isRealFolder ? [folder] : [] }
            return top.filter { Relocation.isAVersion($0.lastPathComponent) }
        }

        private static func folders(holding marker: String, among top: [URL]) -> [URL] {
            var found: [URL] = []
            var level = top
            for _ in 0..<3 {
                var next: [URL] = []
                for candidate in level {
                    let values = try? candidate.appending(path: marker).resourceValues(forKeys: [.isRegularFileKey])
                    if values?.isRegularFile == true {
                        found.append(candidate)
                    } else if let inside = subfolders(of: candidate) {
                        next += inside
                    } else {
                        found.append(candidate)
                    }
                }
                level = next
            }
            return found
        }

        /// The folders in `folder`, Finder's hidden ones left out, or nil when it can't be listed or holds more than a
        /// scan reads, which is counted rather than read.
        private static func subfolders(of folder: URL) -> [URL]? {
            guard case .names(let names) = ScanReads.listing(of: folder) else { return nil }
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey]
            // Named from `folder`, which keeps the spelling the rest of the list uses.
            return names.lazy.filter { !$0.hasPrefix(".") }
                .map { folder.appending(path: $0, directoryHint: .notDirectory) }
                .filter { url in
                    let values = try? url.resourceValues(forKeys: keys)
                    return values?.isDirectory == true && values?.isSymbolicLink != true && values?.isHidden != true
                }
        }

        /// What the folder at `url` holds now: installed packages once its store is there, `kind` otherwise.
        func kind(at url: URL) -> DeveloperEnvironment.ContentKind {
            guard let storeInside else { return kind }
            let store = url.appending(path: storeInside).path(percentEncoded: false)
            return (try? FileManager.default.attributesOfItem(atPath: store)) != nil ? .environments : kind
        }
    }

    /// A setting of Xcode's that holds a path, as Xcode's Settings > Locations writes it.
    @Sendable static func xcodePreference(_ key: String) -> String? {
        CFPreferencesCopyAppValue(key as CFString, "com.apple.dt.Xcode" as CFString) as? String
    }

    /// The caches Xcode 27 names inside DerivedData, beside the folder it makes for each workspace.
    private static let derivedDataCaches: Set<String> = [
        "ModuleCache.noindex", "SDKStatCaches.noindex", "CompilationCache.noindex", "SymbolCache.noindex",
        "SDKExplicitPrecompiledModules",
    ]

    /// Whether a folder in DerivedData is Xcode's, and the workspace it was built for: a cache Xcode names, or a
    /// folder whose `info.plist` names its workspace, as Xcode writes one in each.
    static func derivedDataRow(at url: URL) -> (workspace: DeveloperEnvironment.Workspace?, isXcodes: Bool) {
        guard !derivedDataCaches.contains(url.lastPathComponent) else { return (nil, true) }
        guard
            let info = BoundedRead.propertyList(at: url.appending(path: "info.plist"), maximum: 64 * 1_024),
            let path = info["WorkspacePath"] as? String, !path.isEmpty
        else { return (nil, false) }
        let name = URL(filePath: path).deletingPathExtension().lastPathComponent
        return (DeveloperEnvironment.Workspace(name: name, lastUsed: info["LastAccessedDate"] as? Date), true)
    }

    /// The name of the project whose state VS Code, or an editor built on it, keeps at `url`, when that project is
    /// gone: the `workspace.json` it writes names its folder or workspace file, which is missing from a folder that
    /// is still there. A project on a disk that is not connected, or on another machine, is not known to be gone.
    static func goneProject(at url: URL) -> String? {
        guard
            let data = BoundedRead.data(at: url.appending(path: "workspace.json"), maximum: 64 * 1_024),
            let meta = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let written = meta["folder"] as? String ?? meta["workspace"] as? String,
            let project = URL(string: written), project.isFileURL,
            project.isMissing, !project.isOnADiskNotConnected, !project.deletingLastPathComponent().isMissing
        else { return nil }
        return meta["folder"] != nil ? project.lastPathComponent : project.deletingPathExtension().lastPathComponent
    }

    static func archive(at url: URL) -> DeveloperEnvironment.Archive? {
        guard
            let facts = BoundedRead.propertyList(at: url.appending(path: "Info.plist")),
            let app = facts["ApplicationProperties"] as? [String: Any]
        else { return nil }
        let version = AppInspector.stated(app["CFBundleShortVersionString"])
        let build = AppInspector.stated(app["CFBundleVersion"])
        guard version != nil || build != nil else { return nil }
        return DeveloperEnvironment.Archive(version: version, build: build)
    }

    /// The table's folders of models in `home` of the tool `formula` installs, as they are on the disk now.
    static func modelFolders(ofFormula formula: String, home: URL) -> [URL] {
        definitions.filter { $0.homebrewFormulae.contains(formula) }.flatMap(\.folders)
            .filter { $0.kind == .models && $0.base == .home }
            .flatMap { PathPattern.expand($0.path, home: home, from: .peel) }
    }

    /// Whether `url` is a layer of an Ollama store, wherever `OLLAMA_MODELS` put it: a file named for its digest in the
    /// store's `blobs`, beside its `manifests` (Ollama's `manifest/paths.go`). A layer serves every model using it.
    static func isALayerOfAnOllamaStore(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        guard name.count == 71, name.hasPrefix("sha256-"), name.dropFirst(7).allSatisfy(\.isHexDigit) else {
            return false
        }
        let blobs = url.deletingLastPathComponent()
        guard blobs.lastPathComponent == "blobs" else { return false }
        var info = stat()
        let manifests = blobs.deletingLastPathComponent().appending(path: "manifests")
        return lstat(manifests.path(percentEncoded: false), &info) == 0
    }

    /// Whether `folder` is the home of rustup or Cargo moved elsewhere (`RUSTUP_HOME`, `CARGO_HOME`), known by what
    /// each keeps there: rustup's `settings.toml` and `toolchains`, Cargo's `bin` and its record of what it installed.
    static func isARustHome(_ folder: URL) -> Bool {
        let path = folder.path(percentEncoded: false)
        var info = stat()
        func holds(_ name: String) -> Bool { lstat(path + "/" + name, &info) == 0 }
        return holds("settings.toml") && holds("toolchains")
            || ["bin/cargo", ".crates.toml", ".crates2.json"].contains(where: holds)
    }

    /// Whether the item at `path` is, sits inside, or holds one of the table's folders of models in `home`, which
    /// is never selected for the person. A folder it would hold counts only once it is there.
    static func holdsModels(_ path: String, home: String) -> Bool {
        let item = PathComponents.of((path as NSString).standardizingPath)
        let base = PathComponents.of((home as NSString).standardizingPath)
        guard item.count > base.count, zip(base, item).allSatisfy({ $0.lowercased() == $1.lowercased() })
        else { return false }
        let rest = item.dropFirst(base.count)
        return modelFolders.contains { pattern in
            guard zip(pattern, rest).allSatisfy({ fnmatch($0, $1, FNM_CASEFOLD) == 0 }) else { return false }
            guard rest.count < pattern.count else { return true }
            let folder = URL(filePath: home, directoryHint: .isDirectory)
            return !PathPattern.expand(pattern.joined(separator: "/"), home: folder, from: .peel).isEmpty
        }
    }

    private static let modelFolders = definitions.flatMap(\.folders)
        .filter { $0.kind == .models && $0.base == .home }
        .map { PathComponents.of($0.path) }

    /// The table's folders under one home, which Space leaves to the Developer page, worked out once for all the
    /// folders of an area.
    struct FoldersLeftToDeveloper: Sendable {
        private typealias Left = (path: [String], own: [[String]], isKept: Bool, tool: Definition)
        private let folders: [Left]

        /// A folder a setting moved to a disk that does not answer is left to its tool whole, by its name.
        static func read(
            home: URL, userCache: URL? = nil, root: URL = URL(filePath: "/", directoryHint: .isDirectory)
        ) async -> FoldersLeftToDeveloper {
            let homeNames = names(home)
            let userCacheNames = userCache.map(names)
            let usual = DeveloperCaches.definitions.flatMap { definition in
                let own = definition.ownFolders.map { homeNames + PathComponents.of($0) }
                return definition.folders.compactMap { folder -> Left? in
                    let base = switch folder.base {
                    case .home: homeNames
                    case .userCache: userCacheNames
                    case .userTemporary: nil as [String]?
                    }
                    return base.map {
                        ($0 + PathComponents.of(folder.path), own, folder.kind.isKeptByDefault, definition)
                    }
                }
            }
            // A tool's configuration can move a cache into a place Space shows.
            let settings = ToolSettings(home: home, root: root)
            let moves = DeveloperCaches.definitions.flatMap { definition in
                definition.folders.flatMap { folder in
                    let named = folder.movedBy?.named(preference: { _ in nil }, settings: settings) ?? []
                    return named.compactMap { named in
                        folder.movedBy.map { (named, $0, folder.kind, definition) }
                    }
                }
            }
            let byFolder = Dictionary(grouping: moves, by: \.0).sorted { $0.key.path() < $1.key.path() }
            let moved = await byFolder.concurrentMap(width: 4) { named, moves in
                let folder = PathPattern.comparablePath(of: named)
                return await SlowRead.answer(about: folder) { () -> [Left] in
                    let own = names(named)
                    return moves.flatMap { _, move, kind, definition in
                        move.places(in: named).map { (names($0), [own], kind.isKeptByDefault, definition) }
                    }
                } ?? moves.map { _, _, kind, definition in
                    (PathComponents.of(folder), [PathComponents.of(folder)], kind.isKeptByDefault, definition)
                }
            }
            return FoldersLeftToDeveloper(folders: usual + moved.flatMap(\.self))
        }

        /// Not through `comparablePath`, which drops `/private` only from a path that exists: most in the table don't.
        private static func names(_ url: URL) -> [String] {
            PathComponents.of(PathPattern.canonical(url).path(percentEncoded: false))
        }

        /// The tools' own folders inside `folder`, as the name patterns leading to each (`["Google",
        /// "AndroidStudio*"]`). The folder is read as the kernel names it, as the home is, so another spelling of the
        /// same folder (another case, a link) finds the same.
        func inside(_ folder: URL) -> [[String]] {
            let base = PathComponents.of(PathPattern.canonical(folder).path(percentEncoded: false))
            let owned = folders.compactMap { path, own, _, _ -> [String]? in
                guard path.count > base.count, path.starts(with: base) else { return nil }
                let declared = own.first { $0.count > base.count && path.starts(with: $0) }
                return Array((declared ?? Array(path.prefix(base.count + 1)))[base.count...])
            }
            return Set(owned).sorted { $0.joined(separator: "/") < $1.joined(separator: "/") }
        }

        /// Where `item` sits, name by name, found without opening it. A link is not followed: one in place of a folder
        /// kept on another disk still belongs to the tool.
        private func place(of item: URL) -> [String] {
            let path = item.path(percentEncoded: false)
            return PathComponents.of(PathPattern.locatedWithoutOpening(path) ?? path)
        }

        /// Whether `item` is itself one of the folders the table names.
        func isOneOf(_ item: URL) -> Bool {
            let names = place(of: item)
            return folders.contains { path, _, _, _ in
                path.count == names.count && zip(path, names).allSatisfy { fnmatch($0, $1, FNM_CASEFOLD) == 0 }
            }
        }

        /// Whether `item` is, or holds, a folder of a kind the Developer page never recommends, such as renv's store
        /// that projects link into, found without opening it.
        func holdsWhatAToolKeeps(_ item: URL) -> Bool {
            let names = PathComponents.of(PathPattern.canonicalWithoutOpening(item).path(percentEncoded: false))
            return folders.contains { path, _, isKept, _ in
                isKept && path.count >= names.count
                    && zip(path, names).allSatisfy { fnmatch($0, $1, FNM_CASEFOLD) == 0 }
            }
        }

        /// Whether `item` is, or holds, a folder of a tool with no app, such as the cache of `brew`, whose name an app
        /// may share.
        func belongsToAToolWithNoApp(_ item: URL) -> Bool {
            let names = place(of: item)
            return folders.contains { path, _, _, tool in
                tool.hasNoApp && path.count >= names.count
                    && zip(path, names).allSatisfy { fnmatch($0, $1, FNM_CASEFOLD) == 0 }
            }
        }

        /// The tool that keeps `item` inside a folder of a kind the Developer page never recommends, such as a model
        /// in its store, which it looks for there by name. Found without opening it.
        func toolKeeping(_ item: URL) -> String? {
            let names = PathComponents.of(PathPattern.canonicalWithoutOpening(item).path(percentEncoded: false))
            return folders.first { path, _, isKept, _ in
                isKept && path.count < names.count
                    && zip(path, names).allSatisfy { fnmatch($0, $1, FNM_CASEFOLD) == 0 }
            }?.tool.name
        }
    }

    /// The folders the Developer page offers, relative to the home folder. Only folders one tool owns outright
    /// belong here: no toolchain or tool version in use, nothing holding an account or a token, no path inside another.
    static let definitions: [Definition] = [
        // Apple
        Definition(id: "xcode", name: "Xcode", systemImage: "hammer", appBundleIdentifiers: ["com.apple.dt.Xcode", "com.apple.iphonesimulator"], folders: [
            Folder(
                "Library/Developer/Xcode/DerivedData", .buildData,
                source: "https://developer.apple.com/documentation/xcode-release-notes/xcode-26-release-notes",
                rowsDepth: 1, rowsAreDerivedData: true, movedBy: .xcodeSetting("IDECustomDerivedDataLocation")
            ),
            Folder("Library/Developer/Xcode/UserData/Previews/Simulator Devices", .buildData, source: "Xcode 27: DVTSystemPrerequisites.framework, beside DVTSimulatorDeviceRemover"),
            Folder("Library/Developer/Xcode/UserData-Tests/Previews/Simulator Devices", .buildData, source: "Xcode 27: DVTSystemPrerequisites.framework, beside DVTSimulatorDeviceRemover"),
            Folder("Library/Developer/Xcode/UserData/IB Support/Simulator Devices", .buildData, source: "Xcode 27: DVTSystemPrerequisites.framework, beside DVTSimulatorDeviceRemover"),
            Folder("Library/Developer/Xcode/UserData/RT Support/Simulator Devices", .buildData, source: "Xcode 27: DVTSystemPrerequisites.framework, beside DVTSimulatorDeviceRemover"),
            Folder("Library/Developer/XCTestDevices", .buildData, source: "Xcode 27: DVTSystemPrerequisites.framework, beside DVTSimulatorDeviceRemover"),
            Folder("Library/Developer/XCPGDevices", .buildData, source: "Xcode 27: DVTSystemPrerequisites.framework, beside DVTSimulatorDeviceRemover"),
            Folder("Library/Developer/Xcode/iOS DeviceSupport", .deviceSupport, source: "https://developer.apple.com/documentation/xcode-release-notes/xcode-12_2-release-notes", rowsDepth: 1),
            Folder("Library/Developer/Xcode/watchOS DeviceSupport", .deviceSupport, source: "Xcode 27: CoreSymbolicationDT.framework/Resources/JSONCrashLog/DeviceSupportDirectories.py", rowsDepth: 1),
            Folder("Library/Developer/Xcode/tvOS DeviceSupport", .deviceSupport, source: "Xcode 27: CoreSymbolicationDT.framework/Resources/JSONCrashLog/DeviceSupportDirectories.py", rowsDepth: 1),
            Folder("Library/Developer/Xcode/visionOS DeviceSupport", .deviceSupport, source: "Xcode 27: DVTFoundation.framework (\"%@ DeviceSupport\") and XROS.platform/Info.plist (Description visionOS)", rowsDepth: 1),
            Folder("Library/Developer/Xcode/macOS DeviceSupport", .deviceSupport, source: "Xcode 27: CoreSymbolicationDT.framework/Resources/JSONCrashLog/DeviceSupportDirectories.py", rowsDepth: 1),
            Folder("Library/Developer/Xcode/DocumentationCache", .cache, source: "Xcode 27: DVTFoundation.framework, -[DVTDeveloperPaths documentationCacheDirectoryForCurrentApplication]"),
            Folder("Library/Developer/Xcode/DocumentationIndex", .cache, source: "Xcode 27: DVTFoundation.framework, -[DVTDeveloperPaths documentationIndexDirectoryForCurrentApplication]"),
            Folder("Library/Developer/CoreSimulator/Caches", .cache, source: "Xcode 27: /Library/Developer/PrivateFrameworks/CoreSimulator.framework (\"~/Library/Developer/CoreSimulator/Caches/dyld\")"),
            Folder("Library/Logs/CoreSimulator", .logs, source: "Xcode 27: /Library/Developer/PrivateFrameworks/CoreSimulator.framework (\"%s/Library/Logs/CoreSimulator\")"),
            Folder("Library/Caches/com.apple.dt.Xcode", .cache, source: "https://developer.apple.com/documentation/foundation/filemanager/searchpathdirectory/cachesdirectory"),
            Folder("Library/Developer/Packages", .keptDownloads, source: "https://developer.apple.com/documentation/xcode-release-notes/xcode-16_2-release-notes"),
            Folder(
                "Library/Developer/Xcode/Archives", .archives,
                source: "Xcode 27: IDEFoundation.framework, -[IDEDeveloperPaths defaultDistributionArchivesLocation]",
                rowsDepth: 2, rowEnding: ".xcarchive", movedBy: .xcodeSetting("IDECustomDistributionArchivesLocation")
            ),
        ]),
        // Instruments records into a file it makes in the temporary folder from this template (`mkstemps`).
        Definition(
            id: "instruments", name: "Instruments", systemImage: "waveform.path.ecg",
            appBundleIdentifiers: ["com.apple.dt.Instruments"],
            folders: [
                Folder(
                    "instruments??????.ktrace", .logs,
                    source: "Xcode 27: DVTInstrumentsFoundation.framework (\"instrumentsXXXXXX.ktrace\" in NSTemporaryDirectory)",
                    base: .userTemporary, holdsBackRecentWrites: true
                ),
            ]
        ),
        // MobileBuildMCP was XcodeBuildMCP before it was renamed: each name's folders as each version wrote them, never
        // its state or locks.
        Definition(id: "mobilebuildmcp", name: "MobileBuildMCP", systemImage: "hammer", appBundleIdentifiers: [], folders: [
            Folder("Library/Developer/MobileBuildMCP/workspaces/*/DerivedData", .buildData, source: "https://github.com/getsentry/MobileBuildMCP/blob/d13ff0c707b0681769cf31da0eb42c4f94ceafff/src/utils/log-paths.ts#L55-L62"),
            Folder("Library/Developer/MobileBuildMCP/workspaces/*/result-bundles", .buildData, source: "https://github.com/getsentry/MobileBuildMCP/blob/d13ff0c707b0681769cf31da0eb42c4f94ceafff/src/utils/log-paths.ts#L55-L62"),
            Folder("Library/Developer/MobileBuildMCP/workspaces/*/test-products", .buildData, source: "https://github.com/getsentry/MobileBuildMCP/blob/d13ff0c707b0681769cf31da0eb42c4f94ceafff/src/utils/log-paths.ts#L55-L62"),
            Folder("Library/Developer/MobileBuildMCP/workspaces/*/logs", .logs, source: "https://github.com/getsentry/MobileBuildMCP/blob/d13ff0c707b0681769cf31da0eb42c4f94ceafff/src/utils/log-paths.ts#L55-L62"),
            Folder("Library/Developer/XcodeBuildMCP/workspaces/*/DerivedData", .buildData, source: "https://github.com/getsentry/MobileBuildMCP/blob/e21bf437b923d9717624b6c97c9d367dbf210dff/src/utils/log-paths.ts#L55-L62"),
            Folder("Library/Developer/XcodeBuildMCP/workspaces/*/result-bundles", .buildData, source: "https://github.com/getsentry/MobileBuildMCP/blob/e21bf437b923d9717624b6c97c9d367dbf210dff/src/utils/log-paths.ts#L55-L62"),
            Folder("Library/Developer/XcodeBuildMCP/workspaces/*/test-products", .buildData, source: "https://github.com/getsentry/MobileBuildMCP/blob/e21bf437b923d9717624b6c97c9d367dbf210dff/src/utils/log-paths.ts#L55-L62"),
            Folder("Library/Developer/XcodeBuildMCP/workspaces/*/logs", .logs, source: "https://github.com/getsentry/MobileBuildMCP/blob/e21bf437b923d9717624b6c97c9d367dbf210dff/src/utils/log-paths.ts#L55-L62"),
            Folder("Library/Developer/XcodeBuildMCP/DerivedData", .buildData, source: "https://github.com/getsentry/MobileBuildMCP/blob/8ad1a781cb6145acc176965dede823ed245357ac/src/utils/log-paths.ts#L4-L7"),
            Folder("Library/Developer/XcodeBuildMCP/logs", .logs, source: "https://github.com/getsentry/MobileBuildMCP/blob/8ad1a781cb6145acc176965dede823ed245357ac/src/utils/log-paths.ts#L4-L7"),
        ]),
        Definition(id: "swiftpm", name: "Swift Package Manager", systemImage: "swift", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/org.swift.swiftpm", .downloads, source: "https://github.com/swiftlang/swift-package-manager/blob/708c2736d671a3c32a6a058cd3ee331b36852876/Sources/Basics/FileSystem/FileSystem+Extensions.swift#L246-L253"),
        ]),
        Definition(id: "cocoapods", name: "CocoaPods", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/CocoaPods", .downloads, source: "https://github.com/CocoaPods/CocoaPods/blob/b80e113e28a7e23cd6dbc169f0c923f6b48bf7a2/lib/cocoapods/config.rb#L23"),
            // The CDN copy of the public spec index. The spec repositories a person added sit beside it and stay.
            Folder(".cocoapods/repos/trunk", .cache, source: "https://github.com/CocoaPods/Core/blob/4c1beb2e068e1055d8ed9fa079f94e7817157ba3/lib/cocoapods-core/trunk_source.rb#L2-L7"),
            // The Git clone of the same index, which CocoaPods made as `master` before it read the CDN, and which its
            // 1.8 notes say may go once projects read the CDN; added now, it is named `cocoapods`
            // (`Source::Manager#name_for_url`).
            Folder(".cocoapods/repos/master", .downloads, source: "https://blog.cocoapods.org/CocoaPods-1.8.0-beta/", clonedFrom: "github.com/cocoapods/specs"),
            Folder(".cocoapods/repos/cocoapods", .downloads, source: "https://github.com/CocoaPods/Core/blob/4c1beb2e068e1055d8ed9fa079f94e7817157ba3/lib/cocoapods-core/source/manager.rb#L426-L478", clonedFrom: "github.com/cocoapods/specs"),
        ]),
        Definition(id: "carthage", name: "Carthage", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/org.carthage.CarthageKit", .downloads, source: "https://github.com/Carthage/Carthage/blob/e33e133a5427129b38bfb1ae18d8f56b29a93204/Source/CarthageKit/Constants.swift#L31"),
        ]),
        Definition(id: "homebrew", name: "Homebrew", systemImage: "mug", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/Homebrew/downloads", .downloads, source: "https://github.com/Homebrew/brew/blob/1299da92f98e1284cc762977c0e2de31dbb5854c/Library/Homebrew/download_strategy/abstract_file_download_strategy.rb#L42", movedBy: .homebrewCache(inside: "downloads")),
            Folder("Library/Caches/Homebrew/Cask", .downloads, source: "https://github.com/Homebrew/brew/blob/1299da92f98e1284cc762977c0e2de31dbb5854c/Library/Homebrew/cask/cache.rb#L9", movedBy: .homebrewCache(inside: "Cask")),
            Folder("Library/Caches/Homebrew/bootsnap", .cache, source: "https://github.com/Homebrew/brew/blob/1299da92f98e1284cc762977c0e2de31dbb5854c/Library/Homebrew/startup/bootsnap.rb#L45", movedBy: .homebrewCache(inside: "bootsnap")),
            Folder("Library/Caches/Homebrew/*_cache", .cache, source: "https://github.com/Homebrew/brew/blob/1299da92f98e1284cc762977c0e2de31dbb5854c/Library/Homebrew/package_manager_cache.rb#L8-L27", movedBy: .homebrewCache(inside: "*_cache")),
            Folder("Library/Caches/Homebrew/glide_home", .cache, source: "https://github.com/Homebrew/brew/blob/1299da92f98e1284cc762977c0e2de31dbb5854c/Library/Homebrew/package_manager_cache.rb#L15", movedBy: .homebrewCache(inside: "glide_home")),
            Folder("Library/Caches/Homebrew/api-source", .downloads, source: "https://github.com/Homebrew/brew/blob/1299da92f98e1284cc762977c0e2de31dbb5854c/Library/Homebrew/api.rb#L26", movedBy: .homebrewCache(inside: "api-source")),
            Folder("Library/Caches/Homebrew/gh-actions-artifact", .downloads, source: "https://github.com/Homebrew/brew/blob/1299da92f98e1284cc762977c0e2de31dbb5854c/Library/Homebrew/utils/github/artifacts/github_artifact_download_strategy.rb#L9", movedBy: .homebrewCache(inside: "gh-actions-artifact")),
            Folder("Library/Logs/Homebrew", .logs, source: "https://github.com/Homebrew/brew/blob/1299da92f98e1284cc762977c0e2de31dbb5854c/Library/Homebrew/utils/os.sh#L55-L56"),
        ]),
        Definition(id: "swiftlint", name: "SwiftLint", systemImage: "swift", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/SwiftLint", .cache, source: "https://github.com/realm/SwiftLint/blob/ec4691d9e813a1d3358e82917326b56b0a71d3c9/Source/SwiftLintFramework/Configuration/Configuration+Cache.swift#L80-L85"),
        ]),
        Definition(id: "tuist", name: "Tuist", systemImage: "hammer", appBundleIdentifiers: [], folders: [
            Folder(".cache/tuist", .buildData, source: "https://github.com/tuist/tuist/blob/9365e96671e69386cccae77079743ff871e14b79/server/priv/docs/en/cli/directories.md"),
        ]),
        // JavaScript
        Definition(id: "nodejs", name: "Node.js", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder(
                "node-compile-cache/", .cache,
                source: "https://github.com/nodejs/node/blob/6f71b9ba66553e2f3b31d99db2e1cc19891b3614/doc/api/module.md#L378-L385",
                base: .userTemporary
            ),
        ]),
        Definition(id: "npm", name: "npm", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder(".npm/_cacache", .downloads, source: "https://github.com/npm/cli/blob/b317f16c80df02ea3628cfa77170d5ae9b59720c/workspaces/config/lib/definitions/definitions.js#L443", movedBy: .npmCache(inside: "_cacache")),
            Folder(".npm/_npx", .downloads, source: "https://github.com/npm/cli/blob/b317f16c80df02ea3628cfa77170d5ae9b59720c/workspaces/config/lib/definitions/definitions.js#L444", movedBy: .npmCache(inside: "_npx")),
            Folder(".npm/_logs", .logs, source: "https://github.com/npm/cli/blob/b317f16c80df02ea3628cfa77170d5ae9b59720c/workspaces/config/lib/definitions/definitions.js#L1481-L1486", movedBy: .npmCache(inside: "_logs")),
            Folder(".npm/_prebuilds", .downloads, source: "https://github.com/prebuild/prebuild-install/blob/8e4dbad54ac92c480e2ff213d46140b5fd9a3545/README.md#L148-L154", movedBy: .npmCache(inside: "_prebuilds")),
        ]),
        Definition(id: "yarn", name: "Yarn", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/Yarn", .downloads, source: "https://github.com/yarnpkg/yarn/blob/c2dda503f3759b5be5f0e24ecd9cf5c97a540147/src/util/user-dirs.js#L32-L33", movedBy: .yarnCache),
            // Yarn's Plug'n'Play projects load every package from this cache, so it is listed and never selected:
            // moving it breaks each such project until `yarn install` runs in it again.
            Folder(".yarn/berry/cache", .environments, source: "https://github.com/yarnpkg/berry/blob/e4e423a1eb117b5129f20ac626a03eb7a97aedff/packages/yarnpkg-core/sources/Configuration.ts", movedBy: .yarnGlobalFolder(inside: "cache")),
            Folder(".yarn/berry/metadata", .cache, source: "https://github.com/yarnpkg/berry/blob/e4e423a1eb117b5129f20ac626a03eb7a97aedff/packages/plugin-npm/sources/npmHttpUtils.ts#L317", movedBy: .yarnGlobalFolder(inside: "metadata")),
        ]),
        Definition(id: "pnpm", name: "pnpm", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder("Library/pnpm/store", .environments, source: "https://github.com/pnpm/pnpm.io/blob/ae60a09ef4fe5929d937a24df02e21ecd08c3edc/docs/settings/store.md#L15", rowsAreFormats: true, movedBy: .pnpmStore),
            Folder(".pnpm-store", .environments, source: "https://github.com/pnpm/pnpm.io/blob/ae60a09ef4fe5929d937a24df02e21ecd08c3edc/versioned_docs_archived/version-6.x/npmrc.md#L95-L100", rowsAreFormats: true),
            Folder("Library/Caches/pnpm", .cache, source: "https://github.com/pnpm/pnpm.io/blob/ae60a09ef4fe5929d937a24df02e21ecd08c3edc/docs/settings/other.md#L175"),
        ]),
        Definition(id: "bun", name: "Bun", systemImage: "cube", appBundleIdentifiers: [], folders: [
            // Bun's global virtual store, once turned on, is `links`, and every project's `node_modules` then points
            // into it (Bun's documentation, "Global virtual store").
            Folder(".bun/install/cache", .downloads, source: "https://github.com/oven-sh/bun/blob/aa8307619d8dccbda113a5a4aa1885e0cef7eaba/docs/pm/global-store.mdx", storeInside: "links"),
            Folder("Library/Caches/bun", .cache, source: "https://github.com/oven-sh/bun/blob/aa8307619d8dccbda113a5a4aa1885e0cef7eaba/src/jsc/RuntimeTranspilerCache.rs#L657-L660"),
        ]),
        Definition(id: "giget", name: "giget", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder(".cache/giget", .downloads, source: "https://github.com/unjs/giget/blob/34f8cb6455636fe3652427ef2769aff521ed07bb/src/_utils.ts#L92-L95"),
        ]),
        // Vite+ calls its cache disposable; beside it, and in ~/.vite-plus for an older install, it keeps its runtimes.
        Definition(id: "viteplus", name: "Vite+", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder(".cache/vite-plus", .cache, source: "https://github.com/voidzero-dev/vite-plus/blob/e8f6108b613cd9533f24fdb0f03e87720f921de9/crates/vp_shared/src/dirs.rs#L85-L86"),
            Folder(".vite-plus/cache", .cache, source: "https://github.com/voidzero-dev/vite-plus/blob/e8f6108b613cd9533f24fdb0f03e87720f921de9/crates/vp_shared/src/env_config.rs#L624-L636"),
        ]),
        Definition(id: "deno", name: "Deno", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            // `DENO_DIR` keeps the REPL history (`deno_history.txt`) and what scripts store (`location_data`)
            // beside its caches, so the caches are named one by one, as Deno's `deno_dir.rs` names them. `deps` and
            // the `_v1` databases are Deno 1's names.
            Folder("Library/Caches/deno/remote", .downloads, source: "https://github.com/denoland/deno/blob/b4f08f127652d8442b4d3dbabc277aca3840bc1d/libs/resolver/cache/deno_dir.rs"),
            Folder("Library/Caches/deno/deps", .downloads, source: "https://github.com/denoland/deno/blob/a98e146a55b209458160bcd148497310a9e14441/cli/cache/deno_dir.rs"),
            Folder("Library/Caches/deno/npm", .downloads, source: "https://github.com/denoland/deno/blob/b4f08f127652d8442b4d3dbabc277aca3840bc1d/libs/resolver/cache/deno_dir.rs"),
            Folder("Library/Caches/deno/dl", .downloads, source: "https://github.com/denoland/deno/blob/b4f08f127652d8442b4d3dbabc277aca3840bc1d/libs/resolver/cache/deno_dir.rs"),
            Folder("Library/Caches/deno/gen", .buildData, source: "https://github.com/denoland/deno/blob/b4f08f127652d8442b4d3dbabc277aca3840bc1d/libs/resolver/cache/deno_dir.rs"),
            Folder("Library/Caches/deno/registries", .cache, source: "https://github.com/denoland/deno/blob/b4f08f127652d8442b4d3dbabc277aca3840bc1d/libs/resolver/cache/deno_dir.rs"),
            Folder("Library/Caches/deno/*_cache_v1", .cache, source: "https://github.com/denoland/deno/blob/9e575a286269c38c1af0a918a2a4ea4639a3004b/cli/cache/deno_dir.rs"),
            Folder("Library/Caches/deno/*_cache_v2", .cache, source: "https://github.com/denoland/deno/blob/b4f08f127652d8442b4d3dbabc277aca3840bc1d/libs/resolver/cache/deno_dir.rs"),
        ]),
        Definition(id: "reactnative", name: "React Native CLI", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/react-native-cli", .cache, source: "https://github.com/react-native-community/cli/blob/f4c4ef37ccf98e0205d4a8bc5d9f40f24f1120fd/packages/cli-tools/src/cacheManager.ts#L49-L50"),
        ]),
        Definition(id: "metro", name: "Metro", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder(
                "metro-cache/", .cache,
                source: "https://github.com/facebook/metro/blob/55d9481977172bb8fd35b5f9f4e19685202717a0/packages/metro-config/src/defaults/index.js#L159-L161",
                base: .userTemporary
            ),
            Folder(
                "metro-file-map-*", .cache,
                source: "https://github.com/facebook/metro/blob/55d9481977172bb8fd35b5f9f4e19685202717a0/packages/metro-file-map/src/cache/DiskCacheManager.js#L70-L84",
                base: .userTemporary
            ),
        ]),
        Definition(id: "expo", name: "Expo", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder(".expo/expo-go", .downloads, source: "https://github.com/expo/expo/blob/57441f28c9eea248b6672ffbdcd529b072ea271e/packages/@expo/cli/src/utils/downloadExpoGoAsync.ts#L128-L129"),
            Folder(".expo/versions-cache", .cache, source: "https://github.com/expo/expo/blob/57441f28c9eea248b6672ffbdcd529b072ea271e/packages/@expo/cli/src/api/getVersions.ts#L47"),
            Folder(".expo/ios-simulator-app-cache", .downloads, source: "https://github.com/expo/expo/blob/57441f28c9eea248b6672ffbdcd529b072ea271e/packages/@expo/cli/src/utils/downloadExpoGoAsync.ts#L21"),
            Folder(".expo/android-apk-cache", .downloads, source: "https://github.com/expo/expo/blob/57441f28c9eea248b6672ffbdcd529b072ea271e/packages/@expo/cli/src/utils/downloadExpoGoAsync.ts#L27"),
            Folder(".expo/schema-cache", .cache, source: "https://github.com/expo/expo/blob/57441f28c9eea248b6672ffbdcd529b072ea271e/packages/@expo/cli/src/api/getExpoSchema.ts#L83"),
            Folder(".expo/native-modules-cache", .cache, source: "https://github.com/expo/expo/blob/57441f28c9eea248b6672ffbdcd529b072ea271e/packages/@expo/cli/src/api/getNativeModuleVersions.ts#L35"),
            Folder(
                ".create-expo-app", .cache,
                source: "https://github.com/expo/expo/blob/4a4867fc2948d881deaa704b800d702f0ae377e6/packages/create-expo/src/utils/npm.ts#L22-L25",
                base: .userTemporary
            ),
        ]),
        Definition(id: "nx", name: "Nx", systemImage: "cube", appBundleIdentifiers: [], folders: [
            // One workspace's `cache` and `databases`, named by 16 hex digits of a hash. They go together: Nx
            // answers a cache hit from the database alone, and a database without its cache restores nothing.
            Folder(".nx/" + String(repeating: "[0-9a-f]", count: 16), .buildData, source: "https://github.com/nrwl/nx/blob/ead04276f840b920ffab97eb3f809fef2baf130b/packages/nx/src/utils/cache-directory.ts"),
        ]),
        // The package manager versions Corepack downloaded, and not `lastKnownGood.json` beside them, which holds
        // the ones a person chose.
        Definition(id: "corepack", name: "Corepack", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder(".cache/node/corepack/v1", .downloads, source: "https://github.com/nodejs/corepack/blob/d4dcb1f89741603e776bba9d457425750fa26987/sources/folderUtils.ts"),
        ]),
        Definition(id: "nvm", name: "nvm", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder(".nvm/.cache", .downloads, source: "https://github.com/nvm-sh/nvm/blob/a8bb4974008be929325ae286335702f1a84c5854/nvm.sh#L3519-L3521"),
        ]),
        // Prisma 6 and earlier download their engines here. Prisma 7 has none, so the source is the last that names it.
        Definition(id: "prisma", name: "Prisma", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder(".cache/prisma", .downloads, source: "https://github.com/prisma/prisma/blob/e92bc46e8fff73e3985f86f23393b7e3f0e90010/packages/fetch-engine/src/utils.ts#L38-L40"),
        ]),
        Definition(
            id: "playwright", name: "Playwright", systemImage: "globe", appBundleIdentifiers: [],
            folders: playwrightBrowsers + [
                // A browser's profile and a run's artifacts, which Playwright removes when the browser closes.
                Folder(
                    "playwright_*dev_profile-*/", .cache,
                    source: "https://github.com/microsoft/playwright/blob/7ad3fba1aad9471c7e46d67a11b0e710a5d77ea8/packages/playwright-core/src/server/browserType.ts#L171",
                    base: .userTemporary
                ),
                Folder(
                    "playwright-artifacts-*/", .cache,
                    source: "https://github.com/microsoft/playwright/blob/7ad3fba1aad9471c7e46d67a11b0e710a5d77ea8/packages/playwright-core/src/server/browserType.ts#L161",
                    base: .userTemporary
                ),
            ]
        ),
        Definition(id: "playwrightgo", name: "Playwright for Go", systemImage: "globe", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/ms-playwright-go", .environments, source: "https://github.com/playwright-community/playwright-go/blob/775648cd1805851a893029e5eed1c8a0962b4e30/run.go#L370-L372"),
        ]),
        // The drivers and browsers Selenium Manager keeps, and not `se-config.toml`, its settings, beside them.
        Definition(id: "selenium", name: "Selenium Manager", systemImage: "globe", appBundleIdentifiers: [], folders: [
            Folder(".cache/selenium/*/", .downloads, source: "https://github.com/SeleniumHQ/seleniumhq.github.io/blob/19cbf6d68fcdcb25d26baca4aaa7979b20b4d2b0/website_and_docs/content/documentation/selenium_manager.en.md#L34"),
        ]),
        Definition(id: "cypress", name: "Cypress", systemImage: "globe", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/Cypress", .environments, source: "https://github.com/cypress-io/cypress-documentation/blob/a60694ce7ee13b052668db29e0b068161d06ca13/docs/app/get-started/advanced-installation.mdx#L615"),
        ]),
        Definition(id: "agentbrowser", name: "agent-browser", systemImage: "globe", appBundleIdentifiers: [], folders: [
            Folder(
                ".agent-browser/browsers", .environments,
                source: "https://github.com/vercel-labs/agent-browser/blob/fd77245d0d287c96cf6810a1ef0baa41d11cf9bb/cli/src/install.rs#L10-L120",
                runsTheFirst: (prefix: "chrome-", binaries: [
                    "Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing",
                    "chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing",
                    "chrome-mac-x64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing",
                ])
            ),
        ]),
        // Camoufox's launcher keeps the browser it downloads in the cache folder platformdirs names for it.
        Definition(id: "camoufox", name: "Camoufox", systemImage: "globe", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/camoufox", .environments, source: "https://github.com/CamouBrowser/camoucore/blob/7f7fca768ee7905726d37edb5d9fb4b7ed8390b7/python/core/src/product.py#L47-L49"),
        ]),
        Definition(id: "puppeteer", name: "Puppeteer", systemImage: "globe", appBundleIdentifiers: [], folders: [
            Folder(".cache/puppeteer", .environments, source: "https://github.com/puppeteer/puppeteer/blob/2e45a3af43231cd658285e4da5e7f53e40f24edf/packages/puppeteer/src/getConfiguration.ts#L162-L165"),
        ]),
        Definition(id: "electron", name: "Electron", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/electron", .downloads, source: "https://github.com/electron/get/blob/53178fdcbd62f0e229a4f9695632003637c0f35e/README.md#L123"),
            Folder("Library/Caches/electron-builder", .downloads, source: "https://github.com/electron-userland/electron-builder/blob/ec9135d0626879479ffa4235006f06b14375cc43/website/docs/environment-variables.md#L166"),
            Folder(".electron-gyp", .downloads, source: "https://github.com/electron/rebuild/blob/8b14ce89664a4d341afebb0e5964e912d4453b7f/src/constants.ts#L4"),
            Folder(".electron", .downloads, source: "https://unpkg.com/electron-download@4.1.1/lib/index.js"),
        ]),
        Definition(id: "nodegyp", name: "node-gyp", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/node-gyp", .downloads, source: "https://github.com/nodejs/node-gyp/blob/399f6faedf5abc1eb791678e0a03a91d3fef12aa/bin/node-gyp.js#L25"),
            Folder(".node-gyp", .downloads, source: "https://github.com/nodejs/node-gyp/blob/399f6faedf5abc1eb791678e0a03a91d3fef12aa/CHANGELOG.md#v500-2019-06-13"),
        ]),
        Definition(id: "typescript", name: "TypeScript", systemImage: "cube", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/typescript", .downloads, source: "https://github.com/microsoft/TypeScript/blob/6161772c1370bdd4a82f808e6823bd755eb1870d/tsc/internal/vfs/osvfs/os.go#L231-L247"),
        ]),
        // Python
        Definition(id: "pip", name: "pip", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/pip", .downloads, source: "https://github.com/pypa/pip/blob/a7002c9771a6c3f0317a4e6b9fbdcd22e643f7b6/docs/html/topics/caching.md#L84-L88"),
        ]),
        Definition(id: "poetry", name: "Poetry", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/pypoetry/cache", .downloads, source: "https://github.com/python-poetry/poetry/blob/d4fd21e4711ae948f04e18a1736d9ee85b590e87/src/poetry/config/config.py#L283-L284"),
            Folder("Library/Caches/pypoetry/artifacts", .downloads, source: "https://github.com/python-poetry/poetry/blob/d4fd21e4711ae948f04e18a1736d9ee85b590e87/src/poetry/config/config.py#L287-L288"),
            Folder("Library/Caches/pypoetry/virtualenvs", .environments, source: "https://github.com/python-poetry/poetry/blob/d4fd21e4711ae948f04e18a1736d9ee85b590e87/docs/configuration.md#L631-L639"),
        ]),
        // The cache of uv holds environments, and uv says it is never safe to change directly, so the page gives the
        // commands of uv that clean it.
        Definition(id: "uv", name: "uv", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder(".cache/uv", .environments, source: "https://github.com/astral-sh/uv/blob/46b84fd0bfec23b72f29e8e2185ba68a65052f48/docs/concepts/cache.md#L193-L194"),
        ], cacheCommands: ToolCommands(
            program: "uv", lines: ["uv cache prune", "uv cache clean"],
            sources: ["https://github.com/astral-sh/uv/blob/4beab086383cda16c11141168a697f9ef11197db/docs/concepts/cache.md#L136-L149"]
        )),
        Definition(id: "precommit", name: "pre-commit", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder(
                ".cache/pre-commit", .cache,
                source: "https://github.com/pre-commit/pre-commit.com/blob/1ac27279528630e26a635ade73f8ee3c5a7cc564/sections/advanced.md#L773",
                setsAsideChanges: "patch"
            ),
        ]),
        // Never `patches`, where prek keeps the unstaged changes of the person while its hooks run.
        Definition(id: "prek", name: "prek", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder(".cache/prek/repos", .cache, source: "https://github.com/j178/prek/blob/1832213e1560131685110d2294c112390a6f2a72/crates/prek/src/store.rs#L201-L204"),
            Folder(".cache/prek/updates", .cache, source: "https://github.com/j178/prek/blob/1832213e1560131685110d2294c112390a6f2a72/crates/prek/src/store.rs#L206-L209"),
            Folder(".cache/prek/hooks", .cache, source: "https://github.com/j178/prek/blob/1832213e1560131685110d2294c112390a6f2a72/crates/prek/src/store.rs#L217-L220"),
            Folder(".cache/prek/tools", .downloads, source: "https://github.com/j178/prek/blob/1832213e1560131685110d2294c112390a6f2a72/crates/prek/src/store.rs#L227-L230"),
            Folder(".cache/prek/cache", .cache, source: "https://github.com/j178/prek/blob/1832213e1560131685110d2294c112390a6f2a72/crates/prek/src/store.rs#L232-L235"),
            Folder(".cache/prek/scratch", .cache, source: "https://github.com/j178/prek/blob/1832213e1560131685110d2294c112390a6f2a72/crates/prek/src/store.rs#L247-L250"),
        ]),
        Definition(id: "act", name: "act", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder(".cache/act", .cache, source: "https://github.com/nektos/act/blob/9ae6f10002ba61c3af7112d2a2df1458e22d872a/cmd/root.go#L127"),
            Folder(".cache/actcache", .cache, source: "https://github.com/nektos/act/blob/9ae6f10002ba61c3af7112d2a2df1458e22d872a/cmd/root.go#L123"),
        ]),
        Definition(id: "pipenv", name: "Pipenv", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/pipenv", .downloads, source: "https://github.com/pypa/pipenv/blob/226bc1342043f387eec027fb07a8254768b3f718/pipenv/environments.py#L109-L110"),
            Folder(".local/share/virtualenvs", .environments, source: "https://github.com/pypa/pipenv/blob/226bc1342043f387eec027fb07a8254768b3f718/docs/virtualenv.md#L25"),
        ]),
        Definition(id: "virtualenvwrapper", name: "virtualenvwrapper", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            // The environments, not the hook scripts virtualenvwrapper keeps beside them: a pattern that ends in `/`
            // matches folders only.
            Folder(".virtualenvs/*/", .environments, source: "https://github.com/python-virtualenvwrapper/virtualenvwrapper/blob/e938940847c071ce383e5ad3b10d443228cc434e/docs/source/install.rst"),
        ]),
        Definition(id: "conda", name: "Conda", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("miniconda3/pkgs", .environments, source: "https://www.anaconda.com/docs/getting-started/miniconda/install/mac-cli-install"),
            Folder("anaconda3/pkgs", .environments, source: "https://www.anaconda.com/docs/getting-started/anaconda/install/mac-cli-install"),
            // The graphical installer of Anaconda installed into ~/opt; it now installs into /opt for every account.
            Folder("opt/anaconda3/pkgs", .environments, source: "https://web.archive.org/web/20220124011439/https://docs.anaconda.com/anaconda/install/mac-os/"),
            Folder(".conda/pkgs", .environments, source: "https://github.com/conda/conda/blob/febc565ad11d3c000f03744acfc33aa0acaec236/conda/base/context.py#L834-L847"),
            Folder("miniforge3/pkgs", .environments, source: "https://github.com/conda-forge/miniforge/blob/90db2535aae8465c04f7ac50f00c9a54b27712bc/README.md#L53"),
            // The Mambaforge installer, built by constructor, installed into a folder named after it in lower case.
            Folder("mambaforge/pkgs", .environments, source: "https://github.com/conda/constructor/blob/1763250d29190d8ec1d9d9ba1fdd669d357259fd/constructor/shar.py#L96"),
        ]),
        Definition(id: "mamba", name: "mamba & micromamba", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("micromamba/pkgs", .environments, source: "https://github.com/mamba-org/mamba/blob/661c41ab21d492b4f39e5e6f2af685ee15d2541e/libmamba/src/api/configuration.cpp#L1011-L1015"),
            Folder(".mamba/pkgs", .environments, source: "https://github.com/mamba-org/mamba/blob/661c41ab21d492b4f39e5e6f2af685ee15d2541e/libmamba/src/api/configuration.cpp#L1015"),
        ]),
        Definition(id: "pixi", name: "pixi", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/rattler", .downloads, source: "https://github.com/prefix-dev/pixi/blob/22c8af58b3068292bdad7e995482495fa26f8691/docs/workspace/environment.md#L171-L179"),
        ]),
        Definition(id: "pdm", name: "PDM", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/pdm/http", .cache, source: "https://github.com/pdm-project/pdm/blob/390bb6d1e446380d2a4412addd469a38736d1ade/src/pdm/environments/base.py#L140"),
            Folder("Library/Caches/pdm/wheels", .downloads, source: "https://github.com/pdm-project/pdm/blob/390bb6d1e446380d2a4412addd469a38736d1ade/src/pdm/project/core.py#L912-L944"),
            Folder("Library/Caches/pdm/metadata", .cache, source: "https://github.com/pdm-project/pdm/blob/390bb6d1e446380d2a4412addd469a38736d1ade/src/pdm/project/core.py#L912-L944"),
            Folder("Library/Caches/pdm/hashes", .cache, source: "https://github.com/pdm-project/pdm/blob/390bb6d1e446380d2a4412addd469a38736d1ade/src/pdm/project/core.py#L912-L944"),
            // PDM's `packages` is the store projects link their installed packages into, so it is never selected.
            Folder("Library/Caches/pdm/packages", .environments, source: "https://github.com/pdm-project/pdm/blob/390bb6d1e446380d2a4412addd469a38736d1ade/docs/usage/config.md#L252"),
            Folder("Library/Logs/pdm", .logs, source: "https://github.com/pdm-project/pdm/blob/390bb6d1e446380d2a4412addd469a38736d1ade/src/pdm/project/config.py#L116-L120"),
        ]),
        Definition(id: "hatch", name: "Hatch", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/hatch", .cache, source: "https://github.com/pypa/hatch/blob/7c26ebeaf8b83f5f0374a2545bb15e36c87db0d0/docs/config/hatch.md#L140-L146"),
        ]),
        Definition(id: "pipx", name: "pipx", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/pipx", .cache, source: "https://github.com/pypa/pipx/blob/b09807b86e0844d92f3f92216fcdfcf607161c6c/src/pipx/paths.py#L76-L77"),
            Folder("Library/Logs/pipx", .logs, source: "https://github.com/pypa/pipx/blob/2ccbdf4c879c04f0dda457b47cb6a051146231bb/src/pipx/paths.py#L69"),
        ]),
        Definition(id: "piptools", name: "pip-tools", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/pip-tools", .cache, source: "https://github.com/jazzband/pip-tools/blob/28538e4385d270b8500cc5e2088294cf13456aee/piptools/locations.py#L5-L6"),
        ]),
        Definition(id: "black", name: "Black", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/black", .cache, source: "https://github.com/psf/black/blob/93e5c8204c0340403c925a3bf7b747bf7817aaab/src/black/cache.py#L42-L43"),
        ]),
        Definition(id: "jedi", name: "Jedi & Parso", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/Jedi", .cache, source: "https://github.com/davidhalter/jedi/blob/2e3e9057078a328d846aff43d88e00c13d7cccd5/jedi/settings.py#L77-L78"),
            Folder("Library/Caches/Parso", .cache, source: "https://github.com/davidhalter/parso/blob/b26da16316da46e4770d589ed5f8d404531a22af/parso/cache.py#L69-L70"),
        ]),
        Definition(id: "pyinstaller", name: "PyInstaller", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Application Support/pyinstaller/bincache*/", .cache, source: "https://github.com/pyinstaller/pyinstaller/blob/cea3915d00801b4f45c9f89636ee0ff0d4eaa988/PyInstaller/configure.py#L53-L71"),
        ]),
        // Only the package files `pyenv install` keeps, never `versions`, the Pythons it installed.
        Definition(id: "pyenv", name: "pyenv", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder(".pyenv/cache", .downloads, source: "https://github.com/pyenv/pyenv/blob/f9d17bfc06ccbda37edd84df99a4f50d8d7d2a4a/plugins/python-build/bin/pyenv-install#L235-L238"),
        ]),
        // Rust and Go
        // Only rustup's downloads and temporary files, which `rustup update` empties itself, never its toolchains.
        Definition(id: "rustup", name: "rustup", systemImage: "gearshape.2", appBundleIdentifiers: [], folders: [
            Folder(".rustup/downloads", .downloads, source: "https://github.com/rust-lang/rustup/blob/b46db5ea94c1024c7cd2e7133a7f9b2ec1927478/src/cli/rustup_mode.rs#L1203-L1205"),
            Folder(".rustup/tmp", .cache, source: "https://github.com/rust-lang/rustup/blob/b46db5ea94c1024c7cd2e7133a7f9b2ec1927478/src/dist/download.rs#L44-L45"),
        ]),
        Definition(id: "cargo", name: "Cargo", systemImage: "gearshape.2", appBundleIdentifiers: [], folders: [
            Folder(".cargo/registry/cache", .downloads, source: "https://github.com/rust-lang/cargo/blob/bb2126cffae48394a37db8728dc50a17bbfe54d4/doc/book/src/guide/cargo-home.md#L47-L48"),
            Folder(".cargo/registry/index", .downloads, source: "https://github.com/rust-lang/cargo/blob/bb2126cffae48394a37db8728dc50a17bbfe54d4/doc/book/src/guide/cargo-home.md#L44-L45"),
            Folder(".cargo/registry/src", .downloads, source: "https://github.com/rust-lang/cargo/blob/bb2126cffae48394a37db8728dc50a17bbfe54d4/doc/book/src/guide/cargo-home.md#L50-L51"),
            Folder(".cargo/git/checkouts", .downloads, source: "https://github.com/rust-lang/cargo/blob/bb2126cffae48394a37db8728dc50a17bbfe54d4/doc/book/src/guide/cargo-home.md#L36-L37"),
            Folder(".cargo/git/db", .downloads, source: "https://github.com/rust-lang/cargo/blob/bb2126cffae48394a37db8728dc50a17bbfe54d4/doc/book/src/guide/cargo-home.md#L33-L34"),
        ]),
        Definition(id: "go", name: "Go", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/go-build", .buildData, source: "https://github.com/golang/go/blob/6f5c275ebdc454197fff5f1496521c8f81e20eef/src/cmd/go/alldocs.go#L2372-L2373", movedBy: .goBuildCache),
            Folder("go/pkg/mod/cache/download", .downloads, source: "https://github.com/golang/website/blob/32881aa55f0d81413cda4fe43e0236d0cae2b2ec/_content/ref/mod.md#L4020-L4028", movedBy: .goModuleCache(inside: "cache/download")),
            Folder("go/pkg/mod/cache/vcs", .downloads, source: "https://github.com/golang/website/blob/32881aa55f0d81413cda4fe43e0236d0cae2b2ec/_content/ref/mod.md#L4088-L4095", movedBy: .goModuleCache(inside: "cache/vcs")),
        ]),
        Definition(id: "sccache", name: "sccache", systemImage: "gearshape.2", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/Mozilla.sccache", .buildData, source: "https://github.com/mozilla/sccache/blob/50b329680bec2c01e84bc7b78a5a5cc41cffee82/docs/Local.md#L3"),
        ]),
        Definition(id: "gopls", name: "gopls", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/gopls", .cache, source: "https://github.com/golang/tools/blob/3f3efb7c3b31192232c67403b23a00bfcdbc3eec/gopls/internal/filecache/filecache.go#L430-L438"),
        ]),
        Definition(id: "golangcilint", name: "golangci-lint", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/golangci-lint", .cache, source: "https://github.com/golangci/golangci-lint/blob/efac294f10051803f88873bd278f5675e781b8f5/docs/content/docs/configuration/cli.md#L63"),
        ]),
        Definition(id: "staticcheck", name: "Staticcheck", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/staticcheck", .cache, source: "https://github.com/dominikh/go-tools/blob/6cb65e58a558452b52f57cb43267ff9df669a77a/lintcmd/cache/default.go#L80-L85"),
        ]),
        // JVM and Android
        Definition(id: "gradle", name: "Gradle", systemImage: "cup.and.saucer", appBundleIdentifiers: [], folders: [
            Folder(".gradle/caches", .downloads, source: "https://github.com/gradle/gradle/blob/07329ddefeabecfd93dc018ac91840f3efe542f2/platforms/documentation/docs/src/docs/userguide/reference/runtime-configuration/directory_layout.adoc#L40-L53"),
            Folder(".gradle/wrapper/dists", .downloads, source: "https://github.com/gradle/gradle/blob/07329ddefeabecfd93dc018ac91840f3efe542f2/platforms/documentation/docs/src/docs/userguide/reference/runtime-configuration/directory_layout.adoc#L52"),
            Folder(".gradle/daemon", .cache, source: "https://github.com/gradle/gradle/blob/07329ddefeabecfd93dc018ac91840f3efe542f2/platforms/documentation/docs/src/docs/userguide/reference/runtime-configuration/directory_layout.adoc#L49"),
            Folder(".gradle/notifications", .cache, source: "https://github.com/gradle/gradle/blob/07329ddefeabecfd93dc018ac91840f3efe542f2/platforms/core-runtime/gradle-cli/src/main/java/org/gradle/launcher/cli/WelcomeMessageAction.java#L121-L126"),
            Folder(".gradle/workers", .cache, source: "https://github.com/gradle/gradle/blob/07329ddefeabecfd93dc018ac91840f3efe542f2/platforms/core-execution/worker-main/src/main/java/org/gradle/process/internal/worker/child/DefaultWorkerDirectoryProvider.java#L31-L38"),
            Folder(".gradle/native", .cache, source: "https://github.com/gradle/gradle/blob/07329ddefeabecfd93dc018ac91840f3efe542f2/platforms/core-runtime/native/src/main/java/org/gradle/internal/nativeintegration/services/NativeServices.java#L355-L362"),
            Folder(".gradle/.tmp", .cache, source: "https://github.com/gradle/gradle/blob/07329ddefeabecfd93dc018ac91840f3efe542f2/platforms/core-runtime/base-services/src/main/java/org/gradle/api/internal/file/temp/GradleUserHomeTemporaryFileProvider.java#L29-L37"),
        ]),
        Definition(id: "maven", name: "Maven", systemImage: "cup.and.saucer", appBundleIdentifiers: [], folders: [
            // `mvn install` puts the person's own modules here, which exist nowhere else (Maven's introduction to
            // repositories), while Gradle, Ivy, sbt and NuGet keep only what they download again by themselves.
            Folder(".m2/repository", .environments, source: "https://github.com/apache/maven/blob/b501f5357d5ee4bc26e674bf289fbccd914ff309/api/maven-api-settings/src/main/mdo/settings.mdo#L110"),
            Folder(".m2/wrapper/dists", .downloads, source: "https://github.com/apache/maven-wrapper/blob/24915d789fc9b6e6316c3d6806ca94782fc2c713/maven-wrapper/src/site/markdown/index.md#L29"),
        ]),
        Definition(id: "sbt", name: "sbt & Coursier", systemImage: "cup.and.saucer", appBundleIdentifiers: [], folders: [
            Folder(".sbt/boot", .downloads, source: "https://github.com/sbt/website/blob/5d50117e6ecf26a7557809a3d0c623c44cfc6d8c/src/reference/01-Faq/00.md#L283-L284"),
            Folder(".sbt/preloaded", .downloads, source: "https://github.com/sbt/sbt/blob/967147a876492075aed2e26517e38016186b2304/sbt#L450-L480"),
            Folder(".ivy2/cache", .downloads, source: "https://github.com/apache/ant-ivy/blob/e82f1882b1fdc580fc1c5dcd0935115ad963a747/asciidoc/settings/caches.adoc#L48"),
            // Only the cache. `Coursier/jvm` beside it holds the JVMs `cs java` installed, which `JAVA_HOME`
            // points at (https://get-coursier.io/docs/cache and https://get-coursier.io/docs/cli-java).
            Folder("Library/Caches/Coursier/v1", .downloads, source: "https://github.com/coursier/coursier/blob/d3006393e44af0dc0165813f262de2de51e17a46/doc/docs/cache.md#L30"),
            Folder(".coursier/cache/v1", .downloads, source: "https://github.com/coursier/coursier/blob/d3006393e44af0dc0165813f262de2de51e17a46/doc/docs/cache.md#L48-L54"),
            Folder("Library/Caches/sbt", .buildData, source: "https://github.com/sbt/sbt/blob/515ce25869e3be062ab1b53c619a478e85275a60/main/src/main/scala/sbt/internal/SysProp.scala#L229-L256"),
        ]),
        // A Spring Boot server makes these each time it starts, named for its port and a random number
        // (`AbstractConfigurableWebServerFactory.TempDirs`), and before Spring Boot 4.1 left them behind.
        Definition(id: "springboot", name: "Spring Boot", systemImage: "cup.and.saucer", appBundleIdentifiers: [], folders: [
            Folder(
                "tomcat.*.*/", .cache,
                source: "https://github.com/spring-projects/spring-boot/blob/e5e959e3b66bba353aa87f49d9b8036ebb63f0dc/module/spring-boot-tomcat/src/main/java/org/springframework/boot/tomcat/TomcatWebServerFactory.java#L412",
                base: .userTemporary, holdsBackRecentWrites: true, namesItsPort: true
            ),
            Folder(
                "tomcat-docbase.*.*/", .cache,
                source: "https://github.com/spring-projects/spring-boot/blob/e5e959e3b66bba353aa87f49d9b8036ebb63f0dc/module/spring-boot-tomcat/src/main/java/org/springframework/boot/tomcat/servlet/TomcatServletWebServerFactory.java#L191",
                base: .userTemporary, holdsBackRecentWrites: true, namesItsPort: true
            ),
            Folder(
                "jetty-docbase.*.*/", .cache,
                source: "https://github.com/spring-projects/spring-boot/blob/e5e959e3b66bba353aa87f49d9b8036ebb63f0dc/module/spring-boot-jetty/src/main/java/org/springframework/boot/jetty/servlet/JettyServletWebServerFactory.java#L305",
                base: .userTemporary, holdsBackRecentWrites: true, namesItsPort: true
            ),
        ]),
        // Java Web Start keeps the applications a person installed in its cache, beside the ones it only cached.
        Definition(id: "oraclejava", name: "Java Web Start", systemImage: "cup.and.saucer", appBundleIdentifiers: [], folders: [
            Folder("Library/Application Support/Oracle/Java/Deployment/cache", .environments, source: "https://docs.oracle.com/javase/8/docs/technotes/guides/deploy/properties.html"),
            Folder("Library/Application Support/Oracle/Java/Deployment/log", .logs, source: "https://docs.oracle.com/javase/8/docs/technotes/guides/deploy/properties.html"),
        ]),
        Definition(id: "konan", name: "Kotlin/Native", systemImage: "cup.and.saucer", appBundleIdentifiers: [], folders: [
            Folder(".konan/dependencies", .downloads, source: "https://github.com/JetBrains/kotlin/blob/4e93a0a3323a27fe7064103af6eb76e54afe16eb/native/utils/src/org/jetbrains/kotlin/konan/util/DependencyDirectories.kt#L12-L32"),
            Folder(".konan/cache", .buildData, source: "https://github.com/JetBrains/kotlin/blob/4e93a0a3323a27fe7064103af6eb76e54afe16eb/native/utils/src/org/jetbrains/kotlin/konan/util/DependencyDirectories.kt#L13-L36"),
        ]),
        // Other languages
        Definition(id: "dart", name: "Dart & Flutter", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            // Every Dart project names its packages' folders here in `.dart_tool/package_config.json`, and pub's own
            // `cache clean` warns that each project needs `pub get` again, so they are never selected.
            Folder(".pub-cache/hosted", .environments, source: "https://github.com/dart-lang/site-www/blob/0590fb830cc9d02c97d4c71777f902c3a7936d78/src/content/tools/pub/cmd/pub-get.md#L99-L100"),
            Folder(".pub-cache/git", .environments, source: "https://github.com/dart-lang/pub/blob/90bb91c90cc8edc0d32693f16a4075be6b1e4fce/lib/src/system_cache.dart#L48"),
            Folder(".dartServer/.analysis-driver", .cache, source: "https://github.com/dart-lang/sdk/blob/b5285d7d6abfa375fd2b2645f0541a816d8f0776/pkg/analysis_server/lib/src/analysis_server.dart#L750-L763"),
        ]),
        Definition(id: "composer", name: "Composer", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/composer", .downloads, source: "https://github.com/composer/composer/blob/ae54d59bec96633ae442a009f3793b0b450351cd/doc/06-config.md#L1266-L1272"),
            Folder(".composer/cache", .downloads, source: "https://github.com/composer/composer/blob/e9e8482d8331657123e5c4cad44c7fb36137868e/src/Composer/Factory.php#L122-L128"),
        ]),
        Definition(id: "cpan", name: "CPAN", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".cpan/build", .buildData, source: "https://github.com/andk/cpanpm/blob/c01e087f4a32641c4b4118024666d7d790d9f81c/lib/CPAN/FirstTime.pm#L930"),
        ]),
        Definition(id: "rubygems", name: "RubyGems & Bundler", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".gem/ruby/*/cache", .downloads, source: "https://github.com/ruby/rubygems/blob/6e65a1be83f3e6bc6384dba21d6eafa85822f8f1/lib/rubygems/specification.rb#L1659-L1660"),
            Folder(".gem/specs", .cache, source: "https://github.com/ruby/rubygems/blob/6e65a1be83f3e6bc6384dba21d6eafa85822f8f1/lib/rubygems/defaults.rb#L23-L30"),
            Folder(".cache/gem/gems", .downloads, source: "https://github.com/ruby/rubygems/blob/6e65a1be83f3e6bc6384dba21d6eafa85822f8f1/lib/rubygems/defaults.rb#L151-L158"),
            Folder(".cache/gem/specs", .cache, source: "https://github.com/ruby/rubygems/blob/6e65a1be83f3e6bc6384dba21d6eafa85822f8f1/lib/rubygems/defaults.rb#L26-L28"),
            Folder(".bundle/cache", .downloads, source: "https://github.com/ruby/rubygems/blob/6e65a1be83f3e6bc6384dba21d6eafa85822f8f1/lib/bundler.rb#L284-L303"),
            Folder(".local/share/gem/ruby/*/cache", .downloads, source: "https://github.com/ruby/rubygems/blob/6e65a1be83f3e6bc6384dba21d6eafa85822f8f1/lib/rubygems/defaults.rb#L103-L109"),
        ]),
        // Only the package files `rbenv install` keeps, never `versions`, the Rubies it installed.
        Definition(id: "rbenv", name: "rbenv", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".rbenv/cache", .downloads, source: "https://github.com/rbenv/ruby-build/blob/db86e6ddd6d3b1d8715d005b65fab0c3f2804fdd/bin/rbenv-install#L209-L212"),
        ]),
        Definition(id: "nuget", name: "NuGet", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".nuget/packages", .downloads, source: "https://github.com/NuGet/docs.microsoft.com-nuget/blob/3ecef866b0bc71c8f9ee0b5673dee4b210f8eff1/docs/consume-packages/managing-the-global-packages-and-cache-folders.md#L17"),
            Folder(".local/share/NuGet/v3-cache", .cache, source: "https://github.com/NuGet/docs.microsoft.com-nuget/blob/3ecef866b0bc71c8f9ee0b5673dee4b210f8eff1/docs/consume-packages/managing-the-global-packages-and-cache-folders.md#L18"),
            Folder(".local/share/NuGet/plugins-cache", .cache, source: "https://github.com/NuGet/docs.microsoft.com-nuget/blob/3ecef866b0bc71c8f9ee0b5673dee4b210f8eff1/docs/consume-packages/managing-the-global-packages-and-cache-folders.md#L20"),
        ], programs: ["dotnet"]),
        Definition(id: "julia", name: "Julia", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            // Julia doesn't download a missing artifact again by itself: loading a package that needs one fails until
            // `Pkg.instantiate()` runs in each environment, so they are never selected.
            Folder(".julia/artifacts", .environments, source: "https://github.com/JuliaLang/julia/blob/70432117499f8ac209cb19a904f53611c8893e80/base/initdefs.jl#L111"),
            Folder(".julia/clones", .downloads, source: "https://github.com/JuliaLang/julia/blob/70432117499f8ac209cb19a904f53611c8893e80/base/initdefs.jl#L112"),
            Folder(".julia/compiled", .buildData, source: "https://github.com/JuliaLang/julia/blob/70432117499f8ac209cb19a904f53611c8893e80/base/initdefs.jl#L114"),
            Folder(".julia/scratchspaces", .cache, source: "https://github.com/JuliaLang/julia/blob/70432117499f8ac209cb19a904f53611c8893e80/base/initdefs.jl#L120"),
        ]),
        Definition(id: "nix", name: "Nix", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".cache/nix", .cache, source: "https://github.com/NixOS/nix/blob/e8280775f307a94ca82cea193cfcc14c0d56232a/src/libutil/include/nix/util/users.hh#L28-L30"),
        ]),
        Definition(id: "rubocop", name: "RuboCop", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder(".cache/rubocop_cache", .cache, source: "https://github.com/rubocop/rubocop/blob/ec1080049ab773c5b5cca42cf963349be293c0a7/lib/rubocop/cache_config.rb#L23-L26"),
        ]),
        Definition(id: "hex", name: "Hex", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".hex/packages", .downloads, source: "https://github.com/hexpm/hex/blob/8ce21f32a72de3995ae142d57ca3dffb0d46e645/lib/hex/scm.ex#L8"),
            Folder(".hex/cache.ets", .cache, source: "https://github.com/hexpm/hex/blob/8ce21f32a72de3995ae142d57ca3dffb0d46e645/lib/hex/registry/server.ex#L8"),
            Folder(".hex/cache.bin", .cache, source: "https://github.com/hexpm/hex/blob/edec2dda0968d5a6babd202bad17fcea2d1640bb/lib/hex/registry/server.ex#L8"),
        ]),
        Definition(id: "rebar3", name: "rebar3", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".cache/rebar3/hex", .downloads, source: "https://github.com/erlang/rebar3/blob/f23f21b5166613b555cead1fc43135a411e90451/apps/rebar/src/rebar_packages.erl#L159-L160"),
        ]),
        Definition(id: "gleam", name: "Gleam", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/gleam/hex/hexpm/packages", .downloads, source: "https://github.com/gleam-lang/gleam/blob/acbdbe880f3d26fb52e8ba5ba55d5e6d246b4706/compiler-core/src/paths.rs#L171-L183"),
        ]),
        Definition(id: "cabal", name: "Cabal", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".cache/cabal", .downloads, source: "https://github.com/haskell/cabal/blob/cdb488e5ef41005cb1fa9a534708a459a6e98b2e/doc/config.rst#L112-L115"),
            // Cabal's older layout, with everything in `~/.cabal`.
            Folder(".cabal/packages", .downloads, source: "https://github.com/haskell/cabal/blob/cdb488e5ef41005cb1fa9a534708a459a6e98b2e/cabal-install/src/Distribution/Client/Config.hs#L771-L823"),
            Folder(".cabal/script-builds", .buildData, source: "https://github.com/haskell/cabal/blob/cdb488e5ef41005cb1fa9a534708a459a6e98b2e/cabal-install/src/Distribution/Client/Config.hs#L771-L823"),
        ]),
        Definition(id: "stack", name: "Haskell Stack", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".stack/pantry/hackage", .downloads, source: "https://github.com/commercialhaskell/stack/blob/d5effcd3f32e1dc3e6fc352c65938310f3acd675/doc/topics/stack_root.md#L228-L232"),
            Folder(".stack/setup-exe-cache", .buildData, source: "https://github.com/commercialhaskell/stack/blob/d5effcd3f32e1dc3e6fc352c65938310f3acd675/doc/topics/stack_root.md#L277-L284"),
            Folder(".stack/snapshots", .environments, source: "https://github.com/commercialhaskell/stack/blob/d5effcd3f32e1dc3e6fc352c65938310f3acd675/doc/topics/stack_root.md#L312-L318"),
        ]),
        Definition(id: "opam", name: "opam", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".opam/download-cache", .downloads, source: "https://github.com/ocaml/opam/blob/9b5b02e3097b1d6c870e593488a9bbf2419c90b8/doc/pages/Manual.md#L41"),
        ]),
        Definition(id: "luarocks", name: "LuaRocks", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder(".cache/luarocks", .downloads, source: "https://github.com/luarocks/luarocks/blob/2d2cc8eff2f03c23d142f8059146fb241dcf56b5/src/luarocks/core/cfg.lua#L411-L412"),
        ]),
        Definition(id: "renv", name: "renv", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            // renv links each project's library into this cache, so it is never selected.
            Folder("Library/Caches/org.R-project.R/R/renv/cache", .environments, source: "https://github.com/rstudio/renv/blob/bde1035a41f0f275d2cf58d255603f8d466879f0/vignettes/package-install.Rmd#L56"),
        ]),
        Definition(id: "clojure", name: "Clojure", systemImage: "chevron.left.forwardslash.chevron.right", appBundleIdentifiers: [], folders: [
            Folder(".gitlibs", .downloads, source: "https://github.com/clojure/tools.gitlibs/blob/a306db607ca0232282870d439f2b676912360e84/README.md#L44"),
            // Only the cache: `.clojure` holds the person's own `deps.edn` and tools beside it.
            Folder(".clojure/.cpcache", .cache, source: "https://github.com/clojure/clojure-site/blob/15d0adc7ccd1dc8aa1c622dc824bef76507c276a/content/reference/clojure_cli.adoc#L490-L504"),
        ]),
        Definition(id: "mise", name: "mise", systemImage: "shippingbox", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/mise", .cache, source: "https://github.com/jdx/mise/blob/eb9559f8d1705a0ec796a772fa55a867ae9e4bfb/docs/directories.md#L15"),
        ]),
        // Shells
        Definition(id: "zsh", name: "zsh", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(".zcompdump*", .cache, source: "https://zsh.sourceforge.io/Doc/Release/Completion-System.html#Use-of-compinit"),
        ]),
        // Only the completion scripts plug-ins make again when missing: `dotenv` keeps the files a person allowed
        // beside them in the same cache folder.
        Definition(id: "ohmyzsh", name: "Oh My Zsh", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(".oh-my-zsh/cache/completions", .cache, source: "https://github.com/ohmyzsh/ohmyzsh/blob/4d4cfc287e9d887b81242c0e431b5f49f9cec5c1/oh-my-zsh.sh#L59-L68", isLoadedByZsh: true),
        ]),
        // What wget writes when it goes to the background, `wget-log` (`DEFAULT_LOGFILE` in its `src/log.h`), then
        // `wget-log.1` and so on. Never `.wget-hsts`, the sites wget must reach only over HTTPS.
        Definition(id: "wget", name: "wget", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder("wget-log*", .logs, source: "https://gitlab.com/gnuwget/wget/-/blob/abb989138731341e5cfd285d272b24afb60fd1a9/src/utils.c#L651-666", numberedFile: "wget-log"),
        ]),
        // Editors
        // A JetBrains IDE keeps `LocalHistory` beside its caches: the edits it recorded while a project was
        // open, which are in no repository and nowhere else. The cache folders are listed one by one, so
        // `LocalHistory` is never removed with them.
        Definition(id: "jetbrains", name: "JetBrains IDEs", systemImage: "curlybraces", appBundleIdentifiers: withEarlyAccess([
            "com.jetbrains.intellij", "com.jetbrains.intellij.ce", "com.jetbrains.pycharm", "com.jetbrains.pycharm.ce",
            "com.jetbrains.WebStorm", "com.jetbrains.PhpStorm", "com.jetbrains.goland", "com.jetbrains.rubymine",
            "com.jetbrains.CLion", "com.jetbrains.rider", "com.jetbrains.datagrip", "com.jetbrains.AppCode",
            "com.jetbrains.rustrover", "com.jetbrains.dataspell", "com.jetbrains.gateway", "com.jetbrains.writerside",
            "com.jetbrains.mps", "com.jetbrains.air", "com.jetbrains.aqua", "com.google.android.studio",
        ]), folders: [
            Folder("Library/Caches/JetBrains/*/caches", .cache, source: "https://github.com/JetBrains/intellij-community/blob/0e6f75c33cccdcf8097ef9f0a9ca4a2af8c68cd2/platform/vfs-impl/src/com/intellij/openapi/vfs/newvfs/persistent/FSRecords.java#L80"),
            Folder("Library/Caches/JetBrains/*/index", .cache, source: "https://github.com/JetBrains/intellij-community/blob/0e6f75c33cccdcf8097ef9f0a9ca4a2af8c68cd2/platform/util/src/com/intellij/openapi/application/PathManager.java#L648-L651"),
            Folder("Library/Caches/JetBrains/*/tmp", .cache, source: "https://github.com/JetBrains/intellij-community/blob/0e6f75c33cccdcf8097ef9f0a9ca4a2af8c68cd2/platform/util/src/com/intellij/openapi/application/PathManager.java#L634-L636"),
            // A row for each product: JetBrains Toolbox runs from login and keeps its open log in `Toolbox` here.
            Folder("Library/Logs/JetBrains", .logs, source: "https://www.jetbrains.com/help/idea/directories-used-by-the-ide-to-store-settings-caches-plugins-and-logs.html", rowsDepth: 1),
        ]),
        Definition(id: "vscode", name: "Visual Studio Code", systemImage: "curlybraces", appBundleIdentifiers: ["com.microsoft.VSCode"], folders: [
            Folder("Library/Application Support/Code/Cache", .cache, source: "https://github.com/electron/electron/blob/df79406cecfd393f38d5a18b83379d4ba85cc29b/shell/browser/net/network_context_service.cc#L94-L95"),
            Folder("Library/Application Support/Code/CachedData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/mainImpl.ts#L649-L668"),
            Folder("Library/Application Support/Code/CachedExtensionVSIXs", .downloads, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L127"),
            Folder("Library/Application Support/Code/logs", .logs, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L73-L79"),
            Folder("Library/Application Support/Code/Code Cache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/content/browser/storage_partition_impl.cc#L1587-L1595"),
            Folder("Library/Application Support/Code/GPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L46"),
            Folder("Library/Application Support/Code/DawnWebGPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L48"),
            Folder("Library/Application Support/Code/DawnGraphiteCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L50"),
            Folder("Library/Application Support/Code/DawnCache", .cache, source: "https://github.com/chromium/chromium/blob/68b0fb2a9324b16f8d9c7fc91ef27fde78437821/gpu/ipc/common/gpu_disk_cache_type.cc#L42"),
            Folder("Library/Application Support/Code/CachedProfilesData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/userDataProfile/common/userDataProfile.ts#L274"),
            Folder("Library/Application Support/Code/CachedConfigurations", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/workbench/services/configuration/common/configurationCache.ts#L66"),
            Folder(
                "Library/Application Support/Code/User/workspaceStorage", .projectState, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/storage/electron-main/storageMain.ts#L469-L482",
                rowsDepth: 1, rowsAreProjectState: true
            ),
            Folder("Library/Caches/com.microsoft.VSCode.ShipIt", .downloads, source: "https://github.com/Squirrel/Squirrel.Mac/blob/5c9e2133c09d6f8e2e3c5a45c5b0ffc00448c58a/Squirrel/SQRLUpdater.m#L814-L829"),
        ]),
        Definition(id: "vscodeinsiders", name: "Visual Studio Code - Insiders", systemImage: "curlybraces", appBundleIdentifiers: ["com.microsoft.VSCodeInsiders"], folders: [
            Folder("Library/Application Support/Code - Insiders/Cache", .cache, source: "https://github.com/electron/electron/blob/df79406cecfd393f38d5a18b83379d4ba85cc29b/shell/browser/net/network_context_service.cc#L94-L95"),
            Folder("Library/Application Support/Code - Insiders/CachedData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/mainImpl.ts#L649-L668"),
            Folder("Library/Application Support/Code - Insiders/CachedExtensionVSIXs", .downloads, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L127"),
            Folder("Library/Application Support/Code - Insiders/logs", .logs, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L73-L79"),
            Folder("Library/Application Support/Code - Insiders/Code Cache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/content/browser/storage_partition_impl.cc#L1587-L1595"),
            Folder("Library/Application Support/Code - Insiders/GPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L46"),
            Folder("Library/Application Support/Code - Insiders/DawnWebGPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L48"),
            Folder("Library/Application Support/Code - Insiders/DawnGraphiteCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L50"),
            Folder("Library/Application Support/Code - Insiders/DawnCache", .cache, source: "https://github.com/chromium/chromium/blob/68b0fb2a9324b16f8d9c7fc91ef27fde78437821/gpu/ipc/common/gpu_disk_cache_type.cc#L42"),
            Folder("Library/Application Support/Code - Insiders/CachedProfilesData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/userDataProfile/common/userDataProfile.ts#L274"),
            Folder("Library/Application Support/Code - Insiders/CachedConfigurations", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/workbench/services/configuration/common/configurationCache.ts#L66"),
            Folder(
                "Library/Application Support/Code - Insiders/User/workspaceStorage", .projectState, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/storage/electron-main/storageMain.ts#L469-L482",
                rowsDepth: 1, rowsAreProjectState: true
            ),
            Folder("Library/Caches/com.microsoft.VSCodeInsiders.ShipIt", .downloads, source: "https://github.com/Squirrel/Squirrel.Mac/blob/5c9e2133c09d6f8e2e3c5a45c5b0ffc00448c58a/Squirrel/SQRLUpdater.m#L814-L829"),
        ]),
        Definition(id: "vscodium", name: "VSCodium", systemImage: "curlybraces", appBundleIdentifiers: ["com.vscodium"], folders: [
            Folder("Library/Application Support/VSCodium/Cache", .cache, source: "https://github.com/VSCodium/vscodium/blob/5a73682ca091082675b10c9dc3f348c1d824d94f/docs/migration.md#L23"),
            Folder("Library/Application Support/VSCodium/CachedData", .cache, source: "https://github.com/VSCodium/vscodium/blob/5a73682ca091082675b10c9dc3f348c1d824d94f/docs/migration.md#L23"),
            Folder("Library/Application Support/VSCodium/CachedExtensionVSIXs", .downloads, source: "https://github.com/VSCodium/vscodium/blob/5a73682ca091082675b10c9dc3f348c1d824d94f/docs/migration.md#L23"),
            Folder("Library/Caches/com.vscodium", .cache, source: "https://developer.apple.com/documentation/foundation/filemanager/searchpathdirectory/cachesdirectory"),
            Folder("Library/Application Support/VSCodium/logs", .logs, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L73-L79"),
            Folder("Library/Application Support/VSCodium/Code Cache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/content/browser/storage_partition_impl.cc#L1587-L1595"),
            Folder("Library/Application Support/VSCodium/GPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L46"),
            Folder("Library/Application Support/VSCodium/DawnWebGPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L48"),
            Folder("Library/Application Support/VSCodium/DawnGraphiteCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L50"),
            Folder("Library/Application Support/VSCodium/DawnCache", .cache, source: "https://github.com/chromium/chromium/blob/68b0fb2a9324b16f8d9c7fc91ef27fde78437821/gpu/ipc/common/gpu_disk_cache_type.cc#L42"),
            Folder("Library/Application Support/VSCodium/CachedProfilesData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/userDataProfile/common/userDataProfile.ts#L274"),
            Folder("Library/Application Support/VSCodium/CachedConfigurations", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/workbench/services/configuration/common/configurationCache.ts#L66"),
            Folder(
                "Library/Application Support/VSCodium/User/workspaceStorage", .projectState, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/storage/electron-main/storageMain.ts#L469-L482",
                rowsDepth: 1, rowsAreProjectState: true
            ),
            Folder("Library/Caches/com.vscodium.ShipIt", .downloads, source: "https://github.com/Squirrel/Squirrel.Mac/blob/5c9e2133c09d6f8e2e3c5a45c5b0ffc00448c58a/Squirrel/SQRLShipItLauncher.m#L25-L26"),
        ]),
        Definition(id: "cursor", name: "Cursor", systemImage: "curlybraces", appBundleIdentifiers: ["com.todesktop.230313mzl4w4u92"], folders: [
            Folder("Library/Application Support/Cursor/Cache", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/node/userDataPath.ts#L95-L105"),
            Folder("Library/Application Support/Cursor/CachedData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/mainImpl.ts#L649-L668"),
            Folder("Library/Application Support/Cursor/logs", .logs, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L73-L79"),
            Folder("Library/Application Support/Cursor/Code Cache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/content/browser/storage_partition_impl.cc#L1587-L1595"),
            Folder("Library/Application Support/Cursor/GPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L46"),
            Folder("Library/Application Support/Cursor/DawnWebGPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L48"),
            Folder("Library/Application Support/Cursor/DawnGraphiteCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L50"),
            Folder("Library/Application Support/Cursor/DawnCache", .cache, source: "https://github.com/chromium/chromium/blob/68b0fb2a9324b16f8d9c7fc91ef27fde78437821/gpu/ipc/common/gpu_disk_cache_type.cc#L42"),
            Folder("Library/Application Support/Cursor/CachedExtensionVSIXs", .downloads, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L127"),
            Folder("Library/Application Support/Cursor/CachedProfilesData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/userDataProfile/common/userDataProfile.ts#L274"),
            Folder("Library/Application Support/Cursor/CachedConfigurations", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/workbench/services/configuration/common/configurationCache.ts#L66"),
            Folder(
                "Library/Application Support/Cursor/User/workspaceStorage", .projectState, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/storage/electron-main/storageMain.ts#L469-L482",
                rowsDepth: 1, rowsAreProjectState: true
            ),
        ]),
        Definition(id: "windsurf", name: "Windsurf & Devin", systemImage: "curlybraces", appBundleIdentifiers: ["com.exafunction.windsurf", "ai.cognition.devin"], folders: [
            Folder("Library/Application Support/Devin/Cache", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/node/userDataPath.ts#L95-L105"),
            Folder("Library/Application Support/Devin/CachedData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/mainImpl.ts#L649-L668"),
            Folder("Library/Application Support/Devin/logs", .logs, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L73-L79"),
            Folder("Library/Application Support/Devin/Code Cache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/content/browser/storage_partition_impl.cc#L1587-L1595"),
            Folder("Library/Application Support/Devin/GPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L46"),
            Folder("Library/Application Support/Devin/DawnWebGPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L48"),
            Folder("Library/Application Support/Devin/DawnGraphiteCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L50"),
            Folder("Library/Application Support/Devin/DawnCache", .cache, source: "https://github.com/chromium/chromium/blob/68b0fb2a9324b16f8d9c7fc91ef27fde78437821/gpu/ipc/common/gpu_disk_cache_type.cc#L42"),
            Folder("Library/Application Support/Devin/CachedExtensionVSIXs", .downloads, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L127"),
            Folder("Library/Application Support/Devin/CachedProfilesData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/userDataProfile/common/userDataProfile.ts#L274"),
            Folder("Library/Application Support/Devin/CachedConfigurations", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/workbench/services/configuration/common/configurationCache.ts#L66"),
            Folder(
                "Library/Application Support/Devin/User/workspaceStorage", .projectState, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/storage/electron-main/storageMain.ts#L469-L482",
                rowsDepth: 1, rowsAreProjectState: true
            ),
            Folder("Library/Application Support/Windsurf/Cache", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/node/userDataPath.ts#L95-L105"),
            Folder("Library/Application Support/Windsurf/CachedData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/mainImpl.ts#L649-L668"),
            Folder("Library/Application Support/Windsurf/logs", .logs, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L73-L79"),
            Folder("Library/Application Support/Windsurf/Code Cache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/content/browser/storage_partition_impl.cc#L1587-L1595"),
            Folder("Library/Application Support/Windsurf/GPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L46"),
            Folder("Library/Application Support/Windsurf/DawnWebGPUCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L48"),
            Folder("Library/Application Support/Windsurf/DawnGraphiteCache", .cache, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L50"),
            Folder("Library/Application Support/Windsurf/DawnCache", .cache, source: "https://github.com/chromium/chromium/blob/68b0fb2a9324b16f8d9c7fc91ef27fde78437821/gpu/ipc/common/gpu_disk_cache_type.cc#L42"),
            Folder("Library/Application Support/Windsurf/CachedExtensionVSIXs", .downloads, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/environment/common/environmentService.ts#L127"),
            Folder("Library/Application Support/Windsurf/CachedProfilesData", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/userDataProfile/common/userDataProfile.ts#L274"),
            Folder("Library/Application Support/Windsurf/CachedConfigurations", .cache, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/workbench/services/configuration/common/configurationCache.ts#L66"),
            Folder(
                "Library/Application Support/Windsurf/User/workspaceStorage", .projectState, source: "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/vs/platform/storage/electron-main/storageMain.ts#L469-L482",
                rowsDepth: 1, rowsAreProjectState: true
            ),
        ]),
        Definition(id: "nova", name: "Nova", systemImage: "curlybraces", appBundleIdentifiers: ["com.panic.Nova"], folders: [
            Folder("Library/Caches/com.panic.Nova", .cache, source: "https://developer.apple.com/documentation/foundation/filemanager/searchpathdirectory/cachesdirectory"),
        ]),
        // Every channel of Zed keeps the same folders (`APP_NAME` in paths.rs) under an identifier of its own, the
        // `bundle-*` entries of crates/zed/Cargo.toml at the same commit.
        Definition(id: "zed", name: "Zed", systemImage: "curlybraces", appBundleIdentifiers: [
            "dev.zed.Zed", "dev.zed.Zed-Preview", "dev.zed.Zed-Nightly", "dev.zed.Zed-Dev",
        ], folders: [
            Folder("Library/Caches/Zed", .cache, source: "https://github.com/zed-industries/zed/blob/a84689073d296dfd39987bc7dd478e43ef76d83a/crates/paths/src/paths.rs#L192-L199"),
            Folder("Library/Logs/Zed", .logs, source: "https://github.com/zed-industries/zed/blob/a84689073d296dfd39987bc7dd478e43ef76d83a/crates/paths/src/paths.rs#L228-L235"),
            Folder("Library/Application Support/Zed/node/node-*/cache", .cache, source: "https://github.com/zed-industries/zed/blob/a84689073d296dfd39987bc7dd478e43ef76d83a/crates/node_runtime/src/node_runtime.rs#L721-L724"),
            Folder("Library/Application Support/Zed/node/cache", .cache, source: "https://github.com/zed-industries/zed/blob/a84689073d296dfd39987bc7dd478e43ef76d83a/crates/node_runtime/src/node_runtime.rs#L1031-L1034"),
            Folder("Library/Application Support/Zed/hang_traces", .logs, source: "https://github.com/zed-industries/zed/blob/a84689073d296dfd39987bc7dd478e43ef76d83a/crates/paths/src/paths.rs#L221-L225"),
            Folder("Library/Application Support/Zed/remote_servers", .downloads, source: "https://github.com/zed-industries/zed/blob/a84689073d296dfd39987bc7dd478e43ef76d83a/crates/paths/src/paths.rs#L474-L478"),
            Folder("Library/Application Support/Zed/languages", .environments, source: "https://github.com/zed-industries/zed/blob/a84689073d296dfd39987bc7dd478e43ef76d83a/crates/paths/src/paths.rs#L438-L444"),
            Folder("Library/Application Support/Zed/debug_adapters", .environments, source: "https://github.com/zed-industries/zed/blob/a84689073d296dfd39987bc7dd478e43ef76d83a/crates/paths/src/paths.rs#L446-L452"),
            Folder("Library/Application Support/Zed/external_agents", .environments, source: "https://github.com/zed-industries/zed/blob/3eac46f51dbe8de1931d2d6a617278879551c5fd/crates/paths/src/paths.rs#L382-L388"),
            Folder("Library/Application Support/Zed/copilot", .environments, source: "https://github.com/zed-industries/zed/blob/3eac46f51dbe8de1931d2d6a617278879551c5fd/crates/paths/src/paths.rs#L390-L394"),
            Folder("Library/Application Support/Zed/prettier", .environments, source: "https://github.com/zed-industries/zed/blob/3eac46f51dbe8de1931d2d6a617278879551c5fd/crates/paths/src/paths.rs#L396-L400"),
        ]),
        Definition(id: "sublime", name: "Sublime Text", systemImage: "curlybraces", appBundleIdentifiers: ["com.sublimetext.4", "com.sublimetext.3"], folders: [
            Folder("Library/Caches/Sublime Text", .cache, source: "https://www.sublimetext.com/docs/revert.html"),
            Folder("Library/Caches/com.sublimetext.4", .cache, source: "https://developer.apple.com/documentation/foundation/filemanager/searchpathdirectory/cachesdirectory"),
            Folder("Library/Caches/com.sublimetext.3", .cache, source: "https://developer.apple.com/documentation/foundation/filemanager/searchpathdirectory/cachesdirectory"),
        ]),
        Definition(id: "androidstudio", name: "Android Studio", systemImage: "curlybraces", appBundleIdentifiers: withEarlyAccess(["com.google.android.studio"]), folders: [
            Folder("Library/Caches/Google/AndroidStudio*/caches", .cache, source: "https://developer.android.com/studio/troubleshoot"),
            Folder("Library/Caches/Google/AndroidStudio*/index", .cache, source: "https://developer.android.com/studio/troubleshoot"),
            Folder("Library/Caches/Google/AndroidStudio*/tmp", .cache, source: "https://developer.android.com/studio/troubleshoot"),
            Folder("Library/Logs/Google/AndroidStudio*", .logs, source: "https://developer.android.com/studio/troubleshoot"),
            Folder(".android/cache", .downloads, source: "https://android.googlesource.com/platform/tools/base/+/55f19833771c87543085e99f6d2a6d92ea2adddd/sdklib/src/main/java/com/android/sdklib/repository/legacy/remote/internal/DownloadCache.java#219"),
            Folder(".android/build-cache", .buildData, source: "https://android.googlesource.com/platform/tools/base/+/55f19833771c87543085e99f6d2a6d92ea2adddd/build-system/gradle-core/src/main/java/com/android/build/gradle/internal/BuildCacheUtils.java#108"),
        ], ownFolders: ["Library/Caches/Google/AndroidStudio*", "Library/Logs/Google/AndroidStudio*"]),
        Definition(id: "neovim", name: "Neovim", systemImage: "curlybraces", appBundleIdentifiers: [], folders: [
            Folder(".cache/nvim/luac", .cache, source: "https://github.com/neovim/neovim/blob/f76c1ca25a6cba0a0e2cbb916e14995bd7f987b3/runtime/lua/vim/loader.lua#L54"),
            Folder(".local/share/nvim/lazy", .environments, source: "https://github.com/folke/lazy.nvim/blob/306a05526ada86a7b30af95c5cc81ffba93fef97/lua/lazy/core/config.lua#L8"),
            Folder(".local/share/nvim/lazy-rocks", .environments, source: "https://github.com/folke/lazy.nvim/blob/306a05526ada86a7b30af95c5cc81ffba93fef97/lua/lazy/core/config.lua#L61"),
            Folder(".local/share/nvim/mason", .environments, source: "https://github.com/mason-org/mason.nvim/blob/2a6940af80375532e5e9e7c1f2fc6319a1b7a69d/lua/mason/settings.lua#L9"),
            Folder(".local/state/nvim/lazy", .cache, source: "https://github.com/folke/lazy.nvim/blob/306a05526ada86a7b30af95c5cc81ffba93fef97/lua/lazy/core/config.lua#L220-L225"),
            Folder(".local/state/nvim/logs", .logs, source: "https://github.com/neovim/neovim/blob/f76c1ca25a6cba0a0e2cbb916e14995bd7f987b3/runtime/doc/starting.txt#L1409-L1410"),
        ]),
        // A running Claude Code session reads its shell snapshot for every command, and the history names what is in
        // `paste-cache`, so neither is listed.
        Definition(id: "claudecode", name: "Claude Code", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(
                ".local/share/claude/versions", .environments,
                source: "https://code.claude.com/docs/en/setup#auto-updates", launchers: [".local/bin/claude"]
            ),
            Folder(".claude/cache", .cache, source: "https://code.claude.com/docs/en/claude-directory"),
            Folder(".claude/debug", .logs, source: "https://code.claude.com/docs/en/claude-directory"),
            Folder(".claude/statsig", .cache, source: "https://code.claude.com/docs/en/claude-directory"),
            Folder(".claude/image-cache", .cache, source: "https://code.claude.com/docs/en/claude-directory"),
            Folder(".claude/logs", .logs, source: "https://code.claude.com/docs/en/claude-directory"),
            Folder(".claude/child-logs", .logs, source: "https://code.claude.com/docs/en/claude-directory"),
        ], programs: ["claude"]),
        // OpenClaw's gateway writes a log a day for each profile and prunes them only while it runs; the rest of its
        // folder is the person's, and without `logs` it writes elsewhere, so only the logs are listed.
        Definition(id: "openclaw", name: "OpenClaw", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(".openclaw/logs/openclaw-*.log", .logs, source: "https://docs.openclaw.ai/logging"),
            Folder(".openclaw-*/logs/openclaw-*.log", .logs, source: "https://docs.openclaw.ai/logging"),
        ], programs: ["openclaw"]),
        // Devin's "Troubleshooting": every run of the CLI writes a log there, and the older ones are only gzipped.
        Definition(id: "devin", name: "Devin CLI", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(".local/share/devin/cli/logs", .logs, source: "https://docs.devin.ai/cli/troubleshooting"),
        ], programs: ["devin"]),
        Definition(id: "codex", name: "Codex CLI", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(".codex/log", .logs, source: "https://github.com/openai/codex/blob/dde5f8c5ae9b644c6882b3a48581ac317255d597/codex-rs/core/src/config/mod.rs#L4089-L4093"),
            Folder(".codex/cache", .cache, source: "https://github.com/openai/codex/blob/8c0f7011674145da7e10627769fb221c74fbf7a0/codex-rs/tui/src/pets/ambient.rs#L157-L164"),
            // The installer removes an older release only once nothing uses it, so what it left is never selected.
            Folder(
                ".codex/packages/standalone/releases", .environments,
                source: "https://github.com/openai/codex/blob/712ccf9ba31831506daa7ef906eb08e3b0586b3d/scripts/install/install.sh#L19-L31",
                launchers: [".codex/packages/standalone/current"]
            ),
            Folder(
                ".codex/packages/app-server-daemon/releases", .environments,
                source: "https://github.com/openai/codex/blob/712ccf9ba31831506daa7ef906eb08e3b0586b3d/scripts/install/install.sh#L19-L31",
                launchers: [".codex/packages/app-server-daemon/current", ".codex/packages/app-server-daemon/.migration-current"]
            ),
        ], programs: ["codex"]),
        Definition(id: "copilotcli", name: "GitHub Copilot CLI", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/copilot", .cache, source: "https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-config-dir-reference"),
            Folder(".copilot/logs", .logs, source: "https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-config-dir-reference"),
            Folder(".copilot/plugin-data", .cache, source: "https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-config-dir-reference#what-you-can-safely-delete"),
        ], programs: ["copilot"]),
        Definition(id: "dotslash", name: "DotSlash", systemImage: "arrow.down.circle", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/dotslash", .downloads, source: "https://github.com/facebook/dotslash/blob/2e9a518ea2564e59312a2d225f55f8701542ee1d/src/dotslash_cache.rs#L76-L85"),
        ]),
        Definition(id: "cursoragent", name: "Cursor CLI", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(
                ".local/share/cursor-agent/versions", .environments,
                source: "https://cursor.com/install", launchers: [".local/bin/agent", ".local/bin/cursor-agent"]
            ),
        ]),
        Definition(id: "opencode", name: "opencode", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(".cache/opencode", .cache, source: "https://github.com/anomalyco/opencode/blob/296074aab29138dd94af7d82e70b3513e28746ea/packages/util/src/global.ts#L13-L23"),
            Folder(".local/share/opencode/log", .logs, source: "https://github.com/anomalyco/opencode/blob/2bc2d04ec409231e85474f284e1fd5abaecbd895/packages/util/src/global.ts#L12-L21"),
        ], programs: ["opencode"]),
        Definition(id: "kilo", name: "Kilo Code", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(".cache/kilo", .cache, source: "https://github.com/Kilo-Org/kilocode/blob/fb7e96eda5409517a05948b9efaf01c53997bf6e/packages/kilo-docs/pages/getting-started/settings/sandboxing.md#L108-L113"),
            Folder(".local/share/kilo/log", .logs, source: "https://github.com/Kilo-Org/kilocode/blob/f85ed2ca89d57a55a1e0a5f18d9bcdd9a7d2ec8e/packages/core/src/global.ts#L12-L36"),
        ], programs: ["kilo"]),
        Definition(id: "continue", name: "Continue", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(".continue/logs", .logs, source: "https://github.com/continuedev/continue/blob/5522c6f44ca0ac3528b37244818fbfa39b5af470/core/util/paths.ts#L385-L399"),
            // The codebase index, which Continue makes again when missing; the `globalContext.json` beside it is its
            // state, not a cache.
            Folder(".continue/index/index.sqlite", .cache, source: "https://github.com/continuedev/continue/blob/03b05ef60c378ff06f9e39ada2e22c95fe9ef6ad/core/util/paths.ts#L326-L327"),
            Folder(".continue/index/lancedb", .cache, source: "https://github.com/continuedev/continue/blob/03b05ef60c378ff06f9e39ada2e22c95fe9ef6ad/core/util/paths.ts#L330-L331"),
        ], programs: ["cn"]),
        Definition(id: "cline", name: "Cline", systemImage: "terminal", appBundleIdentifiers: [], folders: [
            Folder(".cline/data/logs", .logs, source: "https://github.com/cline/cline/blob/c3a40572765b76873c597247941118c1778d02c8/docs/cli/cli-reference.mdx#L363-L376"),
        ], programs: ["cline"]),
        // Cloud tools
        Definition(id: "gcloud", name: "Google Cloud CLI", systemImage: "cloud", appBundleIdentifiers: [], folders: [
            Folder(".config/gcloud/logs", .logs, source: "https://docs.cloud.google.com/compute/docs/troubleshooting/general-tips"),
        ]),
        Definition(id: "azure", name: "Azure CLI", systemImage: "cloud", appBundleIdentifiers: [], folders: [
            Folder(".azure/logs", .logs, source: "https://github.com/microsoft/knack/blob/52f769a135a2c18326e025f510c031c99dfc5f69/knack/log.py#L182-L184"),
            Folder(".azure/telemetry", .cache, source: "https://github.com/Azure/azure-cli/blob/da4c0548a2725ea3d08b1d94b8e7fa1b0b07256e/src/azure-cli-telemetry/azure/cli/telemetry/util.py#L30"),
            Folder(".azure/commands", .logs, source: "https://github.com/Azure/azure-cli/blob/da4c0548a2725ea3d08b1d94b8e7fa1b0b07256e/src/azure-cli-core/azure/cli/core/azlogging.py#L61"),
        ]),
        Definition(id: "kubectl", name: "kubectl", systemImage: "cloud", appBundleIdentifiers: [], folders: [
            Folder(".kube/cache/discovery", .cache, source: "https://github.com/kubernetes/cli-runtime/blob/16d14b1ae2188112e291bb04cdf46f34bc8c021d/pkg/genericclioptions/config_flags.go#L317-L331"),
            Folder(".kube/cache/http", .cache, source: "https://github.com/kubernetes/cli-runtime/blob/16d14b1ae2188112e291bb04cdf46f34bc8c021d/pkg/genericclioptions/config_flags.go#L317"),
        ]),
        Definition(id: "helm", name: "Helm", systemImage: "cloud", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/helm", .cache, source: "https://github.com/helm/helm/blob/53dfa521e019f7b832497066032406b9cda9d5d4/pkg/helmpath/lazypath_darwin.go#L32-L34"),
        ]),
        Definition(id: "githubcli", name: "GitHub CLI", systemImage: "cloud", appBundleIdentifiers: [], folders: [
            Folder(".cache/gh", .cache, source: "https://github.com/cli/go-gh/blob/68c032df142b15f041b7b53d5fcae8a918140e69/pkg/config/config.go#L299-L306"),
        ]),
        // `plugin_cache_dir` has no default: this is the folder Terraform's documentation gives as its example.
        Definition(id: "terraform", name: "Terraform", systemImage: "cloud", appBundleIdentifiers: [], folders: [
            Folder(".terraform.d/plugin-cache", .environments, source: "https://developer.hashicorp.com/terraform/cli/config/config-file"),
        ]),
        Definition(id: "pulumi", name: "Pulumi", systemImage: "cloud", appBundleIdentifiers: [], folders: [
            Folder(".pulumi/plugins", .downloads, source: "https://github.com/pulumi/docs/blob/0ea308cd7a6c2b6ee675b855ea2faccb2c43fe84/content/docs/iac/concepts/plugins.md#L83"),
        ]),
        Definition(id: "vercel", name: "Vercel CLI", systemImage: "cloud", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/com.vercel.cli", .cache, source: "https://github.com/vercel/vercel/blob/c628be7835e03a965b93e9cf9e2bd5ac2acbf5eb/packages/cli-config/src/paths.ts#L33-L35"),
        ]),
        // Netlify keeps its token in `config.json` in the same folder, so only these two subfolders are listed.
        Definition(id: "netlify", name: "Netlify CLI", systemImage: "cloud", appBundleIdentifiers: [], folders: [
            Folder("Library/Preferences/netlify/deno-cli", .downloads, source: "https://github.com/netlify/build/blob/03ae88564579d2addfc82970d0b8583963f886aa/packages/edge-bundler/node/bridge.ts#L66"),
            Folder("Library/Preferences/netlify/tunnel", .downloads, source: "https://github.com/netlify/cli/blob/7f1c866914f261e8d57c85763487db88bfb61440/src/utils/live-tunnel.ts#L86"),
        ]),
        // The standalone CLI unpacks the version it runs in `tools` and `runtime` in the same folder, so only these go.
        Definition(id: "firebase", name: "Firebase CLI", systemImage: "cloud", appBundleIdentifiers: [], folders: [
            Folder(".cache/firebase/emulators", .downloads, source: "https://github.com/firebase/firebase-tools/blob/7f7747228cc583ecdaf053ac44f238bffc77f6f0/src/emulator/downloadableEmulators.ts#L29-L30"),
            Folder(".cache/firebase/extensions", .downloads, source: "https://github.com/firebase/firebase-tools/blob/7f7747228cc583ecdaf053ac44f238bffc77f6f0/src/emulator/extensionsEmulator.ts#L108-L110"),
            Folder(".cache/firebase/crashlytics/buildtools", .downloads, source: "https://github.com/firebase/firebase-tools/blob/7f7747228cc583ecdaf053ac44f238bffc77f6f0/src/crashlytics/buildToolsJarHelper.ts#L11-L13"),
            Folder(".cache/firebase/universal-maker", .downloads, source: "https://github.com/firebase/firebase-tools/blob/7f7747228cc583ecdaf053ac44f238bffc77f6f0/src/apphosting/universalMakerDownload.ts#L10"),
            Folder(".cache/firebase/firebase-debug.log", .logs, source: "https://github.com/firebase/firebase-tools/blob/7f7747228cc583ecdaf053ac44f238bffc77f6f0/src/bin/mcp.ts#L101-L104"),
        ]),
        // Virtual machines
        // Docker Desktop's own logs. Its disk image, `Data/vms`, is Space's to show and never offered here.
        Definition(
            id: "docker", name: "Docker Desktop", systemImage: "server.rack", appBundleIdentifiers: ["com.docker.docker"],
            folders: [
                Folder(".docker/models", .models, source: "https://github.com/docker/model-runner/blob/0bb6e68619861f8d4b1dc53cfcf980ecb620d229/pkg/envconfig/envconfig.go#L82-L93"),
                Folder("Library/Containers/com.docker.docker/Data/log", .logs, source: "https://github.com/docker/docs/blob/1cb9a4d2c65d712da863e30cd3a1319ddeea3298/content/manuals/engine/daemon/logs.md#L16"),
            ],
            modelCommands: ToolCommands(
                program: "docker", lines: ["docker model list", "docker model rm <model>"],
                sources: ["https://github.com/docker/model-runner/blob/0bb6e68619861f8d4b1dc53cfcf980ecb620d229/cmd/cli/docs/reference/docker_model_list.yaml#L1-L5", "https://github.com/docker/model-runner/blob/0bb6e68619861f8d4b1dc53cfcf980ecb620d229/cmd/cli/docs/reference/docker_model_rm.yaml#L1-L5"]
            )
        ),
        Definition(id: "lima", name: "Lima", systemImage: "server.rack", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/lima", .downloads, source: "https://github.com/lima-vm/lima/blob/97b6b86ca429d836830e62394b1dd91acbef8e5f/website/content/en/docs/dev/internals.md#L137-L145"),
        ]),
        Definition(id: "tart", name: "Tart", systemImage: "server.rack", appBundleIdentifiers: [], folders: [
            // Its `content` folder holds the disks its stacked machines start from, which it never fetches again.
            Folder(".tart/cache/OCIs", .downloads, source: "https://github.com/cirruslabs/tart/blob/c20da4f9bea82ed4794144c6c753c4d66066663b/Sources/tart/VMStorageOCI.swift#L9"),
            Folder(".tart/cache/IPSWs", .downloads, source: "https://github.com/cirruslabs/tart/blob/c20da4f9bea82ed4794144c6c753c4d66066663b/Sources/tart/IPSWCache.swift#L8"),
        ]),
        Definition(id: "colima", name: "Colima", systemImage: "server.rack", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/colima", .downloads, source: "https://github.com/abiosoft/colima/blob/49dfe87aecc1645905d0fb8a0e43ce29e12138f6/cmd/prune.go#L25-L41"),
        ]),
        Definition(id: "minikube", name: "minikube", systemImage: "server.rack", appBundleIdentifiers: [], folders: [
            Folder(".minikube/cache/iso", .downloads, source: "https://github.com/kubernetes/minikube/blob/39ac29da339bbb70b778a9b606c5bcdb97c1fb7b/site/content/en/docs/handbook/offline.md#L10-L17"),
            Folder(".minikube/cache/kic", .downloads, source: "https://github.com/kubernetes/minikube/blob/39ac29da339bbb70b778a9b606c5bcdb97c1fb7b/site/content/en/docs/handbook/offline.md#L10-L17"),
            Folder(".minikube/cache/preloaded-tarball", .downloads, source: "https://github.com/kubernetes/minikube/blob/39ac29da339bbb70b778a9b606c5bcdb97c1fb7b/site/content/en/docs/handbook/offline.md#L10-L17"),
            Folder(".minikube/cache/linux", .downloads, source: "https://github.com/kubernetes/minikube/blob/39ac29da339bbb70b778a9b606c5bcdb97c1fb7b/site/content/en/docs/handbook/offline.md#L10-L17"),
            Folder(".minikube/cache/darwin", .downloads, source: "https://github.com/kubernetes/minikube/blob/39ac29da339bbb70b778a9b606c5bcdb97c1fb7b/pkg/minikube/node/cache.go#L113-L121"),
        ]),
        Definition(id: "vagrant", name: "Vagrant", systemImage: "server.rack", appBundleIdentifiers: [], folders: [
            Folder(".vagrant.d/boxes", .keptDownloads, source: "https://github.com/hashicorp/vagrant/blob/dc55920a284544919340b975098b4ac9005b08b0/lib/vagrant/environment.rb#L140"),
            Folder(".vagrant.d/tmp", .cache, source: "https://github.com/hashicorp/vagrant/blob/dc55920a284544919340b975098b4ac9005b08b0/lib/vagrant/environment.rb#L143"),
        ]),
        // The modules Clang compiles for `@import` and `-fmodules`, kept in `cache_directory()/clang/ModuleCache`.
        Definition(id: "clang", name: "Clang", systemImage: "hammer", appBundleIdentifiers: [], folders: [
            Folder(
                "clang/ModuleCache", .cache,
                source: "https://github.com/llvm/llvm-project/blob/3ff9208af10d7a6e246e0e411ecfd8db7993baba/clang/lib/Driver/ToolChains/Clang.cpp#L4045-L4057",
                base: .userCache
            ),
        ]),
        // Build systems and media
        // Only the scanner's cache: `ssl` beside it holds the client certificates the scanner signs in with.
        Definition(id: "sonar", name: "SonarScanner", systemImage: "hammer", appBundleIdentifiers: [], folders: [
            Folder(".sonar/cache", .downloads, source: "https://github.com/SonarSource/sonar-scanner-java-library/blob/acfe1ac2b7e0653332112d4bba2e9ba7586f91ba/lib/src/main/java/org/sonarsource/scanner/lib/ScannerEngineBootstrapper.java#L137"),
        ]),
        Definition(id: "ccache", name: "ccache", systemImage: "gearshape.2", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/ccache", .buildData, source: "https://github.com/ccache/ccache/blob/052c47fb85324363a05ddfc51b79fba7d6951ea7/doc/manual.adoc#L575-L577"),
            // A legacy `~/.ccache` also holds `ccache.conf` (https://ccache.dev/manual/latest.html), so only
            // the cache's own shards and its temporary folder are named.
            Folder(".ccache/[0-9a-f]", .buildData, source: "https://github.com/ccache/ccache/blob/052c47fb85324363a05ddfc51b79fba7d6951ea7/doc/manual.adoc#L375-L376"),
            Folder(".ccache/tmp", .buildData, source: "https://github.com/ccache/ccache/blob/052c47fb85324363a05ddfc51b79fba7d6951ea7/doc/manual.adoc#L1246-L1252"),
        ]),
        Definition(id: "bazel", name: "Bazel", systemImage: "gearshape.2", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/bazel", .buildData, source: "https://github.com/bazelbuild/bazel/blob/9e19427a2a5e782d4a106f9b1a4b7b92651b0e18/docs/remote/output-directories.mdx#L32-L41"),
            Folder("Library/Caches/bazelisk", .downloads, source: "https://github.com/bazelbuild/bazelisk/blob/e59b730a8380af9c313afeca366e0191f8141eae/README.md#L312"),
        ]),
        Definition(id: "zig", name: "Zig", systemImage: "gearshape.2", appBundleIdentifiers: [], folders: [
            Folder(".cache/zig", .buildData, source: "https://codeberg.org/ziglang/zig/src/commit/32534ecae6e87ba3ea22698d06843e6d4f353208/lib/std/zig.zig#L1707-L1732"),
        ]),
        Definition(id: "vcpkg", name: "vcpkg", systemImage: "gearshape.2", appBundleIdentifiers: [], folders: [
            Folder(".cache/vcpkg/archives", .buildData, source: "https://github.com/microsoft/vcpkg-tool/blob/4bbb0f73b293c2701541c640a6a4f8cbbf31018e/src/vcpkg/binarycaching.cpp#L1742-L1746"),
        ]),
        Definition(id: "conan", name: "Conan", systemImage: "gearshape.2", appBundleIdentifiers: [], folders: [
            Folder(".conan2/p", .environments, source: "https://github.com/conan-io/conan/blob/342f0391c096133f5775a9d7cf48a0e6f31ffd35/conan/internal/cache/cache.py#L27-L28"),
        ]),
        // Arduino IDE runs arduino-cli, which keeps what its Boards and Library Managers downloaded in `staging` and
        // the compiled cores in its build cache, apart from what they installed.
        Definition(
            id: "arduino", name: "Arduino", systemImage: "cpu", appBundleIdentifiers: ["cc.arduino.IDE2"],
            folders: [
                Folder("Library/Arduino15/staging", .downloads, source: "https://github.com/arduino/arduino-cli/blob/5a581b94989427bfc554b5688d84acec265e159e/docs/configuration.md#L73-L79"),
                Folder("Library/Caches/arduino", .buildData, source: "https://github.com/arduino/arduino-cli/blob/5a581b94989427bfc554b5688d84acec265e159e/docs/configuration.md#L66-L71"),
            ],
            programs: ["arduino-cli"]
        ),
        Definition(id: "pants", name: "Pants", systemImage: "gearshape.2", appBundleIdentifiers: [], folders: [
            Folder(".cache/pants/lmdb_store", .buildData, source: "https://github.com/pantsbuild/pants/blob/e20cd55c4cdbdc93ce67a62c3a08d670138f78d8/docs/docs/using-pants/troubleshooting-common-issues.mdx#L159"),
            Folder(".cache/pants/named_caches", .downloads, source: "https://github.com/pantsbuild/pants/blob/e20cd55c4cdbdc93ce67a62c3a08d670138f78d8/docs/docs/using-pants/troubleshooting-common-issues.mdx#L160"),
        ]),
        Definition(id: "unity", name: "Unity", systemImage: "cube.transparent", appBundleIdentifiers: ["com.unity3d.UnityEditor5.x"], folders: [
            // The Package Manager's cache of downloaded packages: `Library/Unity/cache` up to Unity 2022.3, and
            // `Library/Caches/Unity/upm` from Unity 6 (docs.unity3d.com, Manual/upm-cache.html for each version).
            Folder("Library/Caches/Unity/upm", .downloads, source: "https://docs.unity3d.com/Manual/upm-cache.html"),
            Folder("Library/Unity/cache", .downloads, source: "https://docs.unity3d.com/2022.3/Documentation/Manual/upm-cache.html"),
            Folder("Library/Unity/Asset Store-5.x", .keptDownloads, source: "https://docs.unity.com/asset-store/downloads/asset-store-packages"),
            Folder("Library/Logs/Unity", .logs, source: "https://docs.unity3d.com/Manual/log-files.html"),
        ]),
        Definition(id: "godot", name: "Godot", systemImage: "cube.transparent", appBundleIdentifiers: ["org.godotengine.godot"], folders: [
            Folder("Library/Caches/Godot", .cache, source: "https://github.com/godotengine/godot-docs/blob/a52125d6d0e9eee1fe5e83fea4e496fec313ddf9/tutorials/io/data_paths.rst#L157-L166"),
            Folder("Library/Application Support/Godot/export_templates", .keptDownloads, source: "https://github.com/godotengine/godot/blob/e7cfa294a0b81bed7986be04a848cc1832a3f083/editor/file_system/editor_paths.h#L47"),
        ]),
        // The two folders Steamworks says to delete while Steam is closed, never its games or `userdata`.
        Definition(id: "steam", name: "Steam", systemImage: "gamecontroller", appBundleIdentifiers: ["com.valvesoftware.steam"], folders: [
            Folder("Library/Application Support/Steam/appcache", .cache, source: "https://partner.steamgames.com/doc/sdk/uploading"),
            Folder("Library/Application Support/Steam/depotcache", .cache, source: "https://partner.steamgames.com/doc/sdk/uploading"),
        ]),
        Definition(id: "blender", name: "Blender", systemImage: "cube.transparent", appBundleIdentifiers: ["org.blenderfoundation.blender"], folders: [
            Folder("Library/Caches/Blender", .cache, source: "https://projects.blender.org/blender/blender/src/commit/703834468bfa0464da39634f3cf346a078d5236c/source/blender/blenkernel/intern/appdir.cc#L228"),
        ]),
        // Adobe's page asks to quit Premiere first, and Premiere, After Effects and Media Encoder share the cache. Two
        // of them carry their version in their identifier, as their Info.plists give it (`com.adobe.PremierePro.25`,
        // `com.adobe.ame.application.22`), so they are named by its beginning.
        Definition(id: "adobe", name: "Adobe Media Cache", systemImage: "play.rectangle", appBundleIdentifiers: ["com.adobe.AfterEffects"], folders: [
            Folder("Library/Application Support/Adobe/Common/Media Cache Files", .cache, source: "https://helpx.adobe.com/premiere/desktop/troubleshooting/media-issues/delete-media-cache-files-manually.html"),
            Folder("Library/Application Support/Adobe/Common/Media Cache", .cache, source: "https://helpx.adobe.com/premiere/desktop/troubleshooting/media-issues/delete-media-cache-files-manually.html"),
        ], appIdentifierPrefixes: ["com.adobe.PremierePro.", "com.adobe.ame.application."]),
        // Quantum computing. Everything else these SDKs write in the home folder is settings or an account
        // token, so only these three folders are listed.
        Definition(id: "dwave", name: "D-Wave Ocean", systemImage: "atom", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/dwave-cloud-client", .cache, source: "https://github.com/dwavesystems/dwave-cloud-client/blob/224246a6438fad15ee598423c8abfb39f2cb37c9/dwave/cloud/config/loaders.py#L283-L289"),
        ]),
        Definition(id: "qutip", name: "QuTiP", systemImage: "atom", appBundleIdentifiers: [], folders: [
            Folder(".qutip/qutip_coeffs_*", .buildData, source: "https://github.com/qutip/qutip/blob/56ed7854177e046124118fdcb6b958d557b65984/qutip/settings.py#L278-L283"),
        ]),
        // qBraid's documentation shows this folder in its examples, which come from its hosted environment.
        Definition(id: "qbraid", name: "qBraid", systemImage: "atom", appBundleIdentifiers: [], folders: [
            Folder(".qbraid/environments", .environments, source: "https://docs.qbraid.com/cli/user-guide/environments"),
        ]),

        // Models and datasets
        Definition(id: "ollama", name: "Ollama", systemImage: "brain", appBundleIdentifiers: ["com.electron.ollama"], folders: [
            Folder(".ollama/models", .models, source: "https://github.com/ollama/ollama/blob/42e911bc3d05798cad729cb474bf62f378cb2e26/docs/faq.mdx#L233-L236"),
            Folder(".ollama/logs", .logs, source: "https://github.com/ollama/ollama/blob/42e911bc3d05798cad729cb474bf62f378cb2e26/docs/macos.mdx#L26-L28"),
            Folder("Library/Caches/ollama/updates", .downloads, source: "https://github.com/ollama/ollama/blob/42e911bc3d05798cad729cb474bf62f378cb2e26/app/updater/updater_darwin.go#L88-L96"),
        ], programs: ["ollama"], homebrewFormulae: ["ollama"], modelCommands: ToolCommands(
            program: "ollama", lines: ["ollama ls", "ollama rm <model>"],
            sources: ["https://github.com/ollama/ollama/blob/42e911bc3d05798cad729cb474bf62f378cb2e26/docs/cli.mdx#L88-L97"]
        )),
        // Bionic, the second app of LM Studio, shares its models and runtimes (the `lms` README).
        Definition(id: "lmstudio", name: "LM Studio", systemImage: "brain", appBundleIdentifiers: ["ai.elementlabs.lmstudio", "ai.elementlabs.bionic"], folders: [
            Folder(".lmstudio/models", .models, source: "https://lmstudio.ai/docs/app/advanced/import-model", rowsDepth: 2, movedBy: .lmStudioModels),
            Folder(".cache/lm-studio/models", .models, source: "https://lmstudio.ai/blog/lmstudio-v0.3.6"),
            Folder(".lmstudio/server-logs", .logs, source: "https://lmstudio.ai/blog/lmstudio-v0.3.26"),
        ]),
        // The Whisper models goose downloads for dictation, in the data folder `Paths` gives it.
        Definition(id: "goose", name: "Goose", systemImage: "brain", appBundleIdentifiers: ["com.electron.goose"], folders: [
            Folder(".local/share/goose/models", .models, source: "https://github.com/aaif-goose/goose/blob/b36eb94b2627949b741a07834646bb6b41717061/crates/goose/src/dictation/whisper.rs#L94"),
        ], programs: ["goose"], homebrewFormulae: ["block-goose-cli"]),
        // The launcher of LocalAI keeps everything in `~/.localai`; its models and the backends it installs are listed.
        Definition(id: "localai", name: "LocalAI", systemImage: "brain", appBundleIdentifiers: ["io.localai.launcher"], folders: [
            Folder(".localai/models", .models, source: "https://github.com/mudler/LocalAI/blob/238b1cbdb5d3c60cb33e62f3afef347c520a6921/launcher/src/main/config.ts#L60"),
            Folder(".localai/backends", .environments, source: "https://github.com/mudler/LocalAI/blob/238b1cbdb5d3c60cb33e62f3afef347c520a6921/launcher/src/main/config.ts#L61"),
        ], programs: ["local-ai"], homebrewFormulae: ["localai"]),
        Definition(id: "huggingface", name: "Hugging Face", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/huggingface/hub", .models, source: "https://github.com/huggingface/huggingface_hub/blob/d711944ddf94abe9ef2a34f80d41007968ff9c30/docs/source/en/package_reference/environment_variables.md#L37-L42"),
            Folder(".cache/huggingface/datasets", .models, source: "https://github.com/huggingface/datasets/blob/af4347bd438a00e7c688661f7ae1e377674e0a97/docs/source/cache.mdx#L20"),
            Folder(".cache/huggingface/xet", .cache, source: "https://github.com/huggingface/huggingface_hub/blob/d711944ddf94abe9ef2a34f80d41007968ff9c30/docs/source/en/package_reference/environment_variables.md#L44-L48"),
            Folder(".cache/huggingface/assets", .cache, source: "https://github.com/huggingface/huggingface_hub/blob/d711944ddf94abe9ef2a34f80d41007968ff9c30/docs/source/en/package_reference/environment_variables.md#L50-L56"),
            Folder(".cache/huggingface/transformers", .models, source: "https://github.com/huggingface/transformers/blob/983e40ac3b2af68fd6c927dce09324d54d023e54/src/transformers/utils/hub.py#L70"),
            Folder(".cache/huggingface/modules", .cache, source: "https://github.com/huggingface/transformers/blob/469230357aab0f2b303b0d638c1f8d06edb14184/src/transformers/utils/hub.py#L108"),
        ], modelCommands: ToolCommands(
            program: "hf", lines: ["hf cache ls", "hf cache rm <repo>", "hf cache prune"],
            sources: ["https://github.com/huggingface/huggingface_hub/blob/d711944ddf94abe9ef2a34f80d41007968ff9c30/docs/source/en/guides/manage-cache.md#L435-L439", "https://github.com/huggingface/huggingface_hub/blob/d711944ddf94abe9ef2a34f80d41007968ff9c30/docs/source/en/guides/manage-cache.md#L607-L611", "https://github.com/huggingface/huggingface_hub/blob/d711944ddf94abe9ef2a34f80d41007968ff9c30/docs/source/en/guides/manage-cache.md#L658-L661"]
        )),
        Definition(id: "torch", name: "PyTorch", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/torch/hub", .models, source: "https://github.com/pytorch/pytorch/blob/e8f41c0ef97e73484550856d369c702f69fc10e1/docs/source/hub.md#L122-L124"),
            Folder(".cache/torch/transformers", .models, source: "https://github.com/huggingface/transformers/blob/983e40ac3b2af68fd6c927dce09324d54d023e54/src/transformers/utils/hub.py#L65"),
        ]),
        Definition(id: "mlxdata", name: "MLX Data", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/mlx.data", .models, source: "https://github.com/ml-explore/mlx-data/blob/2f431e90a06c33d2e3f78019b32c563e8fd8a71a/python/mlx/data/datasets/common.py#L11"),
        ]),
        Definition(id: "whisper", name: "Whisper", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/whisper", .models, source: "https://github.com/openai/whisper/blob/86098128c0b4f24f0e2aa2994de830614b474227/whisper/__init__.py#L119-L134"),
        ]),
        // The app keeps its chats beside its models, so only the model files are listed.
        Definition(id: "gpt4all", name: "GPT4All", systemImage: "brain", appBundleIdentifiers: ["gpt4all"], folders: [
            Folder(".cache/gpt4all", .models, source: "https://github.com/nomic-ai/gpt4all/blob/b666d16db5aeab8b91aaf7963adcee9c643734d7/gpt4all-bindings/python/gpt4all/gpt4all.py#L36"),
            Folder("Library/Application Support/nomic.ai/GPT4All/*.gguf", .models, source: "https://github.com/nomic-ai/gpt4all/blob/b666d16db5aeab8b91aaf7963adcee9c643734d7/gpt4all-chat/src/mysettings.cpp#L78-L81", leavesOut: "incomplete"),
        ]),
        Definition(
            id: "buzz", name: "Buzz", systemImage: "brain", appBundleIdentifiers: ["com.chidiwilliams.buzz"], folders: [
                Folder("Library/Caches/Buzz/models", .models, source: "https://github.com/chidiwilliams/buzz/blob/11009639446eb3b6dc886a8e50a1a2ca5ab22dbb/buzz/model_loader.py#L119-L121"),
            ]
        ),
        Definition(id: "tensorflow", name: "TensorFlow Datasets", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder("tensorflow_datasets", .models, source: "https://github.com/tensorflow/datasets/blob/ff9ea5fdcba7cc4d25bac833ecb6659397694c12/tensorflow_datasets/core/constants.py#L36-L37"),
            Folder(".cache/tensorflow_datasets", .cache, source: "https://github.com/tensorflow/datasets/blob/7552998b544ac53c1c3c2fe275e924ee2389da21/tensorflow_datasets/core/community/cache.py#L18-L23"),
        ]),
        Definition(id: "tfhub", name: "TensorFlow Hub", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(
                "tfhub_modules/", .models,
                source: "https://github.com/tensorflow/hub/blob/26c94f67716f457efaa70c63b4d1b561a08be9f1/tensorflow_hub/resolver.py#L102-L106",
                base: .userTemporary
            ),
        ]),
        Definition(id: "chroma", name: "Chroma", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/chroma/onnx_models", .models, source: "https://github.com/chroma-core/chroma/blob/5f30478c11ffdcf8cba1f872993c29d8f84ce0d9/chromadb/utils/embedding_functions/onnx_mini_lm_l6_v2.py#L38-L39"),
        ]),
        Definition(id: "keras", name: "Keras", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".keras/datasets", .models, source: "https://github.com/keras-team/keras/blob/f7116e50cde59245a7b56871b337ca03eb703d11/keras/src/utils/file_utils.py#L230-L232"),
            Folder(".keras/models", .models, source: "https://github.com/keras-team/keras/blob/f7116e50cde59245a7b56871b337ca03eb703d11/keras/src/applications/resnet.py#L209"),
        ]),
        Definition(id: "nltk", name: "NLTK Data", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder("nltk_data", .models, source: "https://github.com/nltk/nltk/blob/350c1c70948fda15ba8db1bea973513d33b2c187/nltk/downloader.py#L1737-L1743"),
        ]),
        Definition(id: "llamacpp", name: "llama.cpp", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder("Library/Caches/llama.cpp", .models, source: "https://github.com/ggml-org/llama.cpp/blob/11fe02151f79c41d0d4af7da708755d73b9c0da6/common/common.cpp#L988-L1007"),
        ]),
        Definition(id: "modelscope", name: "ModelScope", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/modelscope/hub", .models, source: "https://github.com/modelscope/modelscope/blob/6cb35d56b5e45cf30154d85b56db3c67edb032ac/modelscope/utils/file_utils.py#L41-L46"),
            // Since SDK 1.38 models and datasets are kept under the cache root, and `hub` holds only links to them.
            Folder(".cache/modelscope/models", .models, source: "https://github.com/modelscope/modelscope_hub/blob/5810c09aa0c8b5f8348a5c53bdc831099228d9ad/src/modelscope_hub/_cache_manager.py#L100"),
            Folder(".cache/modelscope/datasets", .models, source: "https://github.com/modelscope/modelscope_hub/blob/5810c09aa0c8b5f8348a5c53bdc831099228d9ad/src/modelscope_hub/_cache_manager.py#L199"),
        ]),
        Definition(id: "kagglehub", name: "Kaggle Hub", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/kagglehub", .models, source: "https://github.com/Kaggle/kagglehub/blob/4fe0a176e0e9b815ca4101c371b504ff97239b97/src/kagglehub/config.py#L17"),
        ]),
        Definition(id: "jan", name: "Jan", systemImage: "brain", appBundleIdentifiers: ["jan.ai.app"], folders: [
            Folder("Library/Application Support/Jan/data/llamacpp/models", .models, source: "https://docs.jan.ai/desktop/data-folder", rowsHolding: "model.yml", movedBy: .janDataFolder(inside: "llamacpp/models")),
            Folder("Library/Application Support/Jan/data/mlx/models", .models, source: "https://docs.jan.ai/desktop/data-folder", rowsHolding: "model.yml", movedBy: .janDataFolder(inside: "mlx/models")),
            // The builds of llama.cpp Jan runs models with, which it downloads again only once the person agrees.
            Folder("Library/Application Support/Jan/data/llamacpp/backends", .environments, source: "https://docs.jan.ai/desktop/data-folder", movedBy: .janDataFolder(inside: "llamacpp/backends")),
            // Not followed to a moved data folder: the person chose that folder, and a `logs` there may be theirs.
            Folder("Library/Application Support/Jan/data/logs", .logs, source: "https://docs.jan.ai/desktop/data-folder"),
            // What Jan deletes at every reset: the add-ons it installs, and the caches of the servers it runs with
            // `bun x` and `uv tool run`.
            Folder("Library/Application Support/Jan/data/extensions", .environments, source: "https://docs.jan.ai/desktop/data-folder"),
            Folder("Library/Application Support/Jan/data/.npx", .downloads, source: "https://github.com/janhq/jan/blob/a7752d5be16fc5d92df7809def274ffd2b27db07/src-tauri/src/core/mcp/helpers.rs#L526-L530", storeInside: "install/cache/links"),
            Folder("Library/Application Support/Jan/data/.uvx", .environments, source: "https://github.com/janhq/jan/blob/a7752d5be16fc5d92df7809def274ffd2b27db07/src-tauri/src/core/mcp/helpers.rs#L536-L541"),
        ]),
        Definition(id: "anythingllm", name: "AnythingLLM", systemImage: "brain", appBundleIdentifiers: ["com.anythingllm"], folders: [
            Folder("Library/Application Support/anythingllm-desktop/storage/models", .models, source: "https://docs.anythingllm.com/installation-desktop/storage"),
            Folder("Library/Application Support/anythingllm-desktop/storage/logs", .logs, source: "https://docs.anythingllm.com/installation-desktop/storage"),
        ]),
        Definition(id: "invokeai", name: "InvokeAI", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder("invokeai/models", .models, source: "https://github.com/invoke-ai/InvokeAI/blob/aa46003581e2c482e03e62116f68ef3c3a6f0233/invokeai/app/services/config/config_default.py#L535-L543"),
        ]),
        // DiffusionBee downloads its models to `downloaded_assets`, and its earlier versions downloaded them to
        // `downloads`; the images and history beside them are the person's.
        Definition(id: "diffusionbee", name: "DiffusionBee", systemImage: "brain", appBundleIdentifiers: ["com.diffusionbee.diffusionbee"], folders: [
            Folder(".diffusionbee/downloaded_assets", .models, source: "https://github.com/divamgupta/diffusionbee-stable-diffusion-ui/blob/daf82f80e37b5a8c3e7b6caccedae09a3bf16dc5/electron_app/src/native_functions.js#L586-L596"),
            Folder(".diffusionbee/downloads", .models, source: "https://github.com/divamgupta/diffusionbee-stable-diffusion-ui/blob/f45ca8d7a787cb23b54eb402577bd8da8afd357f/backends/stable_diffusion/downloader.py#L37"),
        ]),
        Definition(id: "comfyui", name: "ComfyUI", systemImage: "brain", appBundleIdentifiers: ["com.todesktop.241012ess7yxs0e"], folders: [
            Folder("ComfyUI-Shared/models", .models, source: "https://github.com/Comfy-Org/Comfy-Desktop/blob/af18c5fb4aa0bd1f299fd9e7200d3747adb22ac1/src/main/settings.ts#L353"),
        ]),
        Definition(id: "mochidiffusion", name: "Mochi Diffusion", systemImage: "brain", appBundleIdentifiers: ["com.joshua-park.Mochi-Diffusion"], folders: [
            Folder("MochiDiffusion/models", .models, source: "https://github.com/MochiDiffusion/MochiDiffusion/blob/5e978c69f4dec37bb0d4ef6558fcfb73b0bb4e98/Mochi%20Diffusion/Support/ModelRepository.swift#L24-L29"),
            Folder("MochiDiffusion/controlnet", .models, source: "https://github.com/MochiDiffusion/MochiDiffusion/blob/5e978c69f4dec37bb0d4ef6558fcfb73b0bb4e98/Mochi%20Diffusion/Support/ModelRepository.swift#L31-L36"),
        ]),
        Definition(id: "omlx", name: "oMLX", systemImage: "brain", appBundleIdentifiers: ["app.omlx"], folders: [
            Folder(".omlx/models", .models, source: "https://github.com/jundot/omlx/blob/8dfaba37eb658223a5b9cc8fd4a9b27a85a885dc/omlx/settings.py#L282-L296"),
            Folder(".omlx/cache", .cache, source: "https://github.com/jundot/omlx/blob/8dfaba37eb658223a5b9cc8fd4a9b27a85a885dc/omlx/settings.py#L443-L455"),
            Folder(".omlx/logs", .logs, source: "https://github.com/jundot/omlx/blob/8dfaba37eb658223a5b9cc8fd4a9b27a85a885dc/omlx/settings.py#L835-L847"),
        ]),
        Definition(id: "handy", name: "Handy", systemImage: "brain", appBundleIdentifiers: ["com.pais.handy"], folders: [
            Folder("Library/Application Support/com.pais.handy/models", .models, source: "https://github.com/cjpais/Handy/blob/bd4b02714ec243c5f92b98d8cdcad083a36e3dfe/src-tauri/src/managers/model.rs#L881-L885"),
        ]),
        Definition(id: "osaurus", name: "Osaurus", systemImage: "brain", appBundleIdentifiers: ["com.dinoki.osaurus"], folders: [
            // Its older place, `Documents/MLXModels`, stays out: Documents is the person's.
            Folder("MLXModels", .models, source: "https://github.com/osaurus-ai/osaurus/blob/2242d30c4446bcd98977ee70bc58cbedb188cff1/Packages/OsaurusCore/Services/DirectoryPickerService.swift#L325-L336"),
        ]),
        Definition(id: "llmgguf", name: "llm-gguf", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder("Library/Application Support/io.datasette.llm/gguf/models", .models, source: "https://github.com/simonw/llm-gguf/blob/2883f62c3543626ae453024f05e95dbf4e136157/llm_gguf.py#L10-L13"),
        ]),
        Definition(id: "exo", name: "exo", systemImage: "brain", appBundleIdentifiers: ["exolabs.EXO"], folders: [
            Folder(".exo/models", .models, source: "https://github.com/exo-explore/exo/blob/a60b95698ca81737d367443674dd5563cbc9559b/src/exo/shared/constants.py#L10-L34"),
        ]),
        Definition(id: "clip", name: "CLIP", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/clip", .models, source: "https://github.com/openai/CLIP/blob/d05afc436d78f1c48dc0dbf8e5980a9d471f35f6/clip/clip.py#L108-L109"),
        ]),
        Definition(id: "easyocr", name: "EasyOCR", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".EasyOCR/model", .models, source: "https://github.com/JaidedAI/EasyOCR/blob/363afb184047ce452e436f4224f3098422df872e/easyocr/easyocr.py#L44-L57"),
        ]),
        Definition(id: "rembg", name: "rembg", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".rembg/models", .models, source: "https://github.com/danielgatis/rembg/blob/cd8f3665dda6c246b5baecb85fda6a2acd644c2a/rembg/sessions/base.py#L157-L185"),
            Folder(".u2net", .models, source: "https://github.com/danielgatis/rembg/blob/cd8f3665dda6c246b5baecb85fda6a2acd644c2a/rembg/sessions/base.py#L143-L154"),
        ]),
        Definition(id: "insightface", name: "InsightFace", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".insightface/models", .models, source: "https://github.com/deepinsight/insightface/blob/81929474ec02e54e3655f6841bced800009c592d/python-package/insightface/model_zoo/model_zoo.py#L619-L621"),
        ]),
        Definition(id: "deepface", name: "DeepFace", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".deepface/weights", .models, source: "https://github.com/serengil/deepface/blob/b6f17a2d30ad89c3c4a490d28ab3f25b8adc97c3/deepface/commons/folder_utils.py#L14-L16"),
        ]),
        Definition(id: "docling", name: "Docling", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/docling/models", .models, source: "https://github.com/docling-project/docling/blob/a76ae4b6acfbb7e9a63b9f8592f05d555e8c3a27/docling/utils/model_downloader.py#L93-L94"),
        ]),
        Definition(id: "gensim", name: "gensim", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder("gensim-data", .models, source: "https://github.com/piskvorky/gensim/blob/37f90ec121eb7cd401448a947e80953e0c53ccdc/gensim/downloader.py#L76-L77"),
        ]),
        // Stanza keeps its models in `stanza_resources` up to 1.11.0, and from 1.11.1 in the cache folder platformdirs
        // names for each version of them.
        Definition(id: "stanza", name: "Stanza", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder("stanza_resources", .models, source: "https://github.com/stanfordnlp/stanza/blob/156f86bff61fe673c3930af5fcf7a44d66b28dac/stanza/resources/common.py#L37-L39"),
            Folder("Library/Caches/stanza/*/resources", .models, source: "https://github.com/stanfordnlp/stanza/blob/c9a2158a87502dd63f757ab1aa933230b0acbce7/stanza/resources/common.py#L33-L45"),
        ]),
        Definition(id: "fastai", name: "fastai", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".fastai/data", .models, source: "https://github.com/fastai/fastai/blob/46231bdc3e88a457c940dd7bde8a03c92fb42901/fastai/data/external.py#L18-L21"),
            Folder(".fastai/models", .models, source: "https://github.com/fastai/fastai/blob/46231bdc3e88a457c940dd7bde8a03c92fb42901/fastai/data/external.py#L18-L21"),
            Folder(".fastai/archive", .downloads, source: "https://github.com/fastai/fastai/blob/46231bdc3e88a457c940dd7bde8a03c92fb42901/fastai/data/external.py#L18-L21"),
        ]),
        Definition(id: "coquitts", name: "Coqui TTS", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder("Library/Application Support/tts", .models, source: "https://github.com/idiap/coqui-ai-TTS/blob/aeb064d41b5d3377354e0bf7a1a247add738f069/TTS/utils/manage.py#L74-L75"),
            Folder("Library/Application Support/tts_cache", .models, source: "https://github.com/idiap/coqui-ai-Trainer/blob/6779b98a188c79ae7d7a2ac0773bf5b4198cb14b/trainer/io.py#L77-L87"),
        ]),
        Definition(id: "bark", name: "Bark", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/suno/bark_v0", .models, source: "https://github.com/suno-ai/bark/blob/f4f32d4cd480dfec1c245d258174bc9bde3c2148/bark/generation.py#L84-L85"),
        ]),
        Definition(id: "llamamodels", name: "Llama Models", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".llama/checkpoints", .models, source: "https://github.com/meta-llama/llama-models/blob/0e0b8c519242d5833d8c11bffc1232b77ad7f301/models/utils/config.py#L11-L13"),
        ]),
        Definition(id: "mlcllm", name: "MLC LLM", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/mlc_llm/model_weights", .models, source: "https://github.com/mlc-ai/mlc-llm/blob/8978ea9aec626d64096aaa92fbc89bda2e3ea802/python/mlc_llm/support/constants.py#L26-L46"),
            Folder(".cache/mlc_llm/model_lib", .buildData, source: "https://github.com/mlc-ai/mlc-llm/blob/8978ea9aec626d64096aaa92fbc89bda2e3ea802/python/mlc_llm/support/constants.py#L26-L46"),
        ]),
        Definition(id: "tabby", name: "Tabby", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".tabby/models", .models, source: "https://github.com/TabbyML/tabby/blob/21b29048d7bcf6b94f9f482f2d0fd05efadfd19f/crates/tabby-common/src/path.rs#L44-L50"),
        ]),
        Definition(id: "instructlab", name: "InstructLab", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/instructlab/models", .models, source: "https://github.com/instructlab/instructlab/blob/253a7a46e3f14fd7e85fa8a4b2e26a6b86e0b220/src/instructlab/defaults.py#L177-L178"),
        ]),
        Definition(id: "ramalama", name: "RamaLama", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".local/share/ramalama", .models, source: "https://github.com/containers/ramalama/blob/6fb09d5567247fa4988f18340e23038629270aac/ramalama/config.py#L109-L114"),
        ]),
        Definition(id: "vosk", name: "Vosk", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".cache/vosk", .models, source: "https://github.com/alphacep/vosk-api/blob/05adbfcc0df27a1535913c6accd4b7fc60ffd59d/python/vosk/__init__.py#L19-L20"),
        ]),
        Definition(id: "argostranslate", name: "Argos Translate", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".local/share/argos-translate/packages", .models, source: "https://github.com/argosopentech/argos-translate/blob/17ed1a9b055c5ba1b51d76b683bbb0c64e2a4a88/argostranslate/settings.py#L137-L140"),
            Folder(".local/cache/argos-translate/downloads", .downloads, source: "https://github.com/argosopentech/argos-translate/blob/17ed1a9b055c5ba1b51d76b683bbb0c64e2a4a88/argostranslate/settings.py#L61-L69"),
        ]),
        Definition(id: "iopath", name: "iopath", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".torch/iopath_cache", .models, source: "https://github.com/facebookresearch/iopath/blob/44f9a451ac092a2b14395e6264b80f0aedfcec1b/iopath/common/file_io.py#L39-L53"),
        ]),
        Definition(id: "paddlex", name: "PaddleX", systemImage: "brain", appBundleIdentifiers: [], folders: [
            Folder(".paddlex/official_models", .models, source: "https://github.com/PaddlePaddle/PaddleX/blob/ffb64904d23708863ff5b8da312a5cbd52a7f462/paddlex/inference/utils/official_models.py#L880"),
        ]),
        // Chromium's docs/user_data_dir.md names each Chrome channel's and Chromium's folder, brave-core's
        // `build/config.gni` and `app/theme/*/BRANDING` each Brave build's folder and identifier, and Opera's desktop
        // blog Opera's (blogs.opera.com/desktop/2023/08). Their disk caches are in `Library/Caches`, which Space
        // empties.
        Definition(
            id: "chrome", name: "Google Chrome", systemImage: "globe", appBundleIdentifiers: chromeIdentifiers,
            folders: ["Chrome", "Chrome Beta", "Chrome Dev", "Chrome Canary"].flatMap {
                chromiumFolders(in: "Library/Application Support/Google/\($0)")
            }
        ),
        // Google's updater, which keeps Chrome and Google's other apps up to date, keeps the last update it downloaded
        // for each app, and only that one (Chromium's `components/update_client/crx_cache.h`), in `crx_cache` inside
        // its own folder, `Application Support/<company>/<product>` (`chrome/updater/util/mac_path_util.mm`).
        Definition(
            id: "googleupdater", name: "Google Updater", systemImage: "shippingbox",
            appBundleIdentifiers: ["com.google.GoogleUpdater"],
            folders: [
                Folder("Library/Application Support/Google/GoogleUpdater/crx_cache", .downloads, source: "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/chrome/updater/util/util.cc#L112-L115"),
            ]
        ),
        Definition(
            id: "chromium", name: "Chromium", systemImage: "globe", appBundleIdentifiers: ["org.chromium.Chromium"],
            folders: chromiumFolders(in: "Library/Application Support/Chromium")
        ),
        Definition(
            id: "brave", name: "Brave", systemImage: "globe",
            appBundleIdentifiers: ["com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.dev",
                                   "com.brave.Browser.nightly"],
            folders: ["Brave-Browser", "Brave-Browser-Beta", "Brave-Browser-Dev", "Brave-Browser-Nightly"].flatMap {
                chromiumFolders(in: "Library/Application Support/BraveSoftware/\($0)")
            }
        ),
        Definition(
            id: "braveorigin", name: "Brave Origin", systemImage: "globe",
            appBundleIdentifiers: ["com.brave.Browser.origin", "com.brave.Browser.origin.beta",
                                   "com.brave.Browser.origin.nightly"],
            folders: ["Brave-Origin", "Brave-Origin-Beta", "Brave-Origin-Nightly"].flatMap {
                chromiumFolders(in: "Library/Application Support/BraveSoftware/\($0)")
            }
        ),
        Definition(
            id: "opera", name: "Opera", systemImage: "globe", appBundleIdentifiers: ["com.operasoftware.Opera"],
            folders: chromiumFolders(in: "Library/Application Support/com.operasoftware.Opera")
        ),
        // Microsoft's native messaging guide names the folder of each Edge channel, and their casks the identifiers.
        // Helium's patches name its folder and identifier (imputnet/helium-chromium at 033c8acf2678).
        Definition(
            id: "edge", name: "Microsoft Edge", systemImage: "globe",
            appBundleIdentifiers: ["com.microsoft.edgemac", "com.microsoft.edgemac.Beta", "com.microsoft.edgemac.Dev",
                                   "com.microsoft.edgemac.Canary"],
            folders: ["Microsoft Edge", "Microsoft Edge Beta", "Microsoft Edge Dev", "Microsoft Edge Canary"].flatMap {
                chromiumFolders(in: "Library/Application Support/\($0)")
            }
        ),
        Definition(
            id: "helium", name: "Helium", systemImage: "globe", appBundleIdentifiers: ["net.imput.helium"],
            folders: chromiumFolders(in: "Library/Application Support/net.imput.helium")
        ),
        // The help pages of Vivaldi and Yandex name their folders, the patches of BrowserOS its own
        // (browseros-ai/BrowserOS at cc21bc6e24ea), and their casks the identifiers.
        Definition(
            id: "vivaldi", name: "Vivaldi", systemImage: "globe",
            appBundleIdentifiers: ["com.vivaldi.Vivaldi", "com.vivaldi.Vivaldi.snapshot"],
            folders: ["Vivaldi", "Vivaldi Snapshot"].flatMap { chromiumFolders(in: "Library/Application Support/\($0)") }
        ),
        Definition(
            id: "yandex", name: "Yandex Browser", systemImage: "globe",
            appBundleIdentifiers: ["ru.yandex.desktop.yandex-browser"],
            folders: chromiumFolders(in: "Library/Application Support/Yandex/YandexBrowser")
        ),
        Definition(
            id: "browseros", name: "BrowserOS", systemImage: "globe", appBundleIdentifiers: ["com.browseros.BrowserOS"],
            folders: chromiumFolders(in: "Library/Application Support/BrowserOS")
        ),
        // Electron names the folder after `name` in package.json, and Vesktop keeps its session in `sessionData` there
        // (Vencord/Vesktop at 55987580de68d2a74a59c3121fc437a5ceccd345); releases before 1.5.0 used `VencordDesktop`.
        Definition(
            id: "vesktop", name: "Vesktop", systemImage: "macwindow",
            appBundleIdentifiers: ["dev.vencord.vesktop", "dev.vencord.desktop"],
            folders: electronCaches(in: "Library/Application Support/vesktop/sessionData")
                + electronCaches(in: "Library/Application Support/VencordDesktop")
        ),
        // T3 Code gives Electron the folder `t3code-v2`, and its first releases had `T3 Code (Alpha)`
        // (`DesktopUserData.ts` of pingdotgg/t3code at 54edf6af83e72fefa86c2977afdd762b9075101c).
        Definition(
            id: "t3code", name: "T3 Code", systemImage: "macwindow", appBundleIdentifiers: ["com.t3tools.t3code"],
            folders: electronCaches(in: "Library/Application Support/t3code-v2")
                + electronCaches(in: "Library/Application Support/T3 Code (Alpha)")
        ),
        // chrome-devtools-mcp drives Chrome in a user data folder of its own, one per channel, for its server and its
        // command line alike (src/browser.ts at commit 9a47b657d7b17b9bc64508530c93d55e8033e2a6 of
        // github.com/ChromeDevTools/chrome-devtools-mcp), so it waits for Chrome to quit.
        Definition(
            id: "chrome-devtools-mcp", name: "Chrome DevTools MCP", systemImage: "globe",
            appBundleIdentifiers: chromeIdentifiers,
            folders: ["chrome-devtools-mcp", "chrome-devtools-mcp-cli"].flatMap { tool in
                ["", "-canary", "-beta", "-dev"].flatMap { channel in
                    let userData = ".cache/\(tool)/chrome-profile\(channel)"
                    return chromiumFolders(in: userData) + chromiumCachesInTheProfile(in: userData)
                }
            }
        ),
        // Playwright MCP keeps a browser profile for each channel and project folder, Chrome by default, and kept them
        // among the browsers before microsoft/playwright 2fc9d1c3 (`tools/mcp/browserFactory.ts` at 1ae6ed1b).
        Definition(
            id: "playwright-mcp", name: "Playwright MCP", systemImage: "globe",
            appBundleIdentifiers: chromeIdentifiers + ["com.google.chrome.for.testing"],
            folders: ["ms-playwright-mcp", "ms-playwright"].flatMap { folder in
                let profiles = "Library/Caches/\(folder)/mcp-chrome-*"
                return chromiumFolders(in: profiles) + chromiumCachesInTheProfile(in: profiles)
            }
        ),
    ]

    private static let chromeIdentifiers = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
    ]

    /// Each browser Playwright installed, in the folder its releases name for one: a browser it listed, with `_` for
    /// `-`, then `-` and the revision. What else it keeps there, its profiles among them, is no browser.
    private static let playwrightBrowsers = [
        "android", "chromium", "chromium_headless_shell", "chromium_tip_of_tree", "chromium_tip_of_tree_headless_shell",
        "chromium_with_symbols", "ffmpeg", "firefox", "firefox_beta", "webkit", "webkit_technology_preview", "winldd",
    ].map { browser in
        Folder(
            "Library/Caches/ms-playwright/\(browser)-*/", .environments,
            source: "https://github.com/microsoft/playwright/blob/be480cb5adbb37990e8c7042025ae2dedfdc330a/packages/playwright-core/src/server/registry/index.ts#L419-L483"
        )
    }

    /// The identifiers of apps built on IntelliJ, each also as its early access build, whose identifier IntelliJ's
    /// build ends in `-EAP` (`platform/build-scripts/resources/mac/Contents/Info.plist`).
    private static func withEarlyAccess(_ identifiers: [String]) -> [String] {
        identifiers + identifiers.map { $0 + "-EAP" }
    }

    /// Chromium's WebGPU cache before it was renamed `DawnWebGPUCache`; nothing removes the old folder.
    private static let formerWebGPUCache =
        "https://github.com/chromium/chromium/blob/68b0fb2a9324b16f8d9c7fc91ef27fde78437821/gpu/ipc/common/gpu_disk_cache_type.cc#L42"

    /// The caches and models Chromium keeps in a browser's user data folder, beside its profiles and in each of them,
    /// named where Chromium names them. What a profile holds for the person, its site data included, is never listed.
    private static func chromiumFolders(in userData: String) -> [Folder] {
        let browser = "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/chrome/browser/"
        let gpu = "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/gpu/ipc/common/gpu_disk_cache_type.cc#L43-L50"
        return ["ShaderCache", "GrShaderCache", "GraphiteDawnCache", "GPUPersistentCache"].map {
            Folder("\(userData)/\($0)", .cache, source: browser + "chrome_content_browser_client.cc#L5199-L5224")
        } + [
            Folder(
                "\(userData)/component_crx_cache", .downloads,
                source: browser + "component_updater/chrome_component_updater_configurator.cc#L135-L140"
            ),
            Folder(
                "\(userData)/extensions_crx_cache", .downloads,
                source: browser + "extensions/updater/chrome_update_client_config.cc#L192-L197"
            ),
        ] + ["GPUCache", "DawnWebGPUCache", "DawnGraphiteCache"].map {
            Folder("\(userData)/*/\($0)", .cache, source: gpu)
        } + [Folder("\(userData)/*/DawnCache", .cache, source: formerWebGPUCache)] + chromiumModels(in: userData)
    }

    /// The HTTP and code caches of the default profile of a user data folder outside Application Support, where
    /// Chrome keeps them in the profile itself (`GetUserCacheDirectory` in `chrome/common/chrome_paths_mac.mm`).
    private static func chromiumCachesInTheProfile(in userData: String) -> [Folder] {
        let chromium = "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/"
        return [
            Folder(
                "\(userData)/Default/Cache", .cache,
                source: chromium + "chrome/browser/net/profile_network_context_service.cc#L1382-L1399"
            ),
            Folder(
                "\(userData)/Default/Code Cache", .cache,
                source: chromium + "content/browser/storage_partition_impl.cc#L1587-L1589"
            ),
        ]
    }

    /// The on-device models the component updater installs again when a feature asks for one, and the models the
    /// optimization guide downloads. Components go in the user data folder:
    /// `chrome_main_delegate.cc` registers the component updater's folder under `DIR_USER_DATA`.
    private static func chromiumModels(in userData: String) -> [Folder] {
        let installer = "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/chrome/browser/component_updater/"
            + "optimization_guide_on_device_model_installer.cc"
        let store = "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/chrome/browser/optimization_guide/model_execution/"
            + "optimization_guide_global_state.cc#L101-L107"
        return [
            Folder("\(userData)/OptGuideOnDeviceModel", .models, source: installer + "#L73-L76"),
            Folder("\(userData)/OptGuideManifestModel", .models, source: installer + "#L84-L85"),
            Folder("\(userData)/optimization_guide_model_store", .models, source: store),
        ]
    }

    @concurrent
    public static func scan(
        in environment: SearchEnvironment = .current, exclusions: Exclusions = .none
    ) async -> [DeveloperEnvironment] {
        let apps = await AppCatalog.installedApps(in: await AppCatalog.directories(in: environment))
        return await scan(
            table(for: apps, home: environment.homeDirectory), homeDirectory: environment.homeDirectory,
            userCacheDirectory: environment.userCacheDirectory,
            userTemporaryDirectory: environment.userTemporaryDirectory, rootDirectory: environment.rootDirectory,
            exclusions: exclusions
        )
    }

    /// Each tool of the table that keeps model weights or datasets, with only their folders.
    private static let modelDefinitions = definitions.compactMap { definition -> Definition? in
        let folders = definition.folders.filter { $0.kind == .models }
        guard !folders.isEmpty else { return nil }
        return Definition(
            id: definition.id, name: definition.name, systemImage: definition.systemImage,
            appBundleIdentifiers: definition.appBundleIdentifiers, folders: folders,
            appIdentifierPrefixes: definition.appIdentifierPrefixes, programs: definition.programs
        )
    }

    /// Whether `models` finds any, without measuring them, or nil when the disk did not say within `budget`: some tools
    /// let the person keep them on another one.
    public static func listsModels(
        in environment: SearchEnvironment = .current, exclusions: Exclusions = .none, within budget: TimeInterval = 1
    ) async -> Bool? {
        await SlowRead.answer(within: budget) { _ in
            let settings = ToolSettings(home: environment.homeDirectory, root: environment.rootDirectory)
            return modelDefinitions.flatMap(\.folders).contains { folder in
                guard let root = folder.root(in: environment) else { return false }
                let moved = folder.movedBy.map { move in
                    move.named(preference: xcodePreference, settings: settings).flatMap(move.places)
                } ?? []
                return !rows(
                    of: folder, at: PathPattern.expand(folder.path, home: root, from: .peel) + moved, root: root,
                    home: environment.homeDirectory, exclusions: exclusions, openFiles: { OpenFiles() }
                ).found.isEmpty
            }
        }
    }

    /// The model weights and datasets the table names, found and measured as the Developer page finds them.
    @concurrent
    public static func models(
        in environment: SearchEnvironment = .current, exclusions: Exclusions = .none
    ) async -> [DeveloperEnvironment.Location] {
        await scan(
            modelDefinitions, homeDirectory: environment.homeDirectory,
            userCacheDirectory: environment.userCacheDirectory,
            userTemporaryDirectory: environment.userTemporaryDirectory, rootDirectory: environment.rootDirectory,
            exclusions: exclusions
        ).flatMap(\.locations)
    }

    /// One definition for each installed Electron app whose session data folder, `Application Support/<its name>` as
    /// Electron's `docs/api/app.md` puts it, holds the `Local State` Electron writes there. It lists only what Electron
    /// and Chromium name as caches, and VS Code's own for an editor built on VS Code, and an app a definition of the
    /// table already covers is left to that definition.
    static func electronDefinitions(for apps: [InstalledApp], home: URL) -> [Definition] {
        electronRule(for: apps, home: home).made
    }

    /// The table, where a tool the table names an Electron app for lists that app's caches too, then a tool for each
    /// other Electron app (`electronDefinitions`).
    static func table(for apps: [InstalledApp], home: URL) -> [Definition] {
        let rule = electronRule(for: apps, home: home)
        return definitions.map { definition in
            guard let more = rule.adding[definition.id] else { return definition }
            var extended = definition
            extended.folders += more
            return extended
        } + rule.made
    }

    private static func electronRule(
        for apps: [InstalledApp], home: URL
    ) -> (made: [Definition], adding: [String: [Folder]]) {
        let covered = Set(definitions.flatMap(\.folders).compactMap { folder -> String? in
            let names = PathComponents.of(folder.path)
            guard names.count > 2, names[0] == "Library", names[1] == "Application Support" else { return nil }
            return names[2].lowercased()
        })
        let named = Dictionary(
            definitions.flatMap { tool in tool.appBundleIdentifiers.map { ($0.lowercased(), tool.id) } },
            uniquingKeysWith: { first, _ in first }
        )
        let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }
        // One tool for each folder of data, which waits for every copy of an app and every app keeping its data there.
        var made: [(folder: String, definition: Definition)] = []
        var adding: [String: [Folder]] = [:]
        for app in apps {
            guard let identifier = app.bundleIdentifier, let bundleName = app.bundleName,
                  !covered.contains(bundleName.lowercased()),
                  exists(app.url.appending(path: "Contents/Frameworks/Electron Framework.framework"))
            else { continue }
            let namer = named[identifier.lowercased()]
            let editor = vsCodeProductName(of: app)
            var names: [String] = []
            for name in editor.map({ [$0] }) ?? [electronName(of: app), bundleName].compactMap(\.self)
            where !name.isEmpty && !name.contains("/") && name != "." && name != ".." && !names.contains(name) {
                names.append(name)
            }
            guard !names.isEmpty, !names.contains(where: { covered.contains($0.lowercased()) }) else { continue }
            // A sandboxed app has its Application Support in its container.
            let places = names.flatMap { name in
                ["Library/Application Support/\(name)"] + (Identifier.isValid(identifier)
                    ? ["Library/Containers/\(identifier)/Data/Library/Application Support/\(name)"] : [])
            }
            guard let place = places.first(where: { exists(home.appending(path: "\($0)/Local State")) }) else {
                continue
            }
            if namer == nil, let index = made.firstIndex(where: { $0.folder == place.lowercased() }) {
                let shared = made[index].definition
                guard !shared.appBundleIdentifiers.contains(identifier) else { continue }
                made[index].definition = Definition(
                    id: shared.id, name: shared.name, systemImage: shared.systemImage,
                    appBundleIdentifiers: shared.appBundleIdentifiers + [identifier], folders: shared.folders
                )
                continue
            }
            let data = PathComponents.of(place).map(PathPattern.literal).joined(separator: "/")
            let folders = electronCaches(in: data) + (editor == nil ? [] : vsCodesOwnFolders(in: data))
            // A tool the table names keeps the app's Electron caches in its own row, so it shows once.
            if let namer {
                let listed = Set((adding[namer] ?? []).map(\.path))
                adding[namer, default: []] += folders.filter { !listed.contains($0.path) }
                continue
            }
            made.append((place.lowercased(), Definition(
                id: "electron.\(identifier)", name: app.name, systemImage: "macwindow",
                appBundleIdentifiers: [identifier], folders: folders
            )))
        }
        return (made.map(\.definition), adding)
    }

    /// The caches Electron and Chromium name in an Electron app's session data folder `data`.
    private static func electronCaches(in data: String) -> [Folder] {
        let electron = "https://github.com/electron/electron/blob/df79406cecfd393f38d5a18b83379d4ba85cc29b/shell/browser/"
        let chromium = "https://github.com/chromium/chromium/blob/54cc36437b23cee8aaffa1289c8bc31bf2f520b9/"
        let codeCache = chromium + "content/browser/storage_partition_impl.cc#L1587-L1595"
        // Each persistent session an app opens keeps the same caches in a folder of its own.
        let partitions = "\(data)/Partitions/*"
        let partition = electron + "electron_browser_context.cc#L384-L390"
        return [
            Folder("\(data)/Cache", .cache, source: electron + "net/network_context_service.cc#L94-L95"),
            Folder("\(data)/Code Cache", .cache, source: codeCache),
            Folder("\(partitions)/Cache", .cache, source: partition),
            Folder("\(partitions)/Code Cache", .cache, source: partition),
        ] + ["GPUCache", "DawnWebGPUCache", "DawnGraphiteCache"].flatMap { cache in
            [
                Folder("\(data)/\(cache)", .cache, source: chromium + "gpu/ipc/common/gpu_disk_cache_type.cc#L43-L50"),
                Folder("\(partitions)/\(cache)", .cache, source: partition),
            ]
        } + [
            Folder("\(data)/DawnCache", .cache, source: formerWebGPUCache),
            Folder("\(partitions)/DawnCache", .cache, source: formerWebGPUCache),
        ] + ["ShaderCache", "GrShaderCache", "GraphiteDawnCache", "GPUPersistentCache"].map {
            Folder("\(data)/\($0)", .cache, source: electron + "electron_browser_client.cc#L1206-L1222")
        }
    }

    /// The name Electron gives the app and its data folder: `productName`, else `name`, in the `package.json` of its
    /// `app.asar`, else of its `app` folder (`shell/browser/app_package.cc`).
    private static func electronName(of app: InstalledApp) -> String? {
        let resources = app.url.appending(path: "Contents/Resources", directoryHint: .isDirectory)
        let package = ElectronArchive.file(named: "package.json", inArchiveAt: resources.appending(path: "app.asar"))
            ?? BoundedRead.data(at: resources.appending(path: "app/package.json"), maximum: 1 << 20)
        guard let package, let manifest = (try? JSONSerialization.jsonObject(with: package)) as? [String: Any],
              let name = manifest["productName"] as? String ?? manifest["name"] as? String
        else { return nil }
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `nameShort` in the app's `product.json`, the name VS Code keeps its data under.
    private static func vsCodeProductName(of app: InstalledApp) -> String? {
        guard let product = ProductFolders.vsCodeProduct(of: app.url), product["dataFolderName"] is String else {
            return nil
        }
        return product["nameShort"] as? String
    }

    /// Also the state of workspaces that are gone.
    private static func vsCodesOwnFolders(in data: String) -> [Folder] {
        let vsCode = "https://github.com/microsoft/vscode/blob/0817aaa824590067854c361e77eb973a08b3cf48/src/"
        return [
            Folder("\(data)/CachedData", .cache, source: vsCode + "mainImpl.ts#L649-L668"),
            Folder("\(data)/logs", .logs, source: vsCode + "vs/platform/environment/common/environmentService.ts#L73-L79"),
            Folder(
                "\(data)/CachedExtensionVSIXs", .downloads,
                source: vsCode + "vs/platform/environment/common/environmentService.ts#L127"
            ),
            Folder(
                "\(data)/CachedProfilesData", .cache,
                source: vsCode + "vs/platform/userDataProfile/common/userDataProfile.ts#L274"
            ),
            Folder(
                "\(data)/CachedConfigurations", .cache,
                source: vsCode + "vs/workbench/services/configuration/common/configurationCache.ts#L66"
            ),
            Folder(
                "\(data)/User/workspaceStorage", .projectState,
                source: vsCode + "vs/platform/storage/electron-main/storageMain.ts#L469-L482",
                rowsDepth: 1, rowsAreProjectState: true
            ),
        ]
    }

    static func scan(
        _ definitions: [Definition],
        homeDirectory: URL,
        userCacheDirectory: URL? = nil,
        userTemporaryDirectory: URL? = nil,
        rootDirectory: URL = URL(filePath: "/", directoryHint: .isDirectory),
        exclusions: Exclusions = .none,
        measure: @escaping LeftoverScanner.Measure = LeftoverScanner.walk,
        preference: @escaping @Sendable (String) -> String? = Self.xcodePreference,
        openFiles: OpenFiles = OpenFiles()
    ) async -> [DeveloperEnvironment] {
        let settings = ToolSettings(home: homeDirectory, root: rootDirectory)
        let listening = definitions.contains { $0.folders.contains(where: \.namesItsPort) }
            ? ListeningPorts.ofThisAccount() : []
        let search = SearchEnvironment(
            homeDirectory: homeDirectory, rootDirectory: rootDirectory, userCacheDirectory: userCacheDirectory,
            userTemporaryDirectory: userTemporaryDirectory
        )
        let commandFolders = search.commandFolders
        let keepers = SyncedFolders()
        // Four tools at a time: measured all at once, their big folders would share the disk and each run out of
        // the time `FileSize` gives a walk, where alone they would finish.
        return await definitions.concurrentMap(width: 4) { definition in
            var found = await environment(
                for: definition, in: search, exclusions: exclusions, measure: measure, preference: preference,
                settings: settings, openFiles: openFiles, listening: listening, keepers: keepers
            )
            if let commands = definition.modelCommands,
               found?.locations.contains(where: { $0.kind == .models }) == true,
               isInstalled(commands.program, in: commandFolders) {
                found?.modelCommands = commands.lines
            }
            if let commands = definition.cacheCommands, found != nil,
               isInstalled(commands.program, in: commandFolders) {
                found?.cacheCommands = commands.lines
            }
            return found
        }
        .compactMap(\.self)
        .sorted { $0.total != $1.total ? $0.total > $1.total : $0.name < $1.name }
    }

    /// Whether `program` is in one of `folders` as a file that runs, a link followed to it.
    static func isInstalled(_ program: String, in folders: [URL]) -> Bool {
        folders.contains { folder in
            let path = folder.appending(path: program).path(percentEncoded: false)
            var info = stat()
            return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG && access(path, X_OK) == 0
        }
    }

    /// Among folders named `<kind>.<port>.<number>`, the newest of each kind on a port in `listening`.
    static func runningServersFolders(_ urls: [URL], listening: Set<Int>) -> Set<String> {
        var newest: [String: (url: URL, made: Date)] = [:]
        for url in urls {
            let parts = url.lastPathComponent.split(separator: ".")
            guard parts.count >= 3, let port = Int(parts[1]), listening.contains(port) else { continue }
            let key = "\(parts[0]).\(port)"
            let made = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if made >= newest[key]?.made ?? .distantPast {
                newest[key] = (url, made)
            }
        }
        return Set(newest.values.map { PathPattern.comparablePath(of: $0.url) })
    }

    private typealias Row = (url: URL, folder: Folder, project: String?, root: URL?)

    /// Nothing is measured. `openFiles` is asked only about what is in the temporary folder.
    private static func rows(
        of folder: Folder, at places: [URL], root: URL, home: URL, exclusions: Exclusions,
        openFiles: () -> OpenFiles
    ) -> (found: [Row], linked: [URL]) {
        let all = places.filter { folder.takes($0) && !exclusions.excludes($0) }
        // Kept elsewhere: `~/.cache` linked to the home would make the person's `~/gh` GitHub CLI's cache.
        let rows = all.filter { !$0.isBehindALink(in: root) }.flatMap { place in
            if !folder.launchers.isEmpty { return folder.olderVersions(in: place, home: home) }
            return folder.runsTheFirst == nil ? folder.rows(in: place) : folder.buildsBesideTheOneItRuns(in: place)
        }
        let found = rows.compactMap { url -> Row? in
            guard !exclusions.excludes(url), !exclusions.holds(url) else { return nil }
            let project = folder.rowsAreProjectState ? Self.goneProject(at: url) : nil
            guard !folder.rowsAreProjectState || project != nil else { return nil }
            // Work kept nowhere else, such as the state Deno's scripts keep in `location_data`, would be lost.
            guard ProtectedData.holdsWorkKeptInACache(url.path(percentEncoded: false)) != .found else { return nil }
            // People move a big cache to another disk with a link, and moving the link frees nothing.
            guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else { return nil }
            guard folder.base != .userTemporary || openFiles().holders(of: url).isEmpty else { return nil }
            return (url, folder, project, root)
        }
        return (found, all.filter { $0.isBehindALink(in: root) })
    }

    private static func unanswered(_ place: URL, of folder: Folder) -> DeveloperEnvironment.Location {
        DeveloperEnvironment.Location(
            url: place, kind: folder.kind, size: nil, source: folder.source, heldBack: .diskDidNotAnswer
        )
    }

    private static func location(
        of row: Row, holding contents: FolderContents?, isServing: Bool, openFiles: OpenFiles, keepers: SyncedFolders
    ) -> DeveloperEnvironment.Location {
        let (url, folder) = (row.url, row.folder)
        let stays = ParentAccess(url.deletingLastPathComponent()).whyItStays(url)
        let keeper = stays == nil ? keepers.keeper(of: url) : nil
        let derived = folder.rowsAreDerivedData ? derivedDataRow(at: url) : nil
        let isTheTools = derived?.isXcodes ?? folder.isTheTools(at: url)
        let holdsAnotherRepository = folder.clonedFrom != nil && !isTheTools && contents?.holdsRepository == true
        let heldBack: HoldBack? = if let stays {
            stays
        } else if keeper != nil {
            .inTheCloud
        } else if let secret = contents.flatMap(HoldBack.secret(in:)) {
            secret
        } else if holdsAnotherRepository {
            .holdsRepository
        } else if let setAside = folder.changesSetAside(at: url) {
            setAside
        } else if isServing {
            .serverStillListens
        } else if folder.isLoadedByZsh, openFiles.runsAProgram(named: "zsh") {
            .loadedByAnOpenShell
        } else if !openFiles.holders(of: url).isEmpty {
            .openInAProgram
        } else if folder.holdsBackRecentWrites, HoldBack.wasWrittenRecently(url, contents: contents) {
            .writtenRecently
        } else {
            nil
        }
        return DeveloperEnvironment.Location(
            url: url,
            kind: folder.kind(at: url),
            size: contents.flatMap { $0.couldNotBeRead ? nil : $0.size },
            source: folder.source,
            couldNotBeRead: contents?.couldNotBeRead == true,
            closedByPermissions: contents?.closedByPermissions == true,
            archive: folder.kind == .archives ? archive(at: url) : nil,
            workspace: derived?.workspace,
            project: row.project,
            isTheTools: isTheTools,
            lastWritten: contents.flatMap { $0.couldNotBeRead ? nil : $0.newestChange },
            heldBack: heldBack,
            syncedBy: keeper,
            isAFile: !url.isRealFolder,
            foundBelow: row.root.flatMap { root in
                let path = PathPattern.comparablePath(of: url)
                return PathComponents.isPath(path, inside: PathPattern.comparablePath(of: root)) ? root : nil
            }
        )
    }

    private static func read(
        _ definition: Definition, in search: SearchEnvironment, exclusions: Exclusions,
        preference: (String) -> String?, settings: ToolSettings, openFiles: OpenFiles
    ) async -> (found: [Row], linked: [URL], silent: [(url: URL, folder: Folder)]) {
        let folders = definition.folders.compactMap { folder in folder.root(in: search).map { (folder, $0) } }
        let home = search.homeDirectory
        let question = "\(definition.id) in \(home.path(percentEncoded: false))"
        var (found, linked, silent) = ([Row](), [URL](), [(url: URL, folder: Folder)]())
        let atHome = await SlowRead.answer(about: question) {
            folders.map { folder, root -> (link: URL?, rows: (found: [Row], linked: [URL])) in
                let place = folder.placeByName(in: root)
                if place.isBehindALink(in: root) {
                    return (TrashService.firstLinkOnTheWay(place, below: root) ?? place, ([], []))
                }
                return (nil, rows(
                    of: folder, at: PathPattern.expand(folder.path, home: root, from: .peel), root: root, home: home,
                    exclusions: exclusions, openFiles: { openFiles }
                ))
            }
        }
        guard let atHome else {
            let named = folders.map { (url: $0.placeByName(in: $1), folder: $0, root: $1) }
            let there = await SlowRead.answer(about: "\(question), by name") {
                named.filter { TrashService.hasALinkOnTheWay($0.url, below: $0.root) || $0.url.isThere }
            } ?? named
            return ([], [], there.map { ($0.url, $0.folder) })
        }
        for ((folder, root), answer) in zip(folders, atHome) {
            found += answer.rows.found
            linked += answer.rows.linked
            guard let link = answer.link else { continue }
            linked += await SlowRead.answer(about: PathPattern.comparablePath(of: link)) {
                PathPattern.expand(folder.path, home: root, from: .peel).filter(folder.takes)
            } ?? [folder.placeByName(in: root)]
        }
        for (folder, root) in folders {
            guard let move = folder.movedBy else { continue }
            for named in move.named(preference: preference, settings: settings) {
                let rows = await SlowRead.answer(about: PathPattern.comparablePath(of: named)) {
                    rows(
                        of: folder, at: move.places(in: named), root: root, home: home, exclusions: exclusions,
                        openFiles: { openFiles }
                    )
                }
                found += rows?.found ?? []
                linked += rows?.linked ?? []
                if rows == nil { silent.append((move.placeByName(in: named), folder)) }
            }
        }
        var seen: Set<String> = []
        let isNew = { (url: URL) in
            !exclusions.excludesByName(url) && seen.insert(url.path(percentEncoded: false)).inserted
        }
        return (
            found.filter { seen.insert(PathPattern.comparablePath(of: $0.url)).inserted }, linked.filter(isNew),
            silent.filter { isNew($0.url) }
        )
    }

    /// Which of `paths` sit inside another of them. A tool can list thousands, so each is looked for among the folders
    /// around it and never compared with every other.
    static func insideAnother(of paths: [String]) -> Set<String> {
        let paths = Set(paths)
        return paths.filter { PathComponents.andTheFoldersAround($0).dropFirst().contains(where: paths.contains) }
    }

    private static func environment(
        for definition: Definition, in search: SearchEnvironment, exclusions: Exclusions,
        measure: @escaping LeftoverScanner.Measure, preference: @escaping @Sendable (String) -> String?,
        settings: ToolSettings, openFiles: OpenFiles, listening: Set<Int>, keepers: SyncedFolders
    ) async -> DeveloperEnvironment? {
        let (found, linked, silent) = await read(
            definition, in: search, exclusions: exclusions, preference: preference, settings: settings,
            openFiles: openFiles
        )
        // A pattern can reach inside a folder another pattern lists, as `*/GPUCache` reaches
        // `GPUPersistentCache/GPUCache`, and that folder goes with the one around it.
        let inside = insideAnother(of: found.map { PathPattern.comparablePath(of: $0.url) })
        let serving = runningServersFolders(found.filter(\.folder.namesItsPort).map(\.url), listening: listening)
        var locations: [DeveloperEnvironment.Location] = []
        for row in found {
            guard !Task.isCancelled else { return nil }
            let path = PathPattern.comparablePath(of: row.url)
            guard !inside.contains(path) else { continue }
            // Awaited, never blocked on: a blocked wait would hold one of the few threads that every scan in the
            // app shares.
            let contents = await measure(row.url)
            let isServing = serving.contains(path)
            locations.append(await SlowRead.answer(about: path) {
                location(of: row, holding: contents, isServing: isServing, openFiles: openFiles, keepers: keepers)
            } ?? unanswered(row.url, of: row.folder))
        }
        locations += silent.map { unanswered($0.url, of: $0.folder) }
        guard !Task.isCancelled else { return nil }
        guard !locations.isEmpty || !linked.isEmpty else { return nil }
        var versionFolders: [URL] = []
        for path in definition.versionFolders {
            let folder = search.homeDirectory.appending(path: path, directoryHint: .isDirectory)
            let located = await SlowRead.answer(about: PathPattern.comparablePath(of: folder)) {
                PathPattern.canonicalWithoutOpening(folder)
            }
            versionFolders += [folder, located].compactMap(\.self)
        }
        return DeveloperEnvironment(
            id: definition.id,
            name: definition.name,
            systemImage: definition.systemImage,
            appBundleIdentifiers: definition.appBundleIdentifiers,
            locations: locations.sorted { SizeTotal([$0.size]) > SizeTotal([$1.size]) },
            appIdentifierPrefixes: definition.appIdentifierPrefixes,
            programs: definition.programs,
            versionFolders: versionFolders,
            keptElsewhere: linked.sorted { $0.path(percentEncoded: false) < $1.path(percentEncoded: false) }
        )
    }
}

extension DeveloperEnvironment {
    /// What a search looks in: the tool's name and the last two names in the path of each folder it keeps.
    public var searchKey: String {
        ([name] + locations.flatMap { $0.url.pathComponents.suffix(2) }).joined(separator: "\n")
    }
}
