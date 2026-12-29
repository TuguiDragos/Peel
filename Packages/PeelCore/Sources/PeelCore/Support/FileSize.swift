import Darwin
public import Foundation
internal import PeelPrivileged
import Synchronization

/// What one walk of a folder found.
public struct FolderContents: Sendable, Hashable {
    /// The space removing the folder would free, which is less than it takes on disk when a file shares its blocks
    /// with an APFS clone, or keeps another name outside it.
    public let size: Int64
    /// True when a version control repository was seen inside (`repositoryMarkers`). Work that is not
    /// committed, or not pushed, exists nowhere else.
    public let holdsRepository: Bool
    /// True when a cryptocurrency wallet or a signing key was seen inside (`isWallet(_:)`). Without the file
    /// or a written recovery phrase, the money or the key is gone for good.
    public let holdsWallet: Bool
    /// True when a password database or its key file was seen inside (`isPasswordDatabase(_:)`).
    public let holdsPasswordDatabase: Bool
    /// True when a file, or a folder that holds something, is named as an app names the person's work: directly inside
    /// (`KeptOnlyHere.namesWorkMadeWithAnApp(_:)`), or at any depth (`KeptOnlyHere.namesAFolderOfWork(lowercased:)`).
    public let holdsWorkMadeWithAnApp: Bool
    /// True when the file where Chromium or Firefox saves passwords was seen inside, which an app built on Chromium
    /// that is no browser has too.
    let holdsSavedLogins: Bool
    /// True when a virtual machine or a Windows bottle was seen inside (`KeptOnlyHere.namesAVirtualMachine(_:)`).
    public let holdsVirtualMachines: Bool
    /// True when Terraform's or OpenTofu's state was seen inside, the only copy of what it made with a local backend.
    public let holdsTerraformState: Bool
    /// The latest modification date of anything inside. A folder's own date does not change when a file in
    /// it is rewritten in place.
    public let newestChange: Date?
    /// True when the folder, or a folder inside it, could not be opened, so not everything inside was seen. `size`
    /// then counts only what was, which must never be read as the folder's size. From macOS 27, another team's
    /// container is refused outright.
    public let couldNotBeRead: Bool
    /// True when all that couldn't be opened was closed by its permissions, which Full Disk Access doesn't open.
    public let closedByPermissions: Bool
    public let isAFile: Bool
    /// The space the folder takes on disk, each file once whatever its names: more than `size` when files share
    /// their blocks with APFS clones elsewhere.
    public let taken: Int64
    /// True when anything but the `.DS_Store` Finder writes was seen inside, however little it frees: a clone, a
    /// link, or an empty file holds something while `size` is 0.
    public let holdsSomething: Bool
    /// What `size` leaves out because a name or a clone elsewhere keeps it.
    let sharedBlocks: SharedBlocks

    /// True when moving the folder would free less than half the space it takes, because most of its files share
    /// their blocks with a copy elsewhere: what it frees is then no measure of how big it is.
    public var sharesMostOfItsStorage: Bool { size * 2 < taken }

    init(
        size: Int64,
        holdsRepository: Bool,
        holdsWallet: Bool = false,
        holdsPasswordDatabase: Bool = false,
        holdsWorkMadeWithAnApp: Bool = false,
        holdsSavedLogins: Bool = false,
        holdsVirtualMachines: Bool = false,
        holdsTerraformState: Bool = false,
        newestChange: Date? = nil,
        couldNotBeRead: Bool = false,
        closedByPermissions: Bool = false,
        isAFile: Bool = false,
        taken: Int64? = nil,
        holdsSomething: Bool? = nil,
        sharedBlocks: SharedBlocks = SharedBlocks()
    ) {
        self.size = size
        self.taken = taken ?? size
        self.holdsSomething = holdsSomething ?? (size > 0)
        self.holdsRepository = holdsRepository
        self.holdsWallet = holdsWallet
        self.holdsPasswordDatabase = holdsPasswordDatabase
        self.holdsWorkMadeWithAnApp = holdsWorkMadeWithAnApp
        self.holdsSavedLogins = holdsSavedLogins
        self.holdsVirtualMachines = holdsVirtualMachines
        self.holdsTerraformState = holdsTerraformState
        self.newestChange = newestChange
        self.couldNotBeRead = couldNotBeRead
        self.closedByPermissions = closedByPermissions
        self.isAFile = isAFile
        self.sharedBlocks = sharedBlocks
    }
}

public enum FileSize {
    /// How long Peel waits for one folder before its size counts as unknown. Long enough to measure a very
    /// large folder. A folder that never answers costs this wait once and is not asked again.
    public static let budget: TimeInterval = 8

    /// How long an answer that landed after its question gave up is handed to the next one. Long enough for a
    /// question asked again soon after, as Applications asks again for an app it could not measure, and short
    /// enough that no scan is fed a folder as it was long before.
    static let lateAnswerLife = Duration.seconds(60)

    /// Forgets the answers kept for the folders holding `urls`, which Peel just moved or put back.
    static func forgetAnswers(holding urls: [URL]) {
        Walks.forget(holding: urls.map { PathPattern.comparablePath(of: $0) })
    }

    /// How a scanner asks for a size. Tests hand in their own, to stand in for a folder that does not answer.
    typealias Measure = @Sendable (URL) async -> Int64?

    static let measure: Measure = { await reclaimableSize(of: $0) }

    /// The space removing a file, or a folder with everything inside it, would free. Nil for a folder that does not
    /// answer within `budget` or that macOS will not let Peel open. No variant answers zero instead: unknown is not
    /// empty, and every caller has to decide how to handle it.
    @concurrent
    public static func reclaimableSize(of url: URL, within budget: TimeInterval = FileSize.budget) async -> Int64? {
        guard let contents = await contents(of: url, within: budget), !contents.couldNotBeRead else { return nil }
        return contents.size
    }

    /// The walk behind `reclaimableSize(of:within:)`, which also reports what it saw on the way. Nil when the
    /// folder does not answer within `budget`, or when the task is canceled.
    ///
    /// A folder a file provider owns (a cloud drive, or a container such as Podcasts') can hold a directory
    /// read in the kernel for minutes, and a system call in the kernel cannot be canceled. The I/O policies
    /// `IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES` and `IOPOL_TYPE_VFS_TRIGGER_RESOLVE` do not prevent it. So
    /// the walk runs on a thread of its own, and the caller stops waiting when `budget` runs out.
    ///
    /// Awaited, never blocked on: scanners ask for dozens of sizes at once, and blocking a thread of Swift's
    /// pool (one per core) for each would hold up every other scan. `@concurrent` because even a single file
    /// costs a trip to the disk, which is never made on the caller's actor.
    @concurrent
    public static func contents(of url: URL, within budget: TimeInterval = FileSize.budget) async -> FolderContents? {
        await contents(of: url, within: budget, walking: walk)
    }

    /// Walks a folder for `contents(of:within:)`. A parameter so a test can stand in for a walk held inside a read.
    typealias Walker = @Sendable (
        _ folder: URL, _ scan: ScanCount?, _ isStopped: @escaping @Sendable () -> Bool
    ) -> FolderContents?

    /// `kind` stands in for what the disk says an item is, as a disk that never says, which no test can make.
    @concurrent
    static func contents(
        of url: URL, within budget: TimeInterval, walking: @escaping Walker,
        keepingLateAnswersFor life: Duration = lateAnswerLife,
        kind isAFolderToWalk: @escaping @Sendable (URL) -> Bool = isAFolderToWalk
    ) async -> FolderContents? {
        // A canceled task starts no walk.
        guard !Task.isCancelled else { return nil }
        let answer: Answer
        switch Walks.ask(about: url, keepingLateAnswersFor: life) {
        case .answered(let contents):
            return contents
        case .wait(let shared, let isNew):
            answer = shared
            if isNew {
                let scan = ScanCount.current
                start(
                    measuring: url, kind: isAFolderToWalk, walking: walking, into: answer, for: Task.currentPriority,
                    countingFor: scan
                )
            }
        }
        await answer.wait(budget)
        return Walks.leave(url, answer, isWithdrawn: Task.isCancelled)
    }

    /// Starts the measure on a thread of its own, not a shared pool, which also asks what the item is and a file's
    /// size: a walk or a read that never returns would keep its pool thread. The thread runs at the priority of the
    /// task that asked, so a scan the user is watching is not throttled as background work.
    private static func start(
        measuring url: URL, kind isAFolderToWalk: @escaping @Sendable (URL) -> Bool, walking: @escaping Walker,
        into answer: Answer, for priority: TaskPriority, countingFor scan: ScanCount?
    ) {
        let thread = Thread {
            let contents = isAFolderToWalk(url)
                ? walking(url, scan) { answer.isStopped } : immediateContents(of: url, countingFor: scan)
            Walks.finish(url, with: contents, into: answer)
        }
        thread.qualityOfService = QualityOfService(priority)
        thread.stackSize = 512 * 1_024
        thread.start()
    }

    /// Whether `url` is a folder to walk rather than an item measured as it is: a file, a link, or what can't be read.
    static func isAFolderToWalk(_ url: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    private static func immediateContents(of url: URL, countingFor scan: ScanCount?) -> FolderContents {
        scan?.add(1)
        do {
            let values = try url.resourceValues(forKeys: [
                .totalFileAllocatedSizeKey, .fileSizeKey, .contentModificationDateKey, .linkCountKey,
                .fileIdentifierKey, .mayShareFileContentKey,
            ])
            var tally = Tally(ofItemAt: url)
            tally.add(url, values)
            let sum = tally.finish()
            return FolderContents(
                size: sum.freed,
                holdsRepository: repositoryMarkers.contains(url.lastPathComponent),
                holdsWallet: isWallet(url.lastPathComponent),
                holdsPasswordDatabase: isPasswordDatabase(url.lastPathComponent),
                holdsTerraformState: isTerraformState(url.lastPathComponent),
                newestChange: values.contentModificationDate,
                isAFile: true,
                taken: sum.taken,
                sharedBlocks: sum.kept
            )
        } catch CocoaError.fileReadNoSuchFile {
            // Nothing is there, which holds nothing.
            return FolderContents(size: 0, holdsRepository: false)
        } catch {
            // macOS would not say what the item is (a folder around it cannot be searched), so its size is not known.
            return FolderContents(
                size: 0, holdsRepository: false, couldNotBeRead: true, closedByPermissions: isClosedByPermissions(error)
            )
        }
    }

    /// True for an item whose contents live only in the cloud (`SF_DATALESS`). Listing such a folder makes its
    /// file provider enumerate it (`NSFileProviderReplicatedExtension.h`), which for an online-only drive means
    /// fetching the whole tree from the server. It holds no local bytes, so the walk skips it.
    static func isDataless(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { return false }
        return info.st_flags & UInt32(SF_DATALESS) != 0
    }

    /// Walks everything under `url`. Nil when `isStopped` turns true on the way, since half a walk is no answer.
    static func walk(_ url: URL, countingFor scan: ScanCount? = nil, unless isStopped: () -> Bool) -> FolderContents? {
        let fileKeys: Set<URLResourceKey> = [
            .isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey, .linkCountKey, .fileIdentifierKey,
            .contentModificationDateKey,
            .mayShareFileContentKey,
        ]
        // Notes whether the folder, or a folder inside it, failed to open. The enumerator reports that only to the
        // error handler and goes on without it, which would read as a folder holding less than it does. A folder
        // that is no longer there holds nothing, which leaves nothing unseen.
        let refused = Refused()
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: Array(fileKeys),
            options: [],
            errorHandler: { _, error in
                if (error as? CocoaError)?.code != .fileReadNoSuchFile { refused.note(error) }
                return true
            }
        ) else { return FolderContents(size: 0, holdsRepository: false, couldNotBeRead: true) }

        var tally = Tally(ofItemAt: url)
        // The folder's own name counts as its entries' do: a `keystore` or a `.git` measured on its own.
        var holdsRepository = repositoryMarkers.contains(url.lastPathComponent)
        var holdsWallet = isWallet(url.lastPathComponent, isAFile: false)
        var holdsPasswordDatabase = isPasswordDatabase(url.lastPathComponent)
        var holdsWorkMadeWithAnApp = false
        // How deep the last folder named for such work is, until an entry under it shows that it holds something.
        var levelOfWork: Int?
        var holdsSavedLogins = false
        var holdsVirtualMachines = KeptOnlyHere.namesAVirtualMachine(url.lastPathComponent)
        var holdsTerraformState = isTerraformState(url.lastPathComponent)
        var holdsSomething = false
        var newestChange: Date?
        // Each entry gets its own autorelease pool, or what reading every name leaves behind would pile up in
        // memory until the walk ends.
        walking: while true {
            let step: Step = autoreleasepool {
                guard let file = enumerator.nextObject() as? URL else { return .finished }
                guard !isStopped() else { return .stopped }
                scan?.add(1)
                // Matched by name alone: a Git worktree or submodule has a `.git` file, a plain repository a
                // `.git` folder.
                let name = file.lastPathComponent
                let lowered = name.lowercased()
                if !holdsSomething, name != ".DS_Store" { holdsSomething = true }
                if repositoryMarkers.contains(name) { holdsRepository = true }
                if !holdsWallet, isWallet(lowercased: lowered, isAFile: isAFile(file)) { holdsWallet = true }
                if !holdsPasswordDatabase, isPasswordDatabase(lowercased: lowered) { holdsPasswordDatabase = true }
                if !holdsVirtualMachines, KeptOnlyHere.namesAVirtualMachine(lowercased: lowered) {
                    holdsVirtualMachines = true
                }
                if !holdsTerraformState, isTerraformState(lowercased: lowered) { holdsTerraformState = true }
                if lowered == "login data" || lowered == "logins.json" { holdsSavedLogins = true }
                if !holdsWorkMadeWithAnApp {
                    let level = enumerator.level
                    if let work = levelOfWork, level <= work { levelOfWork = nil }
                    if levelOfWork != nil {
                        holdsWorkMadeWithAnApp = name != ".DS_Store"
                    } else if KeptOnlyHere.namesAFolderOfWork(lowercased: lowered)
                        || level == 1 && KeptOnlyHere.namesWorkMadeWithAnApp(name) {
                        levelOfWork = level
                    }
                }
                guard let values = try? file.resourceValues(forKeys: fileKeys) else { return .next }
                if let written = values.contentModificationDate, written > newestChange ?? .distantPast {
                    newestChange = written
                }
                guard values.isRegularFile == true else {
                    if isDataless(file) { enumerator.skipDescendants() }
                    return .next
                }
                if levelOfWork == 1, enumerator.level == 1, KeptOnlyHere.namesWorkMadeWithAnApp(name) {
                    holdsWorkMadeWithAnApp = true
                }
                tally.add(file, values)
                return .next
            }
            switch step {
            case .next: continue
            case .finished: break walking
            case .stopped: return nil
            }
        }
        let sum = tally.finish()
        return FolderContents(
            size: sum.freed,
            holdsRepository: holdsRepository,
            holdsWallet: holdsWallet,
            holdsPasswordDatabase: holdsPasswordDatabase,
            holdsWorkMadeWithAnApp: holdsWorkMadeWithAnApp,
            holdsSavedLogins: holdsSavedLogins,
            holdsVirtualMachines: holdsVirtualMachines,
            holdsTerraformState: holdsTerraformState,
            newestChange: newestChange,
            couldNotBeRead: refused.happened,
            closedByPermissions: refused.closedByPermissions,
            taken: sum.taken,
            holdsSomething: holdsSomething,
            sharedBlocks: sum.kept
        )
    }

    private enum Step {
        case next, finished, stopped
    }

    /// What the files of an item free and take. A file with several names, or with clones, goes only once each of them
    /// has gone, so it counts once, and only when all of them are inside.
    private struct Tally {
        /// `alone` is what the file does not share with a clone, whatever other names it has.
        private typealias Blocks = (allocated: Int64, alone: Int64, clones: ReclaimableSpace.Clones?)

        private var freed: Int64 = 0
        private var taken: Int64 = 0
        private var shared = SharedBlocks()
        private var severalNames: [UInt64: (going: Int, names: Int, blocks: Blocks)] = [:]
        private let disk: dev_t

        init(ofItemAt url: URL) {
            var info = stat()
            disk = lstat(url.path(percentEncoded: false), &info) == 0 ? info.st_dev : 0
        }

        mutating func add(_ file: URL, _ values: URLResourceValues) {
            if let names = values.linkCount, names > 1, let identifier = values.fileIdentifier {
                severalNames[identifier, default: (0, names, Self.blocks(of: file, values))].going += 1
            } else {
                count(Self.blocks(of: file, values), isGoing: true)
            }
        }

        private static func blocks(of file: URL, _ values: URLResourceValues) -> Blocks {
            let allocated = allocated(file, values)
            guard values.mayShareFileContent == true else { return (allocated, allocated, nil) }
            let held = ReclaimableSpace.file(at: file)
            return (allocated, held.alone, held.clones)
        }

        private mutating func count(_ blocks: Blocks, isGoing: Bool) {
            let clones = blocks.clones.map { SharedBlocks.Held.clones($0.id, onDisk: $0.disk) }
            // Capped: a server can report any size.
            if clones.map(shared.holds) != true { taken = taken.addingCapped(blocks.allocated) }
            if let clones, let holders = blocks.clones?.count,
               shared.add(clones, going: isGoing ? 1 : 0, of: holders, size: blocks.allocated) { return }
            if isGoing { freed = freed.addingCapped(blocks.alone) }
        }

        mutating func finish() -> (freed: Int64, taken: Int64, kept: SharedBlocks) {
            for (identifier, file) in severalNames {
                let isGoing = file.going >= file.names
                count(file.blocks, isGoing: isGoing)
                if !isGoing, file.blocks.clones == nil {
                    shared.add(
                        .file(identifier, onDisk: disk), going: file.going, of: file.names, size: file.blocks.alone
                    )
                }
            }
            return (freed.addingCapped(shared.freed), taken, shared.kept)
        }
    }

    /// The blocks a file takes, from `stat` when `values` say none for a file that holds something: FAT32 answers
    /// every file's allocated size with zero in a folder walk, where `stat` gives its blocks.
    private static func allocated(_ file: URL, _ values: URLResourceValues) -> Int64 {
        if let size = values.totalFileAllocatedSize, size > 0 { return Int64(size) }
        return values.fileSize == 0 ? 0 : ReclaimableSpace.allocated(file)
    }

    /// Whether a folder of the walk refused to open. Set by the enumerator's error handler on the walking thread,
    /// and read once the walk ends.
    private final class Refused: Sendable {
        private let state = Mutex((happened: false, otherThanByPermissions: false))

        var happened: Bool { state.withLock { $0.happened } }
        var closedByPermissions: Bool { state.withLock { $0.happened && !$0.otherThanByPermissions } }

        func note(_ error: any Error) {
            let byPermissions = isClosedByPermissions(error)
            state.withLock {
                $0.happened = true
                if !byPermissions { $0.otherThanByPermissions = true }
            }
        }
    }

    /// Whether a read failed on ordinary permissions (`EACCES`), which Full Disk Access doesn't lift, rather than on
    /// macOS's privacy protection (`EPERM`) or for another reason.
    static func isClosedByPermissions(_ error: any Error) -> Bool {
        guard let cause = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError else { return false }
        return cause.domain == NSPOSIXErrorDomain && cause.code == Int(EACCES)
    }

    static let repositoryMarkers: Set<String> = [".git", ".hg", ".svn", ".jj", ".pijul", "_darcs"]

    /// True for the names wallets and their keys go by, as each project's own documentation or source gives them:
    /// `wallet.dat` and names ending in it (Bitcoin, Litecoin and their forks, Zcash's Zingo), its dated backups
    /// `wallet.dat.<date>` (Dash, PIVX, Firo), `*.legacy.bak` (Bitcoin Core's copy of a migrated wallet), a `wallets`
    /// or `wallets2` folder (Electrum, Sparrow, Wasabi, Bitcoin Core, Green), `WalletBackups` (Wasabi, Ginger),
    /// `keystore` and `keystores` (Ethereum, Foundry, and the key an Android app is signed with), `*.wallet` (Bisq,
    /// Exodus, Kaspa), `*.keys` (Monero), `*.mmdbdoc_v1` (MyMonero), `hsm_secret`, `emergency.recover`, and
    /// `channel.backup` (Lightning nodes), `node_seed.dat` and `channel_seed.dat` (Eclair), `seed.dat` (phoenixd),
    /// `wallet.seed` (Grin), `mnemonics` (Liana), `keyring-file`, `keyring-test`, and `priv_validator_key.json`
    /// (Cosmos), `voting-keystore.json` (Lighthouse), `all-accounts.keystore.json` (Prysm), `masterseed.json` (Clef),
    /// `starknet_open_zeppelin_accounts.json` (sncast), `wallets.ldb` (Nano), `*.jmdat` (JoinMarket),
    /// `zecwallet-light-wallet.backup.*` (Zecwallet Lite), `sui.keystore`, `sqlite_wallets` (Algorand),
    /// `encryption-identity.txt` (Zallet), `*-keypair.json` (a Solana program's key, which `cargo build-sbf` writes
    /// in `target/deploy` and which gives the program its address), and `.aptos`.
    static func isWallet(_ name: String, isAFile: Bool = true) -> Bool {
        isWallet(lowercased: name.lowercased(), isAFile: isAFile)
    }

    static func isWallet(lowercased name: String, isAFile: @autoclosure () -> Bool) -> Bool {
        walletNames.contains(name) || walletSuffixes.contains { name.hasSuffix($0) }
            || walletPrefixes.contains { name.hasPrefix($0) }
            || walletFileSuffixes.contains { name.hasSuffix($0) } && isAFile()
    }

    /// Taken for one when its kind can't be read.
    private static func isAFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile != false
    }

    private static let walletNames: Set<String> = [
        "wallets", "wallets2", "walletbackups", "keystore", "keystores", "hsm_secret", "emergency.recover",
        "channel.backup", "node_seed.dat", "channel_seed.dat", "seed.dat", "wallet.seed", "mnemonics", "keyring-file",
        "keyring-test", "priv_validator_key.json", "voting-keystore.json", "all-accounts.keystore.json",
        "masterseed.json", "starknet_open_zeppelin_accounts.json", "wallets.ldb", "sui.keystore", "sqlite_wallets",
        "encryption-identity.txt", ".aptos",
    ]

    private static let walletSuffixes = ["wallet.dat", ".wallet"]

    /// How only a file of keys is named: a folder or a link that ends so is something else, as npm's `lodash.keys`.
    private static let walletFileSuffixes = [".legacy.bak", ".keys", ".mmdbdoc_v1", ".jmdat", "-keypair.json"]

    private static let walletPrefixes = ["wallet.dat.", "zecwallet-light-wallet.backup."]

    /// True for a KeePass database (`.kdbx`), a KeePassXC key file (`.keyx`), without which the database cannot be
    /// opened, or a vault 1Password 7 and earlier kept outside an account, in one of the formats it declares
    /// (`.opvault`, `.agilekeychain`, `.legacyagilekeychain`).
    static func isPasswordDatabase(_ name: String) -> Bool {
        isPasswordDatabase(lowercased: name.lowercased())
    }

    static func isPasswordDatabase(lowercased name: String) -> Bool {
        passwordDatabaseSuffixes.contains { name.hasSuffix($0) }
    }

    private static let passwordDatabaseSuffixes = [
        ".kdbx", ".keyx", ".opvault", ".agilekeychain", ".legacyagilekeychain",
    ]

    /// True for the state Terraform or OpenTofu keeps with a local backend, and its copy from before the last change.
    static func isTerraformState(_ name: String) -> Bool {
        isTerraformState(lowercased: name.lowercased())
    }

    static func isTerraformState(lowercased name: String) -> Bool {
        name == "terraform.tfstate" || name == "terraform.tfstate.backup"
    }
}

/// What is known about the folders being walked.
///
/// A folder whose walk runs past the budget is marked abandoned and answered with nil from then on, since
/// asking again would only start another thread that may never return. If the walk does finish late, its
/// answer is kept for whoever asks next, so a big folder is unknown only once. A folder being walked is
/// never walked twice: everyone who asks waits for the same answer, so each folder has one thread at most, besides
/// a walk nobody waits for anymore, which stops at its next entry.
private enum Walks {
    enum Entry {
        case walking(Answer)
        case abandoned(Answer)
        case landed(FolderContents, at: ContinuousClock.Instant)
    }

    enum Asked {
        case answered(FolderContents?)
        case wait(Answer, isNew: Bool)
    }

    private static let entries = Mutex<[String: Entry]>([:])

    /// Returns a known answer, or the walk to wait for (`isNew` when the caller has to start it). An answer
    /// that landed late is handed over once, and only within `life` of landing; the question after that walks
    /// the folder again.
    static func ask(about folder: URL, keepingLateAnswersFor life: Duration) -> Asked {
        entries.withLock { entries in
            let path = PathPattern.comparablePath(of: folder)
            switch entries[path] {
            case .landed(let contents, let landed) where ContinuousClock.now - landed <= life:
                entries[path] = nil
                return .answered(contents)
            case .abandoned:
                return .answered(nil)
            case .walking(let answer):
                answer.join()
                return .wait(answer, isNew: false)
            case .landed, nil:
                let answer = Answer()
                answer.join()
                entries[path] = .walking(answer)
                return .wait(answer, isNew: true)
            }
        }
    }

    /// Ends one wait and returns the answer, if there is one. It runs under the same lock as `finish`, so an
    /// answer arriving at the same moment is either returned here or kept, never lost while the folder is
    /// marked abandoned. A canceled wait marks nothing, since it says nothing about the folder, and the walk
    /// is told to stop once nobody is left waiting for it.
    static func leave(_ folder: URL, _ answer: Answer, isWithdrawn: Bool) -> FolderContents? {
        entries.withLock { entries in
            let path = PathPattern.comparablePath(of: folder)
            let isLastToLeave = answer.leave()
            if let found = answer.taken() {
                // Handed over once: the question after this walks the folder again, even if an earlier waiter
                // had given up on this walk.
                if isOf(entries[path], answer) { entries[path] = nil }
                return found
            }
            if isWithdrawn {
                // Forgotten as well as stopped: the walk may be held inside a read where it cannot see it was
                // stopped, and the next question walks the folder again rather than wait on it.
                if isLastToLeave {
                    answer.stop()
                    if case .walking(let current) = entries[path], current === answer { entries[path] = nil }
                }
            } else if case .walking(let current) = entries[path], current === answer {
                entries[path] = .abandoned(answer)
            }
            return nil
        }
    }

    /// Whether `entry` is the walk `answer` belongs to, still going or given up on.
    private static func isOf(_ entry: Entry?, _ answer: Answer) -> Bool {
        switch entry {
        case .walking(let current), .abandoned(let current): current === answer
        case .landed, nil: false
        }
    }

    /// Forgets what is known or on its way for each folder at or around one of `paths`, which changed: the next
    /// question walks it again, and a walk still going is not kept when it lands.
    static func forget(holding paths: [String]) {
        guard !paths.isEmpty else { return }
        entries.withLock { entries in
            for folder in Array(entries.keys) {
                guard paths.contains(where: { PathComponents.isPath($0, atOrInside: folder) }) else { continue }
                entries[folder] = nil
            }
        }
    }

    static func finish(_ folder: URL, with contents: FolderContents?, into answer: Answer) {
        entries.withLock { entries in
            let path = PathPattern.comparablePath(of: folder)
            let isCurrent = isOf(entries[path], answer)
            guard let contents else {
                // Stopped partway: the next question walks the folder again.
                if isCurrent { entries[path] = nil }
                return
            }
            answer.give(contents)
            // With nobody left to take it, it is kept for whoever asks next.
            if isCurrent, !answer.isAwaited { entries[path] = .landed(contents, at: .now) }
        }
    }
}

extension QualityOfService {
    /// What a thread of its own takes to run at the priority of the task that asked.
    init(_ priority: TaskPriority) {
        self = switch priority {
        case .high...: .userInitiated
        case .medium..<(.high): .default
        case .low..<(.medium): .utility
        default: .background
        }
    }
}

/// One answer, written by a thread that may never come back and read by everyone who is waiting for it.
private final class Answer: Sendable {
    private struct State {
        var contents: FolderContents?
        var waiters: [Int: CheckedContinuation<Void, Never>] = [:]
        /// Waiters woken before they began to wait, which happens to a task canceled early.
        var woken: Set<Int> = []
        var lastWaiter = 0
        var awaiting = 0
    }

    private let state = Mutex(State())
    private let stopped = Atomic<Bool>(false)

    var isStopped: Bool { stopped.load(ordering: .relaxed) }
    var isAwaited: Bool { state.withLock { $0.awaiting > 0 } }

    func join() {
        state.withLock { $0.awaiting += 1 }
    }

    /// True for the last one out.
    func leave() -> Bool {
        state.withLock { state in
            state.awaiting -= 1
            return state.awaiting <= 0
        }
    }

    func stop() {
        stopped.store(true, ordering: .relaxed)
    }

    func give(_ contents: FolderContents) {
        let waiters = state.withLock { state in
            state.contents = contents
            defer { state.waiters = [:] }
            return Array(state.waiters.values)
        }
        waiters.forEach { $0.resume() }
    }

    func taken() -> FolderContents? {
        state.withLock { $0.contents }
    }

    /// Returns when the answer is given, when `budget` runs out, or when the task is canceled, whichever
    /// comes first. It waits on a continuation, not in a sleep loop: `Task.sleep` throws at once in a canceled
    /// task, so such a loop would spin. The deadline only wakes the waiter, so it is cheap to run at
    /// user-initiated priority, where other work does not hold it back.
    func wait(_ budget: TimeInterval) async {
        guard budget > 0 else { return }
        let waiter = state.withLock { state in
            state.lastWaiter += 1
            return state.lastWaiter
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let goesOnWaiting = state.withLock { state in
                    guard state.contents == nil, !state.woken.contains(waiter) else { return false }
                    state.waiters[waiter] = continuation
                    return true
                }
                guard goesOnWaiting else { return continuation.resume() }
                ReadBudget.end(after: budget, isWaiting: { self.isWaiting(waiter) }) { self.wake(waiter) }
            }
        } onCancel: {
            wake(waiter)
        }
    }

    private func isWaiting(_ waiter: Int) -> Bool {
        state.withLock { $0.contents == nil && !$0.woken.contains(waiter) }
    }

    /// Each waiter is woken once, by whichever comes first.
    private func wake(_ waiter: Int) {
        let continuation = state.withLock { state in
            state.woken.insert(waiter)
            return state.waiters.removeValue(forKey: waiter)
        }
        continuation?.resume()
    }
}
