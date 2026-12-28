import Foundation

/// Discord's app only opens another one, which Discord updates in the data folder of the account. It documents nothing
/// of how it picks that one: these are the rules Discord 0.0.427 was seen to follow.
public struct DiscordLauncher: Sendable, Hashable {
    private let dataFolder: String
    private let openedApp: String

    private static let dataFolders = [
        "stable": "discord", "ptb": "discordptb", "canary": "discordcanary", "development": "discorddevelopment",
    ]

    /// Nil for any other app, and for an older Discord, which carries its program in its own bundle.
    init?(ofAppAt url: URL) {
        let settings = Self.settings(at: url.appending(path: "Contents/Resources/launcher.conf"))
        guard let folder = settings["channel"].flatMap({ Self.dataFolders[$0] }),
              let app = settings["executable"], !app.isEmpty, !app.contains("/")
        else { return nil }
        (dataFolder, openedApp) = (folder, app)
    }

    /// Nil while its bundle, `installed`, is no older: Discord then updates itself when it opens next.
    func runningVersion(newerThan installed: String?, home: URL, knownCopies: () -> [URL]) -> String? {
        let data = home.appending(path: "Library/Application Support/\(dataFolder)", directoryHint: .isDirectory)
        let names = names(in: data, knownCopies: knownCopies)
        // Phoenix is another Discord, opened only when the settings ask for it.
        let asked = Self.settings(at: data.appending(path: "launcher_settings.toml"))["distribution"]
        let kinds = asked == "phoenix" ? ["phoenix", "app"] : ["app"]
        let version = kinds.lazy.compactMap { version(of: $0, among: names, in: data) }.first
        guard let version, installed.map({ VersionComparison.isNewer(version, than: $0) }) ?? true else { return nil }
        return version
    }

    /// The names in the data folder. macOS 27 lets only an app with Full Disk Access list it, so without that they come
    /// from the copies there that macOS knows, since it has opened them.
    private func names(in data: URL, knownCopies: () -> [URL]) -> [String] {
        if let names = try? FileManager.default.contentsOfDirectory(atPath: data.path(percentEncoded: false)) {
            return names
        }
        let folder = PathPattern.comparablePath(of: PathPattern.canonicalWithoutOpening(data))
        return knownCopies().map { $0.deletingLastPathComponent() }
            .filter { PathPattern.comparablePath(of: $0.deletingLastPathComponent()) == folder }
            .map(\.lastPathComponent)
    }

    /// The version written down for a kind of Discord if it can run, else the newest that can.
    private func version(of kind: String, among names: [String], in data: URL) -> String? {
        let versions = names.filter { $0.hasPrefix("\(kind)-") }.map { String($0.dropFirst(kind.count + 1)) }
            .compactMap { version in Self.numbers(of: version).map { (version, numbers: $0) } }
            .sorted { $1.numbers.lexicographicallyPrecedes($0.numbers) }.map(\.0)
        let next = Self.settings(at: data.appending(path: "install-state/\(kind).toml"))["next"]
        return (versions.filter { $0 == next } + versions).first { version in
            let program = data.appending(path: "\(kind)-\(version)/\(openedApp).app/Contents/MacOS/\(openedApp)")
            return FileManager.default.isExecutableFile(atPath: program.path(percentEncoded: false))
        }
    }

    private static func numbers(of version: String) -> [Int]? {
        let numbers = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return numbers.count == 3 && !numbers.contains(nil) ? numbers.compactMap(\.self) : nil
    }

    /// The `key = "text"` lines of a file in TOML, which are all Discord writes in these.
    private static func settings(at url: URL) -> [String: String] {
        let text = BoundedRead.data(at: url, maximum: 65_536).map { String(decoding: $0, as: UTF8.self) } ?? ""
        let lines = text.split(whereSeparator: \.isNewline).compactMap {
            $0.wholeMatch(of: /\s*([\w-]+)\s*=\s*"([^"\\]*)"\s*(#.*)?/)
        }
        return Dictionary(lines.map { (String($0.1), String($0.2)) }) { first, _ in first }
    }
}
