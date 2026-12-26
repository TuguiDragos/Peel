import CryptoKit
public import Foundation
internal import PeelPrivileged
import Security
import Synchronization

/// The seal on what History keeps: an HMAC of what Put Back believes of each record and journal line, made with a key
/// Peel keeps in the Keychain. Any program of the account can write History's files, so a record without the seal a
/// key it can't read makes is no word of Peel's on where to put an item back.
public struct HistorySeal: Sendable {
    private let key: SymmetricKey
    /// What a seal of this key begins with, which says no more of the key than that it made the seal. A seal another
    /// key made, such as one a new keychain no longer holds, is then read as no seal rather than as a forged one.
    private let mark: Data

    private static let markLength = 8

    init(key: SymmetricKey) {
        self.key = key
        mark = Data(HMAC<SHA256>.authenticationCode(for: Data("Peel History".utf8), using: key).prefix(Self.markLength))
    }

    /// What a seal says of what it is on.
    public enum Trust: Sendable, Equatable {
        /// Peel wrote it as it reads now.
        case sealed
        /// It carries no seal of this key: an earlier version of Peel wrote it, or the Keychain didn't answer then,
        /// or an earlier key sealed it, or this is `peel`, which never reads the key.
        case unsealed
        /// Its seal is this key's and doesn't match what it says, so something other than Peel wrote it or changed it.
        case forged
    }

    /// The seal Peel's app writes and checks with, once the Keychain answered (`answered`); nil for `peel` and for
    /// tests, which then write no seal and check none.
    public static var current: HistorySeal? { standIn ?? reading.seal }

    /// The seal a test writes and checks with.
    @TaskLocal static var standIn: HistorySeal?

    /// The read of the key the app makes, or one a test stands in for a Keychain that doesn't answer.
    @TaskLocal static var reading = keychain

    private static let keychain = Reading()

    /// Lets the app seal History with the key it keeps in the Keychain, made the first time, so nothing asks the
    /// person. The key is read once: at launch (`readTheKey`), or before then by whatever first writes or judges
    /// History. Without an answer from the Keychain, History is written without a seal and read as an earlier
    /// version's. `peel` never asks the Keychain.
    public static func useTheKeychain() {
        keychain.allow { KeychainKey.read().map { HistorySeal(key: $0) } }
    }

    /// Starts the read of the key, so the Keychain answers beside the rest of the launch.
    public static func readTheKey() {
        keychain.start()
    }

    /// Returns once the key has answered, starting its read if nothing has yet; at once where no read is allowed.
    public static func answered() async {
        guard standIn == nil else { return }
        await reading.answered()
    }

    /// Deletes the key's item, found by its service and account, never by its name, answering whether it is gone. Away
    /// from the main thread, since a locked keychain asks the person first.
    @concurrent public static func forgetTheKeychainKey() async -> Bool {
        // A first read may still be making the key, which would then outlive its deletion.
        await keychain.answered()
        keychain.forget()
        return KeychainKey.delete()
    }

    /// Deletes the key's item while Peel is in its place, the only time the keychain lets it, keeping the key to put
    /// back: nil when Peel holds no key, which it then leaves alone, else whether the item is gone.
    @concurrent public static func setTheKeyAside() async -> Bool? {
        await keychain.answered()
        guard keychain.seal != nil else { return nil }
        return KeychainKey.delete()
    }

    /// Adds the key Peel holds to the keychain again, answering whether an item of the key is there.
    @concurrent public static func putTheKeyBack() async -> Bool {
        guard let seal = keychain.seal else { return false }
        return [errSecSuccess, errSecDuplicateItem].contains(KeychainKey.add(seal.key))
    }

    /// The one read of the key, made once it is allowed, on a thread of its own: the Keychain may keep it waiting.
    final class Reading: Sendable {
        private struct State {
            var read: (@Sendable () -> HistorySeal?)?
            var seal: HistorySeal?
            var answer: Task<Void, Never>?
        }

        private let state = Mutex(State())

        var seal: HistorySeal? { state.withLock { $0.seal } }

        func allow(_ read: @escaping @Sendable () -> HistorySeal?) {
            state.withLock { if $0.read == nil { $0.read = read } }
        }

        func start() {
            state.withLock { state in
                guard state.answer == nil, let read = state.read else { return }
                state.answer = Task.detached { [self] in
                    let seal = await withCheckedContinuation { continuation in
                        let thread = Thread { continuation.resume(returning: read()) }
                        thread.qualityOfService = .userInitiated
                        thread.start()
                    }
                    self.state.withLock { $0.seal = seal }
                }
            }
        }

        func answered() async {
            start()
            await state.withLock { $0.answer }?.value
        }

        func forget() {
            state.withLock { $0.seal = nil }
        }
    }

    func seal(_ record: RemovalRecord) -> Data {
        seal(of: Self.message(of: record))
    }

    func seal(_ entry: RemovalJournal.Entry) -> Data {
        seal(of: Self.message(of: entry))
    }

    private func seal(of message: Data) -> Data {
        mark + Data(HMAC<SHA256>.authenticationCode(for: message, using: key))
    }

    /// A seal of this key that matches nothing, for what is taken in from a line something else wrote.
    var broken: Data { mark }

    func trust(of record: RemovalRecord) -> Trust {
        trust(of: record.seal, on: Self.message(of: record))
    }

    func trust(of entry: RemovalJournal.Entry) -> Trust {
        trust(of: entry.seal, on: Self.message(of: entry))
    }

    private func trust(of seal: Data?, on message: Data) -> Trust {
        guard let seal, seal.prefix(Self.markLength) == mark else { return .unsealed }
        let code = seal.dropFirst(Self.markLength)
        return HMAC<SHA256>.isValidAuthenticationCode(code, authenticating: message, using: key) ? .sealed : .forged
    }

    /// What a seal covers, in one fixed order: what Put Back reads of an item, with the time as History writes it.
    private struct Sealed: Encodable {
        let kind: String
        let id: UUID?
        let batch: UUID
        let originalPath: String
        let trashedPath: String
        let time: String
        let disk: TrashedDisk?
        let identity: TrashedItem.Identity?
        let replacedBy: TrashedItem.Identity?
        let stoppedJob: String?
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static func message(of record: RemovalRecord) -> Data {
        (try? encoder.encode(Sealed(
            kind: "record", id: record.id, batch: record.batch,
            originalPath: record.originalURL.path(percentEncoded: false),
            trashedPath: record.trashedURL.path(percentEncoded: false), time: LogTime.text(for: record.date),
            disk: record.disk, identity: record.identity, replacedBy: record.replacedBy, stoppedJob: record.stoppedJob
        ))) ?? Data()
    }

    private static func message(of entry: RemovalJournal.Entry) -> Data {
        let item = entry.item
        return (try? encoder.encode(Sealed(
            kind: "line", id: nil, batch: entry.batch,
            originalPath: item.originalURL.path(percentEncoded: false),
            trashedPath: item.trashedURL.path(percentEncoded: false), time: LogTime.text(for: item.date),
            disk: entry.disk, identity: item.identity, replacedBy: item.replacedBy, stoppedJob: item.stoppedJob
        ))) ?? Data()
    }
}

/// The key of History's seal, a generic password in the account's login keychain that only the app that made it reads
/// without macOS asking the person.
enum KeychainKey {
    /// The item, by its class, service, and account alone, so an item another program named alike is never it.
    static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.tuguidragos.Peel.History",
            kSecAttrAccount as String: "seal",
        ]
    }

    /// The one keychain the key is read from. Any program of the account can put a keychain of its own first among
    /// those macOS searches, with an item there under the same names.
    @diagnose(DeprecatedDeclaration, as: ignored, reason: "Nothing newer names one keychain kept in a file (TN3137)")
    static var loginKeychain: SecKeychain? {
        let file = URL.homeDirectory.appending(path: "Library/Keychains/login.keychain-db")
        var keychain: SecKeychain?
        return SecKeychainOpen(file.path(percentEncoded: false), &keychain) == errSecSuccess ? keychain : nil
    }

    static func asking(_ keychain: SecKeychain) -> [String: Any] {
        var item = query
        item[kSecMatchSearchList as String] = [keychain]
        item[kSecReturnData as String] = true
        return item
    }

    static func read() -> SymmetricKey? {
        guard let loginKeychain else { return nil }
        return withNoQuestion {
            var found: CFTypeRef?
            switch SecItemCopyMatching(asking(loginKeychain) as CFDictionary, &found) {
            case errSecSuccess:
                guard let data = found as? Data, data.count == 32 else { return nil }
                return SymmetricKey(data: data)
            case errSecItemNotFound:
                return make()
            default:
                return nil
            }
        }
    }

    /// Before it gives an app an item another program made, macOS asks for the person's password in the name of that
    /// app. Such an item is no key of Peel's, so it counts as none. No option of `SecItemCopyMatching` keeps macOS from
    /// asking about a keychain kept in a file, only this switch, which is the whole process's while the key is read.
    @diagnose(DeprecatedDeclaration, as: ignored, reason: "The only switch for a keychain kept in a file")
    private static func withNoQuestion<Answer>(_ read: () -> Answer) -> Answer {
        var mayAsk: DarwinBoolean = true
        SecKeychainGetUserInteractionAllowed(&mayAsk)
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(mayAsk.boolValue) }
        return read()
    }

    static func delete() -> Bool {
        guard let deleting else { return false }
        return [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(deleting as CFDictionary))
    }

    /// The key where Peel puts it, and in the default keychain, where Peel 1.4 put it. An item another program named
    /// alike in a keychain of its own stays there.
    static var deleting: [String: Any]? {
        guard let loginKeychain else { return nil }
        var item = query
        item[kSecMatchSearchList as String] = Array(Set([loginKeychain, defaultKeychain ?? loginKeychain]))
        // Without this, macOS deletes the first item it finds and leaves the others.
        item[kSecMatchLimit as String] = kSecMatchLimitAll
        return item
    }

    @diagnose(DeprecatedDeclaration, as: ignored, reason: "Nothing newer names the default keychain (TN3137)")
    static var defaultKeychain: SecKeychain? {
        var keychain: SecKeychain?
        return SecKeychainCopyDefault(&keychain) == errSecSuccess ? keychain : nil
    }

    private static func make() -> SymmetricKey? {
        let key = SymmetricKey(size: .bits256)
        return add(key) == errSecSuccess ? key : nil
    }

    static func add(_ key: SymmetricKey) -> OSStatus {
        guard let loginKeychain else { return errSecNoSuchKeychain }
        return SecItemAdd(adding(key, to: loginKeychain) as CFDictionary, nil)
    }

    static func adding(_ key: SymmetricKey, to keychain: SecKeychain) -> [String: Any] {
        var item = query
        item[kSecUseKeychain as String] = keychain
        item[kSecAttrLabel as String] = "Peel History"
        item[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        return item
    }
}

/// A place macOS keeps from programs that weren't allowed in, which Peel reaches with Full Disk Access: Put Back
/// takes an item there from a record Peel can't check only once the person says so.
public enum GuardedPlace: Sendable, Hashable {
    case desktop, documents, downloads, iCloudDrive
    /// The container of an app, named by its identifier.
    case container(String)
    /// A group container, named by its group.
    case groupContainer(String)

    /// The guarded place something put at `url` lands in, also when a link or another name of the disk leads there. The
    /// disk is asked without opening a folder, since macOS asks the person before Peel opens one in another app's data.
    static func reached(by url: URL, home: URL) -> GuardedPlace? {
        guard !url.isOnASilentDisk else { return named(by: url, home: home) }
        let located = PathPattern.locatedWithoutOpening(url.path(percentEncoded: false)).flatMap {
            GuardedPlace(of: URL(filePath: $0), home: PathPattern.canonicalWithoutOpening(home))
        }
        return located ?? named(by: url, home: home)
    }

    /// The guarded place `url` names as it is written, under the home or under the folder a link leads to in its place,
    /// which is how Spotlight names a file in a home kept on another disk.
    static func named(by url: URL, home: URL) -> GuardedPlace? {
        GuardedPlace(of: url, home: home) ?? GuardedPlace(of: url, home: PathPattern.canonicalWithoutOpening(home))
    }

    init?(of url: URL, home: URL) {
        let names = PathComponents.of(PathPattern.comparablePath(of: url).lowercased())
        let homeNames = PathComponents.of(PathPattern.comparablePath(of: home).lowercased())
        let original = PathComponents.of(PathPattern.comparablePath(of: url))
        guard names.count > homeNames.count, names.starts(with: homeNames) else { return nil }
        let inside = Array(names.dropFirst(homeNames.count))
        let spelled = Array(original.dropFirst(homeNames.count))
        switch inside.first {
        case "desktop": self = .desktop
        case "documents": self = .documents
        case "downloads": self = .downloads
        case "library" where inside.count > 2 && inside[1] == "containers": self = .container(spelled[2])
        case "library" where inside.count > 2 && inside[1] == "group containers": self = .groupContainer(spelled[2])
        case "library" where inside.count > 1 && inside[1] == "mobile documents": self = .iCloudDrive
        default: return nil
        }
    }
}

/// What the seals of some records say before their items go back.
public struct SealAnswers: Sendable {
    /// Why each item that stays in the Trash does, by its record.
    public private(set) var refusals: [RemovalRecord.ID: RestoreFailure] = [:]
    /// The records Peel can't check.
    public private(set) var unchecked: Set<RemovalRecord.ID> = []

    public init() {}

    /// Away from the main actor, since asking where an item goes back to can wait on a disk.
    @concurrent
    public static func of(
        _ records: [RemovalRecord], by seal: HistorySeal?, on disks: MountedDisks, confirmed: Set<GuardedPlace> = []
    ) async -> SealAnswers {
        var answers = SealAnswers()
        for record in records {
            let trust = seal?.trust(of: record) ?? .unsealed
            answers.refusals[record.id] = record.refusalBySeal(trust, on: disks, confirmed: confirmed)
            if trust != .sealed { answers.unchecked.insert(record.id) }
        }
        return answers
    }
}

/// The items of a Put Back whose records Peel can't check, and the places macOS guards the person said yes to.
public struct UncheckedItems: Sendable {
    private let items: Set<TrashedItem>
    private let confirmed: Set<GuardedPlace>

    public init(_ items: [TrashedItem] = [], confirmed: Set<GuardedPlace> = []) {
        self.items = Set(items)
        self.confirmed = confirmed
    }

    /// Why `item` stays out of `place`: the person didn't say yes to it, and no record Peel wrote names it, as when a
    /// link put on the path since the move leads there.
    func refusal(of item: TrashedItem, into place: GuardedPlace?, home: URL) -> RestoreFailure? {
        guard let place, !confirmed.contains(place),
              items.contains(item) || place != GuardedPlace.named(by: item.originalURL, home: home)
        else { return nil }
        return .guardedPlace(place)
    }
}
