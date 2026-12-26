import AppKit
public import Foundation
internal import PeelPrivileged

/// Plans the emptying of one of Space's folders. The folder itself is never removed (the guard refuses it, and
/// macOS expects to find it), so its children are listed instead, and inside a vendor's folder that holds a tool's
/// own, the vendor's other children. Each passes through the same guard and exclusions as anything else, and one
/// named for an open app is left where it is, since the app may still be writing to it.
public enum SpaceRemoval {
    public struct Plan: Sendable {
        /// Folders and files that will be moved to the Trash.
        public let removable: [URL]
        /// Those left alone because an app that uses them is open, each with the names of those apps.
        public let inUse: [(url: URL, names: [String])]
        /// Folders left to Developer, each a tool's own folder with something inside that Developer lists.
        public let leftToDeveloper: [URL]
        /// The size of each removable item, which is what emptying frees. One whose size is not known is missing
        /// here but stays in `removable`.
        public let sizes: [URL: Int64]
        /// The size of each folder left to Developer (`sizesLeftToDeveloper(in:)`), nil until they are measured, apart
        /// from the plan, so a page lists what it can move without waiting for them.
        public var developerSizes: [URL: Int64]?
        /// Why a removable item is left for the person to choose, from what measuring it saw or a program holding it
        /// open. One missing here holds nothing that keeps it from being selected.
        public var heldBack: [URL: HoldBack] = [:]
        /// The removable items something wrote to in the last 15 minutes, whatever reason `heldBack` gives.
        var writtenRecently: Set<URL> = []
        /// The removable items only an administrator can move, which go through the helper.
        public var needsTheHelper: Set<URL> = []
        /// What the guard never moves from here, each with its reason, so the page can say why the area holds more
        /// than it offers. What the person excluded is left out, as it is everywhere.
        public var refused: [URL: GuardRefusal] = [:]
        /// The folders Peel couldn't look into, so the area may hold more than the plan offers.
        public var unreadable: [URL] = []
        public var needsFullDiskAccess = false

        /// What the page lists, in its order: unknown sizes first, then the largest.
        public var rows: [URL] {
            removable.sorted { SizeTotal([sizes[$1]]) < SizeTotal([sizes[$0]]) }
        }

        /// The open apps whose folders are left alone, each named once and sorted, by the names the user knows, not
        /// the folder names. One app can write to several folders, by its name and by its identifier.
        public var appsToQuit: [String] {
            Set(inUse.flatMap(\.names)).sorted()
        }

        /// What Peel recommends of this plan, which Select Recommended selects: every item it could measure that
        /// nothing holds back.
        public var suggested: Set<URL> {
            Set(sizes.keys).subtracting(heldBack.keys)
        }

        /// One the helper would refuse anyway is left alone rather than locked.
        public func isLocked(_ url: URL, canUseHelper: Bool) -> Bool {
            needsTheHelper.contains(url) && heldBack[url]?.cannotBeMoved != true && !canUseHelper
        }

        /// What stays selected in the area as the helper comes or goes, or as this plan takes the place of `earlier`
        /// (`SelectableRows.keeping(_:after:)`). Nothing is selected for the person.
        public func selection(
            keeping selected: Set<URL>, after earlier: Plan? = nil, canUseHelper: Bool
        ) -> Set<URL> {
            let rows = selectableRows(canUseHelper: canUseHelper)
            return rows.keeping(selected, after: earlier?.selectableRows(canUseHelper: canUseHelper) ?? rows)
        }

        /// What the page can move now, which its total says: the rows a checkbox can select, and as unknown each
        /// folder Peel couldn't look into, since it may hold more.
        public func movable(canUseHelper: Bool) -> SizeTotal {
            let rows = selectableRows(canUseHelper: canUseHelper).selectable
            return SizeTotal(rows.map { sizes[$0] } + unreadable.map { _ -> Int64? in nil })
        }

        public func selectableRows(canUseHelper: Bool) -> SelectableRows<URL> {
            let unlocked = removable.filter { !isLocked($0, canUseHelper: canUseHelper) }
            return SelectableRows(
                rows: removable,
                selectable: unlocked.filter { heldBack[$0]?.cannotBeMoved != true },
                recommended: unlocked.filter(suggested.contains)
            )
        }
    }

    /// The plan while the apps in `running` are open, whose names and groups are read here, away from the main actor.
    @concurrent
    public static func plan(
        for item: SpaceItem,
        environment: SearchEnvironment = .current,
        exclusions: Exclusions = .none,
        running: [RunningCopies.Process]
    ) async -> Plan {
        let names = NamesInUse(running)
        return await plan(
            for: item, environment: environment, exclusions: exclusions,
            running: names.apps, macOS: names.macOS, extensions: names.extensions, own: names.own
        )
    }

    @concurrent
    static func plan(
        for item: SpaceItem,
        environment: SearchEnvironment,
        exclusions: Exclusions = .none,
        running: [String: Set<String>] = [:],
        macOS: Set<String> = [],
        extensions: Set<String> = [],
        own: Set<String> = [],
        measure: @escaping LeftoverScanner.Measure = LeftoverScanner.walk,
        openFiles: OpenFiles = OpenFiles()
    ) async -> Plan {
        let children = await children(
            of: item, environment: environment, exclusions: exclusions, running: running, macOS: macOS,
            extensions: extensions, own: own
        )
        let macOSsOwn = MacOSsOwnItems(environment: environment)
        let reach = HelperReach(environment: environment)
        var sizes: [URL: Int64] = [:]
        var heldBack: [URL: HoldBack] = [:]
        var writtenRecently: Set<URL> = []
        var needsTheHelper: Set<URL> = []
        let measured = await children.removable.concurrentMap(width: LeftoverScanner.concurrentMeasurements) { child in
            (child, await measure(child))
        }
        for (child, why) in children.closed {
            heldBack[child] = why
        }
        for (child, contents) in measured {
            sizes[child] = contents.flatMap { $0.couldNotBeRead ? nil : $0.size }
            let parent = ParentAccess(child.deletingLastPathComponent())
            let needsAnAdministrator = parent.requiresPrivileges(toRemove: child)
            if needsAnAdministrator { needsTheHelper.insert(child) }
            let stays = parent.whyNobodyCanMove(child)
                ?? (needsAnAdministrator && reach.isBeyond(child) ? .beyondTheHelper : nil)
            if item.holdsBackRecentWrites, HoldBack.wasWrittenRecently(child, contents: contents) {
                writtenRecently.insert(child)
            }
            let isMacOSs = macOSsOwn.contains(child) || children.keptByMacOS.contains(child)
            let seen = HoldBack.seen(in: contents)
                ?? (children.usedByExtensions.contains(child) ? .usedByAnExtension : nil)
            heldBack[child] = stays ?? item.heldBack ?? (isMacOSs ? .keptByMacOS : seen)
                ?? (DeveloperCaches.isARustHome(child) ? .holdsWhatAToolKeeps : nil)
                ?? (openFiles.holders(of: child).isEmpty ? nil : .openInAProgram)
                ?? (writtenRecently.contains(child) ? .writtenRecently : nil)
        }
        return Plan(
            removable: children.removable + children.closed.map(\.url),
            inUse: children.inUse,
            leftToDeveloper: children.leftToDeveloper,
            sizes: sizes,
            heldBack: heldBack, writtenRecently: writtenRecently, needsTheHelper: needsTheHelper,
            refused: children.refused,
            unreadable: children.unreadable,
            needsFullDiskAccess: FullDiskAccess.wouldOpen(anyOf: children.unreadable)
        )
    }

    @concurrent
    public static func sizesLeftToDeveloper(in plan: Plan) async -> [URL: Int64] {
        await sizes(of: plan.leftToDeveloper)
    }

    private static func sizes(of folders: [URL]) async -> [URL: Int64] {
        let measured = await folders.concurrentMap(width: LeftoverScanner.concurrentMeasurements) { folder in
            (folder, await LeftoverScanner.walk(folder))
        }
        var sizes: [URL: Int64] = [:]
        for (folder, contents) in measured {
            sizes[folder] = contents.flatMap { $0.couldNotBeRead ? nil : $0.size }
        }
        return sizes
    }

    /// What a move of `chosen` takes from `item`, asked just before it moves. What an app opened since `plan` holds
    /// stays, and so does what was written since. What was being written to already goes, as the person chose.
    @concurrent
    public static func moving(
        _ chosen: Set<URL>, of plan: Plan?, in item: SpaceItem, environment: SearchEnvironment = .current,
        exclusions: Exclusions, running: [RunningCopies.Process]
    ) async -> (removable: [URL], failures: [TrashFailure]) {
        let names = NamesInUse(running)
        let now = await movableNow(
            in: item, environment: environment, exclusions: exclusions,
            running: names.apps, macOS: names.macOS, extensions: names.extensions, own: names.own
        )
        let quiet = now.removable.filter { chosen.contains($0) && plan?.writtenRecently.contains($0) != true }
        let written = item.holdsBackRecentWrites ? await writtenRecently(quiet) : []
        return moving(chosen, offeredNow: now, written: written)
    }

    /// What of `item` can move now, measuring nothing, and what an app open now keeps.
    @concurrent
    static func movableNow(
        in item: SpaceItem,
        environment: SearchEnvironment,
        exclusions: Exclusions = .none,
        running: [String: Set<String>] = [:],
        macOS: Set<String> = [],
        extensions: Set<String> = [],
        own: Set<String> = []
    ) async -> (removable: [URL], inUse: [(url: URL, names: [String])]) {
        let children = await children(
            of: item, environment: environment, exclusions: exclusions, running: running, macOS: macOS,
            extensions: extensions, own: own
        )
        // What the plan lists with a reason it can still move for, such as a folder too full for a quick look.
        let listed = children.closed.filter { !$0.why.cannotBeMoved }.map(\.url)
        return (children.removable + listed, children.inUse)
    }

    /// The failures are each chosen folder an app opened since holds, and each one `written` since.
    static func moving(
        _ chosen: Set<URL>,
        offeredNow now: (removable: [URL], inUse: [(url: URL, names: [String])]),
        written: Set<URL>
    ) -> (removable: [URL], failures: [TrashFailure]) {
        let removable = now.removable.filter { chosen.contains($0) && !written.contains($0) }
        let inUse = now.inUse.filter { chosen.contains($0.url) }.map {
            TrashFailure(url: $0.url, reason: .heldOpen(by: $0.names))
        }
        let changed = written.sorted { $0.path() < $1.path() }.map { TrashFailure(url: $0, reason: .changedSinceScan) }
        return (removable, inUse + changed)
    }

    /// Which of `urls` something wrote to in the last 15 minutes, read again now.
    @concurrent
    static func writtenRecently(_ urls: [URL]) async -> Set<URL> {
        // Four at a time, as the other measurements go. One not measured, on a task canceled, goes by its own date.
        let measured = await urls.concurrentMap(width: 4) { url in (url, await FileSize.contents(of: url)) }
        let contents = Dictionary(measured) { first, _ in first }
        return Set(urls.filter { HoldBack.wasWrittenRecently($0, contents: contents[$0] ?? nil) })
    }

    private static func children(
        of item: SpaceItem,
        environment: SearchEnvironment,
        exclusions: Exclusions,
        running: [String: Set<String>],
        macOS: Set<String>,
        extensions: Set<String>,
        own: Set<String>
    ) async -> (
        removable: [URL], inUse: [(url: URL, names: [String])], leftToDeveloper: [URL], refused: [URL: GuardRefusal],
        unreadable: [URL], closed: [(url: URL, why: HoldBack)], keptByMacOS: Set<URL>, usedByExtensions: Set<URL>
    ) {
        // An area only its own app or tool should empty, such as a virtual machine's disks, offers nothing.
        guard item.handling == .trash else { return ([], [], [], [:], [], [], [], []) }
        let removalGuard = RemovalGuard(environment: environment, exclusions: exclusions)
        var removable: [URL] = []
        var inUse: [(url: URL, names: [String])] = []
        var leftToDeveloper: [URL] = []
        var refused: [URL: GuardRefusal] = [:]
        var unreadable: [URL] = []
        var closed: [(url: URL, why: HoldBack)] = []
        var keptByMacOS: Set<URL> = []
        var usedByExtensions: Set<URL> = []
        let macOSsOwn = MacOSsOwnItems(environment: environment)
        let filesOnly = Set(item.onlyFilesIn.map(PathPattern.comparablePath))
        func sort(
            _ folder: URL, leaving owned: [[String]], owner: Set<String>?, isAnExtensions: Bool = false,
            onlyFiles inside: Bool = false
        ) async {
            let children: [URL], silent: Set<String>
            switch ScanReads.listing(of: folder) {
            case .names(let names):
                children = names.map { folder.appending(path: $0) }
                silent = await SlowRead.silentEntries(among: names, in: folder)
            case .holdsTooMany:
                closed.append((folder, .tooManyToList))
                return
            case .missing:
                return
            case .unreadable:
                unreadable.append(folder)
                return
            }
            let holdsReports = filesOnly.contains(PathPattern.comparablePath(of: folder))
            let onlyFiles = inside || holdsReports
            for child in children {
                let name = child.lastPathComponent
                if ProtectedData.isLeftByFinder(name) { continue }
                if item.leavesMacOSsOwn, SpaceInventory.isMacOSsOwn(name) { continue }
                if own.contains(Naming.normalized(name)) { continue }
                if silent.contains(name) {
                    if !exclusions.excludesByName(child) { closed.append((child, .diskDidNotAnswer)) }
                    continue
                }
                // macOS files older reports in a folder of its own there, such as `Retired`, which stays.
                if holdsReports, child.isRealFolder {
                    await sort(child, leaving: [], owner: owner, isAnExtensions: isAnExtensions, onlyFiles: true)
                    continue
                }
                if onlyFiles, child.isRealFolder { continue }
                // macOS starts its own processes again, so none is asked to quit.
                let isMacOSs = macOS.contains(Naming.normalized(name))
                if isMacOSs { keptByMacOS.insert(child) }
                let app = isMacOSs ? nil : owner ?? running[Naming.normalized(name)]
                if isAnExtensions || extensions.contains(Naming.normalized(name)) { usedByExtensions.insert(child) }
                let listed = owned.filter { fnmatch($0[0], name, FNM_CASEFOLD) == 0 }
                if item.keepsItsFolders, child.isRealFolder, !listed.contains(where: { $0.count == 1 }) {
                    await sort(
                        child, leaving: listed.map { Array($0.dropFirst()) }, owner: app,
                        isAnExtensions: isAnExtensions, onlyFiles: true
                    )
                    continue
                }
                if app == nil, !listed.isEmpty, !listed.contains(where: { $0.count == 1 }), child.isRealFolder {
                    await sort(
                        child, leaving: listed.map { Array($0.dropFirst()) }, owner: owner,
                        isAnExtensions: isAnExtensions
                    )
                    continue
                }
                switch removalGuard.refusal(of: child) {
                case .excluded, .exclusionsNotKnown:
                    continue
                // Developer lists the parts of a tool's folder that are only a cache, and never the rest.
                case _? where !listed.isEmpty:
                    leftToDeveloper.append(child)
                    continue
                // A folder that stays itself is one Space empties on its own page, or one macOS expects to find.
                case .staysItself:
                    continue
                // Listed and left alone with its reason, as on every page: it may hold what Peel never moves.
                case .couldNotLookInside:
                    closed.append((child, .couldNotLookInside))
                    continue
                case .tooManyToLookThrough:
                    closed.append((child, .tooManyToLookThrough))
                    continue
                case .diskDidNotAnswer:
                    closed.append((child, .diskDidNotAnswer))
                    continue
                case let refusal?:
                    refused[child] = refusal
                    continue
                case nil:
                    break
                }
                // Quitting its app would not list a tool's own folder here: Developer lists it.
                if let app, !listed.contains(where: { $0.count == 1 }) {
                    inUse.append((child, app.sorted()))
                } else if !listed.isEmpty {
                    leftToDeveloper.append(child)
                } else {
                    removable.append(child)
                }
            }
        }
        let developerFolders = await DeveloperCaches.FoldersLeftToDeveloper.read(
            home: environment.homeDirectory, userCache: environment.userCacheDirectory, root: environment.rootDirectory
        )
        // A place a link leads away from since the scan is read no more than one the scan found so.
        for url in item.urls where !url.isBehindALink(in: environment.homeDirectory) {
            // Everything in an app's container is that app's, whatever its name, and so is an area an open app uses.
            let container = macOSsOwn.container(holding: url).map(Naming.normalized)
            if let container, own.contains(container) { continue }
            let owner = container.flatMap { running[$0] }
                ?? item.usedWhileOpenBy.lazy.compactMap { running[Naming.normalized($0)] }.first
            await sort(
                url, leaving: developerFolders.inside(url), owner: owner,
                isAnExtensions: container.map(extensions.contains) == true
            )
        }
        return (removable, inUse, leftToDeveloper, refused, unreadable, closed, keptByMacOS, usedByExtensions)
    }

    private struct NamesInUse {
        let apps: [String: Set<String>]
        let macOS: Set<String>
        let extensions: Set<String>
        /// Space leaves Peel's own folders alone: Peel runs whenever Space plans, and they are no other app's to quit.
        let own: Set<String>

        init(_ running: [RunningCopies.Process]) {
            let isPeels = { (process: RunningCopies.Process) in
                process.identifier == getpid() || process.bundleIdentifier.map(Identifier.isPeels) == true
            }
            let others = running.filter { !isPeels($0) }
            let names = { (processes: [RunningCopies.Process]) in Set(namesOfRunningApps(processes).keys) }
            let open = others.filter { !$0.isPartOfMacOS }
            apps = namesOfRunningApps(open.filter { !$0.isAnExtensionOrService })
            macOS = names(others.filter(\.isPartOfMacOS))
            extensions = names(open.filter(\.isAnExtensionOrService))
            own = names(running.filter(isPeels))
        }
    }

    /// Maps each name an open app answers to, normalized, to the names a person knows it by. The names are the bundle
    /// identifier, its last part, and the bundle's file name, since many cache and log folders carry the app's
    /// name rather than its identifier (`Firefox`, `Zed`), the application groups its signature claims, whose
    /// group containers it shares with other apps of its maker, the folders its updater fills while it runs, and its
    /// maker's name.
    static func namesOfRunningApps(_ running: [RunningCopies.Process]) -> [String: Set<String>] {
        let byPlace = Dictionary(running.compactMap { process in
            process.bundleURL.map { (PathPattern.comparablePath(of: $0), process) }
        }) { first, _ in first }
        var names: [String: Set<String>] = [:]
        for process in running {
            let bundle = process.bundleURL?.deletingPathExtension().lastPathComponent
            guard let displayed = whatQuits(process, among: byPlace).name else { continue }
            let spellings = [
                process.bundleIdentifier,
                process.bundleIdentifier?.split(separator: ".").last.map(String.init),
                bundle,
            ].compactMap(\.self) + (process.bundleURL.map(AppInspector.applicationGroups) ?? [])
                + updaterFolders(of: process) + [chromiumCacheFolder(of: process)].compactMap(\.self)
            for spelling in spellings where Naming.isSignificant(spelling) {
                names[Naming.normalized(spelling), default: []].insert(displayed)
            }
            // A folder named for the maker is shared by all of its apps, so the name counts even when many folders
            // carry it, as `Adobe` does.
            if let maker = makersFolder(of: process), Naming.isLongEnough(Naming.normalized(maker)) {
                names[Naming.normalized(maker), default: []].insert(displayed)
            }
        }
        return names
    }

    /// An app with its icon in the Dock quits on its own wherever it sits, as Simulator does inside Xcode.
    private static func whatQuits(
        _ process: RunningCopies.Process, among open: [String: RunningCopies.Process]
    ) -> RunningCopies.Process {
        guard !process.isRegularApp, let place = process.bundleURL else { return process }
        let around = PathComponents.andTheFoldersAround(PathPattern.comparablePath(of: place)).dropFirst()
            .compactMap { open[$0] }
        return around.first(where: \.isRegularApp) ?? around.last ?? process
    }

    /// The name of the maker in the identifier of an open app, which the folder its apps share goes by: `adobe` for
    /// `com.adobe.Photoshop`.
    static func makersFolder(of process: RunningCopies.Process) -> String? {
        process.bundleIdentifier.flatMap(Identifier.vendor(of:))?.split(separator: ".").last.map(String.init)
    }

    /// The name a plan gives an open app, the one the person knows: Finder's, else its identifier.
    /// Those of `apps`, named as a plan names them (`Plan.appsToQuit`), that `running` no longer holds.
    @concurrent
    public static func quit(of apps: [String], running: [RunningCopies.Process]) async -> [String] {
        let open = Set(running.compactMap(\.name))
        return apps.filter { !open.contains($0) }
    }

    /// The folder of `~/Library/Caches` Chromium keeps a browser's caches in: the first part of the `CrProductDirName`
    /// its Info.plist gives, else Google's for a Google Chrome build (`chrome/common/chrome_paths_mac.mm`).
    static func chromiumCacheFolder(of process: RunningCopies.Process) -> String? {
        guard let contents = process.bundleURL?.appending(path: "Contents", directoryHint: .isDirectory) else {
            return nil
        }
        let info = BoundedRead.propertyList(at: contents.appending(path: "Info.plist"))
        if let product = info?["CrProductDirName"] as? String {
            return product.split(separator: "/").first.map(String.init)
        }
        let frameworks = contents.appending(path: "Frameworks", directoryHint: .isDirectory)
        let isGooglesBuild = ["Google Chrome Framework.framework", "Google Chrome for Testing Framework.framework"]
            .contains { frameworks.appending(path: $0, directoryHint: .isDirectory).isRealFolder }
        return isGooglesBuild ? "Google" : nil
    }

    /// Squirrel's folder, named for the app's identifier, electron-updater's, named in its `app-update.yml`, and
    /// Velopack's, which keeps every app's updates in one folder of the caches.
    private static func updaterFolders(of process: RunningCopies.Process) -> [String] {
        let squirrel = process.bundleIdentifier.map { $0 + Squirrel.folderSuffix }
        let contents = process.bundleURL?.appending(path: "Contents", directoryHint: .isDirectory)
        let electron = contents.flatMap(ElectronUpdater.configuration(in:))
            .flatMap(ElectronUpdater.downloadsFolder(fromConfiguration:))
        let velopack = contents.flatMap(Velopack.id(in:)).map { _ in URL(filePath: Velopack.place).lastPathComponent }
        return [squirrel, electron, velopack].compactMap(\.self)
    }
}
