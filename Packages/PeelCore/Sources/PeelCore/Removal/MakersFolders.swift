import Darwin
import Foundation
internal import PeelPrivileged

/// The folders of the apps or their makers between a file an uninstall moved and its Library location, such as
/// `Application Support/MediaHuman`.
struct MakersFolders {
    /// Never the home folder's own top or `/Users/Shared`, which every account uses.
    static let kinds: Set<SearchLocation.Kind> = [.applicationSupport, .caches, .logs, .plugIns, .library]

    let environment: SearchEnvironment
    /// As `Naming.folderName` writes them, so case and punctuation never tell two names apart.
    let names: Set<String>

    /// The folder names of each app and its maker (`InstalledApp.ownFolderNames`). Never Apple's.
    static func names(of apps: [InstalledApp]) -> Set<String> {
        Set(apps.filter { !$0.isApples }.flatMap(\.ownFolderNames))
    }

    /// Deepest first. A folder with another name stops the walk, since it may be any app's, and so does one macOS
    /// keeps under that name directly in its location (`SystemFolders`).
    func above(_ moved: [URL]) -> [URL] {
        let locations = environment.locations
        let kindsAt = Dictionary(grouping: locations, by: { PathPattern.comparablePath(of: $0.url) })
            .mapValues { $0.map(\.kind) }
        let ends = Set(kindsAt.keys)
        let places = locations.filter { Self.kinds.contains($0.kind) }.map { PathPattern.comparablePath(of: $0.url) }
        var folders: [String: URL] = [:]
        for url in moved {
            var folder = url.deletingLastPathComponent()
            var path = PathPattern.comparablePath(of: folder)
            while !ends.contains(path), places.contains(where: { PathComponents.isPath(path, inside: $0) }),
                  names.contains(Naming.folderName(folder.lastPathComponent)) {
                let parent = folder.deletingLastPathComponent()
                let parentPath = PathPattern.comparablePath(of: parent)
                let name = folder.lastPathComponent
                guard !(kindsAt[parentPath] ?? []).contains(where: { SystemFolders.keeps(name, in: $0) }) else { break }
                folders[path] = folder
                folder = parent
                path = parentPath
            }
        }
        return folders.sorted { PathComponents.of($0.key).count > PathComponents.of($1.key).count }.map(\.value)
    }

    /// Those of `above(moved)` that hold nothing but what moves and the folders it empties, deepest first: the
    /// folders a move of all of `moved` takes too.
    func leftEmpty(moving moved: [URL]) -> [URL] {
        var going = Set(moved.map(PathPattern.comparablePath(of:)))
        var folders: [URL] = []
        for folder in above(moved) {
            let path = PathPattern.comparablePath(of: folder)
            let leaving = going.filter { ($0 as NSString).deletingLastPathComponent == path }
            guard case .names(let names) = ScanReads.listing(of: folder, limit: leaving.count),
                  names.allSatisfy({ leaving.contains((path as NSString).appendingPathComponent($0)) })
            else { continue }
            going.insert(path)
            folders.append(folder)
        }
        return folders
    }

    /// Read without the trailing slash, which would follow a link.
    static func isEmpty(_ folder: URL) -> Bool {
        let path = PathPattern.comparablePath(of: folder)
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return false }
        // Counted, not read: a folder of a million items would otherwise be read whole to learn it is not empty.
        return ScanReads.listing(of: folder, limit: 0) == .names([])
    }
}
