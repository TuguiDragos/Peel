internal import PeelPrivileged

/// The names an app that left goes by, those Peel saw it have or the one its identifier teaches, and what the app and
/// its maker call a folder.
struct GoneNames: Sendable {
    /// The identifier of each app, by `key(of:)` of its names.
    private let apps: [String: String]
    /// The identifiers of the apps that call a folder of theirs so, or whose maker does, by `Naming.folderName`.
    private let owners: [String: Set<String>]

    init(_ gone: [RememberedApp]) {
        // An app called just that comes before one whose file or bundle only answers to the name.
        let names = gone.map { ($0, [$0.name]) } + gone.map { ($0, $0.otherNames ?? []) }
        apps = Dictionary(
            names.flatMap { app, names in names.compactMap(Self.key).map { ($0, app.bundleIdentifier) } },
            uniquingKeysWith: { first, _ in first }
        )
        owners = Self.owners(of: gone.map { ($0.bundleIdentifier, $0.ownFolderNames) })
    }

    init(learned apps: [String: String]) {
        self.apps = apps
        owners = Self.owners(of: apps.values.map {
            ($0, Naming.ownFolders(names: [], identifier: $0, developer: nil))
        })
    }

    /// Never an app of Apple's, whose folders hold what macOS keeps too.
    private static func owners(of folders: [(app: String, names: Set<String>)]) -> [String: Set<String>] {
        folders.filter { !ProtectedData.isApplesName($0.app) }.reduce(into: [:]) { owners, folder in
            for name in folder.names { owners[name, default: []].insert(folder.app) }
        }
    }

    var isEmpty: Bool { apps.isEmpty }

    /// The name an item bears for an app, compared without case, spaces, or punctuation, so `rancher-desktop` is
    /// Rancher Desktop's. Nil for a name too short or too generic to tell.
    static func key(of fileName: String) -> String? {
        let key = Naming.folderName(fileName)
        return Naming.isSignificant(key) ? key : nil
    }

    func app(named fileName: String) -> String? {
        Self.key(of: fileName).flatMap { apps[$0] }
    }

    /// The apps that call each of `folders` so, or whose makers do, as `Google` is for Chrome.
    func apps(owning folders: [String]) -> Set<String> {
        let owners = folders.map { self.owners[Naming.folderName($0)] ?? [] }
        return owners.dropFirst().reduce(owners.first ?? []) { $0.intersection($1) }
    }

    func haveAFolder(named name: String) -> Bool {
        owners[Naming.folderName(name)] != nil
    }
}
