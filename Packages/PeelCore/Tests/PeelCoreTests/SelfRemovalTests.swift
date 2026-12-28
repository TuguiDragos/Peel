import Foundation
import Security
@testable import PeelCore
import PeelPrivileged
import ServiceManagement
import Synchronization
import Testing

private actor HelperRequests {
    private(set) var sent: [URL] = []
    private(set) var ledgerMoves = 0
    private(set) var questions = 0

    func send(_ urls: [URL]) { sent += urls }
    func moveLedger() { ledgerMoves += 1 }
    func ask() { questions += 1 }
}

/// Whether macOS says that Peel opens at login, before Remove Peel unregisters its login item and after it.
struct LoginItemAnswers: Sendable {
    var before: Bool?
    var after: Bool?
}

private actor StepLog {
    private(set) var steps: [String] = []
    private(set) var recorded: [TrashResult] = []
    private(set) var helperIsRegistered: Bool?
    private(set) var askedIsRegistered = 0
    private let helperStays: Bool
    private let macOSSaysAfterwards: Bool
    private let uninstallIsAnswered: Bool
    private let onceTheLoginItemIsGone: Bool?
    private let loginItem: LoginItemAnswers

    init(
        helperIsRegistered: Bool?, helperStays: Bool = false, macOSSaysAfterwards: Bool = true,
        uninstallIsAnswered: Bool = true, onceTheLoginItemIsGone: Bool? = false,
        loginItem: LoginItemAnswers = LoginItemAnswers(before: false, after: false)
    ) {
        self.helperIsRegistered = helperIsRegistered
        self.helperStays = helperStays
        self.macOSSaysAfterwards = macOSSaysAfterwards
        self.uninstallIsAnswered = uninstallIsAnswered
        self.onceTheLoginItemIsGone = onceTheLoginItemIsGone
        self.loginItem = loginItem
    }

    func note(_ step: String) { steps.append(step) }
    func record(_ result: TrashResult) { recorded.append(result) }

    func askIsRegistered() -> Bool? {
        askedIsRegistered += 1
        return helperIsRegistered
    }

    func opensAtLogin() -> Bool? { loginItem.before }

    func unregisterLoginItem() -> Bool? {
        steps.append("login item")
        helperIsRegistered = onceTheLoginItemIsGone
        return loginItem.after
    }

    func uninstallHelper() -> SelfRemoval.HelperUninstall {
        steps.append("uninstall helper")
        guard uninstallIsAnswered else { return .notAnswered }
        helperIsRegistered = macOSSaysAfterwards ? helperStays : nil
        return .answered(failure: helperStays ? "Not allowed." : nil)
    }
}

struct SelfRemovalTests {
    private func blockAhead(of app: URL, exclusions: Exclusions = .none) -> SelfRemoval.Block? {
        SelfRemoval.blockAhead(of: app, by: RemovalGuard(environment: .current, exclusions: exclusions))
    }

    @Test func knowsAheadThatACopyPeelRunsFromCannotMove() throws {
        let directory = try TemporaryDirectory()
        let readOnly = URL(filePath: "/System/Applications/Calculator.app")

        let app = try directory.directory("Applications/Peel.app")

        #expect(blockAhead(of: app) == nil)
        #expect(blockAhead(of: readOnly) == .copyThatCannotMove)
        #expect(blockAhead(of: readOnly, exclusions: Exclusions(paths: [readOnly])) == .excluded)
        #expect(blockAhead(of: try directory.directory("Suite.app/Contents/Peel.app")) == .copyThatCannotMove)
        let synced = RemovalGuard(environment: .current, syncKeeper: { _ in .cloud })
        #expect(SelfRemoval.blockAhead(of: app, by: synced) == .copyThatCannotMove)
        #expect(SelfRemoval.isOnAReadOnlyVolume(readOnly))
        #expect(!SelfRemoval.isOnAReadOnlyVolume(directory.url))
    }

    @Test func knowsAheadThatTheExclusionsKeepPeel() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("Applications/Peel.app")
        let info = try PropertyListEncoder().encode(["CFBundleIdentifier": "org.example.peel"])
        _ = try directory.file("Applications/Peel.app/Contents/Info.plist", contents: info)

        #expect(blockAhead(of: app, exclusions: Exclusions(bundleIdentifiers: ["org.example.other"])) == nil)
        #expect(blockAhead(of: app, exclusions: Exclusions(bundleIdentifiers: ["org.example.peel"])) == .excluded)
        #expect(blockAhead(of: app, exclusions: Exclusions(paths: [app])) == .excluded)
        #expect(blockAhead(of: app, exclusions: Exclusions(paths: [app.deletingLastPathComponent()])) == .excluded)
    }

    @Test func knowsAheadThatALockKeepsPeelUntilItIsTakenOff() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("Applications/Peel.app")
        let path = app.path(percentEncoded: false)
        let folder = app.deletingLastPathComponent().path(percentEncoded: false)

        #expect(chflags(path, UInt32(UF_IMMUTABLE)) == 0)
        #expect(blockAhead(of: app) == .locked)
        #expect(chflags(path, 0) == 0 && chflags(folder, UInt32(UF_IMMUTABLE)) == 0)
        #expect(blockAhead(of: app) == .inALockedFolder)
        #expect(chflags(folder, 0) == 0)
        #expect(blockAhead(of: app) == nil)
    }

    @Test func knowsAheadThatPeelMovedSinceItOpened() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("Downloads/Peel.app")
        #expect(blockAhead(of: app) == nil)
        try FileManager.default.moveItem(at: app, to: directory.url.appending(path: "Peel.app"))
        #expect(blockAhead(of: app) == .movedSinceItOpened)
    }

    private func service(
        in directory: borrowing TemporaryDirectory,
        exclusions: Exclusions = .none,
        refusingPeel: Bool = false
    ) throws -> TrashService {
        let trash = try directory.directory("Trash")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        return TrashService(environment: environment, exclusions: exclusions) { url in
            guard !refusingPeel || url.lastPathComponent != "Peel.app" else { throw POSIXError(.EPERM) }
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
    }

    private func paths(_ urls: [URL]) -> Set<String> {
        Set(urls.map(PathPattern.comparablePath))
    }

    private func steps(
        _ log: StepLog,
        in directory: borrowing TemporaryDirectory,
        helperMayBeChanged: Bool = true,
        ledgerMove: PrivilegedHelper.LedgerMove = .moved,
        setHistoryKeyAside: @escaping () async -> Bool? = { nil },
        putHistoryKeyBack: @escaping () async -> Bool = { true },
        forgetHistoryKey: @escaping () async -> Bool = { true }
    ) -> SelfRemoval.Steps {
        SelfRemoval.Steps(
            helperIsRegistered: { await log.askIsRegistered() },
            helperIsEnabled: { await log.helperIsRegistered == true },
            helperMayBeChanged: { helperMayBeChanged },
            helperAnswers: { true },
            moveLedger: { await log.note("move ledger"); return ledgerMove },
            ledgers: ["org.example.helper.ledger", "org.example.helper"].map {
                directory.url.appending(path: "root/var/db/\($0)", directoryHint: .isDirectory)
            },
            uninstallHelper: { await log.uninstallHelper() },
            pauseWork: { await log.note("pause") },
            resumeWork: { await log.note("resume") },
            opensAtLogin: { await log.opensAtLogin() },
            unregisterLoginItem: { await log.unregisterLoginItem() },
            registerLoginItem: { await log.note("login item again") },
            setHistoryKeyAside: setHistoryKeyAside,
            putHistoryKeyBack: putHistoryKeyBack,
            forgetHistoryKey: forgetHistoryKey
        )
    }

    @Test func removesPeelOnceItsHelperAndLoginItemAreGone() async throws {
        let directory = try TemporaryDirectory()
        let requests = HelperRequests()
        let log = StepLog(helperIsRegistered: true, loginItem: LoginItemAnswers(before: true, after: false))
        let app = try directory.directory("home/Applications/Peel.app")
        let cache = try directory.directory("home/Library/Caches/com.example.peel")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let link = try directory.file("home/bin/peel")

        let outcome = await SelfRemoval.remove(
            [cache, app],
            links: [link],
            app: app,
            folder: folder,
            steps: steps(log, in: directory),
            using: try service(in: directory, sendingTo: requests)
        ) { await log.record($0) }

        #expect(await log.steps == ["pause", "move ledger", "uninstall helper", "login item"])
        #expect(paths(await requests.sent) == paths([link]))
        guard case .moved(let moved, let stayed, let opensAtLogin, _) = outcome else {
            Issue.record("Peel stayed: \(outcome)")
            return
        }
        #expect(paths([moved.originalURL]) == paths([app]))
        #expect(stayed.isEmpty)
        #expect(opensAtLogin == false)
        let recorded = await log.recorded.flatMap(\.trashed).map(\.originalURL)
        #expect(paths(recorded) == paths([link, app, cache]))
        #expect(!folder.isThere)
    }

    @Test(arguments: [true, false])
    func setsTheKeyOfHistorysSealAsideWhilePeelIsStillInItsPlace(keyGoes: Bool) async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let history = try directory.file("home/Library/Application Support/Peel/removals.json")
        let calls = Mutex<[String]>([])
        let steps = steps(
            StepLog(helperIsRegistered: false),
            in: directory,
            setHistoryKeyAside: {
                calls.withLock { $0.append("aside, app \(app.isThere), history \(history.isThere)") }
                return keyGoes
            },
            putHistoryKeyBack: { calls.withLock { $0.append("back") }; return true },
            forgetHistoryKey: { calls.withLock { $0.append("forget") }; return true }
        )

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps, using: try service(in: directory)
        ) { _ in }

        guard case .moved(_, _, _, let keyStays) = outcome else {
            Issue.record("Peel stayed: \(outcome)")
            return
        }
        #expect(keyStays == !keyGoes)
        #expect(calls.withLock { $0 } == ["aside, app true, history true"])
        #expect(!history.isThere)
    }

    @Test func putsTheKeyOfHistorysSealBackWhenPeelStays() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let trash = try directory.directory("Trash")
        let service = TrashService(environment: SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )) { url in
            guard url.lastPathComponent != "Peel.app" else { throw POSIXError(.EPERM) }
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        let calls = Mutex<[String]>([])
        let steps = steps(
            StepLog(helperIsRegistered: false),
            in: directory,
            setHistoryKeyAside: { calls.withLock { $0.append("aside") }; return true },
            putHistoryKeyBack: { calls.withLock { $0.append("back") }; return true },
            forgetHistoryKey: { calls.withLock { $0.append("forget") }; return true }
        )

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps, using: service
        ) { _ in }

        let refused = TrashFailure(url: app, reason: .notPermitted)
        #expect(outcome == .stayed(.appStayed(failures: [refused], ledger: .none)))
        #expect(calls.withLock { $0 } == ["aside", "back"])
    }

    @Test(arguments: [true, false])
    func putsTheKeyOfHistorysSealBackWhileHistoryStays(keyComesBack: Bool) async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let history = try directory.file("home/Library/Application Support/Peel/removals.json")
        let program = try directory.runningProgram("home/Library/Application Support/Peel/Tools/runner")
        defer { program.terminate() }
        let calls = Mutex<[String]>([])
        let steps = steps(
            StepLog(helperIsRegistered: false),
            in: directory,
            setHistoryKeyAside: { calls.withLock { $0.append("aside") }; return true },
            putHistoryKeyBack: { calls.withLock { $0.append("back") }; return keyComesBack },
            forgetHistoryKey: { calls.withLock { $0.append("forget") }; return true }
        )

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps, using: try service(in: directory)
        ) { _ in }

        guard case .moved(_, let stayed, _, let keyStays) = outcome else {
            Issue.record("Peel stayed: \(outcome)")
            return
        }
        #expect(paths(stayed.map(\.url)) == paths([folder]))
        #expect(history.isThere)
        #expect(keyStays == keyComesBack)
        #expect(calls.withLock { $0 } == ["aside", "back"])
    }

    @Test(arguments: [true, false])
    func forgetsAKeyPeelCouldNotReadOnceHistoryIsInTheTrash(keyGoes: Bool) async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let history = try directory.file("home/Library/Application Support/Peel/removals.json")
        let historyWasThere = Mutex<[Bool]>([])
        let steps = steps(StepLog(helperIsRegistered: false), in: directory, forgetHistoryKey: {
            historyWasThere.withLock { $0.append(history.isThere) }
            return keyGoes
        })

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps, using: try service(in: directory)
        ) { _ in }

        guard case .moved(_, _, _, let keyStays) = outcome else {
            Issue.record("Peel stayed: \(outcome)")
            return
        }
        #expect(keyStays == !keyGoes)
        #expect(historyWasThere.withLock { $0 } == [false])
    }

    @Test func keepsTheKeyOfHistorysSealWhileHistoryStays() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let history = try directory.file("home/Library/Application Support/Peel/removals.json")
        let program = try directory.runningProgram("home/Library/Application Support/Peel/Tools/runner")
        defer { program.terminate() }
        let asked = Mutex(0)
        let steps = steps(StepLog(helperIsRegistered: false), in: directory, forgetHistoryKey: {
            asked.withLock { $0 += 1 }
            return true
        })

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps, using: try service(in: directory)
        ) { _ in }

        guard case .moved(_, let stayed, _, let keyStays) = outcome else {
            Issue.record("Peel stayed: \(outcome)")
            return
        }
        #expect(paths(stayed.map(\.url)) == paths([folder]))
        #expect(history.isThere)
        #expect(keyStays)
        #expect(asked.withLock { $0 } == 0)
    }

    @Test func theKeyIsFoundByItsServiceAndAccountAndNeverByItsName() {
        let query = KeychainKey.query
        #expect(Set(query.keys) == [kSecClass as String, kSecAttrService as String, kSecAttrAccount as String])
        #expect(query[kSecAttrService as String] as? String == "com.tuguidragos.Peel.History")
        #expect(query[kSecAttrAccount as String] as? String == "seal")
    }

    @MainActor
    @Test func trashesTheSettingsFileASettingWroteBackOnceNothingMoreCanWrite() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("home/Library/Preferences/org.example.peel.plist")
        let trash = try directory.directory("Trash"), environment = settingsEnvironment(in: directory)
        var steps: [String] = []
        let wasTheMainThread = Mutex<Bool?>(nil)

        let stayed = await SelfRemoval.trashSettingsWrittenAgain(
            of: "org.example.peel",
            leaving: [],
            environment: environment,
            makingTheGuard: {
                wasTheMainThread.withLock { $0 = Thread.isMainThread }
                return RemovalGuard(environment: environment)
            },
            flush: { steps.append("flush \($0)") },
            move: {
                steps.append("move \($0.lastPathComponent)")
                try FileManager.default.moveItem(at: $0, to: trash.appending(path: $0.lastPathComponent))
            }
        )

        #expect(stayed == nil)
        #expect(steps == ["flush org.example.peel", "flush org.example.peel", "move org.example.peel.plist"])
        #expect(wasTheMainThread.withLock { $0 } == false, "a silent disk would hold the window")
        #expect(!file.isThere)
    }

    @Test func answersTheSettingsFileThatCouldNotBeMovedSoItIsNamedAmongWhatStayed() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("home/Library/Preferences/org.example.peel.plist")
        let environment = settingsEnvironment(in: directory)

        let stayed = await SelfRemoval.trashSettingsWrittenAgain(
            of: "org.example.peel",
            leaving: [],
            environment: environment,
            makingTheGuard: { RemovalGuard(environment: environment) },
            flush: { _ in },
            move: { _ in throw CocoaError(.fileWriteNoPermission) }
        )

        #expect(stayed == TrashFailure(url: file, reason: .notPermitted))
        #expect(file.isThere)
    }

    @Test func saysWhatTheExclusionsKeepOfWhatRemovePeelWouldTake() async throws {
        let directory = try TemporaryDirectory()
        let environment = settingsEnvironment(in: directory).knowing(copies: [])
        let app = InstalledApp(
            url: try directory.directory("home/Applications/Peel.app"), bundleIdentifier: "org.example.peel",
            name: "Peel"
        )
        let settings = try directory.file("home/Library/Preferences/org.example.peel.plist")
        let page = try directory.file("home/Library/Caches/org.example.peel/page.bin")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let history = try directory.file("home/Library/Application Support/Peel/removals.json")
        func kept(_ paths: [URL]) async -> SelfRemoval.Kept {
            await SelfRemoval.kept(
                by: Exclusions(paths: Set(paths)), of: app, installedApps: [app], folder: folder,
                environment: environment
            )
        }
        func paths(_ urls: [URL]) -> [String] { urls.map { PathPattern.comparablePath(of: $0) }.sorted() }

        #expect(await kept([]) == SelfRemoval.Kept())
        let nothingOfPeels = [URL(filePath: "/Users/Shared/Elsewhere"), folder.appending(path: "gone")]
        #expect(await kept(nothingOfPeels) == SelfRemoval.Kept())

        let preferences = await kept([settings.deletingLastPathComponent()])
        #expect(preferences.settings && !preferences.folder)
        #expect(paths(preferences.files) == paths([settings]))
        let insideTheCache = await kept([page])
        #expect(!insideTheCache.settings)
        #expect(paths(insideTheCache.files) == paths([page.deletingLastPathComponent()]))
        let insideTheFolder = await kept([history])
        #expect(!insideTheFolder.folder && insideTheFolder.files.isEmpty)
        #expect(paths(insideTheFolder.inTheFolder) == paths([history]))
        let whole = await kept([folder.deletingLastPathComponent(), settings])
        #expect(whole.folder && whole.settings && whole.inTheFolder.isEmpty)
        #expect(paths(whole.files) == paths([settings]))
    }

    @Test func namesWhatTheExclusionsKeptOnceAmongWhatStayed() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Application Support/Peel")
        let cache = try directory.directory("Caches/org.example.peel")
        let excluded = TrashFailure.Reason.guarded(.excluded)
        let lock = TrashFailure(url: folder.appending(path: "removals.json.lock"), reason: .locked)
        let stayed = ["removals.json", "exclusions.json"]
            .map { TrashFailure(url: folder.appending(path: $0), reason: excluded) } + [lock]
        let gone = directory.url.appending(path: "Caches/gone")

        let whole = SelfRemoval.Kept(folder: true, files: [cache, gone])
        #expect(whole.among(stayed, folder: folder) == [
            lock, TrashFailure(url: cache, reason: excluded), TrashFailure(url: folder, reason: excluded),
        ])
        #expect(SelfRemoval.Kept(files: [cache]).among(stayed, folder: folder)
            == stayed + [TrashFailure(url: cache, reason: excluded)])
    }

    @Test(arguments: ["stayed", "missing"])
    func leavesASettingsFileThatStayedOrIsNotThere(because reason: String) async throws {
        let directory = try TemporaryDirectory()
        let file = directory.url.appending(path: "home/Library/Preferences/org.example.peel.plist")
        if reason != "missing" { _ = try directory.file("home/Library/Preferences/org.example.peel.plist") }
        var moved: [URL] = []
        let environment = settingsEnvironment(in: directory)

        let stayed = await SelfRemoval.trashSettingsWrittenAgain(
            of: "org.example.peel",
            leaving: reason == "stayed" ? [TrashFailure(url: file, reason: .notPermitted)] : [],
            environment: environment,
            makingTheGuard: { RemovalGuard(environment: environment) },
            flush: { _ in },
            move: { moved.append($0) }
        )

        #expect(stayed == nil)
        #expect(moved.isEmpty)
        #expect(file.isThere == (reason != "missing"))
    }

    @Test func namesTheSettingsFileTheExclusionsKeep() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("home/Library/Preferences/org.example.peel.plist")
        let environment = settingsEnvironment(in: directory)
        var moved: [URL] = []

        let stayed = await SelfRemoval.trashSettingsWrittenAgain(
            of: "org.example.peel",
            leaving: [],
            environment: environment,
            makingTheGuard: { RemovalGuard(environment: environment, exclusions: Exclusions(paths: [file])) },
            flush: { _ in },
            move: { moved.append($0) }
        )

        #expect(stayed == TrashFailure(url: file, reason: .guarded(.excluded)))
        #expect(moved.isEmpty && file.isThere)
    }

    private func settingsEnvironment(in directory: borrowing TemporaryDirectory) -> SearchEnvironment {
        SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
    }

    @Test func removesPeelWithNoHelperRegistered() async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: false)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps(log, in: directory),
            using: try service(in: directory)
        ) { _ in }

        #expect(await log.steps == ["pause", "login item"])
        guard case .moved(_, let stayed, _, _) = outcome else {
            Issue.record("Peel stayed: \(outcome)")
            return
        }
        #expect(stayed.isEmpty)
    }

    /// The second folder is where an earlier helper kept its ledger, and where a newer one leaves a file, which stays.
    @Test(arguments: [
        [], ["org.example.helper.ledger"], ["org.example.helper"], ["org.example.helper.ledger", "org.example.helper"],
    ])
    func saysWhichLedgersStayWhenTheHelperWasUninstalledFirst(_ names: [String]) async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: false)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let ledgers = try names.map { try directory.directory("root/var/db/\($0)") }
        if !names.contains("org.example.helper") { try directory.file("root/var/db/org.example.helper") }

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps(log, in: directory),
            using: try service(in: directory)
        ) { _ in }

        guard case .moved(_, let stayed, _, _) = outcome else {
            Issue.record("Peel stayed: \(outcome)")
            return
        }
        #expect(stayed == ledgers.map { TrashFailure(url: $0, reason: .failed(PrivilegedHelper.leftBehind)) })
        #expect(ledgers.filter(\.isThere) == ledgers)
    }

    @Test func whatTheHelperDidNotTakeBeforeItWentSaysHowToRemoveIt() async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: true)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let ledger = try directory.directory("root/var/db/org.example.helper")

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder,
            steps: steps(log, in: directory, ledgerMove: .stayed), using: try service(in: directory)
        ) { _ in }

        guard case .moved(_, let stayed, _, _) = outcome else {
            Issue.record("Peel stayed: \(outcome)")
            return
        }
        #expect(stayed == [TrashFailure(url: ledger, reason: .failed(PrivilegedHelper.leftBehind))])
    }

    @Test func anAccountThatCannotChangeTheHelperLeavesPeelAsItWas() async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: true)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps(log, in: directory, helperMayBeChanged: false),
            using: try service(in: directory)
        ) { _ in }

        #expect(outcome == .stayed(.helperIsNotThisAccounts))
        #expect(await log.steps.isEmpty)
        #expect(app.isThere)
    }

    @Test func aHelperMacOSSaysNothingOfOnceItsUninstallEndsKeepsPeelWhereItWasAndSaysSo() async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: true, macOSSaysAfterwards: false)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps(log, in: directory),
            using: try service(in: directory)
        ) { _ in }

        #expect(outcome == .stayed(.helperNotKnown(ledger: .moved)))
        #expect(await log.steps == ["pause", "move ledger", "uninstall helper", "resume"])
        #expect(app.isThere)
    }

    @Test func anUninstallMacOSDidNotAnswerTakesNoStatusReadRightAfterAsWhatItLeft() async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: true, uninstallIsAnswered: false)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps(log, in: directory),
            using: try service(in: directory)
        ) { _ in }

        #expect(outcome == .stayed(.helperNotKnown(ledger: .moved)))
        #expect(await log.askedIsRegistered == 1)
        #expect(app.isThere)
    }

    @Test func aLoginItemMacOSDidNotUnregisterInTimeIsNotKnown() async {
        let unanswered = await SelfRemoval.unregisterLoginItem({ throw SlowChange.NotAnswered() }, status: { .enabled })
        let refused = await SelfRemoval.unregisterLoginItem({ throw CocoaError(.featureUnsupported) }, status: {
            .notRegistered
        })
        let gone = await SelfRemoval.unregisterLoginItem({}, status: { .notRegistered })
        let stays = await SelfRemoval.unregisterLoginItem({}, status: { .enabled })
        let silent = await SelfRemoval.unregisterLoginItem({}, status: { nil })

        #expect(unanswered == nil)
        #expect(refused == false && gone == false)
        #expect(stays == true)
        #expect(silent == nil)
    }

    @Test func aHelperMacOSSaysNothingOfFromTheStartKeepsPeelWhereItWasBeforeAnyStep() async throws {
        let directory = try TemporaryDirectory()
        let requests = HelperRequests()
        let log = StepLog(helperIsRegistered: nil)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let link = try directory.file("home/bin/peel")

        let outcome = await SelfRemoval.remove(
            [app], links: [link], app: app, folder: folder, steps: steps(log, in: directory),
            using: try service(in: directory, sendingTo: requests)
        ) { _ in }

        #expect(outcome == .stayed(.helperNotKnown(ledger: .none)))
        #expect(await log.steps.isEmpty)
        #expect(await requests.sent.isEmpty)
        #expect(link.isThere && app.isThere)
    }

    @Test func aHelperStillRegisteredKeepsPeelWhereItWas() async throws {
        let directory = try TemporaryDirectory()
        let requests = HelperRequests()
        let log = StepLog(helperIsRegistered: true, helperStays: true)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let link = try directory.file("home/bin/peel")

        let outcome = await SelfRemoval.remove(
            [app], links: [link], app: app, folder: folder, steps: steps(log, in: directory),
            using: try service(in: directory, sendingTo: requests)
        ) { await log.record($0) }

        #expect(outcome == .stayed(.helperStayed(reason: "Not allowed.", ledger: .moved), linkIsGone: true))
        #expect(await log.steps == ["pause", "move ledger", "uninstall helper", "resume"])
        #expect(paths(await log.recorded.flatMap(\.trashed).map(\.originalURL)) == paths([link]))
        #expect(app.isThere)
    }

    @Test(arguments: [true, false], [true, nil])
    func aHelperRegisteredAgainBeforeTheMoveKeepsPeelWhereItWas(wasRegistered: Bool, later: Bool?) async throws {
        let directory = try TemporaryDirectory()
        let requests = HelperRequests()
        let log = StepLog(helperIsRegistered: wasRegistered, onceTheLoginItemIsGone: later)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let link = try directory.file("home/bin/peel")
        let keyIsAside = Mutex(false)

        let outcome = await SelfRemoval.remove(
            [app], links: [link], app: app, folder: folder,
            steps: steps(log, in: directory, setHistoryKeyAside: { keyIsAside.withLock { $0 = true }; return true }),
            using: try service(in: directory, sendingTo: requests)
        ) { await log.record($0) }

        let ledger: PrivilegedHelper.LedgerMove = wasRegistered ? .moved : .none
        #expect(outcome == .stayed(
            later == true ? .helperIsBack(ledger: ledger) : .helperNotKnown(ledger: ledger),
            linkIsGone: wasRegistered
        ))
        #expect(await log.steps.suffix(2) == ["login item", "resume"])
        #expect(paths(await log.recorded.flatMap(\.trashed).map(\.originalURL)) == paths(wasRegistered ? [link] : []))
        #expect(app.isThere && folder.isThere && !keyIsAside.withLock { $0 })
    }

    /// With the helper gone for good, the move of Peel is refused, so Peel stays each time.
    @Test(arguments: [
        LoginItemAnswers(before: true, after: false), LoginItemAnswers(before: true, after: nil),
        LoginItemAnswers(before: true, after: true), LoginItemAnswers(before: false, after: false),
        LoginItemAnswers(before: nil, after: false),
    ], [true, nil, false])
    func theLoginItemComesBackWhenPeelStaysOnceMacOSSaidItWent(
        answers: LoginItemAnswers, helperLater: Bool?
    ) async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: true, onceTheLoginItemIsGone: helperLater, loginItem: answers)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps(log, in: directory),
            using: try service(in: directory, refusingPeel: true)
        ) { _ in }

        let comesBack = answers.before == true && answers.after == false
        let steps = await log.steps
        #expect(steps == ["pause", "move ledger", "uninstall helper", "login item"]
            + (comesBack ? ["login item again"] : []) + ["resume"])
        guard case .stayed(_, let linkIsGone) = outcome else {
            Issue.record("Peel moved: \(outcome)")
            return
        }
        #expect(!linkIsGone && app.isThere)
    }

    @Test(arguments: ["History unreadable", "exclusions unreadable", "exclusions not yet read"])
    func takesNoStepWhilePeelsOwnMoveWouldBeRefused(_ state: String) async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: true)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let history = folder.appending(path: "removals.json")
        if state == "History unreadable" {
            try FileManager.default.createDirectory(at: history, withIntermediateDirectories: false)
        }
        let trash = try directory.directory("Trash")
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            exclusions: state == "exclusions unreadable" ? .unreadable(because: nil)
                : state == "exclusions not yet read" ? .notYetRead : .none,
            journal: RemovalJournal(beside: history)
        ) { url in
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps(log, in: directory), using: service
        ) { await log.record($0) }

        let reason: TrashFailure.Reason = state == "History unreadable" ? .historyUnreadable
            : .guarded(.exclusionsNotKnown)
        #expect(outcome == .stayed(.appStayed(failures: [TrashFailure(url: app, reason: reason)], ledger: .none)))
        #expect(await log.steps.isEmpty)
        #expect(await log.recorded.isEmpty)
        #expect(app.isThere)
    }

    @Test func saysTheHelperIsGoneWhenPeelStaysAfterIt() async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: true)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps(log, in: directory),
            using: try service(in: directory, refusingPeel: true)
        ) { _ in }

        let refused = TrashFailure(url: app, reason: .notPermitted)
        #expect(outcome == .stayed(.appStayed(failures: [refused], ledger: .moved, helperIsGone: true)))
    }

    @Test func anAppTheMoveRefusesKeepsPeelWhereItWas() async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: false)
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps(log, in: directory),
            using: try service(in: directory, refusingPeel: true)
        ) { _ in }

        let refused = TrashFailure(url: app, reason: .notPermitted)
        #expect(outcome == .stayed(.appStayed(failures: [refused], ledger: .none)))
        #expect(await log.steps == ["pause", "login item", "resume"])
        #expect(folder.isThere)
    }

    private func service(
        in directory: borrowing TemporaryDirectory,
        sendingTo requests: HelperRequests
    ) throws -> TrashService {
        let trash = try directory.directory("Trash")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        return TrashService(environment: environment, moveThroughHelper: answered { urls in
            await requests.send(urls)
            return TrashResult(trashed: urls.map {
                TrashedItem(originalURL: $0, trashedURL: trash.appending(path: $0.lastPathComponent), date: .now)
            })
        }) { url in
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
    }

    @Test func aHelperThatDoesNotAnswerIsSentNothingAndItsLinkAndLedgerStay() async throws {
        let directory = try TemporaryDirectory()
        let requests = HelperRequests()
        let link = try directory.file("home/bin/peel")
        let ledger = try directory.directory("root/var/db/org.example.helper")

        let (links, moved) = await SelfRemoval.beforeTheHelperGoes(
            links: [link],
            helperIsEnabled: true,
            using: try service(in: directory, sendingTo: requests),
            answers: { false },
            moveLedger: { await requests.moveLedger(); return .moved },
            ledgers: [ledger]
        )

        #expect(await requests.sent.isEmpty)
        #expect(await requests.ledgerMoves == 0)
        #expect(links.trashed.isEmpty)
        #expect(links.failures == [TrashFailure(url: link, reason: .failed(PrivilegedHelper.leftBehind))])
        #expect(moved == .stayed)
    }

    @Test func aHelperWaitingForApprovalIsNotAskedAndItsLedgerStays() async throws {
        let directory = try TemporaryDirectory()
        let requests = HelperRequests()
        let link = try directory.file("home/bin/peel")
        let ledger = try directory.directory("root/var/db/org.example.helper")

        let (links, moved) = await SelfRemoval.beforeTheHelperGoes(
            links: [link],
            helperIsEnabled: false,
            using: try service(in: directory, sendingTo: requests),
            answers: { await requests.ask(); return true },
            moveLedger: { await requests.moveLedger(); return .moved },
            ledgers: [ledger]
        )

        #expect(await requests.questions == 0)
        #expect(await requests.sent.isEmpty)
        #expect(await requests.ledgerMoves == 0)
        #expect(links.trashed.isEmpty && links.failures.isEmpty)
        #expect(moved == .stayed)
    }

    @Test func withNoLedgerNoneStaysWhenTheHelperDoesNotAnswer() async throws {
        let directory = try TemporaryDirectory()
        let requests = HelperRequests()

        let (_, moved) = await SelfRemoval.beforeTheHelperGoes(
            links: [],
            helperIsEnabled: true,
            using: try service(in: directory, sendingTo: requests),
            answers: { false },
            moveLedger: { await requests.moveLedger(); return .moved },
            ledgers: [directory.url.appending(path: "root/var/db/org.example.helper", directoryHint: .isDirectory)]
        )

        #expect(moved == .none)
        #expect(await requests.ledgerMoves == 0)
    }

    @Test func aHelperThatAnswersMovesTheLinkAndItsLedger() async throws {
        let directory = try TemporaryDirectory()
        let requests = HelperRequests()
        let link = try directory.file("home/bin/peel")
        let ledger = try directory.directory("root/var/db/org.example.helper")

        let (links, moved) = await SelfRemoval.beforeTheHelperGoes(
            links: [link],
            helperIsEnabled: true,
            using: try service(in: directory, sendingTo: requests),
            answers: { true },
            moveLedger: { await requests.moveLedger(); return .moved },
            ledgers: [ledger]
        )

        #expect(paths(await requests.sent) == paths([link]))
        #expect(paths(links.trashed.map(\.originalURL)) == paths([link]))
        #expect(moved == .moved)
        #expect(await requests.ledgerMoves == 1)
    }

    /// History lives in the folder, so it is written first and goes with it.
    @Test func movesTheFolderLastWithTheRecordOfTheRestInside() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let cache = try directory.directory("home/Library/Caches/com.example.peel")
        let folder = try directory.directory("home/Library/Application Support/Peel")

        let result = await SelfRemoval.move(
            [cache, app],
            app: app,
            folder: folder,
            using: try service(in: directory)
        ) { result in
            try? Data("\(result.trashed.count)".utf8).write(to: folder.appending(path: "removals.json"))
        }

        #expect(paths(result.trashed.map(\.originalURL)) == paths([cache, app, folder]))
        #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
        let moved = try #require(
            result.trashed.first {
                PathPattern.comparablePath(of: $0.originalURL) == PathPattern.comparablePath(of: folder)
            }
        )
        #expect(try String(contentsOf: moved.trashedURL.appending(path: "removals.json"), encoding: .utf8) == "2")
    }

    @Test(.permissionsHold) func knowsAheadThatAFolderThisAccountMayNotChangeHoldsPeel() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("Applications/Peel.app")
        #expect(blockAhead(of: app) == nil)

        try directory.setPermissions(0o555, of: "Applications")
        defer { try? directory.setPermissions(0o755, of: "Applications") }

        #expect(blockAhead(of: app) == .leftToFinder)
    }

    @Test(.permissionsHold) func leavesToFinderAPeelThisAccountOwnsButMayNotChange() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("Applications/Peel.app")
        try directory.setPermissions(0o555, of: "Applications/Peel.app")
        defer { try? directory.setPermissions(0o755, of: "Applications/Peel.app") }

        #expect(blockAhead(of: app) == .leftToFinder)
    }

    @Test func knowsAheadThatAPeelOnANetworkDiskCannotMove() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("nas/Peel.app")

        let there = UnansweringDisk.mounted(at: [app.deletingLastPathComponent()], while: { false }) {
            blockAhead(of: app)
        }

        #expect(there == .copyThatCannotMove && blockAhead(of: app) == nil)
    }

    @Test func sendsToWhoeverMayMovePeelWhenThisAccountMayNot() {
        let wheel: gid_t = 0, staff: gid_t = 20, administrators: gid_t = 80
        let alex: uid_t = 501, blair: uid_t = 502, sam: uid_t = 503
        let groups: [uid_t: Set<gid_t>] = [alex: [staff, administrators], blair: [staff, administrators], sam: [staff]]
        let applications = FolderPermissions(owner: 0, group: administrators, mode: 0o40775)
        func block(_ bundle: FolderPermissions?, in parent: FolderPermissions = applications, for account: uid_t)
            -> SelfRemoval.Block
        {
            SelfRemoval.block(
                forAnAccountThatMayNotMove: bundle, outOf: parent, account: account,
                isMember: { groups[$0, default: []].contains($1) },
                name: { [alex: "Alex", blair: "Blair", sam: "Sam"][$0] }
            )
        }
        let alexs = FolderPermissions(owner: alex, group: administrators, mode: 0o40755)
        let sams = FolderPermissions(owner: sam, group: administrators, mode: 0o40755)
        let roots = FolderPermissions(owner: 0, group: wheel, mode: 0o40755)
        let everyAdministrators = FolderPermissions(owner: 0, group: administrators, mode: 0o40775)
        let sticky = FolderPermissions(owner: 0, group: staff, mode: 0o41777)
        let staffs = FolderPermissions(owner: 0, group: staff, mode: 0o40775)

        #expect(block(alexs, for: blair) == .needsItsOwner("Alex"))
        #expect(block(alexs, for: sam) == .needsItsOwner("Alex"))
        #expect(block(sams, for: blair) == .leftToFinder)
        #expect(block(sams, for: sam) == .leftToFinder)
        #expect(block(sams, in: staffs, for: blair) == .needsItsOwner("Sam"))
        #expect(block(roots, for: blair) == .leftToFinder)
        #expect(block(roots, for: sam) == .leftToFinder)
        #expect(block(everyAdministrators, for: sam) == .leftToFinder)
        #expect(block(everyAdministrators, in: sticky, for: sam) == .leftToFinder)
        #expect(block(alexs, in: sticky, for: blair) == .needsItsOwner("Alex"))
        let lockedByAlex = FolderPermissions(owner: alex, group: administrators, mode: 0o40555)
        #expect(block(lockedByAlex, for: blair) == .leftToFinder)
        #expect(block(nil, for: sam) == .leftToFinder)
    }

    @Test func aScanThatEndsAfterPeelLeftDoesNotBringItsFolderBack() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")

        _ = await SelfRemoval.move([app], app: app, folder: folder, using: try service(in: directory)) { _ in }
        #expect(folder.isMissing)

        _ = await AppMemory(url: folder.appending(path: "apps.json")).remember([])
        #expect(folder.isMissing, "a write made the folder again")
    }

    @Test func peelThatStaysKeepsWritingInItsFolder() async throws {
        let directory = try TemporaryDirectory()
        let app = directory.url.appending(path: "home/Applications/Peel.app", directoryHint: .isDirectory)
        let folder = try directory.directory("home/Library/Application Support/Peel")

        _ = await SelfRemoval.move([app], app: app, folder: folder, using: try service(in: directory)) { _ in }

        #expect(HomebrewChoice(url: folder.appending(path: "homebrew.json")).save(nil) == nil)
    }

    @Test func movesTheAppPeelRunsFrom() async throws {
        let directory = try TemporaryDirectory()
        let app = try RunningProgram.holderOfThisProgram()
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let service = TrashService(environment: environment) { $0 }

        let result = await SelfRemoval.move([app], app: app, folder: folder, using: service) { _ in }

        #expect(result.failures.isEmpty)
        #expect(result.trashed.map(\.originalURL).contains(app))
    }

    @Test func takesItsStepsForTheAppPeelRunsFrom() async throws {
        let directory = try TemporaryDirectory()
        let log = StepLog(helperIsRegistered: true)
        let app = try RunningProgram.holderOfThisProgram()
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let service = TrashService(environment: SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )) { $0 }

        let outcome = await SelfRemoval.remove(
            [app], links: [], app: app, folder: folder, steps: steps(log, in: directory), using: service
        ) { _ in }

        #expect(await log.steps == ["pause", "move ledger", "uninstall helper", "login item"])
        guard case .moved = outcome else {
            Issue.record("Peel stayed: \(outcome)")
            return
        }
    }

    /// The link the helper moved before it went is written into History with the rest, as one removal.
    @Test func recordsWhatTheHelperMovedFirstWithTheRest() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let link = TrashedItem(
            originalURL: URL(filePath: "/usr/local/bin/peel"),
            trashedURL: directory.url.appending(path: "Trash/peel"),
            date: .now,
            identity: nil
        )
        var recorded: [URL] = []

        let result = await SelfRemoval.move(
            [app],
            app: app,
            folder: folder,
            movedFirst: [link],
            using: try service(in: directory)
        ) { recorded = $0.trashed.map(\.originalURL) }

        #expect(paths(recorded) == paths([link.originalURL, app]))
        #expect(paths(result.trashed.map(\.originalURL)) == paths([link.originalURL, app, folder]))
    }

    /// The Terminal settings the person's `.zshrc` and `~/.ssh/config` read stay where those lines look for them, so
    /// the shell and ssh keep them once Peel is gone. Everything else in the folder goes, History included, together
    /// in one folder named Peel, as the Trash shows the whole folder when nothing stays.
    @Test func leavesTheTerminalSettingsTheShellAndSSHRead() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        try directory.file("home/Library/Application Support/Peel/Terminal/zshrc")
        try directory.file("home/Library/Application Support/Peel/Terminal/ssh_config")
        try directory.file("home/Library/Application Support/Peel/exclusions.json", contents: Data("{}".utf8))
        try directory.file("home/Library/Application Support/Peel/.hidden")

        let result = await SelfRemoval.move([app], app: app, folder: folder, using: try service(in: directory)) { _ in
            try? Data("1".utf8).write(to: folder.appending(path: "removals.json"))
        }

        #expect(result.failures.isEmpty)
        #expect(!ShellFile.url(in: folder).isMissing)
        #expect(!SSHFile.url(in: folder).isMissing)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) == ["Terminal"])
        let rest = result.trashed.filter {
            PathPattern.comparablePath(of: $0.originalURL) != PathPattern.comparablePath(of: app)
        }
        #expect(rest.map(\.originalURL.lastPathComponent) == ["Peel"])
        let trashed = try #require(rest.first).trashedURL.path(percentEncoded: false)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: trashed)) == [".hidden", "exclusions.json", "removals.json"])
    }

    @Test func leavesWhatTheGuardKeepsInPeelsFolderWhereItIs() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        try directory.file("home/Library/Application Support/Peel/Terminal/zshrc")
        try directory.file("home/Library/Application Support/Peel/exclusions.json", contents: Data("{}".utf8))
        let copies = try directory.directory("home/Library/Application Support/Peel/Preference Backups")
        try directory.file("home/Library/Application Support/Peel/Preference Backups/org.example.app.plist")
        let service = try service(in: directory, exclusions: Exclusions(paths: [copies]))

        let result = await SelfRemoval.move([app], app: app, folder: folder, using: service) { _ in }

        #expect(!copies.appending(path: "org.example.app.plist").isMissing)
        #expect(result.failures.map(\.url.lastPathComponent) == ["Preference Backups"])
        #expect(result.failures.first?.reason == .guarded(.excluded))
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)))
            == ["Terminal", "Preference Backups"])
    }

    @Test func putsBackWhatItGatheredWhenTheGatheredFolderStays() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        try directory.file("home/Library/Application Support/Peel/Terminal/zshrc")
        try directory.file("home/Library/Application Support/Peel/exclusions.json", contents: Data("{}".utf8))
        let gathered = folder.appending(path: "Peel", directoryHint: .isDirectory)
        let trash = try directory.directory("Trash")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let service = TrashService(environment: environment) { url in
            guard url.standardizedFileURL != gathered.standardizedFileURL else {
                throw CocoaError(.fileWriteNoPermission)
            }
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }

        let result = await SelfRemoval.move([app], app: app, folder: folder, using: service) { _ in }

        #expect(!folder.appending(path: "exclusions.json").isMissing)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)))
            == ["Terminal", "exclusions.json"])
        #expect(result.failures.map(\.url.lastPathComponent) == ["exclusions.json"])
    }

    @Test func movesEachFileOnItsOwnWhenTheFolderCannotBeGathered() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = try directory.directory("home/Library/Application Support/Peel")
        try directory.file("home/Library/Application Support/Peel/Terminal/zshrc")
        try directory.file("home/Library/Application Support/Peel/Peel")
        try directory.file("home/Library/Application Support/Peel/exclusions.json", contents: Data("{}".utf8))

        let result = await SelfRemoval.move([app], app: app, folder: folder, using: try service(in: directory)) { _ in }

        #expect(result.failures.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) == ["Terminal"])
        #expect(Set(result.trashed.map(\.originalURL.lastPathComponent)) == ["Peel.app", "Peel", "exclusions.json"])
    }

    /// When the app stays, its files and its folder stay too: Peel goes on using them.
    @Test func leavesTheFolderWhenTheAppStayed() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let cache = try directory.directory("home/Library/Caches/com.example.peel")
        let folder = try directory.directory("home/Library/Application Support/Peel")

        let result = await SelfRemoval.move(
            [cache, app],
            app: app,
            folder: folder,
            using: try service(in: directory, exclusions: Exclusions(paths: [app]))
        ) { _ in }

        #expect(paths(result.failures.map(\.url)) == paths([app]))
        #expect(FileManager.default.fileExists(atPath: cache.path(percentEncoded: false)), "a file moved although Peel stayed")
        #expect(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    }

    @Test func saysNothingOfAFolderThatWasNeverMade() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("home/Applications/Peel.app")
        let folder = directory.url.appending(path: "home/Library/Application Support/Peel", directoryHint: .isDirectory)

        let result = await SelfRemoval.move([app], app: app, folder: folder, using: try service(in: directory)) { _ in }

        #expect(result.failures.isEmpty)
        #expect(paths(result.trashed.map(\.originalURL)) == paths([app]))
    }
}
