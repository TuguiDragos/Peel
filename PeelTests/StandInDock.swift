import Foundation
@testable import Peel
import PeelCore
import Synchronization

/// Holds its lists in memory and saves them as it quits. One that shows only the apps that are running holds neither
/// list of what is kept in the Dock.
final class StandInDock: DockTileStore {
    let showsOnlyRunningApps = Atomic(false)
    let restarts = Atomic(0)
    private let lists = Mutex<(saved: [DockList: [String]], held: [DockList: [String]])>(([:], [:]))

    init(_ saved: [DockList: [String]]) {
        lists.withLock { $0 = (saved, saved) }
    }

    func tiles(in list: DockList) -> [Any]? { names(in: list).map { ["GUID": $0.hash, "name": $0] } }

    func setTiles(_ tiles: [Any], in list: DockList) -> Bool {
        let names = tiles.compactMap { ($0 as? [String: Any])?["name"] as? String }
        lists.withLock { $0.saved[list] = names }
        return true
    }

    func endTheDock(withoutSaving: Bool) async {
        restarts.add(1, ordering: .relaxed)
        let isStatic = showsOnlyRunningApps.load(ordering: .relaxed)
        lists.withLock { lists in
            if !withoutSaving { lists.saved.merge(lists.held) { _, held in held } }
            lists.held = isStatic ? [.persistent: [], .others: []] : lists.saved
        }
    }

    func isSetByAProfile(_ list: DockList) -> Bool { false }

    func names(in list: DockList) -> [String] { lists.withLock { $0.saved[list] ?? [] } }
}

extension TweakLibrary {
    /// A library whose settings, Dock, and restarts are all stand-ins, so no test reaches those of the Mac it runs on.
    static func overStandIns(
        store: FakeTweakStore = FakeTweakStore(), keepingIn made: MadeUpDefaults, dock: StandInDock = StandInDock([:]),
        restart: @escaping @Sendable (Tweak.Restart) async -> Void = { _ in },
        announcing: @escaping (AttributedString) -> Void = { _ in }
    ) -> TweakLibrary {
        TweakLibrary(
            store: store, defaults: made.defaults,
            dockTiles: DockTiles(store: dock, memory: made.folder.appending(path: "dock-tiles.json")),
            restart: restart, announcing: announcing
        )
    }
}
