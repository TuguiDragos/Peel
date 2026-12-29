import Foundation
internal import PeelPrivileged
import Synchronization

public struct OrphanScanner: Sendable {
    private static let systemPrefixes = [
        "com.apple.", "group.com.apple.", "systemgroup.", "homebrew.", "org.cups.", "org.openssh.", "org.ntp.",
        "org.python.", "org.swift.", "org.llvm.",
    ]

    public let environment: SearchEnvironment
    public let exclusions: Exclusions
    /// Asked for only once something looks orphaned, since `peel` runs Homebrew for them.
    private let casks: @Sendable () async -> [HomebrewPackage]
    private let isRegisteredApp: @Sendable (String) -> Bool
    private let knownPlaces: @Sendable (String) -> [URL]
    private let isOnAnotherDisk: @Sendable (URL) -> Bool
    /// The apps that come with macOS, which can claim files like any other app. Nil means `AppCatalog.systemApps`.
    private let systemApps: [InstalledApp]?
    private let walk: LeftoverScanner.Measure
    /// The most folders listed per location while looking inside folders no orphan is named after.
    private let nestedFolderLimit: Int

    /// The folders the Developer page's table names as a tool's, read again for each scan.
    private func toolsFolders() async -> DeveloperCaches.FoldersLeftToDeveloper {
        await .read(
            home: environment.homeDirectory, userCache: environment.userCacheDirectory, root: environment.rootDirectory
        )
    }
    private let systemExtensions: AppExtensions.SystemExtensionsAnswer
    private let installedByApple: LeftoverScanner.InstalledByApple
    private let teamOfProgram: @Sendable (String) -> String?
    private let programReading: ProgramReading
    private let readOpenFiles: @Sendable () -> OpenFiles
    private let hasFullDiskAccess: @Sendable (_ home: URL) -> Bool

    public init(
        environment: SearchEnvironment = .current, exclusions: Exclusions = .none,
        casks: @escaping @Sendable () async -> [HomebrewPackage]
    ) {
        self.init(
            environment: environment,
            exclusions: exclusions,
            casks: casks,
            isRegisteredApp: AppOwnership.launchServicesKnowsApp(withBundleIdentifier:)
        )
    }

    init(
        environment: SearchEnvironment,
        exclusions: Exclusions = .none,
        casks: @escaping @Sendable () async -> [HomebrewPackage] = { [] },
        isRegisteredApp: @escaping @Sendable (String) -> Bool,
        systemApps: [InstalledApp]? = nil,
        walk: @escaping LeftoverScanner.Measure = LeftoverScanner.walk,
        nestedFolderLimit: Int = NestedSearch.folderLimit,
        systemExtensions: @escaping AppExtensions.SystemExtensionsAnswer = AppExtensions.askingMacOS,
        installedByApple: @escaping LeftoverScanner.InstalledByApple = { await PackageReceipts.isInstalledByApple($0) },
        knownPlaces: @escaping @Sendable (String) -> [URL] = AppInspector.applicationURLs(forBundleIdentifier:),
        isOnAnotherDisk: @escaping @Sendable (URL) -> Bool = Disks.isOnAnotherDisk,
        teamOfProgram: @escaping @Sendable (String) -> String? = BackgroundItemOwnership.ProgramTeams.shared.team(of:),
        programReading: ProgramReading = ProgramReading(),
        openFiles: @escaping @Sendable () -> OpenFiles = { OpenFiles() },
        hasFullDiskAccess: @escaping @Sendable (_ home: URL) -> Bool = {
            FullDiskAccess.currentState(home: $0) == .granted
        }
    ) {
        self.hasFullDiskAccess = hasFullDiskAccess
        self.teamOfProgram = teamOfProgram
        self.programReading = programReading
        readOpenFiles = openFiles
        self.environment = environment
        self.exclusions = exclusions
        self.casks = casks
        self.isRegisteredApp = isRegisteredApp
        self.knownPlaces = knownPlaces
        self.isOnAnotherDisk = isOnAnotherDisk
        self.systemApps = systemApps
        self.walk = walk
        self.nestedFolderLimit = nestedFolderLimit
        self.systemExtensions = systemExtensions
        self.installedByApple = installedByApple
    }

    private var launchdFolders: [SearchLocation] {
        environment.locations.filter { $0.kind == .launchAgents || $0.kind == .launchDaemons }
    }

    private func jobs(installedApps: [InstalledApp], gone: [RememberedApp]) async -> BackgroundItemOwnership {
        let folders = launchdFolders
        let programs = folders.flatMap { folder in
            let files = (try? FileManager.default.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: nil))
            return (files ?? []).filter { $0.pathExtension == "plist" }.compactMap(JobDefinition.init(contentsOf:))
                .flatMap(BackgroundItemOwnership.programs(of:))
        }
        let ownership = BackgroundItemOwnership(
            installedApps: installedApps, remembered: gone, teamOfProgram: teamOfProgram
        )
        return await ownership.knowing(programs: programs, reading: programReading)
            .knowingJobs(in: folders)
    }

    private func ownership(
        installedApps: [InstalledApp], loadedCode: [InstalledApp], gone: [RememberedApp],
        toolsFolders: DeveloperCaches.FoldersLeftToDeveloper, isRegisteredApp: @escaping @Sendable (String) -> Bool
    ) -> AppOwnership {
        AppOwnership(
            installedApps: installedApps, loadedCode: loadedCode, goneApps: gone.map(\.bundleIdentifier),
            goneFromTheAppStore: Set(gone.map { $0.asRemembered(at: $0.lastPlace) }.flatMap(\.appStoreIdentifiers)),
            toolsFolders: toolsFolders, isRegisteredApp: isRegisteredApp
        )
    }

    private func loadedCode() async -> [InstalledApp] {
        let folders = [environment.homeDirectory, environment.rootDirectory].flatMap { base in
            (Plugins.folders.map { ($0.folder, $0.category as Plugin.Category?) } + [(.frameworks, nil)])
                .map { (url: base.appending(path: "Library/\($0.rawValue)", directoryHint: .isDirectory), category: $1) }
        }
        return await folders.concurrentMap(width: folders.count) { folder -> [InstalledApp] in
            let path = PathPattern.comparablePath(of: folder.url)
            guard case .names(let names) = await SlowRead.answer(about: path, { ScanReads.listing(of: folder.url) })
            else { return [] }
            let silent = await SlowRead.silentEntries(among: names, in: folder.url)
            return await SlowRead.answer(about: path) {
                Self.loadedCode(
                    among: names.filter { !silent.contains($0) }.map { folder.url.appending(path: $0) },
                    category: folder.category
                )
            } ?? []
        }.flatMap(\.self)
    }

    private static func loadedCode(among entries: [URL], category: Plugin.Category?) -> [InstalledApp] {
        // The scan names a folder of plug-ins it could not read.
        var unreadable: [URL] = []
        let bundles = category.map { Plugins.bundles(among: entries, category: $0, unreadable: &unreadable) } ?? entries
        return bundles.compactMap { url in
            DeclaredIdentifier.of(url, kind: category == nil ? .frameworks : .plugIns).map {
                InstalledApp(url: url, bundleIdentifier: $0, name: url.deletingPathExtension().lastPathComponent)
            }
        }
    }

    /// Finds the items that no app claims, in every location, grouped by identifier.
    ///
    /// `installedApps` must be the complete list: anything it does not claim can be reported as orphaned.
    /// `remembered` holds the apps Peel has seen installed before, so a group can be named after the app that
    /// left it. `running` is what runs now, known by its bundle identifier: a helper or an agent can keep a
    /// folder that no app bundle claims, and while it runs, its group is marked unsure. `owners` are the groups the
    /// person said belong to an app or a command-line tool (`OrphanOwners`), left out while that app is installed or
    /// that tool is among `tools`, what is installed, or while its kind isn't known.
    @concurrent
    public func scan(
        installedApps: [InstalledApp],
        remembered: [RememberedApp] = [],
        running: [RunningCopies.Process] = [],
        owners: [String: OrphanOwner] = [:],
        tools: InstalledTools = .notKnown,
        leftForAnAdministrator records: [LeftForAnAdministrator.Record] = []
    ) async -> OrphanScan {
        let systemApps = if let systemApps { systemApps } else { await AppCatalog.systemApps.value }
        let (outOfSight, gone) = await RememberedApp.split(remembered, installedApps: installedApps)
        let installedApps = installedApps + outOfSight
        let knownToMacOS = AppsKnownToMacOS()
        let toolsFolders = await toolsFolders()
        let loadedCode = await loadedCode()
        let ownership = ownership(
            installedApps: installedApps + systemApps, loadedCode: loadedCode, gone: gone, toolsFolders: toolsFolders
        ) { [isRegisteredApp] identifier in
            guard isRegisteredApp(identifier) else { return false }
            knownToMacOS.note(identifier)
            return true
        }
        let jobs = await jobs(installedApps: installedApps + systemApps, gone: gone)
        let linkedApps = LinkedApps(remembered, gone: gone)

        let goneNames = GoneNames(gone)
        let goneFolders = GoneFolders(
            gone, installedApps: installedApps, home: environment.homeDirectory, tools: tools
        )

        let linked = await LinkedPlace.places(among: environment.locations.map(\.url), home: environment.homeDirectory)
        var keptElsewhere = linked.filter { !exclusions.excludesByName($0) }
        let skipped = Set(linked.map(PathPattern.comparablePath))
        var named = skipped
        let isRead = { (location: SearchLocation) in !skipped.contains(PathPattern.comparablePath(of: location.url)) }
        let results = await withTaskGroup(of: (location: SearchLocation, result: LocationResult).self) { group in
            let home = environment.homeDirectory.path(percentEncoded: false)
            let root = environment.rootDirectory.path(percentEncoded: false)
            // Safari's web app container is another app's container, which macOS asks about unless Peel has Full Disk
            // Access, so it is read only with it.
            let readsWebApps = hasFullDiskAccess(environment.homeDirectory)
            for location in environment.locations where (location.kind != .safariWebApps || readsWebApps)
                && isRead(location) {
                _ = group.addTaskUnlessCancelled { [exclusions, nestedFolderLimit, walk, installedByApple] in
                    // A browser's manifest is an app's only through the program it names (`servesAProgram`).
                    guard location.kind != .nativeMessagingHosts else {
                        let found = await Self.manifests(in: location, home: home, exclusions: exclusions, walk: walk)
                        return (location, found)
                    }
                    return (location, await Self.scan(
                        location, ownership: ownership, jobs: jobs, linkedApps: linkedApps, goneNames: goneNames,
                        goneIdentifiers: gone.map(\.bundleIdentifier), goneFolders: goneFolders, home: home, root: root,
                        userCache: environment.userCacheDirectory, exclusions: exclusions,
                        nestedFolderLimit: nestedFolderLimit, walk: walk, installedByApple: installedByApple
                    ))
                }
            }
            return await group.reduce(into: [(location: SearchLocation, result: LocationResult)]()) { $0.append($1) }
        }

        // Taken first, so no location lists them under another name.
        let ofAppsThatLeft = await Self.files(of: jobs.ofAppsThatLeft, in: environment, walk: walk)
        // One location can sit inside another one the walk reaches (the recent documents folder, two levels into
        // Application Support), so a file is listed once, under the location nearer it.
        var found: [(identifier: String, item: OrphanItem)] = []
        var seen = Set(ofAppsThatLeft.map { PathPattern.comparablePath(of: $0.item.url) })
        var unreadableLocations: [SearchLocation] = []
        var cutShortLocations: [SearchLocation] = []
        var crowdedFolders: [CrowdedFolder] = []
        for (_, result) in results.sorted(by: { Self.isNearer($0.location, than: $1.location) }) {
            switch result {
            case .found(let items, let cutShort, let unreadable, let crowded, let silent):
                found += items.filter { seen.insert(PathPattern.comparablePath(of: $0.item.url)).inserted }
                unreadableLocations += unreadable
                keptElsewhere += silent.filter {
                    named.insert(PathPattern.comparablePath(of: $0)).inserted && !exclusions.excludesByName($0)
                }
                if let cutShort { cutShortLocations.append(cutShort) }
                crowdedFolders += crowded
            case .unreadable(let location):
                unreadableLocations.append(location)
            }
        }

        // An identifier left behind names its app's own folders too, often in another location, so the names it
        // teaches are looked for once every location is read.
        let learned = Self.learnedNames(
            from: found, installedIdentifiers: (installedApps + systemApps + loadedCode).compactMap(\.bundleIdentifier),
            known: goneNames
        )
        for location in environment.locations
        where !learned.isEmpty && Self.learnedPlaces.contains(location.kind) && isRead(location) {
            let named = await Self.named(
                in: location, names: learned, listed: seen, ownership: ownership, exclusions: exclusions,
                nestedFolderLimit: nestedFolderLimit, home: environment.homeDirectory.path(percentEncoded: false),
                root: environment.rootDirectory.path(percentEncoded: false), walk: walk,
                installedByApple: installedByApple
            )
            let folders = named.items.map { PathPattern.comparablePath(of: $0.item.url) }
            // What was listed inside one of them goes with it, so its size isn't counted twice.
            found.removeAll { entry in
                let path = PathPattern.comparablePath(of: entry.item.url)
                return folders.contains { PathComponents.isPath(path, inside: $0) }
            }
            found += named.items.filter { seen.insert(PathPattern.comparablePath(of: $0.item.url)).inserted }
            unreadableLocations += named.unreadable.filter { !unreadableLocations.contains($0) }
        }
        found += ofAppsThatLeft

        let reach = HelperReach(environment: environment)
        let staged = PathPattern.comparablePath(of: environment.rootDirectory.appending(path: "Library/SystemExtensions"))
        let isStaged = { (item: OrphanItem) in
            PathComponents.isPath(PathPattern.comparablePath(of: item.url), inside: staged)
        }
        let extensions = found.contains { isStaged($0.item) } ? await systemExtensions() ?? [] : []
        let leftAlone = Dictionary(
            extensions.compactMap { copy in
                copy.url.flatMap { url in copy.leftAlone.map { (PathPattern.comparablePath(of: url), $0) } }
            },
            uniquingKeysWith: { first, _ in first }
        )
        let installedFor = Dictionary(
            extensions.compactMap { copy in
                copy.url.flatMap { url in copy.installedFor.map { (PathPattern.comparablePath(of: url), $0) } }
            },
            uniquingKeysWith: { first, _ in first }
        )
        let folders = manifestFolders
        let loadedByOtherApps = Plugins.LoadedByOtherApps(environment: environment)
        let openFiles = readOpenFiles()
        let given = OrphanOwners.given(owners, installedApps: installedApps, tools: tools)
        let rest = await leavingOutWhatCasksName(found, installedApps: installedApps, gone: gone)
        let kept = rest.compactMap { entry -> (identifier: String, item: OrphanItem, holds: ProtectedData.Finding)? in
            guard !exclusions.excludes(entry.item.url), !exclusions.excludes(bundleIdentifier: entry.identifier),
                  !Self.isInAGroup(entry.identifier, among: given),
                  !Self.servesAProgram(entry.item.url, in: folders), !jobs.needs(entry.item.url)
            else { return nil }
            let holds = exclusions.holdsSomething(entry.item.url)
            return holds == .found ? nil : (entry.identifier, entry.item, holds)
        }
        .map { entry in
            var item = entry.item
            if isStaged(item) {
                let path = PathPattern.comparablePath(of: item.url)
                item.heldBack = leftAlone[path] ?? .systemExtension
                item.installedFor = AppExtensions.goneApp(installedFor: installedFor[path])
                return (entry.identifier, item)
            }
            if SignInPlugIns.isOne(item.url, root: environment.rootDirectory) {
                item.heldBack = .signInPlugIn
                return (entry.identifier, item)
            }
            if item.heldBack == nil, loadedByOtherApps.holds(item.url) {
                item.heldBack = .loadedByOtherApps
            }
            if item.heldBack == nil, toolsFolders.holdsWhatAToolKeeps(item.url) {
                item.heldBack = .holdsWhatAToolKeeps
            }
            if item.heldBack == nil, !openFiles.holders(of: item.url).isEmpty {
                item.heldBack = .openInAProgram
            }
            if item.leftAlone == nil, let unknown = HoldBack.unknownInside(entry.holds) {
                item.heldBack = unknown
            }
            return (entry.identifier, Self.holdingBack(item, beyond: reach))
        }
        let teams = Set(installedApps.compactMap(\.teamIdentifier))
        let byPath: (SearchLocation, SearchLocation) -> Bool = {
            $0.url.path(percentEncoded: false) < $1.url.path(percentEncoded: false)
        }
        let (grouped, apart) = Self.settingApart(
            Self.group(
                kept, remembered: gone, installedTeams: teams, installedNames: InstalledNames(installedApps),
                running: RunningCopies.byIdentifier(running)
            )
        )
        let groups = grouped.map { grouped in
            var group = grouped
            group.makersUninstaller = group.rememberedApp.flatMap {
                MakersUninstaller.ofWhatIsLeft(by: $0, installed: installedApps)
            }
            return group
        }
        let recorded = await recorded(
            records,
            listed: Set(kept.map { ItemKey($0.1.url) }),
            installedApps: installedApps,
            ownership: ownership,
            reach: reach
        )
        let forAnAdministrator = (Self.claiming(apart, by: records) + recorded.filter { !jobs.needs($0.item.url) })
            .sorted { Self.comesBefore($0.item, $1.item) }
        let users = environment.rootDirectory.appending(path: "Users", directoryHint: .isDirectory)
        return OrphanScan(
            groups: groups,
            unreadableLocations: unreadableLocations.sorted(by: byPath),
            needsFullDiskAccess: FullDiskAccess.wouldOpen(anyOf: unreadableLocations.map(\.url)),
            keptElsewhere: keptElsewhere.sorted { $0.path() < $1.path() }.map {
                LinkedPlace($0, home: environment.homeDirectory)
            },
            cutShortLocations: cutShortLocations.sorted(by: byPath),
            crowdedFolders: crowdedFolders.eachOnce,
            forAnAdministrator: forAnAdministrator,
            appsOnOtherDisks: knownToMacOS.identifiers.flatMap(knownPlaces).filter(isOnAnotherDisk)
                .compactMap { AppInspector.inspect($0) },
            foldersOfThisAccountAlone: OtherAccounts.exist(in: users) ? environment.foldersOfThisAccountAlone : nil
        )
    }

    /// What an app Peel saw go was named for stays that app's, though the cask of a suite names it too.
    private func leavingOutWhatCasksName(
        _ found: [(identifier: String, item: OrphanItem)], installedApps: [InstalledApp], gone: [RememberedApp]
    ) async -> [(identifier: String, item: OrphanItem)] {
        let isAGoneApps = { (entry: (identifier: String, item: OrphanItem)) in
            entry.item.kind.isForLinks || entry.item.kind == .nativeMessagingHosts
                || AppMemory.app(for: entry.identifier, in: gone) != nil
        }
        guard !found.allSatisfy(isAGoneApps) else { return found }
        let named = NamedByCasks(await casks(), installedApps: installedApps)
        return found.filter { isAGoneApps($0) || !named.names($0.identifier) }
    }

    /// What the scan set apart, each item an uninstall recorded with that uninstall's apps and claim, unless the claim
    /// was only a hint, which says less than what the scan found itself.
    static func claiming(
        _ apart: [AdministratorItem],
        by records: [LeftForAnAdministrator.Record]
    ) -> [AdministratorItem] {
        let byItem = LeftForAnAdministrator.Record.merged(records)
        return apart.map { entry in
            guard let record = byItem[ItemKey(entry.item.url)], record.confidence >= .likely else { return entry }
            return AdministratorItem(
                item: entry.item,
                apps: record.apps.map(\.name),
                claim: AdministratorItem.Claim(reason: record.reason, confidence: record.confidence)
            )
        }
    }

    /// What uninstalls left for an administrator that the scan didn't list, judged as the scan judges what it finds.
    /// A record is a file any process can write, so only a place an uninstall searches counts, the guard every move
    /// asks judges it too, and what one of Apple's packages installed is never listed.
    private func recorded(
        _ records: [LeftForAnAdministrator.Record],
        listed: Set<ItemKey>,
        installedApps: [InstalledApp],
        ownership: AppOwnership,
        reach: HelperReach
    ) async -> [AdministratorItem] {
        let home = environment.homeDirectory.path(percentEncoded: false)
        let root = environment.rootDirectory.path(percentEncoded: false)
        let installed = Set(installedApps.map { $0.reference.lowercased() })
        let merged = LeftForAnAdministrator.Record.merged(records)
        var seen: Set<ItemKey> = []
        let unlisted = records.compactMap { record -> LeftForAnAdministrator.Record? in
            let item = ItemKey(URL(filePath: record.path))
            guard !listed.contains(item), seen.insert(item).inserted else { return nil }
            return merged[item]
        }
        let places = environment.locations.map(\.root)
        let searched = unlisted.filter { record in
            let path = PathPattern.comparablePath(of: URL(filePath: record.path))
            return places.contains { PathComponents.isPath(path, inside: $0) }
        }
        let removalGuard = searched.isEmpty ? nil : RemovalGuard(environment: environment, exclusions: exclusions)
        let homePath = PathPattern.comparablePath(of: environment.homeDirectory)
        var candidates: [LeftForAnAdministrator.Record] = []
        for record in searched where !Task.isCancelled {
            let url = URL(filePath: record.path)
            let name = url.lastPathComponent
            let judged = !record.apps.contains { installed.contains($0.reference.lowercased()) }
                && !record.apps.contains { exclusions.excludes(bundleIdentifier: $0.reference) }
                && Self.isAFileAFolderOrALink(url) && !FileAccess.cannotBeRemoved(url)
                && !ProtectedData.refuses(url.path(percentEncoded: false), home: home)
                && !exclusions.excludes(url) && !exclusions.holds(url)
                && !record.apps.contains { app in
                    let identifier = Identifier.isValid(app.reference)
                        ? app.reference : LeftoverMatcher.key(from: name, kind: record.kind)
                    return ownership.isClaimed(fileName: name, kind: record.kind, identifier: identifier)
                }
                && removalGuard?.refusal(of: url) == nil
            guard judged else { continue }
            let isInTheHome = PathComponents.isPath(PathPattern.comparablePath(of: url), atOrInside: homePath)
            if !isInTheHome, await installedByApple(url) { continue }
            candidates.append(record)
        }
        let walked = await candidates.concurrentMap(width: LeftoverScanner.concurrentMeasurements) { [walk] record in
            await walk(URL(filePath: record.path))
        }
        return zip(candidates, walked).compactMap { record, contents in
            let url = URL(filePath: record.path)
            let item = Self.holdingBack(
                Self.item(
                    at: url, kind: record.kind, contents: contents,
                    parent: ParentAccess(url.deletingLastPathComponent()), home: home, root: root
                ),
                beyond: reach
            )
            guard item.isLeftForAnAdministrator else { return nil }
            return AdministratorItem(
                item: item,
                apps: record.apps.map(\.name),
                claim: AdministratorItem.Claim(reason: record.reason, confidence: record.confidence)
            )
        }
    }

    /// The item held back as `beyondTheHelper` when it needs an administrator where the helper can't move it, and
    /// left for an administrator when nothing else held it back.
    static func holdingBack(_ item: OrphanItem, beyond reach: HelperReach) -> OrphanItem {
        guard item.requiresPrivileges, item.leftAlone == nil, reach.isBeyond(item.url) else { return item }
        var item = item
        item.isLeftForAnAdministrator = item.heldBack == nil
        item.heldBack = .beyondTheHelper
        return item
    }

    /// Takes out of `groups` what only an administrator can move, each with the app it was found for. A group Peel is
    /// unsure of keeps its own, since something may still use them, and a group left empty goes.
    static func settingApart(_ groups: [OrphanGroup]) -> (groups: [OrphanGroup], apart: [AdministratorItem]) {
        var apart: [AdministratorItem] = []
        let kept = groups.compactMap { group -> OrphanGroup? in
            guard group.confidence.level != .unsure else { return group }
            let (leaving, staying) = (
                group.items.filter(\.isLeftForAnAdministrator), group.items.filter { !$0.isLeftForAnAdministrator }
            )
            guard !leaving.isEmpty else { return group }
            apart += leaving.map { AdministratorItem(item: $0, apps: [group.title]) }
            guard !staying.isEmpty else { return nil }
            return OrphanGroup(
                identifier: group.identifier,
                items: staying,
                rememberedApp: group.rememberedApp,
                confidence: group.confidence
            )
        }
        return (kept, apart)
    }

    /// The order a list of orphaned items keeps: the largest first, what could not be measured before all, then by
    /// path.
    static func comesBefore(_ one: OrphanItem, _ other: OrphanItem) -> Bool {
        one.size != other.size
            ? SizeTotal([one.size]) > SizeTotal([other.size])
            : one.url.path(percentEncoded: false) < other.url.path(percentEncoded: false)
    }

    private var manifestFolders: Set<String> {
        let manifests = environment.locations.filter { $0.kind == .nativeMessagingHosts }
        return Set(manifests.map { PathPattern.comparablePath(of: $0.url) })
    }

    /// The deeper of two locations first: two as deep never reach the same file, so any fixed order between them does.
    static func isNearer(_ one: SearchLocation, than other: SearchLocation) -> Bool {
        let (path, otherPath) = (one.url.path(percentEncoded: false), other.url.path(percentEncoded: false))
        let (depth, otherDepth) = (PathComponents.of(path).count, PathComponents.of(otherPath).count)
        guard depth == otherDepth else { return depth > otherDepth }
        return (path, one.kind.rawValue) < (otherPath, other.kind.rawValue)
    }

    /// Whether `url` is a manifest in a folder browsers read native messaging manifests from that still serves its
    /// program: one that is there, or that can't be told. Whatever it is named for, it is no orphan then.
    static func servesAProgram(_ url: URL, in folders: Set<String>) -> Bool {
        folders.contains(PathPattern.comparablePath(of: url.deletingLastPathComponent()))
            && !NativeMessagingManifest.startsNothing(at: url)
    }

    /// The manifests in a folder browsers read native messaging manifests from that start nothing, each under its own
    /// name, which is the name of the host it starts.
    private static func manifests(
        in location: SearchLocation,
        home: String,
        exclusions: Exclusions,
        walk: @escaping LeftoverScanner.Measure
    ) async -> LocationResult {
        let entries: [String]
        switch ScanReads.listing(of: location.url) {
        case .names(let names): entries = names
        case .missing: return .found([], cutShort: nil, unreadable: [])
        case .unreadable: return .unreadable(location)
        case .holdsTooMany(let count):
            let crowded = CrowdedFolder(url: location.url, entries: count)
            return .found([], cutShort: nil, unreadable: [], crowded: [crowded])
        }
        let parent = ParentAccess(location.url)
        let silent = await SlowRead.silentEntries(among: entries, in: location.url)
        var found: [(identifier: String, item: OrphanItem)] = []
        for name in entries where !silent.contains(name) {
            let url = location.url.appending(path: name)
            let host = (name as NSString).deletingPathExtension
            guard NativeMessagingManifest.startsNothing(at: url), !ProtectedData.isApplesName(host),
                  !FileAccess.cannotBeRemoved(url), !ProtectedData.refuses(url.path(percentEncoded: false), home: home),
                  !exclusions.excludes(url)
            else { continue }
            let contents = await walk(url)
            found.append((host, OrphanItem(
                url: url,
                kind: location.kind,
                size: contents.flatMap { $0.couldNotBeRead ? nil : $0.size },
                modificationDate: contents?.newestChange,
                requiresPrivileges: parent.requiresPrivileges(toRemove: url),
                heldBack: parent.whyNobodyCanMove(url),
                foundBelow: location.url,
                scanIdentity: ScanIdentity(ofItemAt: url)
            )))
        }
        return .found(
            found, cutShort: nil, unreadable: [], silentEntries: silent.map { location.url.appending(path: $0) }
        )
    }

    /// Checks `items` again against `installedApps` and the apps Peel remembers, and returns the ones that are still
    /// orphaned.
    @concurrent
    public func stillOrphaned(
        _ items: [OrphanItem], installedApps: [InstalledApp], remembered: [RememberedApp],
        tools: InstalledTools = .notKnown
    ) async -> [OrphanItem] {
        let systemApps = if let systemApps { systemApps } else { await AppCatalog.systemApps.value }
        let (outOfSight, gone) = await RememberedApp.split(remembered, installedApps: installedApps)
        let installedApps = installedApps + outOfSight
        let ownership = ownership(
            installedApps: installedApps + systemApps, loadedCode: await loadedCode(), gone: gone,
            toolsFolders: await toolsFolders(), isRegisteredApp: isRegisteredApp
        )
        let jobs = await jobs(installedApps: installedApps + systemApps, gone: gone)
        let ofAppsThatLeft = Set(
            jobs.ofAppsThatLeft.flatMap { [$0.plist, $0.runs] }.map(PathPattern.comparablePath(of:))
        )
        let folders = manifestFolders
        let goneFolders = GoneFolders(
            gone, installedApps: installedApps, home: environment.homeDirectory, tools: tools
        )
        let linkedApps = LinkedApps(remembered, gone: gone)
        var kept: [OrphanItem] = []
        var named: [(identifier: String, item: OrphanItem)] = []
        for item in items where !Self.servesAProgram(item.url, in: folders) && !jobs.needs(item.url) {
            if ofAppsThatLeft.contains(PathPattern.comparablePath(of: item.url)) {
                kept.append(item)
            } else if item.kind == .nativeMessagingHosts {
                if NativeMessagingManifest.startsNothing(at: item.url) { kept.append(item) }
            } else if item.productFolder != nil {
                let app = Self.goneApp(
                    owningFolder: item.url, kind: item.kind, among: goneFolders, ownership: ownership
                )
                if app != nil { kept.append(item) }
            } else if let app = item.namedAfter {
                let folder = PathPattern.comparablePath(of: item.url.deletingLastPathComponent())
                let listing = await Self.listing(
                    of: item.url, kind: item.kind, namedAfter: app,
                    isInItsMakersFolder: item.foundBelow.map { PathPattern.comparablePath(of: $0) != folder } ?? false,
                    ownership: ownership
                )
                if listing == .listed(app) { named.append((app, item)) }
            } else if case .listed(let identifier) = await Self.orphanIdentifier(
                of: item.url, kind: item.kind, ownership: ownership, jobs: jobs, linkedApps: linkedApps
            ) {
                named.append((identifier, item))
            }
        }
        return kept + (await leavingOutWhatCasksName(named, installedApps: installedApps, gone: gone)).map(\.item)
    }

    /// Files that hold a paid license, or a game library worth hundreds of gigabytes, are never reported.
    static func isSensitive(fileName: String) -> Bool {
        let name = fileName.lowercased()
        if name.contains("license") || name.contains("licence") || name.hasSuffix(".lic") { return true }
        return ["steam", "steamlibrary", "epic games", "epicgameslauncher", "battle.net"].contains { name == $0 || name.hasPrefix($0 + ".") }
    }

    static func orphanIdentifier(
        forKey key: String,
        kind: SearchLocation.Kind,
        isDeclared: (String) -> Bool = { _ in false },
        isAGoneApp: (String) -> Bool = { _ in false },
        isAGoneAppStoreApp: (String) -> Bool = { _ in false }
    ) -> String? {
        var identifier = key
        if kind == .groupContainers || kind == .applicationScripts, let carried = Identifier.withoutGroupPrefix(key) {
            identifier = carried
        }
        let lowercased = identifier.lowercased()
        if SafariWebApp.isIdentifier(identifier) || isAGoneAppStoreApp(identifier) { return identifier }
        guard !systemPrefixes.contains(where: lowercased.hasPrefix), !lowercased.contains("com.apple.") else { return nil }

        if Identifier.isReverseDNS(identifier) {
            return identifier
        }
        if kind == .groupContainers, let remainder = Identifier.teamScoped(identifier)?.remainder {
            let app = Identifier.withoutGroupPrefix(remainder) ?? remainder
            return isAGoneApp(app) ? app : identifier
        }
        if Identifier.isValid(identifier), isDeclared(identifier) {
            return identifier
        }
        return nil
    }

    static func group(
        _ found: [(identifier: String, item: OrphanItem)],
        remembered: [RememberedApp] = [],
        installedTeams: Set<String> = [],
        installedNames: InstalledNames = InstalledNames(),
        running: [String: RunningCopies.Process] = [:],
        now: Date = .now
    ) -> [OrphanGroup] {
        let roots = Set(found.map { groupingKey(for: $0.identifier).lowercased() })
        let grouped = Dictionary(grouping: found) { entry in
            let key = groupingKey(for: entry.identifier).lowercased()
            return root(of: key, among: roots) ?? key
        }

        let groups = grouped.map { root, entries in
            let identifier = entries.map { groupingKey(for: $0.identifier) }.first { $0.lowercased() == root } ?? root
            let app = AppMemory.app(for: identifier, in: remembered)
            let items = entries.map { holdingBack(theLoginsSavedIn: app, in: $0.item) }.sorted(by: comesBefore)
            var group = OrphanGroup(identifier: identifier, items: items, rememberedApp: app)
            group.confidence = OrphanConfidence.judge(
                group, installedTeams: installedTeams, installedNames: installedNames, running: running, now: now
            )
            return group
        }
        return OrphanGroup.listed(groups, bySize: \.total)
    }

    private static func holdingBack(theLoginsSavedIn app: RememberedApp?, in item: OrphanItem) -> OrphanItem {
        guard app?.opensWebPages == true, item.holdsSavedLogins, [nil, .namedLikeTheApp].contains(item.heldBack)
        else { return item }
        var item = item
        item.heldBack = .holdsPasswordsOrCodes
        return item
    }

    /// Whether `identifier` falls in one of `groups`, as `group` gathers them: by its grouping key, the group's own or
    /// one inside it.
    static func isInAGroup(_ identifier: String, among groups: Set<String>) -> Bool {
        root(of: groupingKey(for: identifier).lowercased(), among: groups) != nil
    }

    /// The shortest of `roots` that `key` is, or goes on from after a dot.
    private static func root(of key: String, among roots: Set<String>) -> String? {
        let ends = key.indices.filter { key[$0] == "." } + [key.endIndex]
        return ends.lazy.map { String(key[..<$0]) }.first(where: roots.contains)
    }

    /// The identifier without a team ID or `group.` in front, when what is left is reverse DNS. For example,
    /// "S8EX82NJP6.group.com.example.app" and "group.com.example.app" both group under "com.example.app".
    static func groupingKey(for identifier: String) -> String {
        let key = Identifier.unscoped(identifier)
        return Identifier.isReverseDNS(key) ? key : identifier
    }

    /// Whether the folder holds an item that an installed app claims, or nil when it didn't answer in time or macOS
    /// won't list it. Crash reporters and other shared libraries keep one folder per app inside their own, so a folder
    /// named after nobody can still hold an app's files.
    static func holdsFilesOfAnInstalledApp(
        _ url: URL,
        kind: SearchLocation.Kind,
        ownership: AppOwnership
    ) async -> Bool? {
        guard let names = await SlowRead.names(in: url) else { return nil }
        return names.contains { name in
            let key = LeftoverMatcher.key(from: name, kind: kind)
            guard let identifier = orphanIdentifier(
                forKey: key, kind: kind, isDeclared: ownership.isDeclared, isAGoneApp: ownership.isAGoneApp,
                isAGoneAppStoreApp: ownership.isAGoneAppStoreApp
            ) else { return false }
            return ownership.isClaimed(fileName: name, kind: kind, identifier: identifier)
        }
    }

    /// Whether the item is a file, a folder, or a link. A socket, a pipe, or a device holds nothing to free, and
    /// a live one belongs to whatever is running.
    static func isAFileAFolderOrALink(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { return false }
        return [S_IFDIR, S_IFREG, S_IFLNK].contains(info.st_mode & S_IFMT)
    }

    /// Whether a launchd job file still belongs to something. A job belongs to whatever it runs, which is often
    /// no app (Nix, Tailscale), so `BackgroundItemOwnership` decides, as it does for Background Items. A file
    /// that cannot be read is left alone, while a plist that is not a job can still be reported.
    static func isStillAJob(_ url: URL, kind: SearchLocation.Kind, jobs: BackgroundItemOwnership) -> Bool {
        guard kind == .launchAgents || kind == .launchDaemons, url.pathExtension == "plist" else { return false }
        guard let data = BoundedRead.data(at: url) else { return true }
        guard let job = BoundedRead.propertyList(in: data).flatMap(JobDefinition.init) else { return false }
        return !jobs.isOrphan(job)
    }

    /// The app bundle a link leads into, when that bundle is gone. Nil for a link into an app that is still
    /// there or may be, on a disk that isn't connected or where Peel can't look, or into no app at all. A place an
    /// app Peel remembers had on another disk is judged by that disk's volume, wherever it is mounted now.
    static func goneApp(behind link: URL, among linkedApps: LinkedApps = LinkedApps()) -> URL? {
        guard let destination = link.leadsToInTheEnd?.path(percentEncoded: false),
              let app = PathComponents.outermostApp(of: destination)
        else { return nil }
        let bundle = URL(filePath: app, directoryHint: .isDirectory)
        if let disk = linkedApps.disks[PathPattern.comparablePath(of: bundle)] {
            guard let here = disk.url(on: linkedApps.mounted, directoryHint: .isDirectory) else { return nil }
            return here.isMissing ? bundle : nil
        }
        return bundle.isMissing && !bundle.isOnADiskNotConnected ? bundle : nil
    }

    /// What a link into an app is judged by: the identifier Peel remembers for each place a gone app was, and the disk
    /// of each place a remembered app had on another disk, with the disks mounted now.
    struct LinkedApps: Sendable {
        let identifiers: [String: String]
        let disks: [String: DiskPlace]
        let mounted: MountedDisks

        init(_ remembered: [RememberedApp] = [], gone: [RememberedApp] = [], mounted: MountedDisks = .now()) {
            let place = { (path: String) in
                PathPattern.comparablePath(of: URL(filePath: path, directoryHint: .isDirectory))
            }
            identifiers = Dictionary(gone.map { (place($0.lastPath), $0.bundleIdentifier) }) { first, _ in first }
            disks = Dictionary(
                remembered.flatMap { ($0.disks ?? [:]).map { (place($0.key), $0.value) } }
            ) { first, _ in first }
            self.mounted = mounted
        }
    }

    /// What Orphaned Files makes of an item: listed under an identifier, left out, or not known, for a folder that may
    /// hold an installed app's files and that Peel couldn't look into.
    enum Listing: Equatable {
        case listed(String)
        case notListed
        case notKnown
    }

    /// How an item is listed. A link is named for its tool, so it is listed under the app it leads into: the
    /// identifier Peel remembers for that path, or the app's name. With `onlyWhatCameWithAnApp`, only an identifier
    /// that came with an app Peel saw go is listed (`AppOwnership.cameWithAnAppThatLeft`).
    private static func orphanIdentifier(
        of url: URL,
        kind: SearchLocation.Kind,
        ownership: AppOwnership,
        jobs: BackgroundItemOwnership,
        linkedApps: LinkedApps = LinkedApps(),
        onlyWhatCameWithAnApp: Bool = false
    ) async -> Listing {
        if kind.isForLinks {
            guard let bundle = goneApp(behind: url, among: linkedApps) else { return .notListed }
            return .listed(
                linkedApps.identifiers[PathPattern.comparablePath(of: bundle)]
                    ?? bundle.deletingPathExtension().lastPathComponent
            )
        }
        let name = url.lastPathComponent
        guard
            !isSensitive(fileName: name),
            let identifier = (DeclaredIdentifier.nameSaysNothing(of: url, kind: kind)
                ? nil : orphanIdentifier(
                    forKey: LeftoverMatcher.key(from: name, kind: kind), kind: kind, isDeclared: ownership.isDeclared,
                    isAGoneApp: ownership.isAGoneApp, isAGoneAppStoreApp: ownership.isAGoneAppStoreApp
                ))
                ?? DeclaredIdentifier.of(url, kind: kind).flatMap({
                    orphanIdentifier(
                        forKey: $0, kind: kind, isDeclared: ownership.isDeclared, isAGoneApp: ownership.isAGoneApp,
                        isAGoneAppStoreApp: ownership.isAGoneAppStoreApp
                    )
                }),
            !onlyWhatCameWithAnApp || ownership.cameWithAnAppThatLeft(identifier),
            // A copy in `X/` is named by the identifier of the very app, never by its maker's.
            kind != .codeSignClones || ownership.isAGoneApp(identifier),
            !ownership.isClaimed(fileName: name, kind: kind, identifier: identifier),
            !ownership.isAToolsFolder(url, identifier: identifier),
            !jobs.ownsItem(named: identifier),
            !isStillAJob(url, kind: kind, jobs: jobs)
        else { return .notListed }
        switch await holdsFilesOfAnInstalledApp(url, kind: kind, ownership: ownership) {
        case false?: return .listed(identifier)
        case true?: return .notListed
        case nil: return .notKnown
        }
    }

    /// The gone app whose own product file named `url` for its data, while no installed app has a claim on it.
    static func goneApp(
        owningFolder url: URL,
        kind: SearchLocation.Kind,
        among folders: GoneFolders,
        ownership: AppOwnership
    ) -> (identifier: String, folder: ProductFolder)? {
        guard let named = folders.at(url),
              !ownership.isClaimed(fileName: url.lastPathComponent, kind: kind, identifier: named.identifier)
        else { return nil }
        return named
    }

    /// The places where an app keeps a folder under its own name, such as `Caches/Figma`, and nothing it keeps
    /// there is the person's own work. At the top of a Library a name is a guess, as it is for an uninstall, so only
    /// the name of an app Peel saw counts there, and never for a folder every Library shares, such as Fonts.
    static let namedPlaces: Set<SearchLocation.Kind> = [
        .caches, .logs, .savedApplicationState, .httpStorages, .webKit, .applicationSupport, .library,
    ]

    /// Where a name an identifier taught (`learnedNames`) is looked for.
    static let learnedPlaces = namedPlaces.subtracting([.library])

    /// The names the identifiers in `found` teach, each with its identifier: the third part of an app's identifier,
    /// which names the app (`VirtualBuddy` in `codes.rambo.VirtualBuddy`), while a fourth names a part of it. Never a
    /// plug-in's or a framework's, named for what it does, never a maker's name, and never a name two give.
    static func learnedNames(
        from found: [(identifier: String, item: OrphanItem)], installedIdentifiers: [String], known: GoneNames
    ) -> GoneNames {
        let identifiers = found.filter { !$0.item.kind.isLoadedCode && $0.item.namedAfter == nil }
            .map { groupingKey(for: $0.identifier) }
        let makers = Set((identifiers + installedIdentifiers).compactMap { identifier in
            Identifier.vendor(of: identifier)?.split(separator: ".").last.map { Naming.normalized(String($0)) }
        })
        var names: [String: String] = [:]
        var twice: Set<String> = []
        for identifier in identifiers {
            let parts = identifier.split(separator: ".")
            guard parts.count == 3, let key = GoneNames.key(of: String(parts[2])), Naming.namesAnApp(key),
                  !makers.contains(key), known.app(named: key) == nil
            else { continue }
            if let other = names[key], other.lowercased() != identifier.lowercased() { twice.insert(key) }
            names[key] = names[key] ?? identifier
        }
        return GoneNames(learned: names.filter { !twice.contains($0.key) })
    }

    /// What in `location`, or inside a folder there named for one of the apps or its maker, bears one of `names` and
    /// isn't listed yet, measured, each named after its identifier.
    private static func named(
        in location: SearchLocation,
        names: GoneNames,
        listed: Set<String>,
        ownership: AppOwnership,
        exclusions: Exclusions,
        nestedFolderLimit: Int,
        home: String,
        root: String,
        walk: @escaping LeftoverScanner.Measure,
        installedByApple: LeftoverScanner.InstalledByApple
    ) async -> (items: [(identifier: String, item: OrphanItem)], unreadable: [SearchLocation]) {
        guard case .names(let entries) = ScanReads.listing(of: location.url) else { return ([], []) }
        let silent = await SlowRead.silentEntries(among: entries, in: location.url)
        let parent = ParentAccess(location.url)
        let isListable = { (url: URL) in
            !listed.contains(PathPattern.comparablePath(of: url)) && isAFileAFolderOrALink(url)
                && !ProtectedData.refuses(url.path(percentEncoded: false), home: home) && !exclusions.excludes(url)
        }
        var candidates: [Candidate] = []
        var unreadable: [URL] = []
        var ownFolders: [URL] = []
        for name in entries.sorted()
        where location.considers(fileName: name) && !silent.contains(name) && !Task.isCancelled {
            let url = location.url.appending(path: name)
            let app = names.app(named: name)
            guard app != nil || names.haveAFolder(named: name), isListable(url), !FileAccess.cannotBeRemoved(url)
            else { continue }
            guard let app else {
                if url.isRealFolder { ownFolders.append(url) }
                continue
            }
            switch await listing(of: url, kind: location.kind, namedAfter: app, ownership: ownership) {
            case .listed: candidates.append(Candidate(url: url, identifier: app, namedAfter: app, parent: parent))
            case .notKnown: unreadable.append(url)
            case .notListed: continue
            }
        }
        if NestedSearch.kinds.contains(location.kind) {
            let inside: NestedSearch.Findings<Candidate> = await NestedSearch.walk(
                inside: ownFolders, of: location.kind, limit: nestedFolderLimit,
                opening: { appsOwning($0, in: location.kind, names: names) }
            ) { url, name, apps, parent, canLookInside in
                guard isListable(url) else { return .pass }
                let step = await step(
                    at: url, kind: location.kind, named: names, amongAppsOwningItsFolder: apps, ownership: ownership,
                    parent: parent, home: home, installedByApple: installedByApple
                )
                let goesOn = canLookInside && names.haveAFolder(named: name) && url.isRealFolder
                return step ?? (goesOn ? .lookInside : .pass)
            }
            candidates += inside.found
            unreadable += inside.unreadable
        }
        let walked = await candidates.map(\.url).concurrentMap(width: LeftoverScanner.concurrentMeasurements) {
            await walk($0)
        }
        let items = zip(candidates, walked).map { candidate, contents in
            (
                identifier: candidate.identifier,
                item: item(
                    at: candidate.url, kind: location.kind, contents: contents, parent: candidate.parent, home: home,
                    root: root, namedAfter: candidate.namedAfter, foundBelow: location.url
                )
            )
        }
        return (items, unreadable.map { SearchLocation(kind: location.kind, url: $0) })
    }

    private static func appsOwning(_ folders: [String], in kind: SearchLocation.Kind, names: GoneNames) -> Set<String> {
        SystemFolders.keeps(folders.first ?? "", in: kind) ? [] : names.apps(owning: folders)
    }

    /// What a search does with an item called for one of `apps`, whose folder it is in, or nil for any other.
    /// macOS puts some there itself, such as `/Library/Google/Chrome`, which a package of its own lists.
    private static func step(
        at url: URL,
        kind: SearchLocation.Kind,
        named names: GoneNames,
        amongAppsOwningItsFolder apps: Set<String>,
        ownership: AppOwnership,
        parent: ParentAccess,
        home: String,
        installedByApple: LeftoverScanner.InstalledByApple
    ) async -> NestedSearch.Step<Candidate>? {
        guard !apps.isEmpty, let app = names.app(named: url.lastPathComponent), apps.contains(app) else { return nil }
        switch await listing(of: url, kind: kind, namedAfter: app, isInItsMakersFolder: true, ownership: ownership) {
        case .notListed: return nil
        case .notKnown: return .notKnown
        case .listed:
            let homePath = PathPattern.comparablePath(of: URL(filePath: home, directoryHint: .isDirectory))
            let isInTheHome = PathComponents.isPath(PathPattern.comparablePath(of: url), inside: homePath)
            if !isInTheHome, await installedByApple(url) { return .pass }
            return .take(Candidate(url: url, identifier: app, namedAfter: app, parent: parent))
        }
    }

    /// The file of each of `jobs` and what it runs, under the app that left them.
    private static func files(
        of jobs: [BackgroundItemOwnership.JobOfAnAppThatLeft],
        in environment: SearchEnvironment,
        walk: @escaping LeftoverScanner.Measure
    ) async -> [(identifier: String, item: OrphanItem)] {
        let home = environment.homeDirectory.path(percentEncoded: false)
        let root = environment.rootDirectory.path(percentEncoded: false)
        var files: [(url: URL, kind: SearchLocation.Kind, below: URL, reason: HoldBack, app: String)] = []
        for job in jobs {
            // A job only the team of the app ties to it is a group of its own, named as the job names itself.
            let maker = job.left.isOnlyItsMaker
            let group = maker ? job.label : job.left.app.bundleIdentifier
            let (jobReason, programReason): (HoldBack, HoldBack) = maker
                ? (.jobOfTheMakerOfAnAppThatLeft, .programOfAJobOfTheMakerOfAnAppThatLeft)
                : (.jobOfAnAppThatLeft, .programOfAJobOfAnAppThatLeft)
            files.append((job.plist, job.folder.kind, job.folder.url, jobReason, group))
            let runs = PathPattern.comparablePath(of: job.runs)
            let place = environment.locations
                .filter { PathComponents.isPath(runs, inside: PathPattern.comparablePath(of: $0.url)) }
                .max { $0.url.path(percentEncoded: false).count < $1.url.path(percentEncoded: false).count }
            // From a folder of links only a link moves, so anything else there is left out.
            if let place, !place.kind.isForLinks || job.runs.isSymbolicLink,
               !TrashService.hasALinkOnTheWay(job.runs, below: place.url) {
                files.append((job.runs, place.kind, place.url, programReason, group))
            }
        }
        var paths: Set<String> = []
        let listed = files.filter { file in
            paths.insert(PathPattern.comparablePath(of: file.url)).inserted
                && isAFileAFolderOrALink(file.url) && !FileAccess.cannotBeRemoved(file.url)
                && !ProtectedData.refuses(file.url.path(percentEncoded: false), home: home)
        }
        let walked = await listed.map(\.url).concurrentMap(width: LeftoverScanner.concurrentMeasurements) {
            await walk($0)
        }
        return zip(listed, walked).map { file, contents in
            var found = item(
                at: file.url, kind: file.kind, contents: contents,
                parent: ParentAccess(file.url.deletingLastPathComponent()), home: home, root: root,
                foundBelow: file.below
            )
            found.heldBack = found.heldBack ?? file.reason
            return (file.app, found)
        }
    }

    /// A folder every Library has and no one app owns, as the folders packages share name it.
    private static func isSharedLibraryFolder(_ name: String) -> Bool {
        let path = "/Library/" + name
        return PackageReceipts.sharedDirectories.contains(path) || PackageReceipts.sharedInTheHome.contains(path)
    }

    /// Whether an item called for `app`, which left, is listed as its own: in one of `namedPlaces`, while no installed
    /// app claims that name and no tool with no app keeps the folder.
    static func listing(
        of url: URL,
        kind: SearchLocation.Kind,
        namedAfter app: String,
        isInItsMakersFolder: Bool = false,
        ownership: AppOwnership
    ) async -> Listing {
        let name = url.lastPathComponent
        guard
            namedPlaces.contains(kind), !isSensitive(fileName: name),
            isInItsMakersFolder || !SystemFolders.keeps(name, in: kind),
            kind != .library || !isSharedLibraryFolder(name),
            !ownership.belongsToAToolWithNoApp(url),
            !ownership.isClaimed(fileName: name, kind: kind, identifier: app),
            isInItsMakersFolder || !ownership.anInstalledAppsNameHolds(fileName: name, kind: kind)
        else { return .notListed }
        switch await holdsFilesOfAnInstalledApp(url, kind: kind, ownership: ownership) {
        case false?: return .listed(app)
        case true?: return .notListed
        case nil: return .notKnown
        }
    }

    /// Where a name proves nothing by itself, so only what came with an app Peel saw go is listed: the folders of
    /// code macOS loads, which an installer can fill with no app, the account's temporary and cache folders, where
    /// every program that runs writes files named as it likes, and the top of the home folder, where the person names
    /// their own files.
    static func listsOnlyWhatCameWithAnApp(_ location: SearchLocation, userCache: URL?) -> Bool {
        let kind = location.kind
        let isTheUserCache = userCache.map {
            PathPattern.comparablePath(of: $0) == PathPattern.comparablePath(of: location.url)
        } == true
        return kind.isLoadedCode || kind == .temporaryItems || kind == .codeSignClones || kind == .homeFolder
            || isTheUserCache
    }

    private enum LocationResult: Sendable {
        /// `cutShort` is the folder whose folders the search inside did not all reach, `unreadable` the folders that
        /// search could not look into, and `crowded` those it did not read.
        case found(
            [(identifier: String, item: OrphanItem)], cutShort: SearchLocation?, unreadable: [SearchLocation],
            crowded: [CrowdedFolder] = [], silentEntries: [URL] = []
        )
        case unreadable(SearchLocation)
    }

    /// Something to list, waiting to be measured.
    private struct Candidate {
        let url: URL
        let identifier: String
        var namedAfter: String? = nil
        let parent: ParentAccess
        var folder: ProductFolder? = nil
    }

    private static func scan(
        _ location: SearchLocation,
        ownership: AppOwnership,
        jobs: BackgroundItemOwnership,
        linkedApps: LinkedApps,
        goneNames: GoneNames,
        goneIdentifiers: [String],
        goneFolders: GoneFolders,
        home: String,
        root: String,
        userCache: URL?,
        exclusions: Exclusions,
        nestedFolderLimit: Int,
        walk: @escaping LeftoverScanner.Measure,
        installedByApple: LeftoverScanner.InstalledByApple
    ) async -> LocationResult {
        let entries: [String]
        if location.kind == .codeSignClones {
            entries = location.clones(of: goneIdentifiers)
        } else {
            switch ScanReads.listing(of: location.url) {
            case .names(let names):
                entries = names
                ScanCount.current?.add(entries.count)
            case .missing: return .found([], cutShort: nil, unreadable: [])
            case .unreadable: return .unreadable(location)
            case .holdsTooMany(let count):
                let crowded = CrowdedFolder(url: location.url, entries: count)
                return .found([], cutShort: nil, unreadable: [], crowded: [crowded])
            }
        }

        let parent = ParentAccess(location.url)
        let considered = entries.filter(location.considers(fileName:))
        let silent = await SlowRead.silentEntries(among: considered, in: location.url)
        var candidates: [Candidate] = []
        var nobodysFolders: [URL] = []
        var notLookedInto: [URL] = []
        for name in considered where !silent.contains(name) {
            guard !Task.isCancelled else { break }
            let url = location.url.appending(path: name)
            guard isAFileAFolderOrALink(url), location.kind == .temporaryItems || !FileAccess.cannotBeRemoved(url)
            else { continue }
            // What the guard refuses outright is never listed, whether an installed app claims it or not.
            guard !ProtectedData.refuses(url.path(percentEncoded: false), home: home) else { continue }
            if let named = goneApp(owningFolder: url, kind: location.kind, among: goneFolders, ownership: ownership) {
                let identifier = named.identifier
                candidates.append(Candidate(url: url, identifier: identifier, parent: parent, folder: named.folder))
                continue
            }
            var namedAfter: String?
            var listing = await orphanIdentifier(
                of: url,
                kind: location.kind,
                ownership: ownership,
                jobs: jobs,
                linkedApps: linkedApps,
                onlyWhatCameWithAnApp: listsOnlyWhatCameWithAnApp(location, userCache: userCache)
            )
            if listing == .notListed, let app = goneNames.app(named: name) {
                listing = await Self.listing(of: url, kind: location.kind, namedAfter: app, ownership: ownership)
                if case .listed = listing { namedAfter = app }
            }
            switch listing {
            case .listed(let identifier):
                candidates.append(Candidate(url: url, identifier: identifier, namedAfter: namedAfter, parent: parent))
            case .notKnown:
                notLookedInto.append(url)
            case .notListed:
                if NestedSearch.kinds.contains(location.kind), url.isRealFolder, !exclusions.excludes(url) {
                    nobodysFolders.append(url)
                }
            }
        }

        // Inside those folders a dotted name is as often a file's own (a lock, a backup, an editor's extension) as
        // an app's identifier, so only what came with an app Peel saw go is listed there, or is called for one in a
        // folder of its maker.
        let inside: NestedSearch.Findings<Candidate> = await NestedSearch.walk(
            inside: nobodysFolders,
            of: location.kind,
            limit: nestedFolderLimit,
            opening: { appsOwning($0, in: location.kind, names: goneNames) }
        ) { url, _, apps, parent, canLookInside in
            guard isAFileAFolderOrALink(url), !ProtectedData.refuses(url.path(percentEncoded: false), home: home),
                  !exclusions.excludes(url)
            else { return .pass }
            if let named = goneApp(owningFolder: url, kind: location.kind, among: goneFolders, ownership: ownership) {
                return .take(Candidate(url: url, identifier: named.identifier, parent: parent, folder: named.folder))
            }
            switch await orphanIdentifier(
                of: url, kind: location.kind, ownership: ownership, jobs: jobs, onlyWhatCameWithAnApp: true
            ) {
            case .listed(let identifier): return .take(Candidate(url: url, identifier: identifier, parent: parent))
            case .notKnown: return .notKnown
            case .notListed: break
            }
            let step = await step(
                at: url, kind: location.kind, named: goneNames, amongAppsOwningItsFolder: apps, ownership: ownership,
                parent: parent, home: home, installedByApple: installedByApple
            )
            return step ?? (canLookInside && url.isRealFolder ? .lookInside : .pass)
        }
        candidates += inside.found

        // A few walks at a time, so a few folders that never answer do not each hold the location for a whole budget.
        let walked = await candidates.map(\.url).concurrentMap(width: LeftoverScanner.concurrentMeasurements) {
            await walk($0)
        }
        let found = zip(candidates, walked).map { candidate, contents in
            (
                identifier: candidate.identifier,
                item: item(
                    at: candidate.url, kind: location.kind, contents: contents, parent: candidate.parent, home: home,
                    root: root, namedAfter: candidate.namedAfter, folder: candidate.folder, foundBelow: location.url
                )
            )
        }
        return .found(
            found,
            cutShort: inside.stoppedIn.map { SearchLocation(kind: location.kind, url: $0) },
            unreadable: (notLookedInto + inside.unreadable).map { SearchLocation(kind: location.kind, url: $0) },
            crowded: inside.crowded,
            silentEntries: silent.map { location.url.appending(path: $0) } + inside.silentEntries
        )
    }

    /// The orphaned item at `url`, with its size and newest write from its walk, held back for what it holds, where
    /// it is, and what its walk saw.
    private static func item(
        at url: URL,
        kind: SearchLocation.Kind,
        contents: FolderContents?,
        parent: ParentAccess,
        home: String,
        root: String,
        namedAfter: String? = nil,
        folder: ProductFolder? = nil,
        foundBelow: URL? = nil
    ) -> OrphanItem {
        // The item's own date changes when something is taken out of it, but not when a file inside is
        // rewritten in place, so the newest date inside comes from the walk.
        let own = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let path = url.path(percentEncoded: false)
        let requiresPrivileges = parent.requiresPrivileges(toRemove: url)
        let documents = kind == .containers ? ProtectedData.holdsAContainersDocuments(path) : .nothing
        let wallet = ProtectedData.holdsABrowserWallet(path)
        let library = ProtectedData.holdsALibrary(path)
        let work = ProtectedData.holdsWorkKeptInACache(path)
        let heldBack: HoldBack? = if kind == .temporaryItems, FileAccess.cannotBeRemoved(url) {
            .goneAtNextStartup
        } else if documents == .found {
            .holdsDocuments
        } else if ProtectedData.holds(path, home: home) || wallet == .found {
            .holdsKeys
        } else if library == .found {
            .holdsALibrary
        } else if work == .found {
            .holdsWorkKeptInACache
        } else if let nobody = parent.whyNobodyCanMove(url) {
            nobody
        } else if documents == .notKnown {
            .couldNotLookInside
        } else if [wallet, library, work].contains(.tooMany) {
            .tooManyToLookThrough
        } else if !requiresPrivileges, [wallet, library, work].contains(.notKnown) {
            .couldNotLookInside
        } else if let keptOnlyHere = KeptOnlyHere.reason(for: path, home: home, root: root) {
            keptOnlyHere
        } else if let scripts = KeptOnlyHere.reason(forScriptsIn: kind, contents: contents) {
            scripts
        } else if folder?.holdsWork(at: url) == true {
            .holdsWorkMadeWithTheApp
        } else if kind == .logs, CrashReport.isOne(url) {
            .crashReport
        } else {
            // `/Users/Shared` belongs to every account on the Mac, and the other accounts' apps are not known here.
            HoldBack.seen(in: contents) ?? contents.flatMap(KeptOnlyHere.reason(seenIn:))
                ?? (DeveloperCaches.holdsModels(path, home: home) ? .holdsModels : nil)
                ?? (kind == .sharedFolder ? .sharedWithEveryone : nil) ?? (namedAfter != nil ? .namedLikeTheApp : nil)
        }
        return OrphanItem(
            url: url,
            kind: kind,
            size: contents.flatMap { $0.couldNotBeRead ? nil : $0.size },
            modificationDate: [own, contents?.newestChange].compactMap(\.self).max(),
            requiresPrivileges: requiresPrivileges,
            heldBack: heldBack,
            namedAfter: namedAfter,
            holdsDamagedSettings: kind == .preferences && PreferenceFile.isDamaged(url),
            productFolder: folder,
            // A link in a folder of links leads into the gone app, as its group says.
            leadsTo: kind.isForLinks || !url.isSymbolicLink ? nil : url.leadsToInTheEnd,
            foundBelow: foundBelow,
            scanIdentity: ScanIdentity(ofItemAt: url),
            holdsSavedLogins: contents?.holdsSavedLogins == true
        )
    }
}

/// The folders the product files of apps Peel saw go named for their data, and the places their makers document
/// (`DocumentedPlaces`) that nothing else of theirs uses, by where they are. A folder an installed app names or
/// documents too is left out.
struct GoneFolders: Sendable {
    private let byPath: [String: (identifier: String, folder: ProductFolder)]
    private let names: Set<String>

    init(_ gone: [RememberedApp], installedApps: [InstalledApp], home: URL, tools: InstalledTools) {
        let named = Set(
            installedApps.flatMap { $0.productFolders.map(\.path) + DocumentedPlaces.of($0).map(\.place) }
                .map { $0.lowercased() }
        )
        var byPath: [String: (identifier: String, folder: ProductFolder)] = [:]
        for app in gone {
            let documented = DocumentedPlaces.of(identifier: app.bundleIdentifier)
                .filter { $0.isLeftBehind(in: home, tools: tools) }
                .map { ProductFolder(path: $0.place, proof: $0.proof) }
            for folder in (app.productFolders ?? []).compactMap(ProductFolders.believed) + documented
            where !named.contains(folder.path.lowercased()) {
                let path = PathPattern.comparablePath(of: home.appending(path: folder.path)).lowercased()
                byPath[path] = byPath[path] ?? (app.bundleIdentifier, folder)
            }
        }
        self.byPath = byPath
        names = Set(byPath.keys.compactMap { PathComponents.of($0).last })
    }

    /// The gone app whose folder `url` is, while it holds what that app writes there.
    func at(_ url: URL) -> (identifier: String, folder: ProductFolder)? {
        guard !names.isEmpty, names.contains(url.lastPathComponent.lowercased()),
              let named = byPath[PathPattern.comparablePath(of: url).lowercased()], named.folder.holdsProof(at: url)
        else { return nil }
        return named
    }
}

/// The apps macOS knows, by identifier, that claimed something during one scan.
private final class AppsKnownToMacOS: Sendable {
    private let claimed = Mutex<Set<String>>([])

    var identifiers: [String] { claimed.withLock { $0.sorted() } }

    func note(_ identifier: String) {
        _ = claimed.withLock { $0.insert(identifier) }
    }
}
