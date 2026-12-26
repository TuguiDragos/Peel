import Darwin
public import Foundation
internal import PeelPrivileged

public enum AccessState: Sendable, Hashable {
    case granted
    case missing
    case unknown
}

public enum FullDiskAccess {
    /// Checks whether Peel has Full Disk Access. macOS has no API for it, so Peel tries to list folders that only
    /// Full Disk Access opens, one after another, and the first clear answer decides.
    @concurrent
    public static func state(home: URL = .homeDirectory) async -> AccessState {
        currentState(home: home)
    }

    /// The same, read on the caller's thread.
    static func currentState(
        home: URL = .homeDirectory, listing: (URL) -> Refusal? = FullDiskAccess.whyUnlistable
    ) -> AccessState {
        for probe in probes(in: home) {
            switch listing(probe) {
            case nil: return .granted
            case .privacy: return .missing
            case .permissions, .other: continue
            }
        }
        return .unknown
    }

    static func probes(in home: URL) -> [URL] {
        [".Trash", "Library/Containers/com.apple.Safari", "Library/Safari"].map {
            home.appending(path: $0, directoryHint: .isDirectory)
        }
    }

    /// Why a folder can't be opened or listed: macOS's privacy (TCC) protection fails with `EPERM`, which Full Disk
    /// Access lifts, and the folder's own permissions with `EACCES`, which it doesn't change, as for a `.Trash` that
    /// `sudo` left owned by root.
    public enum Refusal: Sendable, Hashable {
        case privacy
        case permissions
        case other

        public init(error: Int32) {
            self = switch error {
            case EPERM: .privacy
            case EACCES: .permissions
            default: .other
            }
        }
    }

    public static func whyUnlistable(_ url: URL) -> Refusal? {
        listing(url)
    }

    /// For a test: no test can make macOS keep a process out of a folder.
    @TaskLocal static var listing: @Sendable (URL) -> Refusal? = { url in
        guard let directory = opendir(url.path(percentEncoded: false)) else { return Refusal(error: errno) }
        closedir(directory)
        return nil
    }

    /// For a question asked on a thread of its own, which a task local does not reach.
    public static var isRefusedByPrivacy: @Sendable (URL) -> Bool {
        { [listing] in listing($0) == .privacy }
    }

    /// A refusal alone is not enough: macOS can keep a folder closed with Full Disk Access on too.
    static func wouldOpen(
        anyOf folders: some Sequence<URL>, listing: (URL) -> Refusal? = FullDiskAccess.whyUnlistable
    ) -> Bool {
        folders.contains { listing($0) == .privacy } && mayBeMissing(listing: listing)
    }

    /// The same, asking nothing of a disk that does not answer.
    static func wouldOpen(anyThatAnswersAmong folders: [URL]) async -> Bool {
        let isRefused = isRefusedByPrivacy
        let refused = await folders.concurrentMap(width: 4) { folder in
            await SlowRead.answer(about: PathPattern.comparablePath(of: folder)) { isRefused(folder) } == true
        }
        return refused.contains(true) && mayBeMissing()
    }

    public static func mayBeMissing() -> Bool {
        mayBeMissing(listing: whyUnlistable)
    }

    private static func mayBeMissing(listing: (URL) -> Refusal?) -> Bool {
        currentState(listing: listing) != .granted
    }

    /// Whether Peel offers to reopen itself: Full Disk Access is still missing, and System Settings, where it is turned
    /// on, has been in front since Peel started. On macOS 26, access given there reaches only a process started after
    /// it, while on macOS 27 it reaches the running app at once (`reachesARunningApp`), so reopening helps nothing.
    public static func offersReopen(
        _ state: AccessState, systemSettingsWasInFront: Bool, reachesARunningApp: Bool
    ) -> Bool {
        state == .missing && systemSettingsWasInFront && !reachesARunningApp
    }

    public static let settingsURL =
        URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")!
}

/// The link at `/usr/local/bin/peel` to the command line tool inside Peel: the command that creates it, and
/// whether it leads to this copy of Peel.
public enum CommandLineTool {
    public static let path = "/usr/local/bin/peel"
    /// Where Homebrew links the tool when it installs Peel on a Mac with Apple silicon. On an Intel Mac it links
    /// it at `path` itself.
    public static let homebrewPath = "/opt/homebrew/bin/peel"
    /// Every place a `peel` command of this copy's can be: the link Peel offers to make, and Homebrew's.
    public static let paths = [path, homebrewPath]

    /// Whether a `peel` command leads to this copy's tool, from any of `paths`.
    public static func isOnThePath(embedded: URL, at paths: [String] = paths) -> Bool {
        paths.contains { standing(at: $0, embedded: embedded) == .installed }
    }

    /// The link's standing as Settings and Home show it: installed once any of `paths` leads to this copy's tool, as
    /// Homebrew's does on a Mac with Apple silicon, and otherwise the standing of the link Peel offers to make.
    public static func standingOnThePath(embedded: URL, at paths: [String] = paths) -> Standing {
        isOnThePath(embedded: embedded, at: paths) ? .installed : standing(at: paths[0], embedded: embedded)
    }

    public enum Standing: Sendable, Hashable {
        case installed
        case missing
        /// A link to the tool inside another copy of Peel, moved or gone, or to this copy's tool when it does not run.
        /// Replacing it takes nothing but the link.
        case otherPeel
        /// A file that is not a link, or a link to anything but a Peel's tool. It may not be Peel's, so Peel never
        /// offers a command that replaces it.
        case somethingElse(Other)
    }

    public enum Other: Sendable, Hashable {
        case file
        /// A link, to where it leads.
        case link(to: String)
    }

    /// Where Peel is running from. It decides whether a link to the tool inside Peel keeps working.
    public enum Place: Sendable, Hashable {
        /// `/Applications` or `~/Applications`, where an app stays put.
        case applications
        /// The temporary copy macOS runs an app from while it is still marked as downloaded (App Translocation).
        /// Its path changes every time and it is gone when the app quits, so no link may point into it.
        case temporaryCopy
        /// A disk Peel can't write to, such as the disk image it came on, which is ejected sooner or later.
        case readOnlyVolume
        /// Anywhere else, such as Downloads, a disk image, or a build folder. An app there may still be moved.
        case elsewhere
    }

    public static func place(
        of bundle: URL = Bundle.main.bundleURL, home: URL = .homeDirectory,
        isReadOnly: (URL) -> Bool = SelfRemoval.isOnAReadOnlyVolume
    ) -> Place {
        let path = PathPattern.comparablePath(of: bundle)
        guard !PathPattern.isInATranslocatedCopy(path) else { return .temporaryCopy }
        let applications = ["/Applications", PathPattern.comparablePath(of: home) + "/Applications"]
        guard !applications.contains(where: { PathComponents.isPath(path, inside: $0) }) else { return .applications }
        return isReadOnly(bundle) ? .readOnlyVolume : .elsewhere
    }

    /// The shell command that links the tool, built from where Peel really is rather than a fixed path, or nil once the
    /// link leads to this copy's tool, where something that may not be Peel's is in the link's place, and from a
    /// temporary copy or a read-only disk, whose link would lead nowhere once Peel quits or the disk is ejected.
    /// `ln -f` deletes what is there, so only a link to another Peel's tool is replaced.
    public static func installCommand(embedded: URL, standing: Standing) -> String? {
        guard let path = lastingPath(of: embedded) else { return nil }
        let link = switch standing {
        case .missing: "ln -s"
        case .otherPeel: "ln -sf"
        case .installed, .somethingElse: nil as String?
        }
        return link.map { "sudo mkdir -p /usr/local/bin && sudo \($0) '\(path)' \(CommandLineTool.path)" }
    }

    public struct ShellLine: Sendable, Equatable {
        public let file: String
        public let line: String
    }

    /// What an account that is not an administrator adds to the startup file its shell reads to run `peel` from
    /// anywhere, since the link takes `sudo`. Finding that file can mean reading long startup files.
    @concurrent public static func shellLine(embedded: URL) async -> ShellLine? {
        shellLine(embedded: embedded, shell: ShellSessions.shellInTerminal(), home: .homeDirectory)
    }

    /// A function, since the shell reads an alias's text again and would split a path at a space.
    static func shellLine(embedded: URL, shell: String?, home: URL) -> ShellLine? {
        guard let path = lastingPath(of: embedded) else { return nil }
        let line = "peel() { '\(path)' \"$@\"; }"
        switch shell.map(ShellSessions.name) {
        case "fish":
            return ShellLine(file: "~/.config/fish/config.fish", line: "function peel; '\(path)' $argv; end")
        case "bash":
            // Terminal starts a login shell, and bash then reads the first of these that is there and no other.
            let read = [".bash_profile", ".bash_login", ".profile"].first {
                FileManager.default.isReadableFile(atPath: home.appending(path: $0).path(percentEncoded: false))
            }
            return ShellLine(file: "~/" + (read ?? ".bash_profile"), line: line)
        case "zsh":
            let zshrc = ShellSessions.zshInTerminal(home: home)
                .zshrcByTheText(home: home, zdotdir: ShellSessions.sessionZDOTDIR)
            let file = zshrc.map { $0.path(below: home).map { "~/" + $0 } ?? $0.path(percentEncoded: false) }
            return ShellLine(file: file ?? ".zshrc", line: line)
        default:
            return ShellLine(file: "~/.zshrc", line: line)
        }
    }

    /// The tool's path with each single quote closed, escaped, and reopened, or nil from a temporary copy or a
    /// read-only disk, whose tool goes away once Peel quits or the disk is ejected.
    private static func lastingPath(of embedded: URL) -> String? {
        let bundle = embedded.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard ![.temporaryCopy, .readOnlyVolume].contains(place(of: bundle)) else { return nil }
        return embedded.path(percentEncoded: false).replacingOccurrences(of: "'", with: "'\\''")
    }

    public static func standing(at path: String = CommandLineTool.path, embedded: URL) -> Standing {
        let manager = FileManager.default
        guard let destination = try? manager.destinationOfSymbolicLink(atPath: path) else {
            var info = stat()
            guard lstat(path, &info) == 0 else { return .missing }
            // A file that is not a link: something else named `peel`, not Peel's tool.
            return .somethingElse(.file)
        }
        let target = URL(filePath: destination, relativeTo: URL(filePath: path).deletingLastPathComponent())
            .standardizedFileURL
        guard target.path(percentEncoded: false) == embedded.standardizedFileURL.path(percentEncoded: false) else {
            return isAPeelsTool(target) ? .otherPeel : .somethingElse(.link(to: target.path(percentEncoded: false)))
        }
        return manager.isExecutableFile(atPath: target.path(percentEncoded: false)) ? .installed : .otherPeel
    }

    /// Whether `url` is where a copy of Peel keeps its tool: `<name>.app/Contents/Helpers/peel`.
    private static func isAPeelsTool(_ url: URL) -> Bool {
        let names = url.pathComponents
        return names.count >= 4 && names.suffix(3) == ["Contents", "Helpers", "peel"]
            && PathComponents.isNamedAsAnApp(names[names.count - 4])
    }
}

/// App Management has no API, so only a removal shows whether Peel has it.
public enum AppManagement {
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")!

    /// What a removal shows about App Management, or nil when it shows nothing. App Management keeps apps of one team
    /// from changing another's (WWDC 2022, "What's new in privacy"), so only a bundle signed by another team than
    /// Peel's says anything: moved by Peel, it means granted; refused from a folder the user can write to, when nothing
    /// locks it, missing.
    /// Bundles the root helper moved don't count, since the helper doesn't need Peel's permission. Reading a signature
    /// asks `trustd`, so it never runs on the main thread.
    @concurrent
    public static func state(
        after result: TrashResult,
        appBundles: Set<URL>,
        movedByTheHelper: Set<URL> = []
    ) async -> AccessState? {
        await state(
            after: result, appBundles: appBundles, movedByTheHelper: movedByTheHelper, ownTeam: CodeSigning.currentTeam
        )
    }

    @concurrent
    static func state(
        after result: TrashResult,
        appBundles: Set<URL>,
        movedByTheHelper: Set<URL> = [],
        ownTeam: String?,
        teamOf: @Sendable (URL) -> String? = CodeSignature.teamIdentifier(at:)
    ) async -> AccessState? {
        let asked = appBundles.subtracting(movedByTheHelper)
        let guarded = result.trashed.contains { item in
            asked.contains(item.originalURL) && teamOf(item.trashedURL).map { $0 != ownTeam } == true
        }
        if guarded {
            return .granted
        }
        return result.failures.contains { asked.contains($0.url) && refused($0) } ? .missing : nil
    }

    /// The first of `apps` whose own move macOS refused for want of App Management, which Home names: an app the
    /// helper moved is none, and neither is a leftover that is itself an app.
    public static func refusedApp(
        among apps: [InstalledApp], after result: TrashResult, movedByTheHelper: Set<URL> = []
    ) -> InstalledApp? {
        apps.first { app in
            !movedByTheHelper.contains(app.url) && result.failures.contains { $0.url == app.url && refused($0) }
        }
    }

    /// Whether macOS refused `failure` for want of App Management: an app another team signs, refused from a folder
    /// the user can write to, with nothing locking it. The removal alert asks the same.
    public static func refused(_ failure: TrashFailure) -> Bool {
        failure.reason == .notPermitted && failure.isAnotherTeamsApp && isRefusedForWantOfPermission(failure.url)
    }

    /// Whether a refused move of `url` could come from App Management: the user can write to the bundle's folder, and
    /// nothing locks the bundle.
    static func isRefusedForWantOfPermission(_ url: URL) -> Bool {
        let canBeMoved = !FileAccess.requiresPrivilegesToRemove(url) || FileAccess.isProtectedByPrivacy(url)
        return canBeMoved && !FileAccess.isLocked(url)
    }
}
