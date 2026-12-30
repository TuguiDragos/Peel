public import Foundation
internal import PeelPrivileged

/// The files a reset can clear for an app, so the app starts fresh without being uninstalled. The app itself,
/// its launch agents and its helper tools are never part of a reset: removing them would break the app.
public struct AppReset: Sendable {
    public enum Group: String, Sendable, Hashable, CaseIterable {
        /// Settings, caches and window state. An app writes all of it again on the next launch.
        case settings
        /// Cookies and website data. Offered but never preselected, because clearing it signs the user out.
        case webData
        /// Data the app keeps for the user, such as its Application Support folder. Never preselected.
        case appData
    }

    public struct Item: Sendable, Hashable, Identifiable {
        public let url: URL
        public let kind: SearchLocation.Kind
        public let group: Group
        /// Always known: a folder that was not measured or not read is never offered, nor one holding a wallet or a
        /// repository, as the uninstall holds such a folder back.
        public let size: Int64
        /// The folder its scan walked down from to reach it, into real folders alone (`Leftover.foundBelow`).
        public var foundBelow: URL? = nil
        public var scanIdentity: ScanIdentity? = nil
        public var whyNobodyCanMove: HoldBack? = nil

        public var id: URL { url }
    }

    /// A container a reset leaves whole, since the app may keep what exists only on this Mac anywhere in it.
    public struct LeftWhole: Sendable, Hashable {
        public let url: URL
        /// Nil when it is not known.
        public let size: Int64?
        public let why: HoldBack
    }

    /// These apps' data is the user's own mail, messages, notes and photos, so it is never offered.
    static let dataIsNeverOffered: Set<String> = [
        "com.apple.mail",
        "com.apple.MobileSMS",
        "com.apple.Notes",
        "com.apple.Photos",
    ]

    /// Why an uninstall holds a container back that a reset looks past, judging each folder inside it on its own.
    static let lookedPast: Set<HoldBack> = [
        .holdsDocuments, .holdsKeys, .holdsLocalMail, .holdsMessageHistory, .holdsPasswordsOrCodes,
        .holdsVPNConnections, .holdsSignIns, .holdsTheIDOfThisMac, .holdsTorrents, .holdsWorkMadeWithTheApp,
        .holdsVirtualMachines, .couldNotLookInside,
    ]

    /// The only folders a reset clears inside a sandboxed app's container. The container also holds the user's
    /// documents, so it is never offered whole. Everything else in it stays: `Documents`, `Autosave Information`
    /// (unsaved work), `Application Support`, the app's own stores such as Stickies' notes, and the symbolic
    /// links that lead out to the home folder.
    static let containerFolders: [(path: String, group: Group, kind: SearchLocation.Kind)] = [
        ("Data/Library/Saved Application State", .settings, .savedApplicationState),
        ("Data/Library/Caches", .settings, .caches),
        ("Data/Library/Logs", .settings, .logs),
        ("Data/Library/HTTPStorages", .webData, .httpStorages),
        ("Data/Library/WebKit", .webData, .webKit),
        ("Data/Library/Cookies", .webData, .cookies),
    ]

    /// Holds the app's own plist next to symlinks to shared system preferences, so it is read file by file.
    /// `SyncedPreferences`, beside it, keeps the app's iCloud key-value store and is never touched.
    static let containerPreferenceFolder = "Data/Library/Preferences"

    public let app: InstalledApp
    public let items: [Item]
    /// True when the app's data is never offered, because it is the user's mail, messages, notes or photos.
    public let keepsAppData: Bool
    public let needsFullDiskAccess: Bool
    public var staysClosedWithFullDiskAccess = false
    /// Apart from `items`, so nothing can select one.
    public var leftWhole: [LeftWhole] = []

    public func items(in group: Group) -> [Item] {
        items.filter { $0.group == group }
    }

    /// The default selection: the settings group only, which the app rebuilds by itself.
    public var suggestedSelection: Set<URL> {
        selectable.intersection(items(in: .settings).map(\.url))
    }

    public var selectable: Set<URL> {
        Set(items.filter { $0.whyNobodyCanMove == nil }.map(\.url))
    }

    public func groups(in selection: Set<URL>) -> Set<Group> {
        Set(items.filter { selection.contains($0.url) }.map(\.group))
    }

    public func size(of selection: Set<URL>) -> SizeTotal {
        SizeTotal(items.filter { selection.contains($0.url) }.map(\.size))
    }

    /// True when moving `urls` is followed by a `defaults delete` of at least one preference domain.
    public func clearsSettings(moving urls: [URL], home: URL = .homeDirectory) -> Bool {
        !PreferenceCleanup.domains(for: urls, ownedBy: app.bundleIdentifier, home: home).isEmpty
    }

    /// What a reset did, or why it did nothing.
    public struct Outcome: Sendable {
        public enum Stop: Sendable, Equatable {
            case removalsHeld(TrashFailure.Reason)
            case settingsNotSaved(PreferenceBackup.NotSaved)
            case appOpened
        }

        public var stop: Stop?
        public var backup: URL?
        public var result = TrashResult()
        public var askedToMove = 0
        public var clearedSettings = false
        public var privacy: PrivacyReset.Result?

        /// The copy Put Settings Back takes the settings from, only once the reset cleared them.
        public var settingsToPutBack: URL? { clearedSettings ? backup : nil }
    }

    /// Copies the settings in `selection`, asks again whether the app is open, since the copy takes a moment, then
    /// moves the selection to the Trash and resets the privacy permissions when asked. Nothing starts while every move
    /// would be refused, and nothing moves when the copy fails or the app opened meanwhile. In the second case the copy
    /// goes to the Trash, since no reset happened that it could undo.
    @concurrent
    public func run(
        _ selection: Set<URL>,
        resettingPrivacy: Bool,
        exclusions: Exclusions,
        isOpen: @Sendable () async -> Bool
    ) async -> Outcome {
        let app = app
        return await run(
            selection,
            resettingPrivacy: resettingPrivacy,
            through: TrashService(exclusions: exclusions),
            isOpen: isOpen,
            save: { await PreferenceBackup.save($0, for: app, exclusions: exclusions) },
            resetPrivacy: { await PrivacyReset.reset($0) }
        )
    }

    func run(
        _ selection: Set<URL>,
        resettingPrivacy: Bool,
        through service: TrashService,
        isOpen: @Sendable () async -> Bool,
        save: @Sendable ([URL]) async -> PreferenceBackup.Saved,
        resetPrivacy: @Sendable (InstalledApp) async -> PrivacyReset.Result
    ) async -> Outcome {
        var outcome = Outcome()
        if let refusal = service.refusalOfEveryMove {
            outcome.stop = .removalsHeld(refusal)
            return outcome
        }
        // The reset was prepared before the app may have been excluded.
        if service.excludes(app) {
            outcome.stop = .removalsHeld(.guarded(.excluded))
            return outcome
        }
        let urls = selected(selection)
        switch await save(urls) {
        case .failed(let why):
            outcome.stop = .settingsNotSaved(why)
            return outcome
        case .saved(let folder):
            outcome.backup = folder
        case .nothingToSave:
            break
        }
        guard await !isOpen() else {
            if let backup = outcome.backup, await service.trashOwnFiles([backup]).failures.isEmpty {
                outcome.backup = nil
            }
            outcome.stop = .appOpened
            return outcome
        }
        outcome.result = await service.trash(
            urls, ownedBy: app.bundleIdentifier, refusing: TrashService.refusingWhatChangedSinceTheScan(items)
        )
        outcome.askedToMove = urls.count
        outcome.clearedSettings = clearsSettings(
            moving: outcome.result.trashed.map(\.originalURL),
            home: service.environment.homeDirectory
        )
        // The app stays installed, so `tccutil` still finds it after the move.
        if resettingPrivacy, app.bundleIdentifier != nil {
            outcome.privacy = await resetPrivacy(app)
        }
        return outcome
    }

    /// Returns the selected items in the order the sheet lists them. Preference domains are forgotten only after
    /// every file has moved, so the order of the files does not matter.
    public func selected(_ selection: Set<URL>) -> [URL] {
        items.map(\.url).filter(selection.contains)
    }

    static func group(for kind: SearchLocation.Kind) -> Group? {
        switch kind {
        case .preferences, .preferencesByHost, .savedApplicationState, .caches, .logs, .recentDocuments,
            .temporaryItems:
            .settings
        case .cookies, .httpStorages, .webKit, .safariWebApps:
            .webData
        case .applicationSupport, .containers, .groupContainers, .applicationScripts:
            .appData
        // A reset leaves these alone. What every account on the Mac shares is not one user's to reset, and a
        // plug-in, a framework or a copy of the app is code, not a setting.
        case .launchAgents, .launchDaemons, .privilegedHelperTools, .startupItems, .plugIns, .frameworks, .receipts,
             .homebrewReceipt, .library, .codeSignClones,
             .sharedFolder, .hiddenHomeFiles, .homeFolder, .commandLineTools, .shellCompletions, .applicationLinks,
             .nativeMessagingHosts, .elsewhere:
            nil
        }
    }

    /// Finds what a reset of `app` can clear. Only files that are certainly this app's are offered, because a
    /// reset must never touch another app's settings. Anything that needs administrator rights is left out
    /// too, since a reset is a user-level change.
    @concurrent
    public static func prepare(
        _ app: InstalledApp,
        installedApps: [InstalledApp],
        exclusions: Exclusions = .none,
        environment: SearchEnvironment = .current
    ) async -> AppReset {
        await prepare(
            app,
            installedApps: installedApps,
            exclusions: exclusions,
            environment: environment,
            measure: LeftoverScanner.walk
        )
    }

    @concurrent
    static func prepare(
        _ app: InstalledApp,
        installedApps: [InstalledApp],
        exclusions: Exclusions,
        environment: SearchEnvironment,
        measure: LeftoverScanner.Measure
    ) async -> AppReset {
        guard !exclusions.excludes(app) else {
            return AppReset(app: app, items: [], keepsAppData: false, needsFullDiskAccess: false)
        }
        let scanner = LeftoverScanner(environment: environment, exclusions: exclusions)
        let scan = await scanner.scan(app, installedApps: installedApps)
            .holdingBack(whatStaysWith: scanner.sharedUpdaters(besides: app))
            .holdingBack(theLoginsSavedIn: app)
        let keepsAppData = app.bundleIdentifier.map(dataIsNeverOffered.contains) ?? false
        // Only `certain`, never `likely`: a reset ends in `defaults delete`, and a display name or an unlisted
        // prefix may also belong to something else (an app called Yarn, and the Yarn command-line tool). Another
        // copy of the app shares its settings, and a reset waits for every copy to quit.
        let own = scan.leftovers.filter { $0.match.confidence == .certain && $0.match.sharedWith.isEmpty }
        // A container held back for the documents, a wallet's keys, or what the app keeps only on this Mac is still
        // looked into: a reset never offers what holds them, and the settings beside them are what a reset is for.
        let usable = own.filter { leftover in
            let isOffered = leftover.match.heldBack == nil
                || (leftover.match.heldBack?.cannotLeaveItsFolder == true && leftover.isMeasured)
                || (leftover.kind == .containers && leftover.match.heldBack.map(lookedPast.contains) == true)
            return isOffered && !leftover.requiresPrivileges
        }
        func offered(as kind: SearchLocation.Kind) -> Group? {
            group(for: kind).flatMap { keepsAppData && $0 == .appData ? nil : $0 }
        }

        var items = usable.compactMap { leftover -> Item? in
            guard leftover.kind != .containers, let group = offered(as: leftover.kind) else { return nil }
            return Item(
                url: leftover.url, kind: leftover.kind, group: group, size: leftover.size,
                foundBelow: leftover.foundBelow, scanIdentity: leftover.scanIdentity,
                whyNobodyCanMove: leftover.match.heldBack
            )
        }

        var isKeptOut = own.contains { leftover in
            leftover.match.heldBack == .couldNotLookInside && offered(as: leftover.kind) != nil
                && FullDiskAccess.whyUnlistable(leftover.url) == .privacy
        }
        var leftWhole: [LeftWhole] = []
        for container in usable.filter({ $0.kind == .containers }) {
            let kept = whyLeftWhole(container.url, home: environment.homeDirectory, root: environment.rootDirectory)
            if let kept {
                let size = container.isMeasured ? container.size : nil
                leftWhole.append(LeftWhole(url: container.url, size: size, why: kept))
                continue
            }
            let library = container.url.appending(path: "Data/Library", directoryHint: .isDirectory)
            // A container without `Data/Library` is a stub, not one macOS hides from Peel.
            if let refusal = FullDiskAccess.whyUnlistable(library) {
                isKeptOut = isKeptOut || refusal == .privacy
                continue
            }
            items += await itemsInside(
                container.url,
                of: app,
                exclusions: exclusions,
                home: environment.homeDirectory,
                root: environment.rootDirectory,
                foundBelow: container.foundBelow,
                measure: measure
            )
        }

        let mayBeMissing = isKeptOut && FullDiskAccess.mayBeMissing()
        return AppReset(
            app: app,
            items: items.sorted { $0.size > $1.size },
            keepsAppData: keepsAppData,
            needsFullDiskAccess: mayBeMissing,
            staysClosedWithFullDiskAccess: isKeptOut && !mayBeMissing,
            leftWhole: leftWhole
        )
    }

    static func itemsInside(
        _ container: URL,
        of app: InstalledApp,
        exclusions: Exclusions,
        home: URL,
        root: URL,
        foundBelow: URL? = nil,
        measure: LeftoverScanner.Measure
    ) async -> [Item] {
        var items: [Item] = []
        guard container.isRealFolder else { return items }
        for folder in containerFolders {
            let url = container.appending(path: folder.path, directoryHint: .isDirectory)
            guard isReached(folder.path, throughRealFoldersOf: container), !exclusions.excludes(url),
                  !exclusions.holds(url), !holdsKeys(url, home: home), !isKeptOnlyHere(url, home: home, root: root)
            else { continue }
            // What the uninstall would hold back is never offered: a wallet, a repository, backups, a virtual machine,
            // or a browser's passwords inside, or a folder that was not measured or not read.
            let identity = ScanIdentity(ofItemAt: url)
            let seen = await measure(url)
            guard let seen, HoldBack.seen(in: seen) == nil, KeptOnlyHere.reason(seenIn: seen) == nil,
                  !app.opensWebPages || !seen.holdsSavedLogins
            else { continue }
            items.append(Item(
                url: url, kind: folder.kind, group: folder.group, size: seen.size, foundBelow: foundBelow,
                scanIdentity: identity, whyNobodyCanMove: FileAccess.whyNobodyCanMove(url)
            ))
        }
        let preferences = container.appending(path: containerPreferenceFolder, directoryHint: .isDirectory)
        guard isReached(containerPreferenceFolder, throughRealFoldersOf: container) else { return items }
        // Only the file named after the app, or after the container when it is a helper's: that is the file
        // `defaults` reads. A name that merely starts the same (`com.foo.AppOther`) belongs to another app.
        let names = Set(([app.bundleIdentifier] + [container.lastPathComponent]).compactMap { $0?.lowercased() })
            .map { $0 + ".plist" }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: preferences,
            includingPropertiesForKeys: [.isSymbolicLinkKey]
        )) ?? []
        for file in contents where names.contains(file.lastPathComponent.lowercased()) {
            guard (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
                  !exclusions.excludes(file), !isKeptOnlyHere(file, home: home, root: root)
            else { continue }
            let identity = ScanIdentity(ofItemAt: file)
            let seen = await measure(file)
            guard let seen, HoldBack.seen(in: seen) == nil else { continue }
            items.append(Item(
                url: file, kind: .preferences, group: .settings, size: seen.size, foundBelow: foundBelow,
                scanIdentity: identity, whyNobodyCanMove: FileAccess.whyNobodyCanMove(file)
            ))
        }
        return items
    }

    /// Whether `path` inside `container` is a real folder reached through real folders alone, as a scan reaches what
    /// it lists, so a link among them at the move is one made since.
    private static func isReached(_ path: String, throughRealFoldersOf container: URL) -> Bool {
        var url = container
        for name in PathComponents.of(path) {
            url.append(path: name, directoryHint: .isDirectory)
            guard url.isRealFolder else { return false }
        }
        return true
    }

    /// Set where the app may keep what exists only on this Mac anywhere in the container: nothing there is offered, so
    /// Full Disk Access would show nothing more.
    static func whyLeftWhole(_ container: URL, home: URL, root: URL) -> HoldBack? {
        let library = container.appending(path: "Data/Library", directoryHint: .isDirectory)
        return whyKeptOnlyHere(library, home: home, root: root)
    }

    /// Set at or inside a place where an app may keep what exists only on this Mac (`KeptOnlyHere`).
    private static func whyKeptOnlyHere(_ url: URL, home: URL, root: URL) -> HoldBack? {
        let path = { (url: URL) in url.path(percentEncoded: false) }
        return KeptOnlyHere.reason(for: path(url), home: path(home), root: path(root))
    }

    private static func isKeptOnlyHere(_ url: URL, home: URL, root: URL) -> Bool {
        whyKeptOnlyHere(url, home: home, root: root) != nil
    }

    /// True for a folder that holds a wallet's or a key's file `ProtectedData` names, or a browser profile with a
    /// wallet in it, or one Peel can't see all through, which `RemovalGuard` would refuse to move.
    private static func holdsKeys(_ url: URL, home: URL) -> Bool {
        let path = url.path(percentEncoded: false)
        let home = home.path(percentEncoded: false)
        return ProtectedData.refuses(path, home: home) || ProtectedData.holds(path, home: home)
            || ProtectedData.holdsABrowserWallet(path) != .nothing
    }
}

extension AppReset.Item: FoundByAScan {}
