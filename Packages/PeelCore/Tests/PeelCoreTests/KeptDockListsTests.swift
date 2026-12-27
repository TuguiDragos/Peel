import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct KeptDockListsTests {
    /// Reads its lists as it starts and saves them as it quits, as the Dock does with something open that it doesn't
    /// keep. While it shows only what is open, it reads neither list of what the person keeps, and saves both empty.
    private final class StandInDock: DockTileStore {
        private struct State {
            var saved: [DockList: Data] = [:]
            var held: [DockList: Data] = [:]
            var showsOnlyWhatIsOpen = false
            var refuses: Set<DockList> = []
            var writes = 0
            var restarts = 0

            mutating func start() {
                held = showsOnlyWhatIsOpen
                    ? [.persistent: KeptDockListsTests.data([]), .others: KeptDockListsTests.data([])] : saved
            }
        }

        private let state = Mutex(State())

        init(apps: [Any], others: [Any]) {
            state.withLock { state in
                state.saved = [.persistent: KeptDockListsTests.data(apps), .others: KeptDockListsTests.data(others)]
                state.start()
            }
        }

        func tiles(in list: DockList) -> [Any]? {
            state.withLock { $0.saved[list] }.flatMap {
                try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [Any]
            }
        }

        func setTiles(_ tiles: [Any], in list: DockList) -> Bool {
            let data = KeptDockListsTests.data(tiles)
            return state.withLock { state in
                guard !state.refuses.contains(list) else { return false }
                state.saved[list] = data
                state.writes += 1
                return true
            }
        }

        func endTheDock(withoutSaving: Bool) async {
            state.withLock { state in
                if !withoutSaving { state.saved.merge(state.held) { _, held in held } }
                state.restarts += 1
                state.start()
            }
        }

        func isSetByAProfile(_ list: DockList) -> Bool { false }

        func showOnlyWhatIsOpen(_ isOn: Bool) { state.withLock { $0.showsOnlyWhatIsOpen = isOn } }
        func save() { state.withLock { state in state.saved.merge(state.held) { _, held in held } } }
        func refuse(_ lists: Set<DockList>) { state.withLock { $0.refuses = lists } }

        func hold(_ tiles: [Any], in list: DockList) {
            let data = KeptDockListsTests.data(tiles)
            state.withLock { $0.held[list] = data }
        }

        var writes: Int { state.withLock(\.writes) }
        var restarts: Int { state.withLock(\.restarts) }

        func names(in list: DockList) -> [String] {
            (tiles(in: list) ?? []).map { tile in
                DockTiles.path(of: tile).map { ($0 as NSString).lastPathComponent } ?? "spacer"
            }
        }
    }

    private static func data(_ tiles: [Any]) -> Data {
        (try? PropertyListSerialization.data(fromPropertyList: tiles, format: .binary, options: 0)) ?? Data()
    }

    private static func tile(_ path: String, book: Data? = nil, identifier: String? = nil) -> [String: Any] {
        var tile: [String: Any] = ["file-data": ["_CFURLString": path, "_CFURLStringType": 0]]
        tile["book"] = book
        tile["bundle-identifier"] = identifier
        return ["tile-data": tile, "tile-type": "file-tile"]
    }

    private static var calculator: [String: Any] { tile("/System/Applications/Calculator.app") }
    private static var chess: [String: Any] { tile("/System/Applications/Chess.app") }
    private static var mail: [String: Any] { tile("/System/Applications/Mail.app") }
    private static var shared: [String: Any] { tile("/Users/Shared") }
    private static var spacer: [String: Any] {
        ["GUID": 1_234, "tile-data": ["file-label": ""], "tile-type": "small-spacer-tile"]
    }
    private static let lists: [DockList] = [.persistent, .others]

    private static func onlyWhatIsOpen(
        in directory: borrowing TemporaryDirectory, apps: [Any] = [calculator, spacer, chess], others: [Any] = [shared]
    ) async -> (dock: StandInDock, tiles: DockTiles, kept: KeptDockLists) {
        let dock = StandInDock(apps: apps, others: others)
        let tiles = DockTiles(store: dock, memory: directory.url.appending(path: "dock-tiles.json"))
        let kept = tiles.keeping(lists, over: KeptDockLists())
        dock.showOnlyWhatIsOpen(true)
        return (dock, tiles, await tiles.restartTheDock(keeping: lists, over: kept))
    }

    @Test func whatTheDockEmptiesAsItQuitsComesBack() async throws {
        let directory = try TemporaryDirectory()
        let (dock, tiles, kept) = await Self.onlyWhatIsOpen(in: directory)
        #expect(dock.names(in: .persistent).count == 3, "this Dock saved nothing yet")
        dock.showOnlyWhatIsOpen(false)

        #expect(await tiles.putBack(kept, in: Self.lists).isEmpty)

        #expect(dock.names(in: .persistent) == ["Calculator.app", "spacer", "Chess.app"])
        #expect(dock.names(in: .others) == ["Shared"])
    }

    @Test func whatTheDockEmptiedLongBeforeComesBack() async throws {
        let directory = try TemporaryDirectory()
        let (dock, tiles, kept) = await Self.onlyWhatIsOpen(in: directory)
        dock.save()
        #expect(dock.names(in: .persistent).isEmpty && dock.names(in: .others).isEmpty)
        dock.showOnlyWhatIsOpen(false)

        #expect(await tiles.putBack(kept, in: Self.lists).isEmpty)

        #expect(dock.names(in: .persistent) == ["Calculator.app", "spacer", "Chess.app"])
        #expect(dock.names(in: .others) == ["Shared"])
    }

    @Test func listsTheDockNeverEmptiedAreNotWrittenAgain() async throws {
        let directory = try TemporaryDirectory()
        let dock = StandInDock(apps: [Self.calculator, Self.spacer], others: [Self.shared])
        let tiles = DockTiles(store: dock, memory: directory.url.appending(path: "dock-tiles.json"))
        let kept = tiles.keeping(Self.lists, over: KeptDockLists())

        #expect(await tiles.putBack(kept, in: Self.lists).isEmpty)

        #expect(dock.writes == 0)
        #expect(dock.restarts == 1)
    }

    @Test func anAppKeptInTheDockMeanwhileStaysAfterTheOthers() async throws {
        let directory = try TemporaryDirectory()
        let (dock, tiles, kept) = await Self.onlyWhatIsOpen(in: directory)
        dock.hold([Self.mail, Self.chess], in: .persistent)
        dock.showOnlyWhatIsOpen(false)

        #expect(await tiles.putBack(kept, in: Self.lists).isEmpty)

        #expect(dock.names(in: .persistent) == ["Calculator.app", "spacer", "Chess.app", "Mail.app"])
    }

    /// The Dock can name one app by two places, as it names Safari in Applications and in the system's cryptex.
    @Test(arguments: [
        ("/System/Applications/Chess.app", nil), ("/System/Cryptexes/App/Chess.app", "org.example.chess"),
    ])
    func anAppOpenedMeanwhileIsNotShownTwice(place: String, identifier: String?) async throws {
        let chess = Self.tile("/System/Applications/Chess.app", identifier: "org.example.chess")
        let directory = try TemporaryDirectory()
        let (dock, tiles, kept) = await Self.onlyWhatIsOpen(in: directory, apps: [Self.calculator, chess])
        dock.hold([Self.tile(place, identifier: identifier), Self.mail], in: .recent)
        dock.showOnlyWhatIsOpen(false)

        #expect(await tiles.putBack(kept, in: Self.lists).isEmpty)

        #expect(dock.names(in: .persistent) == ["Calculator.app", "Chess.app"])
        #expect(dock.names(in: .recent) == ["Mail.app"])
    }

    @Test func whatThePersonChangedJustBeforeIsKept() async throws {
        let directory = try TemporaryDirectory()
        let dock = StandInDock(apps: [Self.calculator], others: [])
        let tiles = DockTiles(store: dock, memory: directory.url.appending(path: "dock-tiles.json"))
        let before = tiles.keeping(Self.lists, over: KeptDockLists())
        dock.hold([Self.calculator, Self.chess], in: .persistent)
        dock.showOnlyWhatIsOpen(true)

        let kept = await tiles.restartTheDock(keeping: Self.lists, over: before)

        #expect(kept[.persistent].compactMap(DockTiles.path(of:)).last == "/System/Applications/Chess.app")
    }

    @Test func anEmptyListNeverTakesThePlaceOfOneKept() async throws {
        let directory = try TemporaryDirectory()
        let (dock, tiles, kept) = await Self.onlyWhatIsOpen(in: directory)
        dock.save()

        #expect(tiles.keeping(Self.lists, over: kept) == kept)
    }

    @Test func aListArrangedSinceTheSettingWasTurnedOffElsewhereStays() async throws {
        let directory = try TemporaryDirectory()
        let (dock, tiles, kept) = await Self.onlyWhatIsOpen(in: directory)
        dock.save()
        dock.showOnlyWhatIsOpen(false)
        await dock.endTheDock(withoutSaving: true)
        dock.hold([Self.mail], in: .persistent)
        dock.save()

        #expect(await tiles.putBack(kept, in: Self.lists, elsewhere: true).isEmpty)

        #expect(dock.names(in: .persistent) == ["Mail.app"])
        #expect(dock.names(in: .others) == ["Shared"])
    }

    @Test func aDockThatHasNotRestartedSinceStillGivesBackWhatItEmpties() async throws {
        let directory = try TemporaryDirectory()
        let (dock, tiles, kept) = await Self.onlyWhatIsOpen(in: directory)
        dock.showOnlyWhatIsOpen(false)
        #expect(dock.names(in: .others) == ["Shared"], "this Dock saved nothing yet")

        #expect(await tiles.putBack(kept, in: Self.lists, elsewhere: true).isEmpty)

        #expect(dock.names(in: .persistent) == ["Calculator.app", "spacer", "Chess.app"])
        #expect(dock.names(in: .others) == ["Shared"])
    }

    @Test func aListMacOSDoesNotSaveStaysKept() async throws {
        let directory = try TemporaryDirectory()
        let (dock, tiles, kept) = await Self.onlyWhatIsOpen(in: directory)
        dock.save()
        dock.showOnlyWhatIsOpen(false)
        dock.refuse([.persistent])

        let left = await tiles.putBack(kept, in: Self.lists)

        #expect(left.names == [.persistent])
        #expect(left[.persistent].count == 3)
        #expect(dock.names(in: .others) == ["Shared"])
        let restarts = dock.restarts
        #expect(await tiles.putBack(left, in: Self.lists, elsewhere: true) == left)
        #expect(dock.restarts == restarts, "the Dock restarted for a list macOS doesn't save")
    }

    @Test func anAppThatWentMeanwhileDoesNotComeBack() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "HFS+", mountedAt: directory.url.appending(path: "Disk"))
        let root = disk.url.resolvingSymlinksInPath()
        func app(_ path: String) throws -> URL {
            let app = root.appending(path: path, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
            return app
        }
        func keptTile(of app: URL) throws -> [String: Any] {
            Self.tile(PathPattern.comparablePath(of: app), book: try app.bookmarkData())
        }
        let (trashed, moved) = (try app("Applications/Trashed.app"), try app("Applications/Moved.app"))
        let apps = try [
            Self.calculator, keptTile(of: trashed), keptTile(of: moved), Self.tile("/Applications/org.example.Gone.app"),
            Self.tile("/Volumes/org.example.NotConnected/Away.app"),
        ]
        let trash = try app(".Trashes/\(getuid())")
        try FileManager.default.moveItem(at: trashed, to: trash.appending(path: "Trashed.app"))
        try FileManager.default.moveItem(at: moved, to: try app("Applications/Tools").appending(path: "Moved.app"))
        let (dock, tiles, kept) = await Self.onlyWhatIsOpen(in: directory, apps: apps)
        dock.showOnlyWhatIsOpen(false)
        dock.save()

        #expect(await tiles.putBack(kept, in: Self.lists).isEmpty)

        #expect(dock.names(in: .persistent) == ["Calculator.app", "Moved.app", "Away.app"])
    }

    @Test func anAppUninstalledMeanwhileGetsItsIconBackOnceItIsPutBack() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "HFS+", mountedAt: directory.url.appending(path: "Disk"))
        let root = disk.url.resolvingSymlinksInPath()
        let app = root.appending(path: "Applications/Tide.app", directoryHint: .isDirectory)
        let trash = root.appending(path: ".Trashes/\(getuid())", directoryHint: .isDirectory)
        for folder in [app, trash] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let tide = Self.tile(PathPattern.comparablePath(of: app), book: try app.bookmarkData())
        let (dock, tiles, kept) = await Self.onlyWhatIsOpen(in: directory, apps: [Self.calculator, tide, Self.chess])
        try FileManager.default.moveItem(at: app, to: trash.appending(path: "Tide.app"))
        dock.showOnlyWhatIsOpen(false)
        #expect(await tiles.putBack(kept, in: Self.lists).isEmpty)
        #expect(dock.names(in: .persistent) == ["Calculator.app", "Chess.app"])

        try FileManager.default.moveItem(at: trash.appending(path: "Tide.app"), to: app)
        await tiles.putBack([app])

        #expect(dock.names(in: .persistent) == ["Calculator.app", "Tide.app", "Chess.app"])
    }

    @Test func whatIsKeptReadsBackFromThePreferences() async throws {
        let directory = try TemporaryDirectory()
        let (_, _, kept) = await Self.onlyWhatIsOpen(in: directory)
        #expect(KeptDockLists(stored: kept.stored) == kept)
        #expect(Set(kept.stored.keys) == ["persistent-apps", "persistent-others"])
        #expect(KeptDockLists(stored: ["org.example.list": Data(), "persistent-apps": 5]).isEmpty)
    }

    @Test func aLockedFileOfTheDockTakesNoList() throws {
        let directory = try TemporaryDirectory()
        let domain = directory.url.appending(path: "org.example.dock").path(percentEncoded: false)
        let file = domain + ".plist"
        let dock = DockPreferences(domain: domain)
        #expect(dock.setTiles([Self.calculator], in: .persistent))
        #expect(chflags(file, UInt32(UF_IMMUTABLE)) == 0)

        let wrote = dock.setTiles([], in: .persistent)
        chflags(file, 0)

        #expect(!wrote)
        #expect(dock.tiles(in: .persistent)?.count == 1)
    }
}
