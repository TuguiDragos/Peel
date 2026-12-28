import Foundation

/// What picks the version an app runs when it updates itself outside its bundle.
public enum AppLoader: Sendable, Hashable {
    case obsidian(loaderVersion: String)
    case discord(DiscordLauncher)

    static func ofApp(at url: URL) -> Self? {
        ObsidianLoader.loaderVersion(ofAppAt: url).map { .obsidian(loaderVersion: $0) }
            ?? DiscordLauncher(ofAppAt: url).map { .discord($0) }
    }

    /// Nil when the app runs the `installed` version, its bundle's.
    func runningVersion(of identifier: String?, installed: String?, home: URL) -> String? {
        switch self {
        case .obsidian(let loaderVersion):
            ObsidianLoader.runningVersion(loader: loaderVersion, home: home)
        case .discord(let launcher):
            launcher.runningVersion(newerThan: installed, home: home) {
                identifier.map(AppInspector.applicationURLs(forBundleIdentifier:)) ?? []
            }
        }
    }
}
