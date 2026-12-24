import Foundation
@testable import Peel
@testable import PeelCore
import Synchronization
import Testing

@MainActor
struct PackageLibraryTests {
    private final class Dock: DockTileStore {
        private let apps: Mutex<[URL]>

        init(keeping apps: [URL]) {
            self.apps = Mutex(apps)
        }

        func tiles(in list: DockList) -> [Any]? {
            guard list == .persistent else { return nil }
            return apps.withLock(\.self).map { app in
                ["tile-data": ["file-data": ["_CFURLString": app.absoluteString, "_CFURLStringType": 15]]]
            }
        }

        func setTiles(_ tiles: [Any], in list: DockList) -> Bool {
            apps.withLock { $0 = tiles.compactMap { DockTiles.path(of: $0) }.map { URL(filePath: $0) } }
            return true
        }

        func endTheDock(withoutSaving: Bool) async {}

        func isSetByAProfile(_ list: DockList) -> Bool { false }
    }

    private let root = FileManager.default.temporaryDirectory.appending(
        path: "PackageLibraryTests-\(UUID().uuidString)", directoryHint: .isDirectory
    ).resolvingSymlinksInPath()
    private var home: URL { root.appending(path: "home", directoryHint: .isDirectory) }

    /// A receipt that lists one folder of the made-up home.
    private func receipt(_ name: String, of folder: String) throws -> PackageReceipt {
        let url = home.appending(path: folder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return PackageReceipt(
            identifier: "org.example.\(name)", version: nil, installDate: nil, volume: URL(filePath: "/"),
            items: [PackageReceipt.Item(url: url, size: 10, requiresPrivileges: false)]
        )
    }

    private func library(of receipts: [PackageReceipt], dock: Dock = Dock(keeping: [])) throws -> PackageLibrary {
        let trash = root.appending(path: "Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let environment = SearchEnvironment(
            homeDirectory: home, rootDirectory: root.appending(path: "root", directoryHint: .isDirectory)
        )
        return PackageLibrary(
            list: { _ in PackageScan(receipts: receipts) },
            trashService: { _ in
                TrashService(environment: environment, moveToTrash: { url in
                    let destination = trash.appending(path: UUID().uuidString)
                    try FileManager.default.moveItem(at: url, to: destination)
                    return destination
                })
            },
            dockTiles: DockTiles(store: dock, memory: root.appending(path: "dock-tiles.json"))
        )
    }

    private func request(_ receipt: PackageReceipt) -> RemovalRequest {
        RemovalRequest(urls: Set(receipt.items.map(\.url)), sizes: [:])
    }

    @Test func movesTheItemsAskedAboutWhateverTheListShowsByThen() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let asked = try receipt("asked", of: "Library/Application Support/Example Asked")
        let other = try receipt("other", of: "Library/Application Support/Example Other")
        let library = try library(of: [asked, other])
        await library.refresh()
        library.selectedURLs = [asked.items[0].url, other.items[0].url]
        library.selection = other.id

        let (result, _) = await library.remove(request(asked), of: asked) { _ in }

        #expect(result.trashed.map(\.originalURL) == [asked.items[0].url])
        #expect(!other.items[0].url.isMissing)
    }

    @Test func anAppInAFolderThatMovedLeavesTheDockWhateverTheListShowsByThen() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var vendor = try receipt("vendor", of: "Applications/Vendor")
        let tool = vendor.items[0].url.appending(path: "Tool.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tool, withIntermediateDirectories: true)
        vendor.apps = [InstalledApp(url: tool, bundleIdentifier: "org.example.tool", name: "Tool")]
        let other = try receipt("other", of: "Library/Application Support/Example Other")
        let dock = Dock(keeping: [tool])
        let library = try library(of: [vendor, other], dock: dock)
        await library.refresh()
        library.selection = other.id

        let (result, stayed) = await library.remove(request(vendor), of: vendor) { _ in }

        #expect(result.trashed.count == 1 && stayed == nil)
        #expect(dock.tiles(in: .persistent)?.isEmpty == true)
    }
}
