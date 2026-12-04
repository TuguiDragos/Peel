public import Foundation
import PeelPrivileged

/// Git's global settings, read and changed through `git config --global`, Git's own command, in the home Peel
/// serves. `/usr/bin/git` is never run, since without the developer tools it asks macOS to install them.
public struct GitConfig: Sendable {
    /// What kept Git from making a change.
    public enum Refusal: Sendable, Equatable {
        /// What Git wrote on its standard error, in its own words.
        case said(String)
        /// It didn't start, didn't answer in time, or was stopped.
        case noAnswer
    }

    public let executable: URL
    let home: URL

    public static func find(home: URL = .homeDirectory) async -> GitConfig? {
        let folder = await DeveloperFolder.active()
        let homebrew = Homebrew.executableURL?.deletingLastPathComponent().deletingLastPathComponent()
        return find(developerFolder: folder, homebrewPrefix: homebrew, home: home)
    }

    static func find(developerFolder: URL?, homebrewPrefix: URL?, home: URL) -> GitConfig? {
        [developerFolder?.appending(path: "usr/bin/git"), homebrewPrefix?.appending(path: "bin/git")]
            .compactMap { $0 }
            .first { FileManager.default.isExecutableFile(atPath: $0.path(percentEncoded: false)) }
            .map { GitConfig(executable: $0, home: home) }
    }

    /// The global settings by their names in lowercase, a key written with no value as `.some(nil)`. None when
    /// there is no global file, and nil when Git could not read them.
    public func settings() async -> [String: String?]? {
        let files = [home.appending(path: ".gitconfig"), home.appending(path: ".config/git/config")]
        guard files.contains(where: { !$0.isMissing }) else { return [:] }
        return await list(["config", "--global", "--list", "-z"])
    }

    /// What Git applies outside a repository: every file it reads, its own and both global ones, with what they
    /// include, the last value of a key winning. `--global` reads only `~/.gitconfig` while it is there. Run from `/`,
    /// so no repository's own settings come in.
    public func appliedSettings() async -> [String: String?]? {
        await list(["-C", "/", "config", "--list", "-z"])
    }

    private func list(_ arguments: [String]) async -> [String: String?]? {
        guard case .success(let output) = await run(arguments), output.status == 0 else { return nil }
        var settings: [String: String?] = [:]
        for entry in output.standardOutput.split(separator: 0) {
            let text = String(decoding: entry, as: UTF8.self)
            if let newline = text.firstIndex(of: "\n") {
                settings[text[..<newline].lowercased()] = String(text[text.index(after: newline)...])
            } else {
                settings[text.lowercased()] = .some(nil)
            }
        }
        return settings
    }

    /// Where a key is set outside the file `git config --global` writes.
    public enum SetElsewhere: Sendable, Equatable {
        /// A file the global settings include, read where its include stands, so its value can win.
        case includedFile
        /// `~/.config/git/config`, which Git reads beside `~/.gitconfig` while both are there, and before it
        /// (`git-config(1)`, FILES), while `--global` writes only `~/.gitconfig`.
        case otherGlobalFile
        /// The settings file of the Git that is installed, where Apple's Git sets `init.defaultBranch`.
        case installedGit
    }

    /// The keys, in lowercase, set where `git config --global` doesn't write: in a file the global settings include,
    /// or, while the file it writes doesn't set them, in the other global file or the installed Git's own, which Git
    /// reads before it.
    public func keysSetElsewhere() async -> [String: SetElsewhere] {
        let global = await entries(["--global"])
        let written = Set(global.filter { !$0.isAnInclude }.map(\.key))
        var other: [Entry] = []
        if let file = otherGlobalFile {
            other = await entries(["--file", file.path(percentEncoded: false)])
        }
        var found: [String: SetElsewhere] = [:]
        for key in await keysSetByIncludedFiles(includedBy: global + other) {
            found[key] = .includedFile
        }
        for entry in other where !entry.isAnInclude && !written.contains(entry.key) {
            found[entry.key] = found[entry.key] ?? .otherGlobalFile
        }
        for entry in await entries(["--system"]) where !entry.isAnInclude && !written.contains(entry.key) {
            found[entry.key] = found[entry.key] ?? .installedGit
        }
        return found
    }

    /// `~/.config/git/config` while `~/.gitconfig` is there too, the one `--global` writes.
    private var otherGlobalFile: URL? {
        let other = home.appending(path: ".config/git/config")
        return home.appending(path: ".gitconfig").isMissing || other.isMissing ? nil : other
    }

    /// The keys, in lowercase, that the files `including` include set, through `include.path` or
    /// `includeIf.<condition>.path`, and the files those include. Git reads an included file where its include
    /// stands and the last value wins (`git help config`), so a key written at the end of the global file would win
    /// over the person's own in every folder their condition names.
    private func keysSetByIncludedFiles(includedBy including: [Entry]) async -> Set<String> {
        var keys: Set<String> = []
        var read: Set<String> = []
        var pending = Self.includes(in: including, home: home)
        while let file = pending.popLast(), read.count < 64 {
            let path = file.path(percentEncoded: false)
            guard read.insert(path).inserted, !file.isMissing else { continue }
            let entries = await entries(["--file", path])
            keys.formUnion(entries.filter { !$0.isAnInclude }.map(\.key))
            pending += Self.includes(in: entries, home: home)
        }
        return keys
    }

    private struct Entry {
        let file: String
        let key: String
        let value: String?

        var isAnInclude: Bool { key == "include.path" || key.hasPrefix("includeif.") && key.hasSuffix(".path") }
    }

    /// Each setting of `scope`, its key in lowercase, with the file it comes from.
    private func entries(_ scope: [String]) async -> [Entry] {
        guard case .success(let output) = await run(["config"] + scope + ["--list", "-z", "--show-origin"]),
              output.status == 0
        else { return [] }
        let fields = output.standardOutput.split(separator: 0, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
        return stride(from: 0, to: fields.count - 1, by: 2).compactMap { index in
            guard fields[index].hasPrefix("file:") else { return nil }
            let entry = fields[index + 1]
            let newline = entry.firstIndex(of: "\n")
            return Entry(
                file: String(fields[index].dropFirst("file:".count)),
                key: String(entry[..<(newline ?? entry.endIndex)]).lowercased(),
                value: newline.map { String(entry[entry.index(after: $0)...]) }
            )
        }
    }

    /// The files `entries` include: a path beginning with `~/` is taken from the home and a relative one from the
    /// file its include is in, as Git takes them.
    private static func includes(in entries: [Entry], home: URL) -> [URL] {
        entries.filter(\.isAnInclude).compactMap { entry in
            guard let path = entry.value, !path.isEmpty else { return nil }
            if path.hasPrefix("~/") { return home.appending(path: String(path.dropFirst(2))) }
            if path.hasPrefix("/") { return URL(filePath: path) }
            return URL(filePath: entry.file).deletingLastPathComponent().appending(path: path)
        }
    }

    /// Every setting this Git knows, in lowercase, as `git help --config` lists them. A setting whose keys are not
    /// all known is never offered, so a Git that renames or drops one never gets a key it would ignore.
    public func knownKeys() async -> Set<String>? {
        guard case .success(let output) = await run(["help", "--config"]), output.status == 0 else { return nil }
        return Set(output.text.split(separator: "\n").map { $0.lowercased() })
    }

    /// Sets `key` to `value`, and answers why Git didn't, or nil once it did.
    public func set(_ key: String, to value: String) async -> Refusal? {
        refusal(of: await run(["config", "--global", "--replace-all", key, value]))
    }

    /// Removes every value of `key`, and answers why Git didn't, or nil once it did. Git answers 5 when there is
    /// none, which is what was asked.
    public func remove(_ key: String) async -> Refusal? {
        refusal(of: await run(["config", "--global", "--unset-all", key]), alsoDone: 5)
    }

    private func refusal(of run: Result<Subprocess.Output, Subprocess.Failure>, alsoDone: Int32? = nil) -> Refusal? {
        switch run {
        case .failure: .noAnswer
        case .success(let output) where output.status == 0 || output.status == alsoDone: nil
        case .success(let output): .said(output.errorText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Git can be Homebrew's, in a folder any program of the account can write, so it runs on its own.
    private func run(_ arguments: [String]) async -> Result<Subprocess.Output, Subprocess.Failure> {
        await Subprocess.runOnItsOwn(
            executable.path(percentEncoded: false),
            arguments,
            environment: ["HOME": home.pathAsHOME, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"],
            timeout: 10
        )
    }
}
