import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct DockTilesTests {
    /// Keeps each list as a property list, as cfprefsd does.
    private final class Store: DockTileStore {
        let saved = Mutex<[DockList: Data]>([:])
        let refusing = Mutex<Set<DockList>>([])
        let forced = Mutex<Set<DockList>>([])
        /// The lists the Dock holds and is still to save, which it does as it quits.
        let unsaved = Mutex<[DockList: Data]>([:])
        let neverGivesUp = Atomic(false)
        let duringItsFirstEnd = Mutex<(@Sendable () async -> Void)?>(nil)
        let restarts = Atomic(0)

        init(_ tiles: [Any], recent: [Any]? = nil) {
            _ = setTiles(tiles, in: .persistent)
            if let recent {
                _ = setTiles(recent, in: .recent)
            }
        }

        func tiles(in list: DockList) -> [Any]? {
            guard let data = saved.withLock({ $0[list] }) else { return nil }
            return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any]
        }

        func setTiles(_ tiles: [Any], in list: DockList) -> Bool {
            guard !refusing.withLock({ $0.contains(list) }),
                  let data = try? PropertyListSerialization.data(fromPropertyList: tiles, format: .binary, options: 0)
            else { return false }
            saved.withLock { $0[list] = data }
            return true
        }

        func endTheDock(withoutSaving: Bool) async {
            restarts.add(1, ordering: .relaxed)
            let meanwhile = duringItsFirstEnd.withLock { work in
                defer { work = nil }
                return work
            }
            await meanwhile?()
            let neverGivesUp = neverGivesUp.load(ordering: .relaxed)
            let held = unsaved.withLock { held in
                defer { if !neverGivesUp { held = [:] } }
                return held
            }
            if !withoutSaving || neverGivesUp { saved.withLock { $0.merge(held) { _, new in new } } }
        }

        func holdWhatIsSaved(in lists: [DockList] = DockList.allCases) {
            let held = saved.withLock { saved in saved.filter { lists.contains($0.key) } }
            unsaved.withLock { $0 = held }
        }

        func isSetByAProfile(_ list: DockList) -> Bool {
            forced.withLock { $0.contains(list) }
        }

        func paths(in list: DockList = .persistent) -> [String] {
            (tiles(in: list) ?? []).compactMap { DockTiles.path(of: $0) }
        }

        func layout(in list: DockList = .persistent) -> [String?] {
            (tiles(in: list) ?? []).map { DockTiles.path(of: $0) }
        }

        func add(_ tile: Any, at index: Int = 0, in list: DockList = .persistent) {
            var tiles = tiles(in: list) ?? []
            tiles.insert(tile, at: index)
            _ = setTiles(tiles, in: list)
        }
    }

    private static func tile(_ url: String, type: Int = 15) -> [String: Any] {
        ["tile-data": ["file-data": ["_CFURLString": url, "_CFURLStringType": type]], "tile-type": "file-tile"]
    }

    private static func tile(_ url: String, book: Data, identifier: String) -> [String: Any] {
        let file: [String: Any] = ["_CFURLString": url, "_CFURLStringType": 15]
        return ["tile-data": ["file-data": file, "book": book, "bundle-identifier": identifier], "tile-type": "file-tile"]
    }

    private static func app(
        _ directory: borrowing TemporaryDirectory, _ path: String, identifier: String
    ) throws -> URL {
        let info = ["CFBundleIdentifier": identifier]
        try directory.file("\(path)/Contents/Info.plist", contents: PropertyListSerialization.data(
            fromPropertyList: info, format: .xml, options: 0
        ))
        return directory.url.appending(path: path, directoryHint: .isDirectory).resolvingSymlinksInPath()
    }

    private static func spacer() -> [String: Any] {
        ["tile-data": [String: Any](), "tile-type": "spacer-tile"]
    }

    private let studio = URL(filePath: "/Applications/org.example.Studio.app", directoryHint: .isDirectory)

    /// The Dock keeps a gone app's tile as a question mark. Peel takes out only the tiles of that copy, and History
    /// putting the app back puts its tile back where it was.
    @Test func takesOutTheAppsTileAndPutsItBackWhereItWas() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([
            Self.tile("file:///System/Applications/Mail.app/"),
            Self.tile("file:///Applications/org.example.Studio.app/"),
            Self.tile("/Volumes/Other/org.example.Studio.app", type: 0),
            Self.tile("file:///Applications/org.example.Notes.app/"),
        ])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.holding([studio]) == [studio])
        #expect(await tiles.takeOut([studio]) == nil)
        #expect(store.paths() == [
            "/System/Applications/Mail.app", "/Volumes/Other/org.example.Studio.app",
            "/Applications/org.example.Notes.app",
        ])
        #expect(await tiles.holding([studio]).isEmpty)

        await tiles.putBack([studio])
        #expect(store.paths() == [
            "/System/Applications/Mail.app", "/Applications/org.example.Studio.app",
            "/Volumes/Other/org.example.Studio.app", "/Applications/org.example.Notes.app",
        ])
        #expect(store.restarts.load(ordering: .relaxed) == 2)

        await tiles.putBack([studio])
        #expect(store.paths().count == 4, "a tile was put back twice")
    }

    @Test func takesOutTheTileOfAnAppAlreadyInTheTrashWithoutRememberingIt() async throws {
        let directory = try TemporaryDirectory()
        let root = directory.url.resolvingSymlinksInPath()
        let kept = try Self.app(directory, "Applications/org.example.Studio.app", identifier: "org.example.Studio")
        let tile = try Self.tile(kept.absoluteString, book: kept.bookmarkData(), identifier: "org.example.Studio")
        try directory.directory(".Trash")
        let trashed = root.appending(path: ".Trash/org.example.Studio.app", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: kept, to: trashed)
        let store = Store([Self.tile("file:///System/Applications/Mail.app/"), tile])
        let memory = directory.url.appending(path: "dock-tiles.json")
        let tiles = DockTiles(store: store, memory: memory)

        #expect(await tiles.holding([trashed]) == [trashed])
        #expect(await tiles.takeOut([trashed], forgetting: [trashed]) == nil)
        #expect(store.paths() == ["/System/Applications/Mail.app"])
        #expect(store.restarts.load(ordering: .relaxed) == 1)
        #expect(memory.isMissing, "a tile was remembered for an app History never moved")
    }

    @Test func aTileWhoseBookmarkFindsACopyElsewhereIsNotTheTrashedApps() async throws {
        let directory = try TemporaryDirectory()
        let root = directory.url.resolvingSymlinksInPath()
        let kept = try Self.app(directory, "Applications/org.example.Studio.app", identifier: "org.example.Studio")
        let tile = try Self.tile(kept.absoluteString, book: kept.bookmarkData(), identifier: "org.example.Studio")
        try directory.directory("Elsewhere")
        try FileManager.default.moveItem(at: kept, to: root.appending(path: "Elsewhere/org.example.Studio.app"))
        let trashed = try Self.app(directory, ".Trash/org.example.Studio.app", identifier: "org.example.Studio")
        let tiles = DockTiles(store: Store([tile]), memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.holding([trashed]).isEmpty)
    }

    @Test func aStaleTileOfAnotherAppIsNeverTakenForThisOne() async throws {
        let directory = try TemporaryDirectory()
        let root = directory.url.resolvingSymlinksInPath()
        let kept = try Self.app(directory, "Applications/org.example.Studio.app", identifier: "org.example.Studio")
        let tile = try Self.tile(kept.absoluteString, book: kept.bookmarkData(), identifier: "org.example.Other")
        try directory.directory(".Trash")
        let trashed = root.appending(path: ".Trash/org.example.Studio.app", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: kept, to: trashed)
        let tiles = DockTiles(store: Store([tile]), memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.holding([trashed]).isEmpty)
    }

    @Test func takesOutTheTileOfAnAppThePersonMovedOnceItGoesToTheTrash() async throws {
        let directory = try TemporaryDirectory()
        let root = directory.url.resolvingSymlinksInPath()
        let first = try Self.app(directory, "Applications/org.example.Studio.app", identifier: "org.example.Studio")
        let tile = try Self.tile(first.absoluteString, book: first.bookmarkData(), identifier: "org.example.Studio")
        try directory.directory("Applications/Tools")
        let moved = root.appending(path: "Applications/Tools/org.example.Studio.app", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: first, to: moved)
        let store = Store([Self.tile("file:///System/Applications/Mail.app/"), tile])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
        #expect(await tiles.holding([moved]) == [moved])

        try directory.directory(".Trash")
        let trashed = root.appending(path: ".Trash/org.example.Studio.app", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: moved, to: trashed)
        #expect(await tiles.takeOut([moved], foundAt: [moved: trashed]) == nil)
        #expect(store.paths() == ["/System/Applications/Mail.app"])

        try FileManager.default.moveItem(at: trashed, to: moved)
        await tiles.putBack([moved])
        #expect(store.paths().count == 2, "History put the app back without its tile")
    }

    @Test func takesOutATileWithoutRememberingItInAFolderThatIsGone() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([Self.tile("file:///Applications/org.example.Studio.app/")])
        let folder = directory.url.appending(path: "Peel", directoryHint: .isDirectory)
        let tiles = DockTiles(store: store, memory: folder.appending(path: "dock-tiles.json"))

        #expect(await tiles.takeOut([studio], remembering: false) == nil)
        #expect(store.paths().isEmpty)
        #expect(store.restarts.load(ordering: .relaxed) == 1)
        #expect(folder.isMissing)
    }

    /// Several apps removed together restart the Dock once, and each comes back to its own place.
    @Test func takesOutSeveralAppsTilesWithOneRestart() async throws {
        let directory = try TemporaryDirectory()
        let tools = URL(filePath: "/Applications/org.example.Tools.app", directoryHint: .isDirectory)
        let store = Store([
            Self.tile("file:///System/Applications/Mail.app/"),
            Self.tile("file:///Applications/org.example.Studio.app/"),
            Self.tile("file:///Applications/org.example.Notes.app/"),
            Self.tile("file:///Applications/org.example.Tools.app/"),
        ])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.takeOut([studio, tools]) == nil)
        #expect(store.paths() == ["/System/Applications/Mail.app", "/Applications/org.example.Notes.app"])
        #expect(store.restarts.load(ordering: .relaxed) == 1)

        await tiles.putBack([studio])
        await tiles.putBack([tools])
        #expect(store.paths() == [
            "/System/Applications/Mail.app", "/Applications/org.example.Studio.app",
            "/Applications/org.example.Notes.app", "/Applications/org.example.Tools.app",
        ])
    }

    @Test func putsBackSeveralAppsTilesInTheirOrderWithOneRestart() async throws {
        let directory = try TemporaryDirectory()
        let tools = URL(filePath: "/Applications/org.example.Tools.app", directoryHint: .isDirectory)
        let store = Store([
            Self.tile("file:///System/Applications/Mail.app/"),
            Self.tile("file:///Applications/org.example.Studio.app/"),
            Self.tile("file:///Applications/org.example.Notes.app/"),
            Self.tile("file:///Applications/org.example.Tools.app/"),
            Self.tile("file:///System/Applications/Music.app/"),
        ])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
        let original = store.paths()

        #expect(await tiles.takeOut([studio, tools]) == nil)
        await tiles.putBack([tools, studio])

        #expect(store.paths() == original)
        #expect(store.restarts.load(ordering: .relaxed) == 2)
    }

    @Test func appsTakenOutTogetherComeBackInTheirPlacesOneAtATime() async throws {
        let directory = try TemporaryDirectory()
        let tools = URL(filePath: "/Applications/org.example.Tools.app", directoryHint: .isDirectory)
        let store = Store([
            Self.tile("file:///System/Applications/Mail.app/"),
            Self.tile("file:///Applications/org.example.Studio.app/"),
            Self.tile("file:///Applications/org.example.Tools.app/"),
            Self.tile("file:///Applications/org.example.Notes.app/"),
        ])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
        let original = store.paths()

        #expect(await tiles.takeOut([studio, tools]) == nil)
        await tiles.putBack([tools])
        await tiles.putBack([studio])

        #expect(store.paths() == original)
    }

    @Test func aTileThePersonAddedBeforeItMeanwhileMovesNothing() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([
            Self.tile("file:///System/Applications/Mail.app/"),
            Self.tile("file:///Applications/org.example.Studio.app/"),
            Self.tile("file:///Applications/org.example.Notes.app/"),
        ])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.takeOut([studio]) == nil)
        store.add(Self.tile("file:///System/Applications/Music.app/"))
        await tiles.putBack([studio])

        #expect(store.paths() == [
            "/System/Applications/Music.app", "/System/Applications/Mail.app",
            "/Applications/org.example.Studio.app", "/Applications/org.example.Notes.app",
        ])
    }

    @Test func aTileGoesBackOnItsSideOfASpacer() async throws {
        for spacerFirst in [true, false] {
            let directory = try TemporaryDirectory()
            let studioTile = Self.tile("file:///Applications/org.example.Studio.app/")
            let store = Store(
                [Self.tile("file:///System/Applications/Mail.app/")]
                    + (spacerFirst ? [Self.spacer(), studioTile] : [studioTile, Self.spacer()])
                    + [Self.tile("file:///Applications/org.example.Notes.app/")]
            )
            let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
            let original = store.layout()

            #expect(await tiles.takeOut([studio]) == nil)
            store.add(Self.tile("file:///System/Applications/Music.app/"))
            await tiles.putBack([studio])

            #expect(store.layout() == ["/System/Applications/Music.app"] + original, "spacer first: \(spacerFirst)")
        }
    }

    @Test func leavesTheDockAsItIsForAnAppWithNoTile() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([Self.tile("file:///Applications/org.example.Notes.app/")])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.takeOut([studio]) == nil)
        await tiles.putBack([studio])
        #expect(store.paths() == ["/Applications/org.example.Notes.app"])
        #expect(store.restarts.load(ordering: .relaxed) == 0)
    }

    /// A tile the person added again meanwhile is not doubled when History puts the app back.
    @Test func neverDoublesATileThePersonAddedAgain() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([Self.tile("file:///Applications/org.example.Studio.app/")])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.takeOut([studio]) == nil)
        _ = store.setTiles([Self.tile("file:///Applications/org.example.Studio.app/")], in: .persistent)
        await tiles.putBack([studio])

        #expect(store.paths() == ["/Applications/org.example.Studio.app"])
    }

    @Test func takesOutTheAppsRecentTileAndPutsItBackThere() async throws {
        let directory = try TemporaryDirectory()
        let store = Store(
            [Self.tile("file:///System/Applications/Mail.app/")],
            recent: [
                Self.tile("file:///Applications/org.example.Notes.app/"),
                Self.tile("file:///Applications/org.example.Studio.app/"),
            ]
        )
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.holding([studio]) == [studio])
        #expect(await tiles.takeOut([studio]) == nil)
        #expect(store.paths(in: .recent) == ["/Applications/org.example.Notes.app"])
        #expect(store.paths() == ["/System/Applications/Mail.app"])

        await tiles.putBack([studio])
        #expect(store.paths(in: .recent) == [
            "/Applications/org.example.Notes.app", "/Applications/org.example.Studio.app",
        ])
        #expect(store.paths() == ["/System/Applications/Mail.app"])
    }

    @Test func takesOutTheAppsTilesFromBothListsWithOneRestart() async throws {
        let directory = try TemporaryDirectory()
        let store = Store(
            [Self.tile("file:///Applications/org.example.Studio.app/")],
            recent: [Self.tile("file:///Applications/org.example.Studio.app/")]
        )
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.takeOut([studio]) == nil)
        #expect(store.paths().isEmpty)
        #expect(store.paths(in: .recent).isEmpty)
        #expect(store.restarts.load(ordering: .relaxed) == 1)

        await tiles.putBack([studio])
        #expect(store.paths() == ["/Applications/org.example.Studio.app"])
        #expect(store.paths(in: .recent) == ["/Applications/org.example.Studio.app"])
        #expect(store.restarts.load(ordering: .relaxed) == 2)
    }

    @Test func aTileTheDockSavesAsItQuitsIsTakenOutAgain() async throws {
        let directory = try TemporaryDirectory()
        let store = Store(
            [Self.tile("file:///System/Applications/Mail.app/"), Self.tile("file:///Applications/org.example.Studio.app/")],
            recent: [Self.tile("file:///Applications/org.example.Studio.app/")]
        )
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
        store.holdWhatIsSaved()

        #expect(await tiles.takeOut([studio]) == nil)
        #expect(store.paths() == ["/System/Applications/Mail.app"])
        #expect(store.paths(in: .recent).isEmpty)
        #expect(store.restarts.load(ordering: .relaxed) == 2)
    }

    @Test func aDockThatNeverGivesUpItsListsIsNotRestartedForever() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([Self.tile("file:///Applications/org.example.Studio.app/")])
        store.neverGivesUp.store(true, ordering: .relaxed)
        store.holdWhatIsSaved()
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))

        _ = await tiles.takeOut([studio])
        #expect(store.restarts.load(ordering: .relaxed) == 4)
    }

    @Test func aTilePutBackIsPutBackAgainWhenTheDockSavesItsListsAsItQuits() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([
            Self.tile("file:///System/Applications/Mail.app/"), Self.tile("file:///Applications/org.example.Studio.app/"),
        ])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
        #expect(await tiles.takeOut([studio]) == nil)
        store.holdWhatIsSaved()

        await tiles.putBack([studio])
        #expect(store.paths() == ["/System/Applications/Mail.app", "/Applications/org.example.Studio.app"])
    }

    @Test func anAppPutBackWhileTheDockRestartsKeepsItsTile() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([Self.tile("file:///Applications/org.example.Studio.app/")])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
        let studio = studio
        let undo = Mutex<Task<Void, Never>?>(nil)
        store.duringItsFirstEnd.withLock { work in
            work = {
                undo.withLock { $0 = Task { await tiles.putBack([studio]) } }
                for _ in 0..<20 where store.paths().isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
            }
        }

        #expect(await tiles.takeOut([studio]) == nil)
        await undo.withLock(\.self)?.value
        #expect(store.paths() == ["/Applications/org.example.Studio.app"])
    }

    @Test func aRestartForASettingWaitsForTheTileBeingTakenOut() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([Self.tile("file:///Applications/org.example.Studio.app/")])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
        let restart = Mutex<Task<Void, Never>?>(nil)
        let restartsMeanwhile = Atomic(0)
        store.duringItsFirstEnd.withLock { work in
            work = {
                restart.withLock { $0 = Task { await tiles.restartTheDock() } }
                for _ in 0..<20 where store.restarts.load(ordering: .relaxed) == 1 {
                    try? await Task.sleep(for: .milliseconds(10))
                }
                restartsMeanwhile.store(store.restarts.load(ordering: .relaxed), ordering: .relaxed)
            }
        }

        #expect(await tiles.takeOut([studio]) == nil)
        await restart.withLock(\.self)?.value
        #expect(restartsMeanwhile.load(ordering: .relaxed) == 1)
        #expect(store.restarts.load(ordering: .relaxed) == 2)
    }

    @Test func whatThePersonJustChangedInTheDockStays() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([Self.tile("file:///Applications/org.example.Studio.app/")])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
        store.add(Self.tile("file:///System/Applications/Music.app/"))
        store.holdWhatIsSaved()
        _ = store.setTiles([Self.tile("file:///Applications/org.example.Studio.app/")], in: .persistent)

        #expect(await tiles.takeOut([studio]) == nil)
        #expect(store.paths() == ["/System/Applications/Music.app"])
    }

    @Test func aTileTheDockSavedAgainInOneListIsStillRememberedInTheOther() async throws {
        let directory = try TemporaryDirectory()
        let store = Store(
            [Self.tile("file:///Applications/org.example.Studio.app/")],
            recent: [Self.tile("file:///Applications/org.example.Studio.app/")]
        )
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
        store.holdWhatIsSaved(in: [.recent])

        #expect(await tiles.takeOut([studio]) == nil)
        await tiles.putBack([studio])
        #expect(store.paths() == ["/Applications/org.example.Studio.app"])
        #expect(store.paths(in: .recent) == ["/Applications/org.example.Studio.app"])
    }

    @Test func aTileRememberedAtAnEarlierRemovalDoesNotComeBack() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([], recent: [Self.tile("file:///Applications/org.example.Studio.app/")])
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
        #expect(await tiles.takeOut([studio]) == nil)
        store.add(Self.tile("file:///Applications/org.example.Studio.app/"))

        #expect(await tiles.takeOut([studio]) == nil)
        await tiles.putBack([studio])
        #expect(store.paths() == ["/Applications/org.example.Studio.app"])
        #expect(store.paths(in: .recent).isEmpty)
    }

    @Test func twoRemovalsAtOnceEachTakeTheirOwnTileOut() async throws {
        let tools = URL(filePath: "/Applications/org.example.Tools.app", directoryHint: .isDirectory)
        var left: Set<[String]> = []
        for _ in 0..<50 {
            let directory = try TemporaryDirectory()
            let store = Store([
                Self.tile("file:///System/Applications/Mail.app/"),
                Self.tile("file:///Applications/org.example.Studio.app/"),
                Self.tile("file:///Applications/org.example.Tools.app/"),
            ])
            let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))
            async let first = tiles.takeOut([studio])
            async let second = tiles.takeOut([tools])
            _ = await (first, second)
            left.insert(store.paths())
        }
        #expect(left == [["/System/Applications/Mail.app"]])
    }

    @Test func putsBackATileRememberedWithoutItsList() async throws {
        let directory = try TemporaryDirectory()
        let memory = directory.url.appending(path: "dock-tiles.json")
        let tile = try PropertyListSerialization.data(
            fromPropertyList: Self.tile("file:///Applications/org.example.Studio.app/"), format: .binary, options: 0
        )
        let entry: [String: Any] = ["index": 0, "tile": tile.base64EncodedString()]
        try JSONSerialization.data(withJSONObject: [PathPattern.comparablePath(of: studio): [entry]]).write(to: memory)
        let store = Store([Self.tile("file:///System/Applications/Mail.app/")], recent: [])

        await DockTiles(store: store, memory: memory).putBack([studio])

        #expect(store.paths() == ["/Applications/org.example.Studio.app", "/System/Applications/Mail.app"])
        #expect(store.paths(in: .recent).isEmpty)
    }

    @Test func remembersOnlyTheTilesThatLeftTheDock() async throws {
        let directory = try TemporaryDirectory()
        let store = Store(
            [Self.tile("file:///Applications/org.example.Studio.app/")],
            recent: [Self.tile("file:///Applications/org.example.Studio.app/")]
        )
        store.refusing.withLock { $0 = [.recent] }
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.takeOut([studio]) == DockTiles.Stayed(apps: [studio], reason: .notSaved))
        #expect(store.paths().isEmpty)
        #expect(store.paths(in: .recent) == ["/Applications/org.example.Studio.app"])

        store.refusing.withLock { $0 = [] }
        _ = store.setTiles([], in: .recent)
        await tiles.putBack([studio])

        #expect(store.paths() == ["/Applications/org.example.Studio.app"])
        #expect(store.paths(in: .recent).isEmpty, "a tile that never left the Dock was put back")
    }

    @Test func aMemoryThatCannotBeReadWholeIsSetAsideAndKeepsWhatCanBeRead() async throws {
        let directory = try TemporaryDirectory()
        let memory = directory.url.appending(path: "dock-tiles.json")
        let notes = URL(filePath: "/Applications/org.example.Notes.app", directoryHint: .isDirectory)
        let store = Store([
            Self.tile("file:///Applications/org.example.Notes.app/"), Self.tile("file:///Applications/org.example.Studio.app/"),
        ])
        let tiles = DockTiles(store: store, memory: memory)
        #expect(await tiles.takeOut([notes]) == nil)
        var entries = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: memory)) as? [String: Any])
        entries["/Applications/org.example.Broken.app"] = 5
        try JSONSerialization.data(withJSONObject: entries).write(to: memory)

        #expect(await tiles.takeOut([studio]) == nil)
        #expect(store.paths().isEmpty)
        #expect(DamagedFile.copies(of: memory)?.count == 1)
        await tiles.putBack([notes, studio])
        #expect(Set(store.paths()) == ["/Applications/org.example.Notes.app", "/Applications/org.example.Studio.app"])
    }

    @Test func aMemoryThatIsNoJSONIsSetAsideSoTheTileStillLeavesTheDock() async throws {
        let directory = try TemporaryDirectory()
        let memory = try directory.file("dock-tiles.json", contents: Data("{".utf8))
        let store = Store([Self.tile("file:///Applications/org.example.Studio.app/")])
        let tiles = DockTiles(store: store, memory: memory)

        #expect(await tiles.takeOut([studio]) == nil)
        #expect(store.paths().isEmpty)
        #expect(DamagedFile.copies(of: memory)?.count == 1)
    }

    @Test func aMemoryThatCannotBeOpenedKeepsTheTileAndSaysWhy() async throws {
        let directory = try TemporaryDirectory()
        let memory = try directory.directory("dock-tiles.json")
        let store = Store([Self.tile("file:///Applications/org.example.Studio.app/")])
        let tiles = DockTiles(store: store, memory: memory)

        #expect(await tiles.takeOut([studio]) == DockTiles.Stayed(apps: [studio], reason: .notRemembered))
        #expect(store.paths() == ["/Applications/org.example.Studio.app"])
        #expect(store.restarts.load(ordering: .relaxed) == 0)
    }

    @Test func leavesAListAProfileSetsAlone() async throws {
        let directory = try TemporaryDirectory()
        let store = Store([Self.tile("file:///Applications/org.example.Studio.app/")])
        store.forced.withLock { $0 = [.persistent] }
        let tiles = DockTiles(store: store, memory: directory.url.appending(path: "dock-tiles.json"))

        #expect(await tiles.holding([studio]).isEmpty)
        #expect(await tiles.takeOut([studio]) == nil)
        #expect(store.paths() == ["/Applications/org.example.Studio.app"])
        #expect(store.restarts.load(ordering: .relaxed) == 0)
    }
}
