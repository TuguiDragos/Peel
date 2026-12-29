public import Foundation
internal import PeelPrivileged

/// An app Peel has seen installed, kept after the app is gone. An app dragged to the Trash leaves its files
/// behind with nothing to name them, so Peel shows them under the remembered name instead of an identifier.
public struct RememberedApp: Sendable, Hashable, Codable, Identifiable {
    public let bundleIdentifier: String
    public let name: String
    public let teamIdentifier: String?
    public let lastSeen: Date
    /// Where it was the last time Peel saw it, which is worth showing when its files turn up later.
    public let lastPath: String
    /// The other names its files go by (`InstalledApp.matchingNames`), such as `Alfred` for Alfred 6.
    public var otherNames: [String]? = nil
    public var developer: String? = nil
    /// The other places Peel has seen it, such as a copy on another disk, each of which keeps it installed.
    public var otherPaths: [String]? = nil
    /// The folders its own product file named for its data (`InstalledApp.productFolders`).
    public var productFolders: [ProductFolder]? = nil
    /// When Peel, running, read the apps again and found it gone from where it was. Nil when it left while Peel was
    /// closed, since a launch weeks later can't say when.
    public var goneSince: Date? = nil
    /// Whether the App Store signed it under its identifier (`InstalledApp.isSignedByTheAppStore`).
    public var isSignedByTheAppStore: Bool? = nil
    public var opensWebPages: Bool? = nil
    /// Where each of its places on a disk other than the startup disk is, by that disk's volume.
    public var disks: [String: DiskPlace]? = nil
    /// What its bundle carries under identifiers of their own, and the groups it shares (`InstalledApp`), which keep
    /// the files named for them while its disk is not connected.
    public var embeddedBundleIdentifiers: [String]? = nil
    public var applicationGroups: [String]? = nil

    public var id: String { bundleIdentifier }
}

extension RememberedApp {
    /// Whether Peel last saw the app in a copy that doesn't stay: one an installer mounted in a `MountPoints` folder,
    /// or one in a temporary folder, other than the copy macOS runs a downloaded app from.
    public func wasLastSeenInATemporaryCopy(
        temporaryFolder: URL? = SearchEnvironment.current.userTemporaryDirectory
    ) -> Bool {
        guard !PathPattern.isInATranslocatedCopy(lastPath) else { return false }
        let temporary = ["/private/tmp", "/tmp"] + [temporaryFolder].compactMap(\.self).flatMap { folder in
            let path = PathPattern.comparablePath(of: folder)
            return [path, path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : "/private" + path]
        }
        return PathComponents.of(lastPath).contains("MountPoints")
            || temporary.contains { PathComponents.isPath(lastPath, inside: $0) }
    }

    /// The app as it is now, when Peel cannot tell that it left: its bundle is still where Peel last saw it, the disk
    /// it was on is not connected, or macOS will not let Peel read its Info.plist. Nil once the place can be looked at
    /// and the app is not there.
    /// A place on another disk is known by that disk's volume: while no disk mounted has it, or more than one does, the
    /// app is out of sight, and once one has it, the app is looked for there, wherever that disk is mounted now.
    func stillInstalled(on mounted: MountedDisks = .now()) -> InstalledApp? {
        let places = ([lastPath] + (otherPaths ?? [])).map { path in
            let url = URL(filePath: path, directoryHint: .isDirectory)
            guard let disk = disks?[path] else { return (url: url, isOutOfSight: url.isOnADiskNotConnected) }
            return disk.url(on: mounted, directoryHint: .isDirectory).map { (url: $0, isOutOfSight: false) }
                ?? (url: url, isOutOfSight: true)
        }
        for place in places where !place.isOutOfSight {
            guard let app = AppInspector.inspect(place.url) else { continue }
            if app.bundleIdentifier == bundleIdentifier { return app }
            if isNow(app) { return asRemembered(at: place.url) }
        }
        return places.first { $0.isOutOfSight || AppInspector.isClosed($0.url) }.map(\.url).map(asRemembered(at:))
    }

    /// Whether `app` is this one under an identifier an update changed: the same name, and no other maker signs it.
    func isNow(_ app: InstalledApp) -> Bool {
        Naming.normalized(app.name) == Naming.normalized(name)
            && (teamIdentifier == nil || app.teamIdentifier == nil || teamIdentifier == app.teamIdentifier)
    }

    var ownFolderNames: Set<String> {
        Naming.ownFolders(
            names: Set([name] + (otherNames ?? [])), identifier: bundleIdentifier, developer: developer
        )
    }

    func asRemembered(at url: URL) -> InstalledApp {
        InstalledApp(
            url: url, bundleIdentifier: bundleIdentifier, name: name, teamIdentifier: teamIdentifier,
            applicationGroups: applicationGroups ?? [], embeddedBundleIdentifiers: embeddedBundleIdentifiers ?? [],
            isSignedByTheAppStore: isSignedByTheAppStore == true, productFolders: productFolders ?? [],
            opensWebPages: opensWebPages == true
        )
    }

    /// The apps of `remembered` that are only out of sight, as installed apps, and those that are gone. An app among
    /// `installedApps` is neither, and only an app that is gone can have left files behind.
    public static func split(
        _ remembered: [RememberedApp], installedApps: [InstalledApp], within budget: TimeInterval = FileSize.budget
    ) async -> (outOfSight: [InstalledApp], gone: [RememberedApp]) {
        await split(remembered, installedApps: installedApps, within: budget) { $0.stillInstalled(on: $1) }
    }

    static func split(
        _ remembered: [RememberedApp], installedApps: [InstalledApp], within budget: TimeInterval,
        lookingUp lookUp: @escaping @Sendable (RememberedApp, MountedDisks) -> InstalledApp?
    ) async -> (outOfSight: [InstalledApp], gone: [RememberedApp]) {
        let listed = Set(installedApps.compactMap { $0.bundleIdentifier?.lowercased() })
        let unlisted = remembered.filter { !listed.contains($0.bundleIdentifier.lowercased()) }
        let outOfSight = await lookedFor(unlisted, within: budget, lookingUp: lookUp).compactMap(\.self)
        let here = Set(outOfSight.compactMap { $0.bundleIdentifier?.lowercased() })
        return (outOfSight, unlisted.filter { !here.contains($0.bundleIdentifier.lowercased()) })
    }

    /// Each of `apps` as it is now, each looked for on a thread of its own within `budget`, a few at a time: one whose
    /// place does not answer is out of sight, and so are the others last seen in its folder, which are not asked.
    private static func lookedFor(
        _ apps: [RememberedApp], within budget: TimeInterval,
        lookingUp lookUp: @escaping @Sendable (RememberedApp, MountedDisks) -> InstalledApp?
    ) async -> [InstalledApp?] {
        guard !apps.isEmpty else { return [] }
        let mounted = MountedDisks.now()
        var found = [InstalledApp?](repeating: nil, count: apps.count)
        var stalled: Set<String> = []
        await withTaskGroup(of: (index: Int, app: InstalledApp?, answered: Bool).self) { group in
            var pending = apps.indices.makeIterator()
            func askNext() {
                while let index = pending.next() {
                    let app = apps[index]
                    guard !stalled.contains(app.folder), !Task.isCancelled else {
                        found[index] = app.asRemembered(at: app.lastPlace)
                        continue
                    }
                    group.addTask {
                        let answer = await SlowRead.answer(within: budget) { _ in lookUp(app, mounted) }
                        return answer.map { (index, $0, true) } ?? (index, app.asRemembered(at: app.lastPlace), false)
                    }
                    return
                }
            }
            for _ in 0..<max(ProcessInfo.processInfo.activeProcessorCount, 2) {
                askNext()
            }
            while let result = await group.next() {
                if !result.answered { stalled.insert(apps[result.index].folder) }
                found[result.index] = result.app
                askNext()
            }
        }
        return found
    }

    private var folder: String { (lastPath as NSString).deletingLastPathComponent }
    private var lastPlace: URL { URL(filePath: lastPath, directoryHint: .isDirectory) }
}

public struct AppMemory: Sendable {
    /// The most apps remembered, which is enough for any Mac. The least recently seen are dropped first.
    public static let maximumApps = 2000
    private static let mostOtherPaths = 8

    public let url: URL

    public init(url: URL = AppMemory.defaultURL) {
        self.url = url
    }

    public static var defaultURL: URL { url(inHome: .homeDirectory) }

    static func url(inHome home: URL) -> URL {
        PeelFolder.url(inHome: home).appending(path: "apps.json")
    }

    @concurrent
    public func load() async -> [RememberedApp] {
        // Taking the lock makes its file and folder, and a read must leave a home as it found it.
        guard !url.isMissing else { return [] }
        return FileLock.whileHeld(beside: url) { read() } ?? []
    }

    /// Records the apps currently installed, keeping every app seen before. Reading, merging, and writing happen
    /// under one lock, so two refreshes that overlap cannot lose each other's apps.
    /// `gone` holds the identifiers a reading of the apps no longer found, against the reading before it while Peel
    /// ran: each is noted as gone from then, once its place can be looked at and it isn't there.
    @discardableResult
    @concurrent
    public func remember(_ apps: [InstalledApp], gone: Set<String> = [], now: Date = .now) async -> [RememberedApp] {
        await remember(apps, gone: gone, now: now, within: FileSize.budget) { $0.stillInstalled(on: $1) }
    }

    /// Records an app Peel has just moved, and when it left, so what it leaves behind is still found by its name.
    public func rememberLeaving(_ app: InstalledApp, now: Date = .now) async {
        await remember([app], now: now)
        guard let identifier = app.bundleIdentifier else { return }
        await remember([], gone: [identifier], now: now)
    }

    /// Whether an app left asks its place's disk, which may not answer, so that is asked before the lock is taken.
    func remember(
        _ apps: [InstalledApp], gone: Set<String>, now: Date, within budget: TimeInterval,
        lookingUp lookUp: @escaping @Sendable (RememberedApp, MountedDisks) -> InstalledApp?
    ) async -> [RememberedApp] {
        let asked = gone.isEmpty ? [] : await load().filter {
            gone.contains($0.bundleIdentifier) && $0.goneSince == nil
        }
        let split = await RememberedApp.split(asked, installedApps: [], within: budget, lookingUp: lookUp)
        let left = Set(split.gone.map(\.bundleIdentifier))
        return FileLock.whileHeld(beside: url) { remember(apps, left: left, now: now, onTopOf: read()) }
    }

    /// `known` is nil when the file cannot be read or reached. Its contents are then unknown, so it is never
    /// written over, and the apps currently installed are still returned for this run.
    private func remember(
        _ apps: [InstalledApp], left: Set<String>, now: Date, onTopOf known: [RememberedApp]?
    ) -> [RememberedApp] {
        var byIdentifier = Dictionary(
            (known ?? []).map { ($0.bundleIdentifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for identifier in left {
            guard var app = byIdentifier[identifier], app.goneSince == nil else { continue }
            app.goneSince = now
            byIdentifier[identifier] = app
        }
        for app in apps where !app.isSystemProtected {
            guard let identifier = app.bundleIdentifier else { continue }
            let path = PathPattern.comparablePath(of: app.url)
            let earlier = byIdentifier[identifier].map { [$0.lastPath] + ($0.otherPaths ?? []) } ?? []
            let others = earlier.filter { $0 != path }.prefix(Self.mostOtherPaths)
            var disks = (byIdentifier[identifier]?.disks ?? [:]).filter { others.contains($0.key) }
            disks[path] = DiskPlace(of: app.url)
            let otherNames = app.matchingNames.subtracting([app.name]).sorted()
            byIdentifier[identifier] = RememberedApp(
                bundleIdentifier: identifier,
                name: app.name,
                teamIdentifier: app.teamIdentifier,
                lastSeen: now,
                lastPath: path,
                otherNames: otherNames.isEmpty ? nil : otherNames,
                developer: app.developer,
                otherPaths: others.isEmpty ? nil : Array(others),
                productFolders: app.productFolders.isEmpty ? nil : app.productFolders,
                isSignedByTheAppStore: app.isSignedByTheAppStore ? true : nil,
                opensWebPages: app.opensWebPages ? true : nil,
                disks: disks.isEmpty ? nil : disks,
                embeddedBundleIdentifiers: app.embeddedBundleIdentifiers.isEmpty ? nil : app.embeddedBundleIdentifiers,
                applicationGroups: app.applicationGroups.isEmpty ? nil : app.applicationGroups
            )
        }

        let kept = byIdentifier.values
            .sorted {
                $0.lastSeen != $1.lastSeen ? $0.lastSeen > $1.lastSeen : $0.bundleIdentifier < $1.bundleIdentifier
            }
            .prefix(Self.maximumApps)
            .map { $0 }
        if known != nil { write(kept) }
        return kept
    }

    /// Returns nil when the file cannot be read or reached. The file is the only record of apps that are gone,
    /// so a row that cannot be decoded costs only that row. The damaged file is first kept under another name,
    /// and when that fails, this returns nil so the file is left alone.
    private func read() -> [RememberedApp]? {
        guard !url.isMissing else { return [] }
        guard let data = BoundedRead.data(at: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let apps = try? decoder.decode([RememberedApp].self, from: data) { return apps }
        let readable = (try? decoder.decode([Row].self, from: data))?.compactMap(\.app) ?? []
        guard DamagedFile.setAside(url) != nil else { return nil }
        write(readable)
        return readable
    }

    /// One row of the file, decoded on its own. `app` is nil when the row is not a valid app.
    private struct Row: Decodable {
        let app: RememberedApp?

        init(from decoder: any Decoder) {
            app = try? RememberedApp(from: decoder)
        }
    }

    /// Returns the remembered app a leftover identifier belongs to: the same identifier, or else the longest one
    /// it starts with, so `com.example.app.helper` belongs to `com.example.app`. A two-part identifier
    /// (`md.obsidian`) is shaped like a maker's domain, which everything that maker ships starts with, so it never
    /// counts as a prefix. `LeftoverMatcher` follows the same rule.
    public static func app(for identifier: String, in remembered: [RememberedApp]) -> RememberedApp? {
        let lowercased = identifier.lowercased()
        if let exact = remembered.first(where: { $0.bundleIdentifier.lowercased() == lowercased }) {
            return exact
        }
        return remembered
            .filter {
                Identifier.componentCount(of: $0.bundleIdentifier) >= 3
                    && lowercased.hasPrefix($0.bundleIdentifier.lowercased() + ".")
            }
            .max { $0.bundleIdentifier.count < $1.bundleIdentifier.count }
    }

    private func write(_ apps: [RememberedApp]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(apps) else { return }
        try? PeelFolder.write(data, to: url)
    }
}
