public import Foundation
import PeelPrivileged
import ServiceManagement
import Synchronization

public enum PrivilegedHelper {
    static let unavailable = "The Peel helper is not answering. Repair it in Settings > Helper."
    /// What is said of the items of a request the helper didn't answer when it answered a later one of the same move.
    static let stoppedMidway = "The Peel helper stopped during the move and then answered again. Try the move again."
    /// What Remove Peel says of what the helper didn't take before it went, once Peel is in the Trash.
    static let leftBehind = "The Peel helper could not take this with it. To remove it, choose Go > Go to Folder in Finder, enter the folder it is in, and drag it to the Trash, which asks for an administrator."
    /// What is said of an item a helper's answer leaves out, which is no sign the helper didn't answer.
    static let saidNothing = "The Peel helper said nothing about this one, so Peel does not know what became of it."
    /// What is said of an item still in its place when the helper's answer never came: a helper held up in a move
    /// may still take it, and a line written before the request brings it into History once Peel opens again.
    static let mayStillMove = "The Peel helper did not answer in time, so whether it moved this is not known. If it did, History lists it the next time Peel opens. If it is still where it was, it can be moved again."

    public enum Status: Sendable, Equatable {
        case notRegistered
        case requiresApproval
        case enabled
        /// macOS has no record of the helper: never registered on this Mac, or forgotten since. A copy signed otherwise
        /// than the one that registered it reads it so too.
        case notFound
        /// An answer Peel doesn't know.
        case unavailable

        /// Whether macOS has the helper registered: enabled, or waiting for the person's approval.
        public var isRegistered: Bool {
            self == .enabled || self == .requiresApproval
        }
    }

    /// Whether the helper can act, and if not, why.
    public enum Standing: Sendable, Equatable {
        case ready
        case notInstalled
        case waitingForApproval
        case notAnswering
        /// The helper of a newer Peel has run on this Mac, so this one serves nothing, installed or not.
        case tooOld

        public init(status: Status, isResponding: Bool?, isTooOld: Bool) {
            self = switch status {
            case _ where isTooOld: .tooOld
            case .enabled: isResponding == false ? .notAnswering : .ready
            case .requiresApproval: .waitingForApproval
            case .notRegistered, .notFound, .unavailable: .notInstalled
            }
        }
    }

    /// What came of asking to change the helper.
    public enum ChangeApproval: Sendable, Equatable {
        case approved
        case canceled
        case refused
    }

    private static var service: SMAppService {
        .daemon(plistName: HelperIdentity.launchdPlistName)
    }

    /// What macOS says of the helper, waited for with no budget on the thread that asks: read so only by
    /// `statusQuestion` and on a thread of its own inside a change. Any other read is `currentStatus()`.
    private static var status: Status {
        status(of: service.status)
    }

    public static let statusWait: TimeInterval = 2
    /// How long a change of the helper or of the login item waits for `smd`, beyond which it is not known.
    public static let changeWait: TimeInterval = 10

    /// The one question about the helper on its way at a time, made anew by each change, which makes earlier answers
    /// old.
    private static let statusQuestion = Mutex(SlowQuestion { PrivilegedHelper.status })
    /// The changes of the helper: while one macOS left unanswered is on its way, its status may still be the old one.
    static let changes = SlowChange.Lane()

    static func status(of status: SMAppService.Status) -> Status {
        switch status {
        case .notRegistered: .notRegistered
        case .requiresApproval: .requiresApproval
        case .enabled: .enabled
        case .notFound: .notFound
        @unknown default: .unavailable
        }
    }

    /// What macOS says of the helper, asked away from the caller's actor, or nil when `smd` does not answer within
    /// `statusWait` or a change of the helper is still on its way.
    @concurrent
    public static func currentStatus() async -> Status? {
        await status(after: changes)
    }

    static func status(after lane: SlowChange.Lane) async -> Status? {
        guard !lane.isBusy else { return nil }
        return await statusQuestion.withLock { $0 }.answer(within: statusWait)
    }

    /// Whether macOS says the helper is enabled. An answer that does not come counts as not enabled.
    public static func isEnabled() async -> Bool {
        await currentStatus() == .enabled
    }

    /// Returns once no change of the helper is on its way and the status asked has come.
    public static func whenStatusAnswered() async {
        await whenStatusAnswered(after: changes)
    }

    static func whenStatusAnswered(after lane: SlowChange.Lane) async {
        await lane.whenFree()
        await statusQuestion.withLock { $0 }.whenAnswered()
    }

    private static func forgetStatus() {
        statusQuestion.withLock { $0 = SlowQuestion { PrivilegedHelper.status } }
    }

    @concurrent
    public static func register() async throws {
        defer { forgetStatus() }
        try await register(
            { try await changes.run(within: changeWait) { try service.register() } },
            status: {
                guard !changes.isBusy else { return nil }
                return await SlowRead.answer(within: statusWait, while: { false }) { _ in status }
            },
            pause: { try await Task.sleep(for: .seconds(4)) }
        )
    }

    static let registrationAttempts = 4

    /// macOS refuses (`EPERM`) to register a service it has just unregistered until Background Task Management has
    /// saved the change, a few seconds after the last one, and a refusal counts as a change. So a refusal is tried
    /// again after a longer pause, while the helper reads as not registered; one turned off in Login Items waits.
    static func register(
        _ attempt: () async throws -> Void,
        status: () async -> Status?,
        pause: () async throws -> Void
    ) async throws {
        for remaining in (0..<registrationAttempts).reversed() {
            do {
                return try await attempt()
            } catch let error as NSError
                where remaining > 0 && error.domain == SMAppServiceErrorDomain && error.code == Int(EPERM) {
                guard await status() == .notRegistered else { throw error }
                try await pause()
            }
        }
    }

    public static func unregister() async throws {
        defer { forgetStatus() }
        try await changes.run(within: changeWait) { service.unregister(completionHandler: $0) }
    }

    /// Unregisters the helper and registers it again. `SMAppService` refuses to register a service that is
    /// already registered, so a helper left by an older version of Peel can only be replaced this way.
    public static func repair() async throws {
        var unregistering: (any Error)?
        do {
            try await unregister()
        } catch let unanswered as SlowChange.NotAnswered {
            throw unanswered
        } catch {
            unregistering = error
        }
        do {
            try await register()
        } catch {
            throw repairFailure(registering: error, afterUnregistering: unregistering)
        }
    }

    /// Why a repair failed. A helper that could not be unregistered is still registered, and registering it again
    /// only answers `kSMErrorAlreadyRegistered`, so the reason is what unregistering answered.
    static func repairFailure(registering: any Error, afterUnregistering unregistering: (any Error)?) -> any Error {
        let failure = registering as NSError
        guard let unregistering, failure.domain == SMAppServiceErrorDomain,
              failure.code == Int(kSMErrorAlreadyRegistered)
        else { return registering }
        return unregistering
    }

    /// True when this account is an administrator, whom the helper serves as one. Any other account needs an
    /// administrator's approval for each action (`AdministratorConsent`).
    public static var isAdministrator: Bool {
        UserAuthorization.isAdministrator(getuid())
    }

    /// `isAdministrator`, asked away from the caller's actor: the answer comes from opendirectoryd.
    @concurrent
    public static func isAdministratorNow() async -> Bool {
        isAdministrator
    }

    /// The words macOS's window shows under its own when Peel asks an administrator, in the reader's language, which
    /// the app sets: PeelCore has no catalog.
    public static var consentPrompt: String? {
        get { prompt.withLock { $0 } }
        set { prompt.withLock { $0 = newValue } }
    }

    private static let prompt = Mutex<String?>(nil)

    /// The same, when Peel asks to install, repair, or remove the helper.
    public static var changePrompt: String? {
        get { changeWords.withLock { $0 } }
        set { changeWords.withLock { $0 = newValue } }
    }

    private static let changeWords = Mutex<String?>(nil)

    /// The approval the requests of the action under way carry.
    @TaskLocal static var consent: AdministratorConsent?

    /// Runs `body` with one approval for all of its requests to the helper, asked for at the first that needs one and
    /// destroyed when `body` ends, or within an action already under way with that action's.
    public static func withOneConsent<T, E: Error>(_ body: () async throws(E) -> T) async throws(E) -> T {
        try await withOneConsent(AdministratorConsent(), body)
    }

    static func withOneConsent<T, E: Error>(
        _ made: @autoclosure () -> AdministratorConsent, _ body: () async throws(E) -> T
    ) async throws(E) -> T {
        if consent != nil { return try await body() }
        let consent = made()
        let result: Result<T, E> = await $consent.withValue(consent) {
            do throws(E) {
                return .success(try await body())
            } catch {
                return .failure(error)
            }
        }
        await consent.end()
        return try result.get()
    }

    /// Whether macOS asks an administrator before a helper this account installs can run: on macOS 27, for an account
    /// that isn't an administrator, while macOS has no record of the helper. It turns it on only in Login Items.
    public static func macOSAsksFirst(isAdministrator: Bool, status: Status) -> Bool {
        guard #available(macOS 27, *) else { return false }
        return macOSAsksFirst(isAdministrator: isAdministrator, status: status, onMacOS27: true)
    }

    static func macOSAsksFirst(isAdministrator: Bool, status: Status, onMacOS27: Bool) -> Bool {
        onMacOS27 && !isAdministrator && status == .notFound
    }

    /// Installs the helper once approved or, when `macOSAsksFirst`, at once, since macOS asks then; one macOS lets run
    /// anyway stays only once an administrator approves. Answers the approval and what was thrown.
    public static func install(
        _ register: () async throws -> Void,
        approval: () async -> ChangeApproval,
        unregister: () async throws -> Void,
        status: () async -> Status?,
        macOSAsksFirst: Bool
    ) async -> (approval: ChangeApproval, error: (any Error)?) {
        guard macOSAsksFirst else {
            do {
                return (try await changeAsAnAdministrator(register, approval: approval), nil)
            } catch {
                return (.approved, error)
            }
        }
        var thrown: (any Error)?
        do {
            try await register()
        } catch {
            thrown = error
        }
        // A status macOS does not give may be a helper it lets run, so it is asked about like one.
        let after = await status()
        guard after == .enabled || after == nil else { return (.approved, thrown) }
        let answer = await approval()
        guard answer != .approved else { return (answer, thrown) }
        do {
            try await unregister()
            return (answer, nil)
        } catch {
            return (answer, error)
        }
    }

    /// Runs `change` for an administrator, or once one approves it: macOS lets any account unregister the helper.
    @discardableResult
    public static func changeAsAnAdministrator(
        _ change: () async throws -> Void,
        approval: () async -> ChangeApproval = { await approvalToChange() }
    ) async throws -> ChangeApproval {
        let answer = await approval()
        if answer == .approved { try await change() }
        return answer
    }

    /// Approved at once for an administrator, otherwise asked in macOS's window.
    @concurrent
    public static func approvalToChange() async -> ChangeApproval {
        await approvalToChange(
            isAdministrator: { await isAdministratorNow() },
            ask: { await AdministratorConsent.approvalToChange(prompt: changePrompt) }
        )
    }

    static func approvalToChange(
        isAdministrator: () async -> Bool, ask: () async -> ChangeApproval
    ) async -> ChangeApproval {
        await isAdministrator() ? .approved : await ask()
    }

    /// Whether a newer helper has run on this Mac, read from the file it left, so nobody is offered or asked for what
    /// this one would refuse.
    @concurrent
    public static func isTooOld() async -> Bool {
        !NewestHelper().allows(CodeSigning.currentBuild)
    }

    public static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Whether any copy of Peel has registered its helper, or nil while launchd does not say. `SMAppService` answers
    /// only for the copy that asks. `launchctl print` exits with 113 when nothing registered the label.
    @concurrent
    public static func isRegisteredByAnyCopy() async -> Bool? {
        isRegistered(by: await Subprocess.run(
            "/bin/launchctl",
            ["print", "system/\(HelperIdentity.helperIdentifier)"],
            timeout: 10
        ))
    }

    static func isRegistered(by answer: Result<Subprocess.Output, Subprocess.Failure>) -> Bool? {
        switch answer {
        case .success(let output): output.status == 0
        case .failure(.timedOut): nil
        // Taken as an answer: on a Mac that lets no one run launchctl, the helper could otherwise never be installed.
        case .failure: false
        }
    }

    /// True when the helper answers over XPC with this app's protocol version and both sides pass the code
    /// signing checks.
    @concurrent
    public static func isResponding() async -> Bool {
        await isResponding(connecting: helperConnection)
    }

    static func isResponding(
        connecting connect: @escaping @Sendable () -> NSXPCConnection?,
        waitingAtMost wait: TimeInterval = answerWait,
        runningHelper: @escaping @Sendable (Date, TimeInterval) async -> pid_t? = {
            await runningHelper(startedBefore: $0, within: $1)
        },
        untilEnded: @escaping @Sendable (pid_t, TimeInterval) async -> Bool = { await ProcessEnds.ends($0, within: $1) }
    ) async -> Bool {
        // The steps between two questions run at the timers' quality too: a task that asks at a lower one resumes
        // behind Peel's busy threads, and the wait it spent there would be taken from a helper that answered.
        await Task.detached(priority: .userInitiated) {
            let deadline = ContinuousClock.now.advanced(by: .seconds(wait))
            let left = { ContinuousClock.now.duration(to: deadline) / .seconds(1) }
            let asked = Date.now
            let first = await askVersion(connecting: connect, waitingAtMost: wait)
            if first.value == HelperIdentity.protocolVersion { return true }
            guard first.value != nil || first.wasRejected else { return false }
            // A helper of another version, or one XPC turns away because an update deleted its program, is one the
            // update left running: it leaves as soon as no connection is open (`HelperLifetime`), and launchd then
            // starts the one this copy carries. Another copy's helper keeps running.
            var process = first.process
            if process == nil { process = await runningHelper(asked, left()) }
            if let process {
                guard await untilEnded(process, left()) else { return false }
            }
            return await askVersion(connecting: connect, waitingAtMost: left()).value == HelperIdentity.protocolVersion
        }.value
    }

    /// The process launchd runs the helper in, if it already ran when Peel asked at `date`: XPC names no process whose
    /// answer it turned away, launchd tells any account about a job of the system domain, and a process started later
    /// can't have answered, being the helper this copy carries, started for another question.
    @concurrent
    static func runningHelper(startedBefore date: Date, within limit: TimeInterval) async -> pid_t? {
        guard limit > 0, case .success(let output) = await Subprocess.run(
            "/bin/launchctl", ["print", "system/\(HelperIdentity.helperIdentifier)"], timeout: limit
        ) else { return nil }
        return process(in: Launchctl.answer(status: output.status, output: output.text), startedBefore: date)
    }

    static func process(
        in answer: Launchctl.Answer, startedBefore date: Date, startTime: (pid_t) -> Date? = ProcessEnds.startTime
    ) -> pid_t? {
        guard case .details(let details) = answer, let process = details.pid, let started = startTime(process),
              started < date
        else { return nil }
        return process
    }

    private static func askVersion(
        connecting connect: @escaping @Sendable () -> NSXPCConnection?,
        waitingAtMost wait: TimeInterval
    ) async -> Reply<Int?> {
        await answer(connecting: connect, waitingAtMost: wait, fallback: nil) { helper, finish in
            helper.protocolVersion { finish($0) }
        }
    }

    /// How long a request is waited for before it counts as unanswered: longer than the helper works on one request's
    /// items (`HelperRequest.timeToMove`), or than one `launchctl` run, which the helper stops after 30 seconds.
    static let requestWait: TimeInterval = 120

    /// How long the helper is given to say it is there: launchd starts a job at most once every 10 seconds
    /// (`man launchd.plist`, ThrottleInterval), and the helper itself starts in a fraction of a second.
    static let answerWait: TimeInterval = 15

    /// At utility quality these timers would wait behind any utility work queued before them.
    static let timers = DispatchQueue.global(qos: .userInitiated)

    /// Moves `urls` to the Trash in one request, so at most `HelperRequest.maximumItems` of them: the helper refuses
    /// more.
    @concurrent
    static func moveToTrash(_ urls: [URL]) async -> Moved {
        await moveToTrash(urls, connecting: helperConnection, answerWait: answerWait)
    }

    private enum MoveCame: Sendable {
        case reply(HelperTrashReply), lost, notSent
    }

    @concurrent
    static func moveToTrash(
        _ urls: [URL], connecting connect: @escaping @Sendable () -> NSXPCConnection?, answerWait wait: TimeInterval
    ) async -> Moved {
        let trash = URL.homeDirectory.appending(path: ".Trash", directoryHint: .isDirectory)
        // Read before the move, so that if the answer is lost, moved items can be found in the Trash by identity.
        let links = Dictionary(urls.map { ($0, FileIdentity.Link.of($0)) }, uniquingKeysWith: { first, _ in first })
        let paths = urls.map { $0.path(percentEncoded: false) }
        let refusing = { (sentence: String) in
            HelperTrashReply(moved: [:], failed: Dictionary(paths.map { ($0, sentence) }) { first, _ in first })
        }
        let came: MoveCame = await withHelper(
            connecting: connect, answerWait: wait, fallback: .lost, notThere: .notSent,
            refused: .reply(refusing(HelperRefusal.notAuthorized.rawValue))
        ) { helper, approval, finish in
            helper.moveItemsToTrash(
                version: HelperIdentity.protocolVersion, sentAt: HelperRequest.now, approval: approval, atPaths: paths
            ) { moved, failed in
                finish(.reply(HelperTrashReply(moved: moved, failed: failed)))
            }
        }
        return switch came {
        case .reply(let reply):
            Moved(result: Self.result(for: urls, reply: reply, links: links, trash: trash), request: .answered)
        case .lost: Moved(result: Self.result(for: urls, reply: nil, links: links, trash: trash), request: .unanswered)
        case .notSent:
            Moved(
                result: Self.result(for: urls, reply: refusing(Self.unavailable), links: links, trash: trash),
                request: .notSent
            )
        }
    }

    /// Builds the result of one request from the helper's reply. The helper moves items one by one and answers
    /// once, at the end. With no answer (the helper was uninstalled midway or crashed), the items that did move
    /// are found in the Trash by identity: History is the only way back for what the helper moved, and
    /// reporting them all as failed would leave them out of History.
    static func result(
        for urls: [URL],
        reply: HelperTrashReply?,
        links: [URL: FileIdentity.Link?],
        trash: URL
    ) -> TrashResult {
        var result = TrashResult()
        for url in urls {
            let path = url.path(percentEncoded: false)
            if let destination = reply?.moved[path] {
                let trashedURL = URL(filePath: destination)
                result.trashed.append(
                    TrashedItem(
                        originalURL: url,
                        trashedURL: trashedURL,
                        date: .now,
                        identity: .init(ofItemAt: trashedURL)
                    )
                )
            } else if reply == nil, !url.isThere, let link = links[url] ?? nil,
                      let found = TrashService.item(link, in: trash)
                          ?? TrashService.item(link, named: url.lastPathComponent, in: trash) {
                result.trashed.append(
                    TrashedItem(originalURL: url, trashedURL: found, date: .now, identity: .init(ofItemAt: found))
                )
            } else if (links[url] ?? nil) == nil, url.isMissing {
                // Nothing was there when the request went, nor is now: neither moved nor a failure.
                continue
            } else {
                let reason = reply.map { $0.failed[path] ?? Self.saidNothing } ?? Self.mayStillMove
                result.failures.append(TrashFailure(url: url, reason: .failed(reason)))
            }
        }
        return result
    }

    @concurrent
    static func runDaemonCommand(_ command: DaemonCommand, label: String) async -> LaunchdAnswer {
        await withHelper(fallback: .unanswered, refused: .failed(HelperRefusal.notAuthorized.rawValue)) {
            helper, approval, finish in
            helper.runDaemonCommand(
                version: HelperIdentity.protocolVersion,
                sentAt: HelperRequest.now,
                approval: approval,
                command: command.rawValue,
                label: label
            ) { failure in
                finish(failure.map { .failed($0) } ?? .done)
            }
        }
    }

    /// The folder the helper keeps its ledger in: root's, so only the helper can move it.
    static var ledgerFolder: URL {
        URL(filePath: HelperLedger.defaultFolder, directoryHint: .isDirectory)
    }

    /// The folders a ledger can be in: the helper's own, and an earlier helper's until a newer one takes it over.
    static var ledgerFolders: [URL] {
        [ledgerFolder, URL(filePath: HelperLedger.earlierFolder, directoryHint: .isDirectory)]
    }

    /// What became of the helper's ledger when Peel asked for it to go to the Trash.
    public enum LedgerMove: Sendable, Equatable {
        /// There was no ledger.
        case none
        case moved
        case stayed
    }

    /// Has the helper move its own ledger to this user's Trash, since nothing else can move it.
    @concurrent
    public static func moveLedgerToTrash() async -> LedgerMove {
        guard ledgerFolder.isThere else { return .none }
        // Only an administrator removes Peel, and the helper serves one with no approval.
        let failure: String? = await request(
            connecting: helperConnection, fallback: Self.unavailable, refused: Self.unavailable, approval: { Data() }
        ) { helper, _, finish in
            helper.moveLedgerToTrash(version: HelperIdentity.protocolVersion, sentAt: HelperRequest.now) { failure in
                finish(failure)
            }
        }
        return failure == nil ? .moved : .stayed
    }

    /// The team that signed the program each of the system daemons `labels` runs, keyed by label, which the helper
    /// reads as root for an account kept out of those programs' folders: nil when the helper doesn't answer.
    @concurrent
    public static func teamsOfDaemonPrograms(_ labels: [String]) async -> [String: String]? {
        // Reading asks for no approval, so the helper answers an administrator alone.
        await request(
            connecting: helperConnection, fallback: [String: String]?.none, refused: [String: String]?.none,
            approval: { Data() }
        ) { helper, _, finish in
            helper.teamsOfDaemonPrograms(version: HelperIdentity.protocolVersion, labels: labels) { teams in
                finish(teams)
            }
        }
    }

    /// Has the helper make this account's Trash on the startup disk, where macOS makes none while the home folder is
    /// on another disk. Nil once it is there, or why it isn't.
    @concurrent
    static func makeTrash() async -> String? {
        await withHelper(fallback: Self.unavailable, refused: HelperRefusal.notAuthorized.rawValue) {
            helper, approval, finish in
            helper.makeTrash(
                version: HelperIdentity.protocolVersion, sentAt: HelperRequest.now, approval: approval
            ) { failure in
                finish(failure)
            }
        }
    }

    /// What became of one request to the helper. Not sent when the helper did not answer whether it runs, or macOS did
    /// not say it runs.
    enum Request: Sendable, Equatable { case answered, unanswered, notSent }

    /// What one request to put items back came to: for each item, nil once it is back or why it stayed, and what became
    /// of the request.
    struct PutBack: Sendable {
        let left: [String?]
        let request: Request
    }

    /// What one request to move items to the Trash came to, and what became of the request.
    struct Moved: Sendable {
        var result: TrashResult
        var request: Request
    }

    private enum PutBackCame: Sendable {
        case left([String: String]), lost, notSent
    }

    /// Puts `items` back in one request, in order. More than `HelperRequest.maximumItems` are refused here, since the
    /// helper answers only for the first of them and an item it leaves out reads as back.
    @concurrent
    static func restore(_ items: [TrashedItem]) async -> PutBack {
        await restore(items, connecting: helperConnection, answerWait: answerWait)
    }

    @concurrent
    static func restore(
        _ items: [TrashedItem], connecting connect: @escaping @Sendable () -> NSXPCConnection?,
        answerWait wait: TimeInterval
    ) async -> PutBack {
        guard items.count <= HelperRequest.maximumItems else {
            return PutBack(left: items.map { _ in HelperRefusal.tooManyItems.rawValue }, request: .answered)
        }
        let trashPaths = items.map { $0.trashedURL.path(percentEncoded: false) }
        let destinations = items.map { $0.originalURL.path(percentEncoded: false) }
        let refused = Dictionary(trashPaths.map { ($0, HelperRefusal.notAuthorized.rawValue) }) { one, _ in one }
        let came: PutBackCame = await withHelper(
            connecting: connect, answerWait: wait, fallback: .lost, notThere: .notSent, refused: .left(refused)
        ) { helper, approval, finish in
            helper.restoreItems(
                version: HelperIdentity.protocolVersion,
                sentAt: HelperRequest.now,
                approval: approval,
                fromTrashPaths: trashPaths,
                toPaths: destinations
            ) { left in
                finish(.left(left))
            }
        }
        return switch came {
        case .left(let left): putBack(items, left: left)
        case .lost: putBack(items, left: nil)
        case .notSent: PutBack(left: items.map { _ in Self.unavailable }, request: .notSent)
        }
    }

    /// With no answer, an item counts as back only when it stands in its place again, known by its identity: the helper
    /// may have put back part of the request before its answer was lost.
    static func putBack(_ items: [TrashedItem], left: [String: String]?) -> PutBack {
        guard let left else {
            let left = items.map { $0.standing == .backInItsPlace ? nil : Self.saidNothing }
            return PutBack(left: left, request: .unanswered)
        }
        return PutBack(left: items.map { left[$0.trashedURL.path(percentEncoded: false)] }, request: .answered)
    }

    /// The helper's interface as Peel calls it. NSXPC checks the classes of a reply where it is decoded, which is
    /// here, so the dictionaries the trash and Put Back methods answer with are held to strings on this side: anything
    /// else would stop Peel when Swift reads them.
    static func remoteInterface() -> NSXPCInterface {
        let interface = NSXPCInterface(with: (any PeelHelperProtocol).self)
        let trash = #selector((any PeelHelperProtocol).moveItemsToTrash(version:sentAt:approval:atPaths:withReply:))
        let strings = NSSet(array: [NSDictionary.self, NSString.self]) as? Set<AnyHashable> ?? []
        for index in 0...1 {
            interface.setClasses(strings, for: trash, argumentIndex: index, ofReply: true)
        }
        let back = #selector(
            (any PeelHelperProtocol).restoreItems(version:sentAt:approval:fromTrashPaths:toPaths:withReply:)
        )
        interface.setClasses(strings, for: back, argumentIndex: 0, ofReply: true)
        let teams = #selector((any PeelHelperProtocol).teamsOfDaemonPrograms(version:labels:withReply:))
        interface.setClasses(strings, for: teams, argumentIndex: 0, ofReply: true)
        return interface
    }

    /// Sends a request that changes something with the approval of the action under way, and answers `refused` when no
    /// administrator gave one.
    private static func withHelper<T: Sendable>(
        connecting connect: @escaping @Sendable () -> NSXPCConnection? = helperConnection,
        answerWait wait: TimeInterval = answerWait,
        fallback: T,
        notThere: T? = nil,
        refused: T,
        _ body: @escaping @Sendable (any PeelHelperProtocol, Data, @escaping @Sendable (T) -> Void) -> Void
    ) async -> T {
        await withOneConsent {
            await request(
                connecting: connect, answerWait: wait, fallback: fallback, notThere: notThere, refused: refused,
                approval: { await consent?.approval() }, body
            )
        }
    }

    /// Sends a request only once the helper has answered, within its own short wait, on a connection of its own: a
    /// helper launchd keeps but cannot start never answers, and the request would wait the longest any request may.
    /// The approval is asked for only then, so nobody is asked for what can't be done. A helper that isn't there was
    /// asked nothing, which `notThere` says; without one, `fallback` does, as for a request left unanswered.
    static func request<T: Sendable>(
        connecting connect: @escaping @Sendable () -> NSXPCConnection?,
        answerWait wait: TimeInterval = answerWait,
        fallback: T,
        notThere: T? = nil,
        refused: T,
        approval: () async -> Data?,
        _ body: @escaping @Sendable (any PeelHelperProtocol, Data, @escaping @Sendable (T) -> Void) -> Void
    ) async -> T {
        guard await isResponding(connecting: connect, waitingAtMost: wait) else { return notThere ?? fallback }
        guard let approval = await approval() else { return refused }
        return await ask(connecting: connect, waitingAtMost: requestWait, fallback: fallback) { helper, finish in
            body(helper, approval, finish)
        }
    }

    /// A connection that takes only the helper's own code, or nil when Peel has no team to require.
    private static func helperConnection() -> NSXPCConnection? {
        guard let teamIdentifier = CodeSigning.currentTeam else { return nil }
        let connection = NSXPCConnection(machServiceName: HelperIdentity.machServiceName, options: .privileged)
        connection.setCodeSigningRequirement(
            CodeSigning.requirement(
                identifier: HelperIdentity.helperIdentifier, teamIdentifier: teamIdentifier, minimumBuild: nil
            )
        )
        return connection
    }

    static func ask<T: Sendable>(
        connecting connect: @escaping @Sendable () -> NSXPCConnection?,
        waitingAtMost wait: TimeInterval,
        fallback: T,
        _ body: @escaping @Sendable (any PeelHelperProtocol, @escaping @Sendable (T) -> Void) -> Void
    ) async -> T {
        await answer(connecting: connect, waitingAtMost: wait, fallback: fallback, body).value
    }

    private struct Reply<Value: Sendable>: Sendable {
        let value: Value
        /// The process that answered, which XPC names once it has accepted a message from it.
        let process: pid_t?
        /// Whether XPC turned the answer away, its sender not meeting this copy's requirement for the helper.
        let wasRejected: Bool
    }

    private static func answer<T: Sendable>(
        connecting connect: @escaping @Sendable () -> NSXPCConnection?,
        waitingAtMost wait: TimeInterval,
        fallback: T,
        _ body: @escaping @Sendable (any PeelHelperProtocol, @escaping @Sendable (T) -> Void) -> Void
    ) async -> Reply<T> {
        // XPC delivers a reply at the quality its message went out with, and never while Peel keeps every thread at
        // that quality busy, so the message goes out at the timer's quality, whatever the task that asks.
        await Task.detached(priority: .userInitiated) {
            guard let connection = connect() else { return Reply(value: fallback, process: nil, wasRejected: false) }
            connection.remoteObjectInterface = remoteInterface()
            connection.resume()
            defer { connection.invalidate() }

            let (value, wasRejected) = await withCheckedContinuation { continuation in
                let once = ResumeOnce()
                let finish: @Sendable (T, Bool) -> Void = { value, wasRejected in
                    if once.claim() {
                        continuation.resume(returning: (value, wasRejected))
                    }
                }
                // A helper that is running but never answers keeps the connection valid, and so does one launchd
                // keeps and cannot start, so only this timer ends the wait.
                timers.asyncAfter(deadline: .now() + wait) { finish(fallback, false) }
                guard
                    let helper = connection.remoteObjectProxyWithErrorHandler({ error in
                        let error = error as NSError
                        finish(fallback, error.domain == NSCocoaErrorDomain
                            && error.code == NSXPCConnectionCodeSigningRequirementFailure)
                    }) as? any PeelHelperProtocol
                else {
                    finish(fallback, false)
                    return
                }
                body(helper) { finish($0, false) }
            }
            let process = connection.processIdentifier
            return Reply(value: value, process: process > 0 ? process : nil, wasRejected: wasRejected)
        }.value
    }
}

struct HelperTrashReply: Sendable {
    let moved: [String: String]
    let failed: [String: String]
}

private final class ResumeOnce: Sendable {
    private let hasResumed = Mutex(false)

    func claim() -> Bool {
        hasResumed.withLock { hasResumed in
            defer { hasResumed = true }
            return !hasResumed
        }
    }
}
