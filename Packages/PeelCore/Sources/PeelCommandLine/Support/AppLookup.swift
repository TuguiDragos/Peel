import Foundation
import PeelCore

enum AppLookup {
    enum Failure: Error, Equatable, CustomStringConvertible {
        case notFound(String)
        case ambiguous(String, [String])
        case unreadable(String, AppInspector.Unreadable)
        case excluded(String)
        case exclusionsUnreadable(String, FileProblem?)

        var description: String {
            switch self {
            case .notFound(let query):
                "No installed app matches \"\(Output.plain(query))\". Run `peel apps` to see installed apps."
            case .ambiguous(let query, let paths):
                "Several apps match \"\(Output.plain(query))\". Use one of these paths:\n" + paths.map { "  \(Output.plain($0))" }.joined(separator: "\n")
            case .unreadable(let path, let reason):
                Self.sentence(saying: reason, about: Output.plain(path))
            case .excluded(let name):
                "\(Output.plain(name)) is excluded in Peel's settings, so Peel leaves it alone."
            case .exclusionsUnreadable(let path, let why):
                "Peel couldn't read your exclusions at \(Output.plain(path)), so it left everything alone. Open Peel and click Start Over in Settings > Exclusions." + why.sentence
            }
        }

        private static func sentence(saying reason: AppInspector.Unreadable, about path: String) -> String {
            switch reason {
            case .gone: "\(path) isn't there."
            case .notAnApp: "\(path) isn't an app."
            case .noInfo: "\(path) has no Info.plist, the file that says what an app is, so Peel can't read it as one."
            case .infoClosed: "Permissions keep your account from reading the Info.plist in \(path), so Peel can't read it as an app."
            case .infoKeptByPrivacy: "macOS keeps your terminal app from reading the Info.plist in \(path). Allow it in System Settings > Privacy & Security > Files and Folders, or give it Full Disk Access."
            case .infoKeptEvenWithFullDiskAccess: "macOS keeps your terminal app from reading the Info.plist in \(path) even with Full Disk Access, so Peel cannot read it as an app."
            case .infoDamaged: "The Info.plist in \(path) isn't a property list Peel can read, so Peel can't read it as an app."
            case .builtForAnotherPlatform: "\(path) is built for another Apple platform, not for the Mac, so Peel has nothing to uninstall."
            case .didNotAnswer: "The disk that holds \(path) didn't answer in time, so Peel can't read it as an app."
            }
        }
    }

    /// Throws when `app` is excluded in Peel's settings, so the command line leaves it alone as the app does.
    /// While the saved list can't be read, it throws for every app, since what the user excluded is unknown.
    static func refuseIfExcluded(
        _ app: InstalledApp,
        by exclusions: Exclusions,
        savedAt url: URL = ExclusionStore.defaultURL
    ) throws(Failure) {
        if let refusal = refusal(of: app, by: exclusions, savedAt: url) { throw refusal }
    }

    static func refusal(
        of app: InstalledApp,
        by exclusions: Exclusions,
        savedAt url: URL = ExclusionStore.defaultURL
    ) -> Failure? {
        guard !exclusions.isUnreadable else {
            return .exclusionsUnreadable(url.path(percentEncoded: false), exclusions.whyUnreadable)
        }
        return exclusions.excludes(app) ? .excluded(app.name) : nil
    }

    /// The apps Peel could read, once it has said what it couldn't: a file shared with an app it didn't see would
    /// otherwise read as the chosen app's alone.
    static func apps(from catalog: AppScan) -> [InstalledApp] {
        if let note = Output.unreadableNote(for: catalog) { Output.note(note) }
        return catalog.apps
    }

    /// Reads a bundle that isn't among the installed apps from the disk. Injected so a test doesn't depend on
    /// the folder it runs from.
    typealias Inspect = (URL) -> InstalledApp?

    /// Finds an app by path, bundle identifier, or name, tried in that order, a path being read from `folder`. A name
    /// may end in `.app`, like the bundle's file name; when a bundle of that name also sits in `folder` and is not
    /// the app the name finds, the answer is ambiguous, since either may be meant (`./Foo.app` names the one there).
    static func app(
        matching query: String, in apps: [InstalledApp], from folder: URL = .currentFolder,
        inspect: Inspect = AppInspector.inspect
    ) throws(Failure) -> InstalledApp {
        if query.contains("/") {
            return try app(at: query, in: apps, from: folder, inspect: inspect)
        }
        // Two bundles can share an identifier: a copy in `~/Applications` beside one in `/Applications`, or a
        // beta beside the release. Taking the first match would remove whichever sorted first, so this throws.
        let byIdentifier = apps.filter { $0.bundleIdentifier?.caseInsensitiveCompare(query) == .orderedSame }
        switch byIdentifier.count {
        case 0: break
        case 1: return byIdentifier[0]
        default: throw .ambiguous(query, byIdentifier.map { normalizedPath($0.url) })
        }
        // Compared without the user's locale: under Turkish rules, `iina` wouldn't match `IINA`.
        let named = apps.filter {
            names(of: $0).contains {
                $0.compare(bareName(query), options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
            }
        }
        let local = localBundle(named: query, in: folder).map(normalizedPath)
        let paths = named.map { normalizedPath($0.url) }
        if let local, !paths.isEmpty, !paths.contains(local) {
            throw .ambiguous(query, paths + [local])
        }
        switch named.count {
        case 0: break
        case 1: return named[0]
        default: throw .ambiguous(query, paths)
        }
        // A name ending in `.app` may still be a bundle sitting in the current folder.
        guard local != nil, let app = try? app(at: query, in: apps, from: folder, inspect: inspect) else {
            throw .notFound(query)
        }
        return app
    }

    /// The bundle named `query` in `folder`, when `query` ends in `.app` and one is there.
    private static func localBundle(named query: String, in folder: URL) -> URL? {
        guard URL(filePath: query).isNamedAsAnApp else { return nil }
        let url = URL(argument: query, relativeTo: folder)
        var isFolder: ObjCBool = false
        let isThere = FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isFolder)
        return isThere && isFolder.boolValue ? url : nil
    }

    /// Finds the app at a path, which may be a bundle that isn't installed, such as one in the current folder.
    private static func app(
        at query: String, in apps: [InstalledApp], from folder: URL, inspect: Inspect
    ) throws(Failure) -> InstalledApp {
        let path = normalizedPath(URL(argument: query, relativeTo: folder))
        if let app = apps.first(where: { normalizedPath($0.url) == path }) {
            return app
        }
        if let app = AppCatalog.app(at: URL(filePath: path), among: apps) {
            return app
        }
        let bundle = URL(filePath: path, directoryHint: .isDirectory)
        guard let app = inspect(bundle) else { throw .unreadable(query, AppInspector.whyUnreadable(bundle)) }
        return app
    }

    /// The names an app answers to: the name the Finder shows, the bundle's file name, and `CFBundleName`.
    private static func names(of app: InstalledApp) -> [String] {
        [app.name, app.url.deletingPathExtension().lastPathComponent, app.bundleName].compactMap(\.self)
    }

    private static func bareName(_ query: String) -> String {
        URL(filePath: query).isNamedAsAnApp ? String(query.dropLast(".app".count)) : query
    }

    private static func normalizedPath(_ url: URL) -> String {
        PathPattern.comparablePath(of: url)
    }
}
