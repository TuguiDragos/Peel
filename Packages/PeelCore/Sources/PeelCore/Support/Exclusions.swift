public import Foundation
internal import PeelPrivileged

/// Paths and apps the user asked Peel to leave alone. Excluded items never appear in results and are never removed.
public struct Exclusions: Sendable, Codable, Hashable {
    public var paths: Set<URL> {
        didSet { spell(written.filter { paths.contains($0.key) }) }
    }

    public var bundleIdentifiers: Set<String> {
        didSet { appFolderNames = Self.folderNames(of: bundleIdentifiers) }
    }
    /// Every way each excluded path can be written, worked out once, since that asks the path's disk. A list read from
    /// its file goes by the names in it until `followingLinks` has asked the disks.
    private var written: [URL: Set<String>] = [:]
    /// All of `written`, each as its names, since paths are compared name by name.
    private var spellings: [[String]] = []
    /// The excluded apps' identifiers, lowercase: what sits in a folder of that name is excluded with the app.
    private var appFolderNames: Set<String> = []
    /// True when the saved list exists but could not be read, so what the user excluded is unknown. Nothing is
    /// moved while this is true.
    public private(set) var isUnreadable = false
    /// Why the saved list could not be read, when Peel knows.
    public private(set) var whyUnreadable: FileProblem?
    /// False until the saved list has been read. Nothing is moved before, as for a list that cannot be read.
    public private(set) var hasBeenRead = true
    /// How many entries of the saved list could not be read, and so leave nothing alone.
    public fileprivate(set) var unreadableEntries = 0

    /// True when what the user excluded is known: the saved list was read, and could be.
    public var isKnown: Bool { hasBeenRead && !isUnreadable }

    public static let none = Exclusions()
    public static func unreadable(because why: FileProblem?) -> Exclusions {
        var exclusions = Exclusions()
        exclusions.isUnreadable = true
        exclusions.whyUnreadable = why
        return exclusions
    }
    /// The list before the saved one has been read.
    public static let notYetRead: Exclusions = {
        var exclusions = Exclusions()
        exclusions.hasBeenRead = false
        return exclusions
    }()

    private enum CodingKeys: String, CodingKey {
        case paths
        case bundleIdentifiers
    }

    /// Compares what is excluded, the places the paths lead to included, which can come later than the paths.
    public static func == (one: Exclusions, other: Exclusions) -> Bool {
        one.paths == other.paths && one.bundleIdentifiers == other.bundleIdentifiers && one.written == other.written
            && one.isUnreadable == other.isUnreadable && one.whyUnreadable == other.whyUnreadable
            && one.hasBeenRead == other.hasBeenRead && one.unreadableEntries == other.unreadableEntries
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(paths)
        hasher.combine(bundleIdentifiers)
        hasher.combine(isUnreadable)
        hasher.combine(whyUnreadable)
        hasher.combine(hasBeenRead)
        hasher.combine(unreadableEntries)
    }

    /// One saved entry. `value` is nil when the entry cannot be decoded, so a bad entry is dropped, not the list.
    private struct Entry<Value: Decodable>: Decodable {
        let value: Value?

        init(from decoder: any Decoder) {
            value = try? decoder.singleValueContainer().decode(Value.self)
        }
    }

    /// One saved path: a file address, as Peel writes it, or an absolute path, as a person may write one. `value` is
    /// nil for anything else.
    private struct PathEntry: Decodable {
        let value: URL?

        init(from decoder: any Decoder) {
            let text = try? decoder.singleValueContainer().decode(String.self)
            value = text.flatMap { text in
                text.hasPrefix("/") ? URL(filePath: text) : URL(string: text).flatMap { url in
                    url.isFileURL && url.path(percentEncoded: false).hasPrefix("/") ? url : nil
                }
            }
        }
    }

    /// True when `earlier` had on its list something this one doesn't, so what `earlier` left out may be back.
    public func bringsBackSomethingLeftOut(by earlier: Exclusions) -> Bool {
        !earlier.paths.isSubset(of: paths) || !earlier.bundleIdentifiers.isSubset(of: bundleIdentifiers)
    }

    public init(paths: Set<URL> = [], bundleIdentifiers: Set<String> = []) {
        self.init(paths: paths, bundleIdentifiers: bundleIdentifiers, following: FollowedPath.placesNow)
    }

    private init(paths: Set<URL>, bundleIdentifiers: Set<String>, following: (_ path: String) -> Set<String>) {
        // A URL with no path would exclude everything, so only file URLs with an absolute path are kept.
        self.paths = Set(
            paths.lazy
                .filter { $0.isFileURL && $0.path(percentEncoded: false).hasPrefix("/") }
                .map { $0.standardized }
        )
        self.bundleIdentifiers = bundleIdentifiers
        appFolderNames = Self.folderNames(of: bundleIdentifiers)
        spell(self.paths.reduce(into: [:]) { $0[$1] = Self.names(of: $1, following) })
    }

    /// The list with the names `other` knows for the paths they share.
    func knowing(_ other: Exclusions) -> Exclusions {
        var list = self
        list.spell(written.merging(other.written.filter { paths.contains($0.key) }) { _, known in known })
        return list
    }

    /// Takes `known` for how the paths can be written, and asks the disk only about the others.
    private mutating func spell(_ known: [URL: Set<String>]) {
        written = known
        for path in paths where written[path] == nil { written[path] = Self.names(of: path, FollowedPath.placesNow) }
        // The root, which has no name, is left out: it would exclude everything.
        spellings = written.values.joined().map(PathComponents.of).filter { !$0.isEmpty }
    }

    /// The list with the links on the way to each path followed, so a path is left alone under the name of the place
    /// it leads to as well. A disk that doesn't answer within `budget` holds up neither the other paths nor the list:
    /// what is on it is left alone by the names known without asking it. A canceled task still gets the whole list,
    /// since a move is judged by it.
    func followingLinks(
        within budget: TimeInterval = FileSize.budget,
        reading link: @escaping @Sendable (_ path: String) -> String? = FollowedPath.link(at:)
    ) async -> Exclusions {
        let paths = Array(paths)
        let followed = await Task.detached {
            await paths.concurrentMap(width: paths.count) { url in
                let path = PathPattern.comparablePath(of: url)
                let places = await FollowedPath.places(of: path, within: budget, reading: link)
                return (url, Self.names(of: url) { _ in places })
            }
        }.value
        var list = self
        list.spell(written.merging(followed) { _, followed in followed })
        return list
    }

    /// The list with the places a disk that was silent has named since. It asks no disk.
    public func withLateAnswers() -> Exclusions {
        var list = self
        list.spell(written.reduce(into: [:]) { names, entry in
            names[entry.key] = entry.value.union(Self.names(of: entry.key, FollowedPath.placesKnown))
        })
        return list
    }

    /// Tells each time a disk that was silent while a list was read has answered.
    public static func lateAnswers() -> AsyncStream<Void> { FollowedPath.lateAnswers() }

    /// Every way `url` can be written, once `following` says where the links on its way lead.
    private static func names(of url: URL, _ following: (_ path: String) -> Set<String>) -> Set<String> {
        let path = PathPattern.comparablePath(of: url)
        let places = following(path).map { PathPattern.comparablePath(of: URL(filePath: $0)) }
        return ProtectedData.spellings(named: Set(places + [path]))
    }

    private static func namesAlone(of url: URL) -> Set<String> {
        names(of: url) { [$0] }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let paths = try container.decodeIfPresent([PathEntry].self, forKey: .paths) ?? []
        let identifiers = try container.decodeIfPresent([Entry<String>].self, forKey: .bundleIdentifiers) ?? []
        self.init(
            paths: Set(paths.compactMap(\.value)), bundleIdentifiers: Set(identifiers.compactMap(\.value)),
            following: { [$0] }
        )
        unreadableEntries = paths.count(where: { $0.value == nil }) + identifiers.count(where: { $0.value == nil })
    }

    public var isEmpty: Bool { paths.isEmpty && bundleIdentifiers.isEmpty }

    /// Adds `urls`, leaving out any already on the list under another spelling, as `/private/var` is `/var`.
    public mutating func add(_ urls: [URL]) {
        for url in urls where !lists(url) { paths.insert(url.standardized) }
    }

    func adding(_ other: Exclusions) -> Exclusions {
        var both = self
        both.add(Array(other.paths))
        both.bundleIdentifiers.formUnion(other.bundleIdentifiers)
        return both
    }

    /// Takes `urls` off the list, however each entry was written. Returns whether anything came off.
    @discardableResult
    public mutating func remove(_ urls: [URL]) -> Bool {
        let asked = urls.map(names)
        let removed = paths.filter { entry in asked.contains { !names(of: entry).isDisjoint(with: $0) } }
        paths.subtract(removed)
        return !removed.isEmpty
    }

    public func lists(_ url: URL) -> Bool {
        let asked = names(of: url)
        return written.values.contains { !$0.isDisjoint(with: asked) }
    }

    /// Every way `url` can be written, as the list knows it, or else as its disk says.
    private func names(of url: URL) -> Set<String> {
        written[url.standardized] ?? Self.names(of: url, FollowedPath.placesNow)
    }

    /// True when `url` is excluded or sits inside something excluded. Compared name by name: a slash and a
    /// combining mark after it are one `Character`, so a name beginning with the mark would never read as
    /// inside its folder to a comparison of characters.
    public func excludes(_ url: URL) -> Bool {
        guard !spellings.isEmpty || !appFolderNames.isEmpty else { return false }
        return excludes(spellings: Self.spellings(of: url))
    }

    /// The same by the name of `url` alone, asking no disk, for what is drawn, as `reasons(excludingByName:app:)` and
    /// `isTooBroad(byName:)` are. Whatever moves is judged by `excludes(_:)`, which also knows where a link leads.
    public func excludesByName(_ url: URL) -> Bool {
        excludes(spellings: Self.namesAlone(of: url))
    }

    /// `excludes(_:)` for a path whose spellings are already worked out.
    func excludes(spellings asked: Set<String>) -> Bool {
        asked.contains { path in
            let names = PathComponents.of(path)
            return spellings.contains { names.starts(with: $0) } || names.contains(where: appFolderNames.contains)
        }
    }

    /// True when something excluded is known to sit inside `url`, so moving `url` would take it along.
    public func holds(_ url: URL) -> Bool {
        holdsSomething(url) == .found
    }

    /// Whether something excluded sits inside `url`, or why that is not known: a folder inside can't be looked into
    /// for an excluded app. It reads the disk.
    func holdsSomething(_ url: URL) -> ProtectedData.Finding {
        guard !spellings.isEmpty || !bundleIdentifiers.isEmpty else { return .nothing }
        if holds(spellings: Self.spellings(of: url)) { return .found }
        switch appFolders(inside: url) {
        case .success(let found): return found.isEmpty ? .nothing : .found
        case .failure(let unlisted): return ProtectedData.Finding(unlisted)
        }
    }

    /// Why an item stays for the exclusions: something excluded is inside, or a folder inside can't be looked into
    /// for one, which only Peel can do, since the helper knows nothing of the exclusions.
    func holdBack(for url: URL) -> HoldBack? {
        let finding = holdsSomething(url)
        return finding == .found ? .holdsAnExclusion : HoldBack.unknownInside(finding)
    }

    /// `holds(_:)` for a path whose spellings are already worked out.
    func holds(spellings asked: Set<String>) -> Bool {
        let asked = asked.map(PathComponents.of)
        return spellings.contains { inside in
            asked.contains { inside.count > $0.count && inside.starts(with: $0) }
        }
    }

    /// The excluded apps' folders, and the excluded apps themselves, a level or two inside `folder`, or why a folder
    /// there can't be listed. It reads the disk.
    func appFolders(inside folder: URL) -> Result<[URL], ProtectedData.Unlisted> {
        guard !bundleIdentifiers.isEmpty else { return .success([]) }
        guard let whole = ProtectedData.WholeLook.current else { return excludedApps(inside: folder) }
        return whole.remembered("exclusions", in: folder.path(percentEncoded: false)) { excludedApps(inside: folder) }
    }

    private func excludedApps(inside folder: URL) -> Result<[URL], ProtectedData.Unlisted> {
        let isExcluded = { (url: URL) in
            appFolderNames.contains(url.lastPathComponent.lowercased()) || isAnExcludedApp(url)
        }
        var found: [URL] = []
        var unlistedInside: ProtectedData.Unlisted?
        let unlisted = ProtectedData.eachName(in: folder.path(percentEncoded: false), followingLinks: false) { name in
            let child = folder.appending(path: name)
            if isExcluded(child) {
                found.append(child)
            } else if child.isRealFolder {
                unlistedInside = ProtectedData.eachName(in: child.path(percentEncoded: false), followingLinks: false) {
                    let inside = child.appending(path: $0)
                    if isExcluded(inside) { found.append(inside) }
                    return true
                }
            }
            return unlistedInside == nil
        }
        if let unlisted = unlisted ?? unlistedInside { return .failure(unlisted) }
        return .success(found)
    }

    /// Whether `url` is an app whose own Info.plist declares an excluded identifier: its bundle is named for the app,
    /// so no name says so. It reads the disk.
    func isAnExcludedApp(_ url: URL) -> Bool {
        guard !bundleIdentifiers.isEmpty, url.isNamedAsAnApp else { return false }
        return AppInspector.bundleIdentifier(ofAppAt: url).map(excludes(bundleIdentifier:)) == true
    }

    /// The excluded places inside `url`, leaving out one inside another, so what they hold is counted once.
    public func places(inside url: URL) -> [URL] {
        let asked = names(of: url)
        let inside = paths.filter { Self.isAny(of: names(of: $0), insideAnyOf: asked) }
            + ((try? appFolders(inside: url).get()) ?? [])
        let written = inside.map(names)
        return inside.indices.filter { place in
            !inside.indices.contains { other in
                Self.isAny(of: written[place], insideAnyOf: written[other])
                    || other < place && !written[other].isDisjoint(with: written[place])
            }
        }.map { inside[$0] }
    }

    /// Whether one of `paths` is below one of `folders`.
    private static func isAny(of paths: Set<String>, insideAnyOf folders: Set<String>) -> Bool {
        let folders = folders.map(PathComponents.of)
        return paths.map(PathComponents.of).contains { path in
            folders.contains { path.count > $0.count && path.starts(with: $0) }
        }
    }

    /// Every way `url` can be written (see `ProtectedData.spellings(of:)`). An exclusion has to match all of
    /// them, or an item under `/var`, `/tmp` or `/etc` would slip past it when named through `/private`.
    /// What is on a disk that does not answer goes by its name, and by where a link on the other disks leads.
    private static func spellings(of url: URL) -> Set<String> {
        let path = PathPattern.comparablePath(of: url)
        guard OwnDisks.networkDisk(of: path).map(SlowRead.isSilentNow) != true else {
            return names(of: url) { [OwnDisks.held.end(of: $0)] }
        }
        return ProtectedData.spellings(of: path)
    }

    /// Lowercase, as the disk compares names. A single word is too common to say whose a folder is.
    private static func folderNames(of identifiers: Set<String>) -> Set<String> {
        Set(identifiers.filter(Identifier.isValid).map { $0.lowercased() })
    }

    /// What on the list excludes an item: the app's identifier and the entries for the item itself, which taking off
    /// the list includes it again, and the excluded folders and apps' folders around it, which hold other things too.
    public struct Reasons: Sendable, Hashable {
        public let identifier: String?
        public let paths: [URL]
        public let folders: [URL]
        public let apps: [String]

        public var isEmpty: Bool { identifier == nil && paths.isEmpty && folders.isEmpty && apps.isEmpty }
    }

    /// `app` is the identifier of the app the item is, when it is one.
    public func reasons(excluding url: URL, app: String?) -> Reasons {
        reasons(excluding: names(of: url), app: app)
    }

    public func reasons(excludingByName url: URL, app: String?) -> Reasons {
        reasons(excluding: Self.namesAlone(of: url), app: app)
    }

    private func reasons(excluding asked: Set<String>, app: String?) -> Reasons {
        let sorted = paths.sorted { $0.path(percentEncoded: false) < $1.path(percentEncoded: false) }
        return Reasons(
            identifier: app.flatMap { bundleIdentifiers.contains($0) ? $0 : nil },
            paths: sorted.filter { !names(of: $0).isDisjoint(with: asked) },
            folders: sorted.filter { Self.isAny(of: asked, insideAnyOf: names(of: $0)) },
            apps: bundleIdentifiers.sorted().filter { identifier in
                let name = identifier.lowercased()
                return appFolderNames.contains(name) && asked.contains { PathComponents.of($0).contains(name) }
            }
        )
    }

    public func excludes(bundleIdentifier: String) -> Bool {
        bundleIdentifiers.contains(bundleIdentifier)
    }

    public func excludes(_ app: InstalledApp) -> Bool {
        app.bundleIdentifier.map(excludes(bundleIdentifier:)) == true || excludes(app.url)
    }

    /// The same by what the reading of `app` found, for what is drawn.
    public func excludesByName(_ app: InstalledApp) -> Bool {
        app.bundleIdentifier.map(excludes(bundleIdentifier:)) == true || excludesByName(app.url)
            || app.realURL.map(excludesByName) == true
    }

    /// Whether `brew uninstall`, or an upgrade, which deletes the version it replaces, would delete something excluded:
    /// an app the package installs (`apps` are the installed apps known to be its), an app identifier it quits,
    /// whatever else it placed, what its `uninstall` stanza names, or its own folder in the installation's Caskroom
    /// or Cellar. Nil when one of these can't be looked into for an excluded app. An unreadable list, or one not read
    /// yet, counts as excluding every package, since neither can be undone.
    public func excludes(
        _ package: HomebrewPackage,
        apps: [InstalledApp],
        installation: HomebrewInstallation?,
        home: URL = .homeDirectory
    ) -> Bool? {
        guard isKnown else { return true }
        if apps.contains(where: { $0.bundleIdentifier.map(excludes(bundleIdentifier:)) == true }) { return true }
        if bundleIdentifiers.contains(where: package.quits) { return true }
        let own = installation.map {
            (package.kind == .cask ? $0.caskroom : $0.cellar).appending(path: package.name, directoryHint: .isDirectory)
        }
        var left = PathPattern.LeftUnread()
        let named = isEmpty ? [] : package.uninstallPatterns.flatMap {
            CaskEvidence.expand($0, home: home, leaving: &left)
        }
        let folders = package.appTargets.map { URL(filePath: $0, directoryHint: .isDirectory) } + apps.map(\.url)
            + (package.commandLinks + package.otherTargets).map { URL(filePath: $0) } + named
            + [own].compactMap(\.self)
        // What a `**/` did not read may hold something excluded.
        var isKnownToHoldNothing = left.isEmpty
        for folder in folders {
            if excludes(folder) { return true }
            switch holdsSomething(folder) {
            case .found: return true
            case .notKnown, .tooMany: isKnownToHoldNothing = false
            case .nothing: break
            }
        }
        return isKnownToHoldNothing ? false : nil
    }

    /// The packages Upgrade All upgrades: none excluded, and none whose upgrade takes an excluded formula with it
    /// (`HomebrewPackage.upgradedWith`, among `installed`).
    public func joiningUpgradeAll(
        _ outdated: [HomebrewPackage],
        appsOf: (HomebrewPackage) -> [InstalledApp],
        installation: HomebrewInstallation?,
        installed: [HomebrewPackage] = []
    ) -> [HomebrewPackage] {
        outdated.filter { package in
            package.joinsUpgradeAll && ([package] + package.upgradedWith(among: installed)).allSatisfy {
                excludes($0, apps: appsOf($0), installation: installation) == false
            }
        }
    }

    /// The installed formulae whose own folder in `cellar` is excluded or holds something excluded, which Homebrew
    /// is told to keep: `brew cleanup`, and the autoremove `brew uninstall` runs, delete formulae and their old
    /// versions for good. An unreadable list, or one not read yet, keeps every formula. Or the folder that can't be
    /// looked into: the Cellar, or a formula's own folder in it.
    public func keptFormulae(inCellar cellar: URL) -> Result<[String], CannotLookInside> {
        guard let names = ProtectedData.names(in: cellar.path(percentEncoded: false), followingLinks: true) else {
            return .failure(CannotLookInside(folder: cellar))
        }
        var kept: [String] = []
        for name in names.sorted() where !name.hasPrefix(".") {
            let own = cellar.appending(path: name, directoryHint: .isDirectory)
            guard isKnown, !excludes(own) else {
                kept.append(name)
                continue
            }
            switch holdsSomething(own) {
            case .found: kept.append(name)
            case .nothing: break
            case .notKnown, .tooMany: return .failure(CannotLookInside(folder: own))
            }
        }
        return .success(kept)
    }

    /// A folder Peel can't look into, or into a folder a level or two inside it, for what the exclusions cover.
    public struct CannotLookInside: Error, Equatable {
        public let folder: URL
    }

    public func keeping<T>(_ items: [T], url: (T) -> URL) -> [T] {
        guard !isEmpty else { return items }
        return items.filter { !excludes(url($0)) }
    }
}

extension Exclusions {
    /// True for a path too broad to exclude: `/`, a folder at the top of the disk, the home folder, or its
    /// Library. Excluding one would leave the tools with little or nothing to show, and `/` would protect
    /// nothing at all, since a bare `/` would match everything and is ignored. It is judged on every spelling
    /// matching reads, so the same folder written in another case is as broad.
    public static func isTooBroad(_ url: URL, home: URL = .homeDirectory) -> Bool {
        isTooBroad(spellings(of: url), broad: broadPlaces(in: home))
    }

    public static func isTooBroad(byName url: URL) -> Bool {
        isTooBroad(namesAlone(of: url), broad: broadPlacesHere)
    }

    private static func isTooBroad(_ asked: Set<String>, broad: Set<String>) -> Bool {
        asked.contains { PathComponents.of($0).count < 2 } || !asked.isDisjoint(with: broad)
    }

    private static let broadPlacesHere = broadPlaces(in: .homeDirectory)

    private static func broadPlaces(in home: URL) -> Set<String> {
        let topFolders = ["/Applications", "/Library", "/System", "/Users", "/Volumes"].map { URL(filePath: $0) }
        return Set(([home, home.appending(path: "Library")] + topFolders).flatMap(spellings(of:)))
    }
}

public struct ExclusionStore: Sendable {
    public let url: URL
    private let followingLinks: @Sendable (Exclusions) async -> Exclusions

    public init(url: URL = ExclusionStore.defaultURL) {
        self.init(url: url) { await $0.followingLinks() }
    }

    init(url: URL, followingLinks: @escaping @Sendable (Exclusions) async -> Exclusions) {
        self.url = url
        self.followingLinks = followingLinks
    }

    public static var defaultURL: URL {
        url(inHome: .homeDirectory)
    }

    static func url(inHome home: URL) -> URL {
        PeelFolder.url(inHome: home).appending(path: "exclusions.json")
    }

    /// What `change(_:)` did.
    public enum Outcome: Sendable, Equatable {
        /// The list as it was saved.
        case saved(Exclusions)
        /// The saved list cannot be read, so it was left as it is; and why, when Peel knows.
        case unreadable(FileProblem?)
        /// The list could not be written. It carries what the list would have been, which the app keeps until it
        /// quits, and why.
        case notSaved(Exclusions, FileProblem)
    }

    /// Loads the saved list. No file means an empty list. A file that cannot be read or reached gives an unreadable
    /// list, never an empty one, so what the user excluded stays protected.
    @concurrent
    public func load() async -> Exclusions {
        await followingLinks(read())
    }

    /// Keeps a list that cannot be read beside a new, empty one. A list that reads stays as it is: starting it over
    /// would throw away what the person chose.
    public func startOver() async -> StartOver {
        FileLock.whileHeld(beside: url) {
            guard read().isUnreadable else { return .notNeeded }
            return .settingAside(url)
        }
    }

    /// Changes the saved list with `transform`. The list is read again and written under the file's lock, so what
    /// another process saved meanwhile, such as `peel exclusions add` while the app runs, is kept. A saved list that
    /// cannot be read is left as it is, unless `startsOver`: it is then kept under another name and `transform`
    /// starts a new list, which is what an edit in Settings does and what `peel` never does.
    @concurrent
    public func change(
        startingOverIfUnreadable startsOver: Bool = false,
        _ transform: @Sendable (inout Exclusions) -> Void
    ) async -> Outcome {
        let known = await load()
        return FileLock.whileHeld(beside: url) {
            var exclusions = read().knowing(known)
            if exclusions.isUnreadable {
                guard startsOver else { return .unreadable(exclusions.whyUnreadable) }
                exclusions = .none
            }
            transform(&exclusions)
            return save(exclusions)
        }
    }

    func read() -> Exclusions {
        guard !url.isMissing else { return .none }
        guard let data = BoundedRead.data(at: url) else { return .unreadable(because: BoundedRead.whyUnreadable(url)) }
        guard let saved = try? JSONDecoder().decode(Exclusions.self, from: data) else {
            return .unreadable(because: .damaged)
        }
        return saved
    }

    private func save(_ exclusions: Exclusions) -> Outcome {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(exclusions)
            // What couldn't be read isn't written again, so the file it was in is kept as it was.
            let replaced = read()
            if replaced.isUnreadable || replaced.unreadableEntries > 0 { try DamagedFile.settingAside(url) }
            try PeelFolder.write(data, to: url)
            var saved = exclusions
            saved.unreadableEntries = 0
            return .saved(saved)
        } catch {
            return .notSaved(exclusions, FileProblem(error))
        }
    }
}
