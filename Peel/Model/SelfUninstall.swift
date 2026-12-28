import AppKit
import Foundation
import Observation
import PeelCore

/// Peel removing itself: its own files and the app, once the helper and the login item are gone. The app holds one,
/// so a removal goes on, and is told, whatever page or window started it.
@Observable
final class SelfUninstall {
    private(set) var isRunning = false
    /// Where Peel's words are read once it is in the Trash: the folder of the language it was using, there, since the
    /// main bundle still names the place Peel left. Nil reads them from the main bundle.
    private(set) var words: Bundle?
    /// Why Peel would not move itself from where it runs, as last looked.
    private(set) var blockAhead: SelfRemoval.Block?
    /// How this copy of Peel is removed, nil until Peel first looks.
    private(set) var way: Way?
    private var onlyAnAdministratorMovesTheTool = false
    private var looks = OverlappingChecks()
    /// Says what came of a removal that didn't end with Peel gone: the app's own alert, which a test stands in for.
    private let tell: @MainActor (Report, _ words: Bundle?) -> Void
    private let findingTheWay: () async -> Way

    enum Report: Equatable {
        case stayed(String)
        /// Peel is in the Trash, and what stayed behind, after which Peel quits.
        case leftBehind(String)
    }

    init(
        tell: @escaping @MainActor (Report, _ words: Bundle?) -> Void = SelfUninstall.alert,
        findingTheWay: @escaping () async -> Way = SelfUninstall.wayOfThisCopy
    ) {
        self.tell = tell
        self.findingTheWay = findingTheWay
    }

    /// The alert of the app, shown wherever the person is, since the page that started the removal may be gone.
    static func alert(_ report: Report, words: Bundle?) {
        let alert = NSAlert()
        switch report {
        case .stayed(let reason):
            alert.messageText = String(localized: "Peel couldn’t remove itself.")
            alert.informativeText = reason
            alert.runModal()
        case .leftBehind(let lines):
            alert.messageText = String(localized: "Peel is in the Trash, but a few things stayed behind.", bundle: words)
            alert.informativeText = lines
            alert.addButton(withTitle: String(localized: "Quit Peel", bundle: words))
            alert.runModal()
            quit()
        }
    }

    /// Runs `removal` alone: never beside another, nor while Peel moves something, puts something back, or runs
    /// Homebrew, and a quit is refused meanwhile. What came to hold Peel since its question, `why`, is said instead.
    func runAlone(
        heldBy why: String? = nil, quitGuard: QuitGuard = .shared, _ removal: () async -> Void
    ) async {
        guard !isRunning else { return }
        if let why {
            tell(.stayed(why), words)
            return
        }
        guard !quitGuard.hasWorkUnderWay else {
            tell(.stayed(String(localized: "Peel is still moving something, putting something back, or running Homebrew. Try again once it’s done.")), words)
            return
        }
        isRunning = true
        defer { isRunning = false }
        await quitGuard.runRefusingQuit(removal)
    }

    nonisolated enum Way: Equatable, Sendable {
        /// With the command of the Homebrew that installed this copy, which goes on listing it otherwise.
        case homebrew(command: String, takesThePeelCommand: Bool)
        case removePeel
        /// Peel can't look into the Homebrew chosen in Settings, which may have installed this copy.
        case notKnown(HomebrewChoice.Refusal)
    }

    /// Reads who installed this copy from the disk, so no `brew` is run or waited for.
    @concurrent
    nonisolated static func wayOfThisCopy() async -> Way {
        let choice = await Homebrew.brewToRun()?.unrunnableChoice
        return way(origin: Homebrew.origin(of: Bundle.main.bundleURL), unrunnable: choice?.refusal)
    }

    nonisolated static func way(
        origin: Homebrew.Origin?, unrunnable: HomebrewChoice.Refusal? = nil,
        inTerminal word: (URL) -> String = Homebrew.wordForTerminal(running:)
    ) -> Way {
        guard let origin else {
            return switch unrunnable {
            case .unreadable?: .notKnown(.unreadable)
            case .diskDidNotAnswer?: .notKnown(.diskDidNotAnswer)
            default: .removePeel
            }
        }
        let link = origin.brew.deletingLastPathComponent().appending(path: "peel")
        return .homebrew(
            command: "\(word(origin.brew)) uninstall --zap --cask \(Homebrew.lastWord(naming: origin.token))",
            takesThePeelCommand: link.path(percentEncoded: false) == CommandLineTool.path
        )
    }

    /// Looks again at who installed this copy and at what would keep it where it is, which Homebrew, Finder, and the
    /// exclusions can change while Peel runs.
    func lookAhead(exclusions: Exclusions) async {
        let look = looks.start()
        var block = blockAhead
        if exclusions.isKnown {
            block = await SelfRemoval.blockAhead(of: Bundle.main.bundleURL, exclusions: exclusions)
        }
        let way = await findingTheWay()
        let onlyAnAdministratorMovesTheTool = await Self.onlyAnAdministratorMovesTheTool()
        guard !Task.isCancelled, looks.mayShow(look) else { return }
        if blockAhead != block { blockAhead = block }
        if self.way != way { self.way = way }
        if self.onlyAnAdministratorMovesTheTool != onlyAnAdministratorMovesTheTool {
            self.onlyAnAdministratorMovesTheTool = onlyAnAdministratorMovesTheTool
        }
    }

    /// What keeps Remove Peel from being chosen: its button, the words under it, and the removal itself ask this alone.
    enum Hold: Equatable {
        /// Nothing at all may move now.
        case everyMove(TrashFailure.Reason)
        case notLookedYet
        case block(SelfRemoval.Block)
        case helperNotKnown
        case helperChanging
        case helperGoesFirst
        case homebrewNotKnown(HomebrewChoice.Refusal)
        /// Until the apps are read, a file Peel shares with one of them would look like Peel's alone.
        case appsNotRead
    }

    static func hold(
        everyMove: TrashFailure.Reason?, block: SelfRemoval.Block?, helper status: PrivilegedHelper.Status?,
        isAdministrator: Bool, isChangingTheHelper: Bool, way: Way?, appsAreRead: Bool
    ) -> Hold? {
        if let everyMove { return .everyMove(everyMove) }
        guard let way else { return .notLookedYet }
        if let block { return .block(block) }
        guard let status else { return .helperNotKnown }
        if isChangingTheHelper { return .helperChanging }
        if waitsForAnAdministrator(isAdministrator: isAdministrator, status: status) { return .helperGoesFirst }
        if case .notKnown(let why) = way { return .homebrewNotKnown(why) }
        return appsAreRead ? nil : .appsNotRead
    }

    /// Whether Peel can't remove itself from this account: its helper is registered, and only an administrator may
    /// change it.
    static func waitsForAnAdministrator(isAdministrator: Bool, status: PrivilegedHelper.Status?) -> Bool {
        !isAdministrator && status?.isRegistered == true
    }

    static var helperGoesFirst: String {
        String(localized: "On this account, choose Uninstall Helper in Settings > Helper first, where an administrator enters a name and password, then choose Remove Peel.")
    }

    /// Why Remove Peel waits while macOS has not said how the helper stands.
    static var helperNotKnownYet: String {
        String(localized: "macOS has not said yet whether the Peel helper is installed.")
    }

    /// What Remove Peel's question says goes before the files: the helper while it is registered, or while macOS has
    /// not said, since every account on this Mac shares it, and the login item while it is on.
    static func whatGoesFirst(helperIsRegistered: Bool?, opensAtLogin: Bool) -> String? {
        switch (helperIsRegistered != false, opensAtLogin) {
        case (true, true):
            String(localized: "Peel removes its helper, which serves every account on this Mac, so it goes for all of them, and stops opening at login.")
        case (true, false):
            String(localized: "Peel removes its helper, which serves every account on this Mac, so it goes for all of them.")
        case (false, true): String(localized: "Peel stops opening at login.")
        case (false, false): nil
        }
    }

    /// What the exclusions keep of Peel's own files, which its question names before and its last alert after.
    static func kept(by exclusions: Exclusions, installedApps: [InstalledApp]) async -> SelfRemoval.Kept {
        guard !exclusions.isEmpty, let app = await AppLibrary.inspect(Bundle.main.bundleURL) else {
            return SelfRemoval.Kept()
        }
        return await SelfRemoval.kept(by: exclusions, of: app, installedApps: installedApps, folder: PeelFolder.url)
    }

    static var removeCommand: String {
        "sudo rm -f /usr/local/bin/peel"
    }

    /// Whether `/usr/local/bin/peel` is Peel's own tool, which only an administrator can move. For another program's
    /// `peel`, `removeCommand` would delete a file that is not Peel's.
    @concurrent
    nonisolated private static func onlyAnAdministratorMovesTheTool() async -> Bool {
        let embedded = Bundle.main.bundleURL.appending(path: "Contents/Helpers/peel")
        return CommandLineTool.standing(embedded: embedded) == .installed
            && FileAccess.requiresPrivilegesToRemove(URL(filePath: CommandLineTool.path))
    }

    func leavesCommandLineTool(helper status: PrivilegedHelper.Status) -> Bool {
        Self.leavesCommandLineTool(way: way, helper: status, needsAnAdministrator: onlyAnAdministratorMovesTheTool)
    }

    /// A link to Peel's tool that only an administrator can move stays when Homebrew removes Peel, unless its cask made
    /// it, and when Remove Peel does while the helper that would take it isn't enabled.
    static func leavesCommandLineTool(
        way: Way?, helper status: PrivilegedHelper.Status, needsAnAdministrator: Bool
    ) -> Bool {
        guard let way, needsAnAdministrator else { return false }
        if case .homebrew(_, let takesThePeelCommand) = way { return !takesThePeelCommand }
        return status != .enabled
    }

    /// What Remove Peel asks of the helper along the way. Whether it is registered comes from macOS at that moment,
    /// never from the model's last answer, which a change of the helper under way leaves behind. A helper macOS says
    /// nothing of may still be registered, so Peel does not move.
    static func steps(
        helper: HelperModel,
        work: StandingWork,
        status: @escaping () async -> PrivilegedHelper.Status? = PrivilegedHelper.currentStatus
    ) -> SelfRemoval.Steps {
        SelfRemoval.Steps(
            helperIsRegistered: { await status()?.isRegistered },
            helperIsEnabled: { await status() == .enabled },
            uninstallHelper: { await helper.uninstallForRemovePeel() },
            work: work
        )
    }

    /// Removes Peel. The plan is made first, so a plan that cannot be made leaves Peel as it was, and then
    /// `SelfRemoval.remove` takes the steps.
    func run(
        heldBy why: String?,
        installedApps: [InstalledApp],
        helper: HelperModel,
        pausing work: StandingWork,
        recording record: (TrashResult) async -> Void = { _ in }
    ) async {
        await runAlone(heldBy: why) {
            await remove(installedApps: installedApps, helper: helper, pausing: work, recording: record)
        }
    }

    private func remove(
        installedApps: [InstalledApp],
        helper: HelperModel,
        pausing work: StandingWork,
        recording record: (TrashResult) async -> Void
    ) async {
        let bundleURL = Bundle.main.bundleURL
        guard let app = await AppLibrary.inspect(bundleURL) else {
            tell(.stayed(AppInspector.whyUnreadable(bundleURL).explanation(at: bundleURL)), words)
            return
        }
        let exclusions = ExclusionsStore.shared.exclusions
        async let keptByThem = Self.kept(by: exclusions, installedApps: installedApps)
        let plan = await Uninstallation.prepare(app, installedApps: installedApps, exclusions: exclusions)
        let urls = plan.unreviewedSelection
        if urls.isEmpty {
            let block = await SelfRemoval.blockAhead(of: bundleURL, exclusions: exclusions)
            let reason = Self.explanation(
                of: block ?? .copyThatCannotMove, isAdministrator: helper.isAdministrator,
                helperIsRegistered: helper.isRegistered
            )
            tell(.stayed(reason), words)
            return
        }

        let kept = await keptByThem
        let language = Bundle.main.preferredLocalizations.first
        let outcome = await SelfRemoval.remove(
            urls,
            links: plan.unreviewedLinks,
            app: bundleURL,
            folder: PeelFolder.url,
            steps: Self.steps(helper: helper, work: work),
            using: TrashService(exclusions: exclusions),
            recording: record
        )
        guard case .moved(let moved, let notMoved, let opensAtLogin, let keyStays) = outcome else {
            if case .stayed(let stay, let linkIsGone) = outcome {
                tell(.stayed(Self.failure(for: stay, linkIsGone: linkIsGone)), words)
            }
            return
        }
        words = language.flatMap {
            Bundle(url: moved.trashedURL.appending(path: "Contents/Resources/\($0).lproj", directoryHint: .isDirectory))
        }
        _ = await DockTiles().takeOut([bundleURL], remembering: false)
        let stayed = kept.among(notMoved, folder: PeelFolder.url)
        var lines = Self.lines(of: stayed, in: words)
        lines += await Self.shellLines(namingPeelAt: bundleURL, in: words)
        if let loginItem = Self.loginItemLine(opensAtLogin: opensAtLogin, in: words) {
            lines.append(loginItem)
        }
        if keyStays {
            lines.append(String(localized: "The key named Peel History is still in your keychain: delete it in Keychain Access.", bundle: words))
        }
        // Once nothing more can write Peel's settings: the alert below is modal, and Peel then quits at once.
        if let identifier = Bundle.main.bundleIdentifier,
           let settings = await SelfRemoval.trashSettingsWrittenAgain(
               of: identifier, leaving: stayed, exclusions: exclusions
           ) {
            lines += Self.lines(of: [settings], in: words)
        }
        guard lines.isEmpty else {
            tell(.leftBehind(lines.joined(separator: "\n\n")), words)
            return
        }
        Self.quit()
    }

    /// What stayed, a paragraph for each reason with its items, in the words of `words`.
    static func lines(of stayed: [TrashFailure], in words: Bundle?) -> [String] {
        RemovalFailureAlert.underTheirReasons(
            stayed.map { stay in
                (stay.url.abbreviatedPath, { count in stay.reason.explanationOncePeelIsGone(for: count, in: words) })
            },
            limit: nil
        )
    }

    /// The lines of the shell startup files that still name Peel once it moved from `app`, such as the one that runs
    /// its command, which Peel gives an account that is not an administrator, in the words of `words`.
    static func shellLines(namingPeelAt app: URL, home: URL = .homeDirectory, in words: Bundle?) async -> [String] {
        let references = await ShellReferences.find(naming: [app], home: home)
        guard !references.isEmpty else { return [] }
        let places = references.map { String(localized: "\($0.file.abbreviatedPath), line \($0.line)", bundle: words) }
        return [String(localized: "Your shell startup files still name what moved, at \(places.formatted(.list(type: .and))). If a new Terminal window shows an error, remove or change those lines: Peel reads these files and never changes them.", bundle: words)]
    }

    /// Why Peel stays and the steps this account can take, once macOS has said whether the helper is registered.
    static func explanation(of block: SelfRemoval.Block, isAdministrator: Bool, helperIsRegistered: Bool?) -> String {
        switch (block, isAdministrator) {
        case (.excluded, _):
            String(localized: "Peel won’t move itself: it is excluded in Settings > Exclusions. Take it off the list there, then choose Remove Peel again.")
        case (.movedSinceItOpened, _):
            String(localized: "Peel has moved since it opened. Quit Peel, open it from where it is now, and choose Remove Peel again.")
        case (.copyThatCannotMove, _):
            String(localized: "Peel runs from a copy it cannot move. Quit Peel, move it to the Applications folder, open it there, and choose Remove Peel again.")
        case (.locked, _):
            String(localized: "Peel is locked. In Finder, choose File > Get Info and deselect Locked, then choose Remove Peel again.")
        case (.inALockedFolder, _):
            String(localized: "The folder Peel is in is locked. In Finder, choose File > Get Info for that folder and deselect Locked, then choose Remove Peel again.")
        case (.needsItsOwner(let owner), true):
            String(localized: "Peel will not move itself from here: it belongs to the account \(owner). Log in to that account and choose Remove Peel there. Dragging Peel to the Trash in Finder leaves its helper, its login item, and its files behind.")
        case (.needsItsOwner, false), (.leftToFinder, _):
            switch helperIsRegistered {
            case true? where isAdministrator:
                String(localized: "Peel will not move itself from here: this account is not allowed to move it. Choose Uninstall Helper in Settings > Helper first, then quit Peel and drag it to the Trash in Finder, which asks for an administrator name and password. The files Peel keeps in this account stay behind, and so does its login item while “Open Peel at login” is on.")
            case true?:
                String(localized: "Peel will not move itself from here: this account is not allowed to move it. Choose Uninstall Helper in Settings > Helper first, where an administrator enters a name and password, then quit Peel and drag it to the Trash in Finder, which asks for an administrator too. The files Peel keeps in this account stay behind, and so does its login item while “Open Peel at login” is on.")
            case false?:
                String(localized: "Peel will not move itself from here: this account is not allowed to move it. Quit Peel and drag it to the Trash in Finder, which asks for an administrator name and password. The files Peel keeps in this account stay behind, and so does its login item while “Open Peel at login” is on.")
            case nil:
                helperNotKnownYet
            }
        }
    }

    /// What Remove Peel says of its login item once Peel is in the Trash, nil when the item is gone.
    static func loginItemLine(opensAtLogin: Bool?, in words: Bundle?) -> String? {
        switch opensAtLogin {
        case true?:
            String(localized: "Peel is still set to open at login: remove it in System Settings > General > Login Items & Extensions.", bundle: words)
        case nil:
            String(localized: "macOS did not say whether Peel still opens at login. If System Settings > General > Login Items & Extensions lists it, remove it there.", bundle: words)
        case false?:
            nil
        }
    }

    static func failure(for stay: SelfRemoval.Stay, linkIsGone: Bool = false) -> String {
        let link = String(localized: "The link to the peel command is in the Trash. Settings > General has the command that makes it again.")
        return linkIsGone ? "\(reason(for: stay))\n\n\(link)" : reason(for: stay)
    }

    private static func reason(for stay: SelfRemoval.Stay) -> String {
        func said(_ reason: String, _ ledger: PrivilegedHelper.LedgerMove) -> String {
            ledger == .moved ? "\(reason)\n\n\(ledgerInTheTrash)" : reason
        }
        switch stay {
        case .helperIsNotThisAccounts:
            return helperGoesFirst
        case .helperStayed(let reason, let ledger):
            return said(reason ?? String(localized: "The Peel helper could not be removed, so Peel stayed where it was."), ledger)
        case .helperIsBack(let ledger):
            return said(String(localized: "The Peel helper was installed again before Peel could move, so Peel stayed where it was. Choose Remove Peel again."), ledger)
        case .helperNotKnown(let ledger):
            return said(String(localized: "macOS did not say whether the Peel helper is installed, so Peel stayed where it was. Try again in a moment."), ledger)
        case .appStayed(let failures, let ledger, let helperIsGone):
            let lines = RemovalFailureAlert.underTheirReasons(
                failures.map { ($0.url.abbreviatedPath, $0.reason.explanation(for:)) }, limit: nil
            )
            let helper = helperIsGone
                ? [String(localized: "The Peel helper is already removed, for every account. Install it again in Settings > Helper.")]
                : []
            return (lines + (ledger == .moved ? [ledgerInTheTrash] : []) + helper).joined(separator: "\n\n")
        }
    }

    /// Said when Peel stays after the helper's ledger went to the Trash, where it became the person's, so the helper
    /// never believes it again.
    private static var ledgerInTheTrash: String {
        String(localized: "The Peel helper keeps a record of what it moves, and that record is already in the Trash. History can no longer put back what the helper moved, but you can drag it out of the Trash in Finder.")
    }

    /// Exits at once with `_exit`: `NSApp.terminate` would let AppKit write the window's frame and saved state again,
    /// and `exit` runs the handlers that write the cookie store at exit, all of which were just removed.
    static func quit() {
        _exit(EXIT_SUCCESS)
    }
}
