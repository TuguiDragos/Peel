public import Foundation
internal import PeelPrivileged
import Synchronization

/// The Dock's lists: the apps the person keeps in it, the recent ones it shows beside them, and the folders and files
/// the person keeps on its other side.
public enum DockList: String, Codable, Sendable {
    case persistent = "persistent-apps"
    case recent = "recent-apps"
    case others = "persistent-others"

    static let ofApps: [DockList] = [.persistent, .recent]
}

/// Where the Dock keeps its tiles. Tests stand in for it, so they never change the Dock.
public protocol DockTileStore: Sendable {
    func tiles(in list: DockList) -> [Any]?
    func setTiles(_ tiles: [Any], in list: DockList) -> Bool
    /// Returns once the Dock has ended, which macOS starts again at once. As it quits, the Dock saves the lists it
    /// holds, unless it is ended `withoutSaving`.
    func endTheDock(withoutSaving: Bool) async
    /// Whether a configuration profile sets the list, which then can't be changed.
    func isSetByAProfile(_ list: DockList) -> Bool
}

extension DockTileStore {
    /// Restarts the Dock on what `change` wrote. As it quits the Dock can save its own lists over that, so `change`
    /// runs again on what it left, and says whether it had to write. The Dock that started before that write is ended
    /// too.
    func restartTheDock(on change: () -> Bool) async {
        await endTheDock(withoutSaving: false)
        for _ in 0..<3 {
            guard change() else { return }
            await endTheDock(withoutSaving: true)
        }
    }
}

/// The Dock's own lists, read and written through CFPreferences as the Tweaks are, never in its file: cfprefsd keeps
/// its own copy of the domain. The Dock reads the lists again when it starts.
public struct DockPreferences: DockTileStore {
    private let domain: String

    public init() {
        self.init(domain: "com.apple.dock")
    }

    init(domain: String) {
        self.domain = domain
    }

    public func tiles(in list: DockList) -> [Any]? {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(list.rawValue as CFString, domain as CFString) as? [Any]
    }

    public func setTiles(_ tiles: [Any], in list: DockList) -> Bool {
        guard !isSetByAProfile(list), !FileAccess.isLocked(TweakStore.file(of: domain)) else { return false }
        CFPreferencesSetAppValue(list.rawValue as CFString, tiles as CFArray, domain as CFString)
        return CFPreferencesAppSynchronize(domain as CFString)
    }

    public func endTheDock(withoutSaving: Bool) async {
        await DockProcess.end(withoutSaving: withoutSaving)
    }

    public func isSetByAProfile(_ list: DockList) -> Bool {
        CFPreferencesAppValueIsForced(list.rawValue as CFString, domain as CFString)
    }
}

/// An app's tiles in the Dock, which keeps a gone app's tile as a question mark, and a recent one pointing at the app
/// in the Trash. An uninstall can take them out, and History putting the app back puts them back where they were.
public struct DockTiles: Sendable {
    /// The apps whose tiles stayed in the Dock, and why.
    public struct Stayed: Sendable, Equatable {
        public enum Reason: String, Sendable, Equatable {
            /// Peel couldn't save where the tiles were, which History needs to put them back, so it took none out.
            case notRemembered
            /// macOS didn't save the Dock's lists.
            case notSaved
        }

        public let apps: [URL]
        public let reason: Reason
    }

    private struct Removed: Codable {
        let list: DockList
        let index: Int
        let tile: Data
        /// The paths of every tile in its list when it was taken out, nil for one with no path, such as a spacer.
        let around: [String?]?

        init(list: DockList, index: Int, tile: Data, around: [String?]) {
            self.list = list
            self.index = index
            self.tile = tile
            self.around = around
        }

        /// A tile remembered before Peel took out recent ones names no list: it came from the persistent one.
        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            list = try container.decodeIfPresent(DockList.self, forKey: .list) ?? .persistent
            index = try container.decode(Int.self, forKey: .index)
            tile = try container.decode(Data.self, forKey: .tile)
            around = try container.decodeIfPresent([String?].self, forKey: .around)
        }

        /// Where the tile goes back among tiles leading to `paths`: right after the nearest tile that was before it and
        /// is still there, past the spacers that were between them, else right before the nearest that was after it,
        /// else at its old index.
        func place(among paths: [String?]) -> Int {
            guard let around, around.indices.contains(index) else { return min(index, paths.count) }
            var spacers = 0
            for path in around[..<index].reversed() {
                guard let path else {
                    spacers += 1
                    continue
                }
                guard var place = paths.firstIndex(of: path) else { continue }
                place += 1
                while spacers > 0, place < paths.count, paths[place] == nil {
                    place += 1
                    spacers -= 1
                }
                return place
            }
            spacers = 0
            for path in around[(index + 1)...] {
                guard let path else {
                    spacers += 1
                    continue
                }
                guard var place = paths.firstIndex(of: path) else { continue }
                while spacers > 0, place > 0, paths[place - 1] == nil {
                    place -= 1
                    spacers -= 1
                }
                return place
            }
            return min(index, paths.count)
        }
    }

    let store: any DockTileStore
    private let memory: URL

    public init(
        store: any DockTileStore = DockPreferences(),
        memory: URL = PeelFolder.url.appending(path: "dock-tiles.json")
    ) {
        self.store = store
        self.memory = memory
    }

    /// Those of `apps` that have a tile Peel can take out of the Dock: none in a list a configuration profile sets.
    @concurrent
    public func holding(_ apps: [URL]) async -> Set<URL> {
        let asked = apps.map { Asked(app: $0, now: $0) }
        let lists = changeableLists.compactMap { store.tiles(in: $0) }.map { Places($0, lookingFor: asked) }
        return Set(asked.filter { app in lists.contains { !$0.indices(of: app).isEmpty } }.map(\.app))
    }

    /// Takes the tiles of `apps` out of the Dock, remembering where each was, and restarts the Dock once. Answers the
    /// apps whose tiles stayed and why, or nil when none did. An app that has moved is looked for where it went
    /// (`moves`). Peel removing itself remembers nothing, since its folder, where the memory is kept, has gone
    /// to the Trash, and the tile of an app in `forgotten` is not remembered either: such an app was already in the
    /// Trash, so History, which puts a tile back, never moved it.
    @concurrent
    public func takeOut(
        _ apps: [URL], foundAt moves: [URL: URL] = [:], remembering: Bool = true, forgetting forgotten: Set<URL> = []
    ) async -> Stayed? {
        let asked = apps.map { Asked(app: $0, now: moves[$0] ?? $0) }
        let forgotten = Set(forgotten.map(key))
        return await inTurn(locking: remembering) {
            var pass = takeOutOnce(asked, again: false) { remembering && !forgotten.contains($0) }
            guard pass.wrote else { return pass.stayed }
            await store.restartTheDock {
                pass = takeOutOnce(asked, again: true) { remembering && !forgotten.contains($0) }
                return pass.wrote
            }
            return pass.stayed
        }
    }

    private func takeOutOnce(
        _ asked: [Asked], again: Bool, remembering: (String) -> Bool
    ) -> (wrote: Bool, stayed: Stayed?) {
        let lists = Dictionary(uniqueKeysWithValues: changeableLists.compactMap { list in
            store.tiles(in: list).map { (list, $0) }
        })
        let places = lists.mapValues { Places($0, lookingFor: asked) }
        var removed: [String: [Removed]] = [:]
        for one in asked {
            let found = lists.flatMap { list, tiles in
                (places[list]?.indices(of: one) ?? []).map { (list, tiles[$0], $0) }
            }
            let kept = found.compactMap { list, tile, index in
                (try? PropertyListSerialization.data(fromPropertyList: tile, format: .binary, options: 0))
                    .map { Removed(list: list, index: index, tile: $0, around: places[list]?.paths ?? []) }
            }
            if !found.isEmpty, kept.count == found.count { removed[key(one.app)] = kept }
        }
        guard !removed.isEmpty else { return (false, nil) }
        let withTiles = asked.map(\.app).filter { removed[key($0)] != nil }
        let remembered = removed.filter { remembering($0.key) }
        guard remembered.isEmpty || remember(remembered, again: again) else {
            return (false, Stayed(apps: withTiles, reason: .notRemembered))
        }
        var written: Set<DockList> = []
        for (list, tiles) in lists {
            let taken = Set(removed.values.flatMap { $0.filter { $0.list == list }.map(\.index) })
            guard !taken.isEmpty else { continue }
            if store.setTiles(tiles.indices.filter { !taken.contains($0) }.map { tiles[$0] }, in: list) {
                written.insert(list)
            }
        }
        let failed = Set(removed.values.flatMap { $0.map(\.list) }).subtracting(written)
        guard !failed.isEmpty else { return (true, nil) }
        forget(remembered.mapValues { _ in failed })
        let stayed = withTiles.filter { app in removed[key(app)]?.contains { failed.contains($0.list) } == true }
        return (!written.isEmpty, Stayed(apps: stayed, reason: .notSaved))
    }

    /// Puts back the tiles taken out for `apps`, each in its own list unless that list holds one for its app again,
    /// and restarts the Dock once. A tile goes back beside the tiles it sat between, so apps taken out together come
    /// back where they were, together or one at a time in any order, even after the person added other tiles.
    public func putBack(_ apps: [URL]) async {
        guard memory.deletingLastPathComponent().isThere else { return }
        let keys = Set(apps.map(key))
        await inTurn(locking: true) {
            var pass = putBackOnce(keys)
            if pass.wrote {
                await store.restartTheDock {
                    pass = putBackOnce(keys)
                    return pass.wrote
                }
            }
            forget(pass.settled)
        }
    }

    /// `settled` holds the lists each app needs nothing more in.
    private func putBackOnce(_ keys: Set<String>) -> (wrote: Bool, settled: [String: Set<DockList>]) {
        let remembered = read() ?? [:]
        let removed = keys.compactMap { key in remembered[key].map { (key: key, entries: $0) } }
        var settled: [String: Set<DockList>] = [:]
        var wrote = false
        for list in DockList.ofApps {
            let wanted = removed.filter { $0.entries.contains { $0.list == list } }
            guard !wanted.isEmpty, var tiles = store.tiles(in: list) else { continue }
            let there = Set(tiles.compactMap(Self.path(of:)))
            let entries = wanted.filter { !there.contains($0.key) }.flatMap(\.entries).filter { $0.list == list }
            // The tile of an app the person moved keeps the place it had before.
            let missing = entries.sorted { $0.index < $1.index }.compactMap { entry in
                (try? PropertyListSerialization.propertyList(from: entry.tile, format: nil)).map { (entry, $0) }
            }.filter { _, tile in Self.path(of: tile).map(there.contains) != true }
            for (entry, tile) in missing {
                tiles.insert(tile, at: entry.place(among: tiles.map(Self.path(of:))))
            }
            if !missing.isEmpty {
                guard store.setTiles(tiles, in: list) else { continue }
                wrote = true
            }
            for app in wanted { settled[app.key, default: []].insert(list) }
        }
        return (wrote, settled)
    }

    /// Restarts the Dock on a change of its settings.
    func restartTheDock() async {
        await inTurn(locking: true) { await store.endTheDock(withoutSaving: false) }
    }

    /// The last change of the lists, which the next one waits for.
    private static let last = Mutex<Task<Void, Never>?>(nil)

    /// Makes one change of the lists at a time, the Dock's restart included, since the second look at them would undo
    /// an Undo made between the two. `locking` keeps other processes out as well.
    func inTurn<Answer: Sendable>(
        locking: Bool, _ change: @escaping @Sendable () async -> Answer
    ) async -> Answer {
        let current = Self.last.withLock { last in
            let current = Task { [last] in
                await last?.value
                return locking ? await FileLock.whileHeld(beside: memory, waitingFor: change) : await change()
            }
            last = Task { _ = await current.value }
            return current
        }
        return await current.value
    }

    /// The path a tile leads to, from the URL or the path it keeps for its file.
    static func path(of tile: Any) -> String? {
        guard
            let data = (tile as? [String: Any])?["tile-data"] as? [String: Any],
            let file = data["file-data"] as? [String: Any],
            let text = file["_CFURLString"] as? String
        else { return nil }
        let url = (file["_CFURLStringType"] as? Int) == 0 ? URL(filePath: text) : URL(string: text)
        return url.map(PathPattern.comparablePath)
    }

    /// Where the bookmark the Dock keeps beside a tile's path finds the tile's app, for a path that leads nowhere: the
    /// Dock keeps the place an app was kept from once the app moves, to the Trash too.
    static func bookmarkedPath(of tile: Any, leadingNowhereFrom path: String) -> String? {
        guard URL(filePath: path).isMissing,
              let book = ((tile as? [String: Any])?["tile-data"] as? [String: Any])?["book"] as? Data
        else { return nil }
        var isStale = false
        let found = try? URL(
            resolvingBookmarkData: book, options: [.withoutUI, .withoutMounting], relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
        return found.map(PathPattern.comparablePath)
    }

    private static func identifier(of tile: Any) -> String? {
        (((tile as? [String: Any])?["tile-data"] as? [String: Any])?["bundle-identifier"] as? String)?.lowercased()
    }

    /// An app asked about: the place its tile names, and where it is now, which its tile's bookmark finds.
    private struct Asked {
        let app: URL
        let place: String
        let now: String
        let identifier: String?

        init(app: URL, now: URL) {
            self.app = app
            place = PathPattern.comparablePath(of: app)
            self.now = PathPattern.comparablePath(of: now)
            let info = BoundedRead.propertyList(at: AppBundleLayout(of: now).infoFolder.appending(path: "Info.plist"))
            identifier = (info?["CFBundleIdentifier"] as? String)?.lowercased()
        }
    }

    /// Where each tile of a list leads, worked out once for the list. Only a tile naming an app asked about is looked
    /// for on disk, so another app's tile, on a disk that may not answer, is never waited on.
    private struct Places {
        let paths: [String?]
        let identifiers: [String?]
        let bookmarked: [String?]

        init(_ tiles: [Any], lookingFor asked: [Asked]) {
            let wanted = Set(asked.compactMap(\.identifier))
            let paths = tiles.map(DockTiles.path(of:))
            let identifiers = tiles.map(DockTiles.identifier(of:))
            bookmarked = tiles.indices.map { index in
                guard let identifier = identifiers[index], wanted.contains(identifier), let path = paths[index]
                else { return nil }
                return DockTiles.bookmarkedPath(of: tiles[index], leadingNowhereFrom: path)
            }
            self.paths = paths
            self.identifiers = identifiers
        }

        func indices(of app: Asked) -> [Int] {
            paths.indices.filter { index in
                paths[index] == app.place
                    || app.identifier != nil && identifiers[index] == app.identifier && bookmarked[index] == app.now
            }
        }
    }

    private func key(_ app: URL) -> String {
        PathPattern.comparablePath(of: app)
    }

    /// The Dock's lists of apps no configuration profile sets.
    private var changeableLists: [DockList] {
        DockList.ofApps.filter { !store.isSetByAProfile($0) }
    }

    /// Taken out `again`, an app keeps what the first look remembered of its tile in the other list.
    private func remember(_ removed: [String: [Removed]], again: Bool) -> Bool {
        change { entries in
            for (key, tiles) in removed {
                let lists = Set(tiles.map(\.list))
                entries[key] = (again ? entries[key] ?? [] : []).filter { !lists.contains($0.list) } + tiles
            }
        }
    }

    private func forget(_ settled: [String: Set<DockList>]) {
        guard !settled.isEmpty else { return }
        _ = change { entries in
            for (key, lists) in settled {
                let left = entries[key]?.filter { !lists.contains($0.list) } ?? []
                entries[key] = left.isEmpty ? nil : left
            }
        }
    }

    private func change(_ edit: (inout [String: [Removed]]) -> Void) -> Bool {
        guard var entries = read() else { return false }
        edit(&entries)
        guard let data = try? JSONEncoder().encode(entries) else { return false }
        return (try? PeelFolder.write(data, to: memory)) != nil
    }

    /// The memory, empty while there is none, or nil when it can't be opened. One that opens and can't be read whole
    /// keeps the entries that can, and is set aside, as Peel's other memories are, so a tile is remembered again.
    private func read() -> [String: [Removed]]? {
        guard !memory.isMissing else { return [:] }
        guard let data = BoundedRead.data(at: memory) else { return nil }
        if let entries = try? JSONDecoder().decode([String: [Removed]].self, from: data) { return entries }
        let readable = (try? JSONDecoder().decode([String: Entry].self, from: data))?.compactMapValues(\.removed) ?? [:]
        guard DamagedFile.setAside(memory) != nil else { return nil }
        if let data = try? JSONEncoder().encode(readable) {
            _ = try? PeelFolder.write(data, to: memory)
        }
        return readable
    }

    /// One app's entry of the memory, decoded on its own: nil when it isn't one.
    private struct Entry: Decodable {
        let removed: [Removed]?

        init(from decoder: any Decoder) {
            removed = try? [Removed](from: decoder)
        }
    }
}
