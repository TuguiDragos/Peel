import Darwin
public import Foundation
import PeelPrivileged

/// The `brew` the person chose in Settings, for a Homebrew in a prefix of its own such as `/opt/brew`, which
/// Homebrew supports while the prefix is no longer than its default one. It is kept in the Peel folder, so the app
/// and `peel` run the same Homebrew, and it is never read from the environment: whatever could set a variable
/// would then choose which program Peel runs.
public struct HomebrewChoice: Sendable {
    public enum Refusal: Sendable, Equatable {
        case notBrew
        /// Nothing is at its place, as while the disk it is on is not connected.
        case missing
        case notAProgram
        /// Another account, `owner` by its short name when it has one, could change what it runs.
        case ownedByAnotherAccount(owner: String?)
        case writableByEveryone
        case diskDidNotAnswer
        /// The file that says which `brew` was chosen is there and can't be read.
        case unreadable
    }

    public struct Unrunnable: Sendable, Equatable {
        /// Nil when the choice itself can't be read.
        public let brew: URL?
        public let refusal: Refusal
    }

    public enum Reading: Sendable, Equatable {
        case nothingChosen
        case chosen(URL)
        case unreadable
    }

    public let url: URL

    public init(url: URL = HomebrewChoice.defaultURL) {
        self.url = url
    }

    /// Where a test keeps a choice of its own, in place of this Mac's.
    @TaskLocal static var standIn: URL?

    public static var defaultURL: URL {
        standIn ?? url(inHome: .homeDirectory)
    }

    static func url(inHome home: URL) -> URL {
        PeelFolder.url(inHome: home).appending(path: "homebrew.json")
    }

    /// What the file says was chosen. A choice that can't be read, like one that can no longer be run, stays the
    /// choice, so Peel runs no other `brew` in its place.
    public func reading() -> Reading {
        guard !url.isMissing else { return .nothingChosen }
        guard let data = BoundedRead.data(at: url) else { return .unreadable }
        do {
            let path = try JSONDecoder().decode(String?.self, from: data)
            return path.map { .chosen(URL(filePath: $0)) } ?? .nothingChosen
        } catch {
            return .unreadable
        }
    }

    /// The chosen `brew`, or nil when none was chosen or the choice can't be read.
    public func load() -> URL? {
        if case .chosen(let brew) = reading() { brew } else { nil }
    }

    /// Keeps `brew` as the one to run, or forgets the choice when it is nil, and answers why it couldn't be saved, or
    /// nil once it is.
    @discardableResult
    public func save(_ brew: URL?) -> FileProblem? {
        do {
            if reading() == .unreadable {
                try DamagedFile.settingAside(url)
            }
            try PeelFolder.write(try JSONEncoder().encode(brew?.path(percentEncoded: false)), to: url)
            return nil
        } catch {
            return FileProblem(error)
        }
    }

    /// The `brew` the person chose in a file panel that hands back `file`, and why it can't be the one Peel runs.
    public static func judged(_ file: URL) async -> (brew: URL, refusal: Refusal?) {
        await SlowRead.answer(onTheDiskOf: file) {
            let brew = asChosen(file, usualPlaces: Homebrew.usualPlaces)
            return (brew, refusal(of: brew))
        } ?? (file, .diskDidNotAnswer)
    }

    /// A panel shows the file a link leads to, so when a usual place is a link to that very file, as
    /// `/usr/local/bin/brew` is to `/usr/local/Homebrew/bin/brew` on an Intel Mac, the usual place was chosen.
    static func asChosen(_ brew: URL, usualPlaces: [URL]) -> URL {
        let file = brew.resolvingSymlinksInPath().path(percentEncoded: false)
        return usualPlaces.first { place in
            place.isSymbolicLink && place.resolvingSymlinksInPath().path(percentEncoded: false) == file
        } ?? brew
    }

    /// `refusal(of:)` for whoever must not wait for a network disk that fell silent.
    static func awaitedRefusal(of brew: URL) async -> Refusal? {
        await SlowRead.answer(onTheDiskOf: brew) { refusal(of: brew) } ?? .diskDidNotAnswer
    }

    /// Why `brew` cannot be the one Peel runs, or nil. A link is followed, since the file it leads to is what runs.
    static func refusal(of brew: URL, user: uid_t = getuid()) -> Refusal? {
        guard brew.lastPathComponent == "brew" else { return .notBrew }
        guard !brew.leadsToASilentDiskNow else { return .diskDidNotAnswer }
        let path = brew.path(percentEncoded: false)
        var info = stat()
        guard stat(path, &info) == 0 else { return [ENOENT, ENOTDIR].contains(errno) ? .missing : .notAProgram }
        guard info.st_mode & S_IFMT == S_IFREG, access(path, X_OK) == 0 else { return .notAProgram }
        guard info.st_uid == user || info.st_uid == 0 else {
            return .ownedByAnotherAccount(owner: AccountRecord.field(of: info.st_uid) { $0.pw_name })
        }
        return info.st_mode & S_IWOTH == 0 ? nil : .writableByEveryone
    }
}
