import Darwin
public import Foundation
internal import PeelPrivileged
import Synchronization

public struct SearchLocation: Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case applicationSupport
        case applicationScripts
        case caches
        case containers
        case groupContainers
        case preferences
        case preferencesByHost
        case savedApplicationState
        case recentDocuments
        case logs
        case httpStorages
        case webKit
        case cookies
        case launchAgents
        case launchDaemons
        case privilegedHelperTools
        /// `/Library/StartupItems`, where older software keeps a folder that runs at startup.
        case startupItems
        /// The folders macOS loads plug-ins from.
        case plugIns
        /// `~/Library/Frameworks`, where an app can install a framework other programs load.
        case frameworks
        /// The two files that are an installer receipt, which is how macOS still counts a package as installed.
        case receipts
        /// An installed cask's folder in Homebrew's Caskroom, which holds Homebrew's record that it installed the app.
        case homebrewReceipt
        /// The top of a Library itself, where a vendor keeps a folder of its own beside macOS's.
        case library
        case temporaryItems
        /// The folder beside the account's cache and temporary folders (`X/`) where a browser built on Chromium keeps a
        /// copy of itself while it runs. Only a folder there named `<its identifier>.code_sign_clone` is looked at.
        case codeSignClones
        /// `/Users/Shared`, where apps meant for everyone on the Mac keep their files.
        case sharedFolder
        /// What an app hides in the home folder itself, like `~/.hammerspoon` or `~/.config/op`.
        case hiddenHomeFiles
        /// The top of the home folder, where a few apps keep a folder of their own beside the ones every
        /// account starts with: `~/Postman`, `~/VirtualBox VMs`.
        case homeFolder
        /// The folders commands are run from by name (`CommandFolders`), where an app, a package manager, or a person
        /// links a tool. Only a link into the app counts as the app's: a tool is named for what it does (`docker`),
        /// not for its maker.
        case commandLineTools
        /// The folders an app's installer links the shell completions of its tools into, for zsh, fish, bash, and
        /// PowerShell, as a Homebrew cask does. As for a tool, only a link into the app counts as the app's.
        case shellCompletions
        /// `/Applications` and the home's `Applications`, where an app can be put through a link, which leads nowhere
        /// once the app goes. As for a tool, only a link that leads to the app counts as the app's, and only a link
        /// there is of this kind: anything else is an app or the person's own folder.
        case applicationLinks
        /// The folders where a browser looks for the manifests of the programs its extensions may run. A manifest
        /// is named for its host, not for the app, so only one whose program is inside the app counts as the app's.
        case nativeMessagingHosts
        /// The folder inside Safari's own `com.apple.Safari.WebApp` container where it keeps a container for each of
        /// its web apps, named by that web app's identifier. Looked into only when a Safari web app is removed.
        case safariWebApps
        /// Somewhere no scan looks, which only a Homebrew cask can name: `~/Documents/Foo`, `/usr/local/etc/foo`.
        case elsewhere

        /// True for the folders where a name says nothing of whose an item is (a tool, its completion, an alias in an
        /// Applications folder), so only a link that leads to an app or into it says whose it is.
        public var isForLinks: Bool {
            self == .commandLineTools || self == .shellCompletions || self == .applicationLinks
        }

        /// True for the Applications folders, where a found path is of this kind only when it is a link.
        var countsOnlyLinks: Bool {
            self == .applicationLinks
        }

        /// True for a folder in a browser's own data, which goes with the browser: no folder above it is kept for it.
        var sitsInABrowsersOwnData: Bool {
            self == .nativeMessagingHosts
        }
    }

    public let kind: Kind
    public let url: URL
    /// At the top of a Library, the names that same Library searches as places of their own, which it never offers
    /// whole: `Preferences` is looked inside and never moved.
    let skipped: Set<String>
    /// For a browser's native messaging folder, the apps that read it besides the browser it is named for, each
    /// known by an identifier that is theirs or that theirs continues after a dot.
    let alsoReadBy: [String]
    /// `url` as paths are compared, and its names, which every search asks of each location.
    let root: String
    let rootNames: [String]

    public init(kind: Kind, url: URL) {
        self.init(kind: kind, url: url, skipped: [])
    }

    init(kind: Kind, url: URL, skipped: Set<String> = [], alsoReadBy: [String] = []) {
        self.kind = kind
        self.url = url
        self.skipped = skipped
        self.alsoReadBy = alsoReadBy
        root = PathPattern.comparablePath(of: url)
        rootNames = PathComponents.of(root)
    }

    /// True when this location looks at an entry with this name.
    func considers(fileName: String) -> Bool {
        kind.considers(fileName: fileName) && !skipped.contains(fileName)
    }

    func isAlsoRead(byAppKnownAs identifier: String?) -> Bool {
        guard let identifier = identifier?.lowercased() else { return false }
        return alsoReadBy.contains { reader in
            let reader = reader.lowercased()
            return identifier == reader || identifier.hasPrefix(reader + ".")
        }
    }
}

extension SearchLocation.Kind {
    init(_ folder: LibraryFolder) {
        switch folder {
        case .applicationSupport: self = .applicationSupport
        case .applicationScripts: self = .applicationScripts
        case .caches: self = .caches
        case .containers: self = .containers
        case .groupContainers: self = .groupContainers
        case .preferences: self = .preferences
        case .preferencesByHost: self = .preferencesByHost
        case .savedApplicationState: self = .savedApplicationState
        case .recentDocuments: self = .recentDocuments
        case .logs: self = .logs
        case .httpStorages: self = .httpStorages
        case .webKit: self = .webKit
        case .cookies: self = .cookies
        case .launchAgents: self = .launchAgents
        case .launchDaemons: self = .launchDaemons
        case .privilegedHelperTools: self = .privilegedHelperTools
        case .startupItems: self = .startupItems
        case .frameworks: self = .frameworks
        case .audioUnits, .audioDrivers, .vst, .vst3, .clap, .midiDrivers, .cameraPlugIns, .internetPlugIns,
            .preferencePanes, .quickLook,
             .screenSavers, .spotlight, .services, .inputMethods, .colorPickers, .contextualMenuItems, .mailBundles,
             .mailPlugInCopies, .mailCopiesOfTheMacsPlugIns, .aax, .mas, .imageUnits, .dictionaries,
             .automatorActions, .contactsPlugIns:
            self = .plugIns
        }
    }

    /// True for code macOS loads, which is named for what it does rather than for who made it, and whose date does
    /// not move when it is used: a plug-in or a framework.
    var isLoadedCode: Bool {
        self == .plugIns || self == .frameworks
    }

    /// True when this kind of location looks at an entry with this name. The home folder is split in two: hidden
    /// entries, and the rest except the folders every account starts with.
    func considers(fileName: String) -> Bool {
        switch self {
        case .hiddenHomeFiles: fileName.hasPrefix(".")
        case .homeFolder: !fileName.hasPrefix(".") && !SearchEnvironment.accountFolderNames.contains(fileName.lowercased())
        case .codeSignClones: Self.cloneOwner(of: fileName) != nil
        default: true
        }
    }

    /// The identifier a folder in `X/` is named for, as Chromium names its copy (`code_sign_clone_manager.mm`), or nil
    /// for any other name, one that is no valid identifier, and Apple's.
    static func cloneOwner(of fileName: String) -> String? {
        guard fileName.hasSuffix(SearchLocation.cloneSuffix) else { return nil }
        let identifier = String(fileName.dropLast(SearchLocation.cloneSuffix.count))
        guard Identifier.isValid(identifier), !ProtectedData.isApplesName(identifier) else { return nil }
        return identifier
    }
}

extension SearchLocation {
    static let cloneSuffix = ".code_sign_clone"

    /// The names of the copies of the apps `identifiers` name that are real folders here, in `X/`, which is never
    /// listed: each is looked up by its name, so nothing else in it is read.
    func clones(of identifiers: some Sequence<String>) -> [String] {
        identifiers.map { $0 + Self.cloneSuffix }.filter { name in
            // A name is judged before it names a place: an identifier is whatever a bundle or `apps.json` says.
            Kind.cloneOwner(of: name) != nil && FileAccess.isARealFolder(url.appending(path: name))
        }
    }
}

public struct SearchEnvironment: Sendable {
    public let homeDirectory: URL
    public let rootDirectory: URL
    public let userCacheDirectory: URL?
    public let userTemporaryDirectory: URL?
    public let codeSignCloneDirectory: URL?
    /// Every copy macOS knows of the app with an identifier, which a test of an app that exists has to say itself.
    var knownCopies: @Sendable (String) -> [URL] = AppInspector.applicationURLs(forBundleIdentifier:)
    /// Made on the first read and kept for every copy, since the folders it is made from never change.
    private let searchedPlaces = SearchedPlaces()

    public init(
        homeDirectory: URL,
        rootDirectory: URL,
        userCacheDirectory: URL? = nil,
        userTemporaryDirectory: URL? = nil,
        codeSignCloneDirectory: URL? = nil
    ) {
        self.homeDirectory = homeDirectory
        self.rootDirectory = rootDirectory
        self.userCacheDirectory = userCacheDirectory
        self.userTemporaryDirectory = userTemporaryDirectory
        self.codeSignCloneDirectory = codeSignCloneDirectory
    }

    /// The folders only this account writes in: its home, and the folders macOS gives it beside its caches.
    var foldersOfThisAccountAlone: [URL] {
        [homeDirectory, userCacheDirectory, userTemporaryDirectory, codeSignCloneDirectory].compactMap(\.self)
    }

    /// The account's `X/` beside its cache folder `C/`, or nil when `cache` is not named `C` or `X` is not a real
    /// folder: no other folder of `/private/var` is ever read.
    public static func codeSignClones(besideCache cache: URL) -> URL? {
        guard cache.lastPathComponent == "C" else { return nil }
        let folder = cache.deletingLastPathComponent().appending(path: "X", directoryHint: .isDirectory)
        return FileAccess.isARealFolder(folder) ? folder : nil
    }

    func copyOfItself(keptBy app: InstalledApp) -> URL? {
        guard let folder = codeSignCloneDirectory, let identifier = app.bundleIdentifier else { return nil }
        return SearchLocation(kind: .codeSignClones, url: folder).clones(of: [identifier]).first
            .map { folder.appending(path: $0, directoryHint: .isDirectory) }
    }

    /// Every place a search looks in.
    public var locations: [SearchLocation] {
        searchedPlaces.made.withLock { made in
            if let made { return made }
            let searched = Self.searched(
                home: homeDirectory, root: rootDirectory, userCache: userCacheDirectory,
                userTemporary: userTemporaryDirectory, codeSignClones: codeSignCloneDirectory
            )
            made = searched
            return searched
        }
    }

    private final class SearchedPlaces: Sendable {
        let made = Mutex<[SearchLocation]?>(nil)
    }

    public static var current: SearchEnvironment {
        let cache = darwinUserDirectory(_CS_DARWIN_USER_CACHE_DIR)
        return SearchEnvironment(
            homeDirectory: .homeDirectory,
            rootDirectory: URL(filePath: "/", directoryHint: .isDirectory),
            userCacheDirectory: cache,
            userTemporaryDirectory: darwinUserDirectory(_CS_DARWIN_USER_TEMP_DIR),
            codeSignCloneDirectory: cache.flatMap(codeSignClones(besideCache:))
        )
    }

    /// The folders commands are run from by name (`CommandFolders`), under this root and home.
    var commandFolders: [URL] {
        Self.commandFolders(root: rootDirectory, home: homeDirectory)
    }

    private static func commandFolders(root: URL, home: URL) -> [URL] {
        (CommandFolders.usrLocal + CommandFolders.homebrew + CommandFolders.macPorts).map {
            root.appending(path: $0, directoryHint: .isDirectory)
        } + CommandFolders.home.map { home.appending(path: $0, directoryHint: .isDirectory) }
    }

    /// True for an app at `path` that a person keeps on its own. One inside the home's Library or the Mac's is part
    /// of another app (a helper, an agent, an update being prepared, a build) and goes with that app.
    func keepsOnItsOwn(appAt path: String) -> Bool {
        ![homeDirectory, rootDirectory].contains { folder in
            let library = folder.appending(path: "Library", directoryHint: .isDirectory)
            return PathComponents.isPath(path, inside: PathPattern.comparablePath(of: library))
        }
    }

    static let userEntries = LibraryFolder.user.map { (SearchLocation.Kind($0), $0.rawValue) }
    static let localEntries = LibraryFolder.local.map { (SearchLocation.Kind($0), $0.rawValue) }

    /// Lowercased, because disks ignore case by default, so `desktop` is the Desktop folder.
    static let accountFolderNames = Set(ProtectedData.accountFolders.map { $0.lowercased() })

    /// The first folder of every path the home's Library and the Mac's search as a location of their own, such as
    /// `Preferences`. The top of a Library never offers one of its own whole: it is looked inside, never moved. One
    /// only the other Library searches, such as `PrivilegedHelperTools` in the home's, is a folder like any other. The
    /// home's `Receipts` holds what packages installed for this account left, each weighed as a receipt.
    static let homeLibraryEntriesScannedElsewhere = firstFolders(
        of: userEntries.map(\.1) + Plugins.folders.map(\.folder.rawValue) + ["Receipts"]
    )
    static let localLibraryEntriesScannedElsewhere = firstFolders(
        of: localEntries.map(\.1) + Plugins.folders.map(\.folder.rawValue) + systemCodeFolders
    )

    private static func firstFolders(of paths: [String]) -> Set<String> {
        Set(paths.map { String($0.prefix { $0 != "/" }) })
    }

    /// Where a driver's kernel extensions, a file system's bundles and authorization plug-ins stay in `/Library`.
    /// They are searched like plug-ins, named for what they do, but the helper does not serve these folders, so what
    /// is found there is listed and never moved.
    static let systemCodeFolders = ["Extensions", "Filesystems", SignInPlugIns.folder]

    private static func searched(
        home homeDirectory: URL,
        root rootDirectory: URL,
        userCache userCacheDirectory: URL?,
        userTemporary userTemporaryDirectory: URL?,
        codeSignClones codeSignCloneDirectory: URL?
    ) -> [SearchLocation] {
        let userLibrary = homeDirectory.appending(path: "Library", directoryHint: .isDirectory)
        let localLibrary = rootDirectory.appending(path: "Library", directoryHint: .isDirectory)

        var locations = Self.userEntries.map {
            SearchLocation(kind: $0.0, url: userLibrary.appending(path: $0.1, directoryHint: .isDirectory))
        }
        locations += Self.localEntries.map {
            SearchLocation(kind: $0.0, url: localLibrary.appending(path: $0.1, directoryHint: .isDirectory))
        }
        // The Plug-ins tool's own table, so the two cannot diverge.
        locations += [userLibrary, localLibrary].flatMap { library in
            Plugins.folders.map { folder, _ in
                SearchLocation(
                    kind: .plugIns, url: library.appending(path: folder.rawValue, directoryHint: .isDirectory)
                )
            }
        }
        locations += Self.systemCodeFolders.map {
            SearchLocation(kind: .plugIns, url: localLibrary.appending(path: $0, directoryHint: .isDirectory))
        }
        if let userCacheDirectory {
            locations.append(SearchLocation(kind: .caches, url: userCacheDirectory))
        }
        if let userTemporaryDirectory {
            locations.append(SearchLocation(kind: .temporaryItems, url: userTemporaryDirectory))
        }
        if let codeSignCloneDirectory {
            locations.append(SearchLocation(kind: .codeSignClones, url: codeSignCloneDirectory))
        }
        locations += commandFolders(root: rootDirectory, home: homeDirectory).map {
            SearchLocation(kind: .commandLineTools, url: $0)
        }
        locations += [rootDirectory, homeDirectory].map {
            SearchLocation(kind: .applicationLinks, url: $0.appending(path: "Applications", directoryHint: .isDirectory))
        }
        locations += ["usr/local", "opt/homebrew"].flatMap { prefix in
            PrivilegedPathPolicy.shellCompletionFolders.map { prefix + "/" + $0 }
        }.map {
            SearchLocation(kind: .shellCompletions, url: rootDirectory.appending(path: $0, directoryHint: .isDirectory))
        }
        let hosts = [
            (userLibrary, NativeMessagingFolder.inTheUsersLibrary),
            (localLibrary, NativeMessagingFolder.inTheMacsLibrary),
        ]
        locations += hosts.flatMap { library, folders in
            folders.map { folder in
                SearchLocation(
                    kind: .nativeMessagingHosts,
                    url: library.appending(path: folder.path, directoryHint: .isDirectory),
                    alsoReadBy: folder.alsoReadBy
                )
            }
        }
        locations.append(SearchLocation(kind: .safariWebApps, url: SafariWebApp.containers(inLibrary: userLibrary)))
        locations.append(SearchLocation(
            kind: .sharedFolder,
            url: rootDirectory.appending(path: "Users/Shared", directoryHint: .isDirectory)
        ))
        locations.append(SearchLocation(kind: .hiddenHomeFiles, url: homeDirectory))
        locations.append(SearchLocation(kind: .homeFolder, url: homeDirectory))
        locations += [
            SearchLocation(kind: .library, url: userLibrary, skipped: Self.homeLibraryEntriesScannedElsewhere),
            SearchLocation(kind: .library, url: localLibrary, skipped: Self.localLibraryEntriesScannedElsewhere),
        ]
        return locations
    }

    private static func darwinUserDirectory(_ name: Int32) -> URL? {
        let length = confstr(name, nil, 0)
        guard length > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: length)
        guard confstr(name, &buffer, length) > 0 else { return nil }
        let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return URL(filePath: path, directoryHint: .isDirectory)
    }
}
