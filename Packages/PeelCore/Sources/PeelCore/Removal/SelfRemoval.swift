public import Foundation
internal import PeelPrivileged
import ServiceManagement

/// Moves Peel's own files to the Trash, and then the Peel folder, which holds History.
public enum SelfRemoval {
    /// What Remove Peel asks of the helper, the work Peel keeps running and the login item. Tests stand in for each.
    public struct Steps {
        /// Whether the helper is registered, nil when macOS does not say.
        let helperIsRegistered: () async -> Bool?
        let helperIsEnabled: () async -> Bool
        let helperMayBeChanged: () async -> Bool
        let helperAnswers: () async -> Bool
        let moveLedger: () async -> PrivilegedHelper.LedgerMove
        let ledgers: [URL]
        let uninstallHelper: () async -> HelperUninstall
        let pauseWork: () async -> Void
        let resumeWork: () async -> Void
        /// Whether Peel opens at login, nil when macOS does not say.
        let opensAtLogin: () async -> Bool?
        /// Unregisters Peel as a login item, answering as `opensAtLogin` does.
        let unregisterLoginItem: () async -> Bool?
        let registerLoginItem: () async -> Void
        /// Deletes the key History's seal is made with while Peel is in its place, keeping it to put back: nil when
        /// Peel holds no key, else whether the key is out of the keychain.
        let setHistoryKeyAside: () async -> Bool?
        /// Adds the key set aside to the keychain again, answering whether it is there.
        let putHistoryKeyBack: () async -> Bool
        /// Deletes the key History's seal is made with, answering whether it is gone.
        let forgetHistoryKey: () async -> Bool

        public init(
            helperIsRegistered: @escaping () async -> Bool?,
            helperIsEnabled: @escaping () async -> Bool,
            uninstallHelper: @escaping () async -> HelperUninstall,
            work: StandingWork
        ) {
            self.init(
                helperIsRegistered: helperIsRegistered,
                helperIsEnabled: helperIsEnabled,
                helperMayBeChanged: { await PrivilegedHelper.isAdministratorNow() },
                helperAnswers: { await PrivilegedHelper.isResponding() },
                moveLedger: { await PrivilegedHelper.moveLedgerToTrash() },
                ledgers: PrivilegedHelper.ledgerFolders,
                uninstallHelper: uninstallHelper,
                pauseWork: { await work.pause() },
                resumeWork: { await work.resume() },
                opensAtLogin: { await SelfRemoval.loginItemStatus().map(SelfRemoval.opensAtLogin) },
                unregisterLoginItem: {
                    await SelfRemoval.unregisterLoginItem {
                        try await LoginItem.changesOfTheMainApp.run(within: PrivilegedHelper.changeWait) {
                            SMAppService.mainApp.unregister(completionHandler: $0)
                        }
                    } status: {
                        await SelfRemoval.loginItemStatus()
                    }
                },
                registerLoginItem: {
                    try? await LoginItem.changesOfTheMainApp.run(within: PrivilegedHelper.changeWait) {
                        try SMAppService.mainApp.register()
                    }
                },
                setHistoryKeyAside: { await HistorySeal.setTheKeyAside() },
                putHistoryKeyBack: { await HistorySeal.putTheKeyBack() },
                forgetHistoryKey: { await HistorySeal.forgetTheKeychainKey() }
            )
        }

        init(
            helperIsRegistered: @escaping () async -> Bool?,
            helperIsEnabled: @escaping () async -> Bool,
            helperMayBeChanged: @escaping () async -> Bool,
            helperAnswers: @escaping () async -> Bool,
            moveLedger: @escaping () async -> PrivilegedHelper.LedgerMove,
            ledgers: [URL],
            uninstallHelper: @escaping () async -> HelperUninstall,
            pauseWork: @escaping () async -> Void,
            resumeWork: @escaping () async -> Void,
            opensAtLogin: @escaping () async -> Bool?,
            unregisterLoginItem: @escaping () async -> Bool?,
            registerLoginItem: @escaping () async -> Void,
            setHistoryKeyAside: @escaping () async -> Bool? = { nil },
            putHistoryKeyBack: @escaping () async -> Bool = { true },
            forgetHistoryKey: @escaping () async -> Bool = { true }
        ) {
            self.helperIsRegistered = helperIsRegistered
            self.helperIsEnabled = helperIsEnabled
            self.helperMayBeChanged = helperMayBeChanged
            self.helperAnswers = helperAnswers
            self.moveLedger = moveLedger
            self.ledgers = ledgers
            self.uninstallHelper = uninstallHelper
            self.pauseWork = pauseWork
            self.resumeWork = resumeWork
            self.opensAtLogin = opensAtLogin
            self.unregisterLoginItem = unregisterLoginItem
            self.registerLoginItem = registerLoginItem
            self.setHistoryKeyAside = setHistoryKeyAside
            self.putHistoryKeyBack = putHistoryKeyBack
            self.forgetHistoryKey = forgetHistoryKey
        }
    }

    /// How the uninstall of the helper ended.
    public enum HelperUninstall: Equatable, Sendable {
        /// macOS answered, with why the helper could not be unregistered when it said.
        case answered(failure: String?)
        /// macOS did not answer, so what it says of the helper right away is not yet what the uninstall left.
        case notAnswered
    }

    /// Unregisters Peel's login item, answering whether Peel still opens at login, nil when macOS does not say.
    /// Unregistering an item that was never registered fails too, so what counts is the status after it.
    static func unregisterLoginItem(
        _ unregister: () async throws -> Void, status: () async -> SMAppService.Status?
    ) async -> Bool? {
        do {
            try await unregister()
        } catch is SlowChange.NotAnswered {
            return nil
        } catch {}
        return await status().map(opensAtLogin)
    }

    private static func opensAtLogin(_ status: SMAppService.Status) -> Bool {
        status == .enabled || status == .requiresApproval
    }

    /// Nil while a change of the login item is on its way, and when macOS does not answer.
    private static func loginItemStatus() async -> SMAppService.Status? {
        guard !LoginItem.changesOfTheMainApp.isBusy else { return nil }
        return await SlowRead.answer(within: PrivilegedHelper.statusWait, while: { false }) { _ in
            SMAppService.mainApp.status
        }
    }

    public enum Outcome: Equatable {
        /// `linkIsGone` when the helper had already moved the link to the `peel` command to the Trash.
        case stayed(Stay, linkIsGone: Bool = false)
        /// Peel's app is in the Trash. `stayed` is what didn't go with it, the helper's ledger included, `opensAtLogin`
        /// nil when macOS did not say, and `keyStays` whether the key of History's seal is still in the keychain.
        case moved(app: TrashedItem, stayed: [TrashFailure], opensAtLogin: Bool?, keyStays: Bool)
    }

    /// Why Remove Peel would move nothing of Peel's from where it runs.
    public enum Block: Sendable, Equatable {
        case excluded
        case movedSinceItOpened
        /// Peel runs from a copy that can't be moved from where it is: on a disk that is read-only or has no Trash,
        /// inside another app, or in a folder the guard keeps, such as one that syncs.
        case copyThatCannotMove
        case locked
        case inALockedFolder
        /// Peel belongs to another account, named here, which may move it from where it is.
        case needsItsOwner(String)
        /// Neither this account nor the one Peel belongs to may move Peel from where it is, so only Finder can,
        /// asking for an administrator.
        case leftToFinder
    }

    /// What the exclusions keep of what Remove Peel would take.
    public struct Kept: Sendable, Equatable {
        /// Peel's folder, whole.
        public var folder = false
        public var inTheFolder: [URL] = []
        /// Peel's files outside its folder, its settings among them.
        public var files: [URL] = []
        public var settings = false

        public init(folder: Bool = false, inTheFolder: [URL] = [], files: [URL] = [], settings: Bool = false) {
            self.folder = folder
            self.inTheFolder = inTheFolder
            self.files = files
            self.settings = settings
        }

        /// What `stayed` once Peel moved, with the files no move was asked for, and `folder` named once when it is
        /// kept whole.
        public func among(_ stayed: [TrashFailure], folder: URL) -> [TrashFailure] {
            let reason = TrashFailure.Reason.guarded(.excluded)
            let all = stayed + files.filter(\.isThere).map { TrashFailure(url: $0, reason: reason) }
            guard self.folder else { return all }
            let path = PathPattern.comparablePath(of: folder)
            return all.filter { failure in
                failure.reason != reason
                    || !PathComponents.isPath(PathPattern.comparablePath(of: failure.url), atOrInside: path)
            } + [TrashFailure(url: folder, reason: reason)]
        }
    }

    /// A scan never lists what is excluded, so this is what a plan made without the exclusions would take.
    @concurrent
    public static func kept(
        by exclusions: Exclusions, of app: InstalledApp, installedApps: [InstalledApp], folder: URL
    ) async -> Kept {
        await kept(by: exclusions, of: app, installedApps: installedApps, folder: folder, environment: .current)
    }

    static func kept(
        by exclusions: Exclusions, of app: InstalledApp, installedApps: [InstalledApp], folder: URL,
        environment: SearchEnvironment
    ) async -> Kept {
        guard !exclusions.isEmpty else { return Kept() }
        let plan = await Uninstallation.prepare(app, installedApps: installedApps, environment: environment)
        let files = (plan.unreviewedSelection + plan.unreviewedLinks).filter { file in
            file != app.url && (exclusions.excludes(file) || exclusions.holds(file))
        }
        let settings = app.bundleIdentifier.map { settingsFile(of: $0, home: environment.homeDirectory) }
            .map(PathPattern.comparablePath)
        let keepsTheFolder = exclusions.excludes(folder)
        return Kept(
            folder: keepsTheFolder && folder.isThere,
            inTheFolder: keepsTheFolder ? [] : exclusions.places(inside: folder).filter(\.isThere),
            files: files,
            settings: files.contains { PathPattern.comparablePath(of: $0) == settings }
        )
    }

    private static func settingsFile(of identifier: String, home: URL) -> URL {
        home.appending(path: "Library/Preferences/\(identifier).plist")
    }

    /// Why Peel at `app` won't move itself, known before any plan is made. It reads the disk.
    @concurrent
    public static func blockAhead(of app: URL, exclusions: Exclusions) async -> Block? {
        blockAhead(of: app, by: RemovalGuard(environment: .current, exclusions: exclusions))
    }

    static func blockAhead(of app: URL, by removalGuard: RemovalGuard) -> Block? {
        if app.isMissing { return .movedSinceItOpened }
        let refusal = removalGuard.refusal(of: app)
        if refusal == .excluded { return .excluded }
        let whyNobodyCan = FileAccess.whyNobodyCanMove(app)
        if refusal != nil || isOnAReadOnlyVolume(app) || whyNobodyCan == .onADiskWithoutATrash
            || app.enclosingPackage != nil {
            return .copyThatCannotMove
        }
        if whyNobodyCan == .locked { return .locked }
        if whyNobodyCan == .inALockedFolder { return .inALockedFolder }
        guard FileAccess.requiresPrivilegesToRemove(app) else { return nil }
        return block(
            forAnAccountThatMayNotMove: FolderPermissions(of: app, followingALink: false),
            outOf: FolderPermissions(of: app.deletingLastPathComponent(), followingALink: true),
            account: getuid(),
            isMember: GroupMembership.isMember(_:of:),
            name: AccountRecord.name(of:)
        )
    }

    /// Who may move Peel when this account may not: the account Peel belongs to when that one may, else nobody but
    /// Finder.
    static func block(
        forAnAccountThatMayNotMove bundle: FolderPermissions?, outOf parent: FolderPermissions?, account: uid_t,
        isMember: (uid_t, gid_t) -> Bool, name: (uid_t) -> String?
    ) -> Block {
        guard let bundle, let parent else { return .leftToFinder }
        let owner = bundle.owner
        if owner != 0, owner != account,
           mayMove(bundle, outOf: parent, as: owner, isInGroup: { isMember(owner, $0) }),
           let ownersName = name(owner) {
            return .needsItsOwner(ownersName)
        }
        return .leftToFinder
    }

    /// Whether `account` may move a folder out of its parent, as `rename(2)` and `man 7 sticky` judge it: it writes
    /// in both, and a sticky parent lets only the folder's owner or the parent's do it.
    static func mayMove(
        _ bundle: FolderPermissions, outOf parent: FolderPermissions, as account: uid_t, isInGroup: (gid_t) -> Bool
    ) -> Bool {
        if parent.mode & S_ISVTX != 0, account != bundle.owner, account != parent.owner { return false }
        return parent.lets(account, write: isInGroup) && bundle.lets(account, write: isInGroup)
    }

    /// Whether `url` is on a volume mounted read-only (`statfs(2)`, `MNT_RDONLY`), which Foundation's resource value
    /// doesn't say of the startup disk.
    public static func isOnAReadOnlyVolume(_ url: URL) -> Bool {
        var info = statfs()
        return statfs(url.path(percentEncoded: false), &info) == 0 && info.f_flags & UInt32(MNT_RDONLY) != 0
    }

    /// Moves Peel's settings file to the Trash again once nothing more can write it, since a setting written while
    /// Remove Peel ran writes it back whole. Answers why it is still there, unless it is among `stayed` already.
    public static func trashSettingsWrittenAgain(
        of identifier: String, leaving stayed: [TrashFailure], exclusions: Exclusions
    ) async -> TrashFailure? {
        await trashSettingsWrittenAgain(
            of: identifier, leaving: stayed, environment: .current,
            makingTheGuard: { RemovalGuard(environment: .current, exclusions: exclusions) },
            flush: { _ = CFPreferencesAppSynchronize($0 as CFString) },
            move: { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
        )
    }

    static func trashSettingsWrittenAgain(
        of identifier: String, leaving stayed: [TrashFailure], environment: SearchEnvironment,
        makingTheGuard: @Sendable () -> RemovalGuard, flush: (String) -> Void, move: (URL) throws -> Void
    ) async -> TrashFailure? {
        flush(identifier)
        let file = settingsFile(of: identifier, home: environment.homeDirectory)
        let path = PathPattern.comparablePath(of: file)
        guard !file.isMissing, !stayed.contains(where: { PathPattern.comparablePath(of: $0.url) == path })
        else { return nil }
        if let refusal = await refusal(of: file, by: makingTheGuard) {
            return TrashFailure(url: file, reason: .guarded(refusal))
        }
        // A setting may have been written while the guard was asked. From here on nothing waits, so none is.
        flush(identifier)
        do {
            try move(file)
            return nil
        } catch {
            return TrashFailure(url: file, reason: TrashService.reason(for: error))
        }
    }

    @concurrent
    private static func refusal(
        of file: URL, by makingTheGuard: @Sendable () -> RemovalGuard
    ) async -> GuardRefusal? {
        makingTheGuard().refusal(of: file)
    }

    public enum Stay: Equatable {
        /// On this account the helper goes first, from Settings > Helper.
        case helperIsNotThisAccounts
        /// The helper is still registered. `reason` says why its uninstall failed, when it did say.
        case helperStayed(reason: String?, ledger: PrivilegedHelper.LedgerMove)
        /// The helper was registered again before Peel moved, as another account can do.
        case helperIsBack(ledger: PrivilegedHelper.LedgerMove)
        /// macOS did not say whether the helper is registered, before its uninstall or once it ended.
        case helperNotKnown(ledger: PrivilegedHelper.LedgerMove)
        /// Peel's own move was refused. `helperIsGone` when the helper was already uninstalled before it.
        case appStayed(failures: [TrashFailure], ledger: PrivilegedHelper.LedgerMove, helperIsGone: Bool = false)
    }

    /// Removes Peel: the helper, after it has moved Peel's links and its ledger, then the login item, then `urls`
    /// through `move`. The work Peel keeps running is paused from the first step, since it would write Peel's files
    /// again, and resumed when Peel stays.
    public static func remove(
        _ urls: [URL],
        links: [URL],
        app: URL,
        folder: URL,
        steps: Steps,
        using service: TrashService,
        recording record: (TrashResult) async -> Void
    ) async -> Outcome {
        // Nothing that can't be undone starts before macOS says whether the helper is registered, or while Peel's own
        // move would be refused.
        guard let helperWasRegistered = await steps.helperIsRegistered() else {
            return .stayed(.helperNotKnown(ledger: .none))
        }
        if helperWasRegistered, await !steps.helperMayBeChanged() {
            return .stayed(.helperIsNotThisAccounts)
        }
        if let refusal = await service.refusalsNow(ofApps: [app], lettingTheirProgramsRun: [app])[app] {
            return .stayed(.appStayed(failures: [TrashFailure(url: app, reason: refusal)], ledger: .none))
        }
        await steps.pauseWork()
        var ledger = PrivilegedHelper.LedgerMove.none
        var movedLinks = TrashResult()
        var loginItemIsGone = false
        func stays(_ stay: Stay) async -> Outcome {
            if loginItemIsGone { await steps.registerLoginItem() }
            await steps.resumeWork()
            return .stayed(stay, linkIsGone: !movedLinks.trashed.isEmpty)
        }
        func staysBeforeTheMove(_ stay: Stay) async -> Outcome {
            if !movedLinks.trashed.isEmpty {
                await record(TrashResult(trashed: movedLinks.trashed))
            }
            return await stays(stay)
        }
        if helperWasRegistered {
            (movedLinks, ledger) = await beforeTheHelperGoes(
                links: links,
                helperIsEnabled: await steps.helperIsEnabled(),
                using: service,
                answers: steps.helperAnswers,
                moveLedger: steps.moveLedger,
                ledgers: steps.ledgers
            )
            let uninstall = await steps.uninstallHelper()
            // A helper still registered would point into the Trash, so Peel moves only once the helper is gone.
            var isRegistered: Bool?
            if uninstall != .notAnswered { isRegistered = await steps.helperIsRegistered() }
            guard isRegistered == false else {
                guard case .answered(let failure) = uninstall, isRegistered == true || failure != nil else {
                    return await staysBeforeTheMove(.helperNotKnown(ledger: ledger))
                }
                return await staysBeforeTheMove(.helperStayed(reason: failure, ledger: ledger))
            }
        }
        let openedAtLogin = await steps.opensAtLogin()
        let opensAtLogin = await steps.unregisterLoginItem()
        loginItemIsGone = openedAtLogin == true && opensAtLogin == false
        // Asked again, since macOS can take seconds with the login item.
        guard let helperIsBack = await steps.helperIsRegistered() else {
            return await staysBeforeTheMove(.helperNotKnown(ledger: ledger))
        }
        if helperIsBack { return await staysBeforeTheMove(.helperIsBack(ledger: ledger)) }
        let keyIsAside = await steps.setHistoryKeyAside()
        let result = await move(
            urls, app: app, folder: folder, movedFirst: movedLinks.trashed, using: service, recording: record
        )
        let moved = result.trashed.first(where: { $0.originalURL == app })
        // The key seals History, so it comes back while Peel or History stays.
        let historyStays = moved == nil || !RemovalHistory.url(in: folder).isMissing
        let keyIsBack = keyIsAside == true && historyStays ? await steps.putHistoryKeyBack() : false
        guard let moved else {
            return await stays(
                .appStayed(failures: result.failures, ledger: ledger, helperIsGone: helperWasRegistered)
            )
        }
        // The helper is gone and Peel is in the Trash, so what the helper didn't take can only be removed by hand.
        let left = movedLinks.failures.map(\.url) + steps.ledgers.filter(\.isRealFolder)
        let stayed = result.failures + left.map { TrashFailure(url: $0, reason: .failed(PrivilegedHelper.leftBehind)) }
        var keyIsGone = keyIsAside == true && !keyIsBack
        if keyIsAside == nil, !historyStays {
            keyIsGone = await steps.forgetHistoryKey()
        }
        return .moved(app: moved, stayed: stayed, opensAtLogin: opensAtLogin, keyStays: !keyIsGone)
    }

    /// Moves `app` to the Trash, then the rest of `urls` once it has moved, and then `folder`, all but the Terminal
    /// settings the person's `.zshrc` and `~/.ssh/config` read, which go on working without Peel. `record` writes
    /// History into `folder` first, with `movedFirst`, what the helper moved before it went, so the record goes with
    /// it. Nothing is written after that (`PeelFolder.take`), or the folder would be created again.
    public static func move(
        _ urls: [URL],
        app: URL,
        folder: URL,
        movedFirst: [TrashedItem] = [],
        using service: TrashService,
        recording record: (TrashResult) async -> Void
    ) async -> TrashResult {
        let files = urls.filter { $0 != app }
        var result = await service.trash(
            apps: urls.filter { $0 == app },
            thenFiles: { stayed in stayed.isEmpty ? files : [] },
            usingHelperFor: [],
            lettingTheirProgramsRun: [app]
        )
        result.trashed.insert(contentsOf: movedFirst, at: 0)
        await record(result)
        guard result.trashed.contains(where: { $0.originalURL == app }) else { return result }
        PeelFolder.take(folder)
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return result }
        let terminal = ShellFile.url(in: folder).deletingLastPathComponent()
        let moved = terminal.isMissing
            ? await service.trash([folder]) : await movingTogether(folder, leaving: terminal, using: service)
        result.trashed += moved.trashed
        result.failures += moved.failures
        return result
    }

    /// Has the helper take Peel's own links in the root folders and its ledger before it is unregistered, asking it
    /// once first: a helper that cannot start would keep each request waiting, so then nothing is sent and both stay.
    static func beforeTheHelperGoes(
        links: [URL],
        helperIsEnabled: Bool,
        using service: TrashService,
        answers: () async -> Bool,
        moveLedger: () async -> PrivilegedHelper.LedgerMove,
        ledgers: [URL]
    ) async -> (links: TrashResult, ledger: PrivilegedHelper.LedgerMove) {
        guard helperIsEnabled, await answers() else {
            let reason = TrashFailure.Reason.failed(PrivilegedHelper.leftBehind)
            let left = helperIsEnabled ? links.map { TrashFailure(url: $0, reason: reason) } : []
            return (TrashResult(failures: left), ledgers.contains(where: \.isRealFolder) ? .stayed : .none)
        }
        return (await service.trash(links, usingHelperFor: Set(links)), await moveLedger())
    }

    /// Moves everything in `folder` but `kept` to the Trash gathered in a folder named Peel, so the Trash shows Peel's
    /// files as one item. The guard and the open files are asked about each entry where it is, before anything is
    /// gathered, and what was gathered goes back to its name when the gathered folder stays.
    private static func movingTogether(
        _ folder: URL, leaving kept: URL, using service: TrashService
    ) async -> TrashResult {
        let manager = FileManager.default
        let entries: [URL]
        do {
            entries = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent != kept.lastPathComponent }
        } catch {
            return TrashResult(failures: [TrashFailure(url: folder, reason: .failed(error.localizedDescription))])
        }
        let openFiles = OpenFiles()
        var stayed: [TrashFailure] = []
        var going: [URL] = []
        for entry in entries {
            if let reason = service.refusal(of: entry) ?? openFiles.refusal(of: entry, lettingItsProgramsRun: false) {
                stayed.append(TrashFailure(url: entry, reason: reason))
            } else {
                going.append(entry)
            }
        }
        let together = folder.appending(path: "Peel", directoryHint: .isDirectory)
        guard !going.isEmpty, (try? manager.createDirectory(at: together, withIntermediateDirectories: false)) != nil
        else {
            var result = going.isEmpty ? TrashResult() : await service.trashOwnFiles(going)
            result.failures += stayed
            return result
        }
        var gathered: [URL] = []
        var left: [URL] = []
        for entry in going {
            let inside = together.appending(path: entry.lastPathComponent)
            if (try? manager.moveItem(at: entry, to: inside)) != nil {
                gathered.append(entry)
            } else {
                left.append(entry)
            }
        }
        var result = await service.trashOwnFiles([together] + left)
        if let refused = result.failures.first(where: { $0.url == together }) {
            result.failures.removeAll { $0.url == together }
            for entry in gathered {
                let inside = together.appending(path: entry.lastPathComponent)
                let back = (try? manager.moveItem(at: inside, to: entry)) != nil
                result.failures.append(TrashFailure(url: back ? entry : inside, reason: refused.reason))
            }
            rmdir(together.path(percentEncoded: false))
        }
        result.failures += stayed
        return result
    }
}
