public import Foundation

/// What the person keeps in the Dock, held by Peel while a setting of the Dock empties its lists.
public struct KeptDockLists: Sendable, Equatable {
    private var lists: [DockList: Data] = [:]

    public init(stored: [String: Any] = [:]) {
        for (name, tiles) in stored {
            guard let list = DockList(rawValue: name) else { continue }
            lists[list] = tiles as? Data
        }
    }

    public var stored: [String: Data] {
        Dictionary(uniqueKeysWithValues: lists.map { ($0.key.rawValue, $0.value) })
    }

    public var isEmpty: Bool { lists.isEmpty }

    var names: Set<DockList> { Set(lists.keys) }

    subscript(list: DockList) -> [Any] {
        get {
            lists[list].flatMap {
                try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [Any]
            } ?? []
        }
        set {
            lists[list] = try? PropertyListSerialization.data(fromPropertyList: newValue, format: .binary, options: 0)
        }
    }

    func only(_ names: Set<DockList>) -> KeptDockLists {
        var some = self
        some.lists = lists.filter { names.contains($0.key) }
        return some
    }
}

extension DockTiles {
    /// An empty list leaves what was kept for it, since the Dock may have emptied it meanwhile.
    public func keeping(_ lists: [DockList], over kept: KeptDockLists) -> KeptDockLists {
        var kept = kept
        for list in lists {
            if let tiles = store.tiles(in: list), !tiles.isEmpty { kept[list] = tiles }
        }
        return kept
    }

    /// The lists are read once the Dock has quit: as it quits, it may save what the person changed just before.
    public func restartTheDock(keeping lists: [DockList], over kept: KeptDockLists) async -> KeptDockLists {
        await inTurn(locking: true) {
            await store.endTheDock(withoutSaving: false)
            return keeping(lists, over: kept)
        }
    }

    /// For a setting turned off `elsewhere`, maybe long ago, only an empty list is filled.
    @concurrent
    public func putBack(_ kept: KeptDockLists, in lists: [DockList], elsewhere: Bool = false) async -> KeptDockLists {
        let (still, gone) = await whatIsStillThere(of: kept)
        return await inTurn(locking: true) {
            var held = still
            var refused: Set<DockList> = []
            func putBackOnce() -> Bool {
                var wrote = false
                refused = []
                for list in lists {
                    let now = store.tiles(in: list) ?? []
                    guard !elsewhere || now.isEmpty else { continue }
                    let missing = Self.tiles(of: held[list], missingFrom: now)
                    held[list] += Self.tiles(of: now, missingFrom: held[list] + kept[list])
                    guard !missing.isEmpty else { continue }
                    if store.setTiles(held[list], in: list) { wrote = true } else { refused.insert(list) }
                }
                return takeWhatIsKeptOutOfTheRecentApps() || wrote
            }
            let wrote = putBackOnce()
            // The Dock that runs may still hold the lists the setting emptied, whatever they hold now.
            guard wrote || !elsewhere || refused != kept.names else { return kept }
            await store.restartTheDock(on: putBackOnce)
            if !gone.isEmpty, !refused.contains(.persistent) { _ = remember(gone, again: false) }
            return kept.only(refused)
        }
    }

    /// The Dock adds an app it doesn't keep to its recent ones, and shows one that is in both lists twice.
    private func takeWhatIsKeptOutOfTheRecentApps() -> Bool {
        let kept = store.tiles(in: .persistent) ?? []
        let (paths, identifiers) = (Set(kept.compactMap(Self.path(of:))), Set(kept.compactMap(Self.identifier(of:))))
        let recent = store.tiles(in: .recent) ?? []
        let others = recent.filter { tile in
            Self.path(of: tile).map(paths.contains) != true
                && Self.identifier(of: tile).map(identifiers.contains) != true
        }
        return others.count < recent.count && store.setTiles(others, in: .recent)
    }

    private func whatIsStillThere(of kept: KeptDockLists) async -> (kept: KeptDockLists, gone: [String: [Removed]]) {
        await SlowRead.answer(within: FileSize.budget) { _ in
            var (still, gone) = (kept, [String: [Removed]]())
            for list in kept.names {
                let tiles = kept[list]
                let leaving = tiles.indices.filter { Self.leadsToWhatHasGone(tiles[$0]) }
                still[list] = tiles.indices.filter { !leaving.contains($0) }.map { tiles[$0] }
                let paths = tiles.map(Self.path(of:))
                for index in leaving where list == .persistent {
                    guard let path = paths[index], let tile = try? PropertyListSerialization.data(
                        fromPropertyList: tiles[index], format: .binary, options: 0
                    ) else { continue }
                    gone[path] = [Removed(list: list, index: index, tile: tile, around: paths)]
                }
            }
            return (still, gone)
        } ?? (kept, [:])
    }

    private static func leadsToWhatHasGone(_ tile: Any) -> Bool {
        guard let path = path(of: tile) else { return false }
        let place = URL(filePath: path)
        guard place.isMissing, !place.isOnADiskNotConnected else { return false }
        return bookmarkedPath(of: tile, leadingNowhereFrom: path).map {
            TrashService.isAtOrInsideATrash(URL(filePath: $0))
        } ?? true
    }

    private static func tiles(of tiles: [Any], missingFrom others: [Any]) -> [Any] {
        let there = Set(others.compactMap(name(of:)))
        return tiles.filter { tile in
            name(of: tile).map { !there.contains($0) } ?? !others.contains { ($0 as? NSObject)?.isEqual(tile) == true }
        }
    }

    private static func name(of tile: Any) -> String? {
        path(of: tile) ?? ((tile as? [String: Any])?["GUID"] as? NSNumber)?.stringValue
    }
}
