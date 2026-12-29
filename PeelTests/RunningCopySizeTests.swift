import Darwin
import Foundation
@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct RunningCopySizeTests {
    /// Apps in a folder of their own, and the `X` folder where a browser built on Chromium keeps a clone of itself.
    private struct Place {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "PeelTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        let made: MadeUpDefaults
        var environment: SearchEnvironment {
            SearchEnvironment(
                homeDirectory: folder.appending(path: "home"), rootDirectory: folder.appending(path: "root"),
                codeSignCloneDirectory: folder.appending(path: "X", directoryHint: .isDirectory)
            )
        }

        init() throws { made = try MadeUpDefaults() }

        func forget() {
            made.forget()
            try? FileManager.default.removeItem(at: folder)
        }

        func app(_ name: String, identifier: String, team: String? = nil) throws -> (app: InstalledApp, bytes: Int64) {
            let url = folder.appending(path: "\(name).app", directoryHint: .isDirectory)
            let file = url.appending(path: "Contents/Resources/pages.pak")
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data((0..<1_048_576).map { _ in UInt8.random(in: 0...255) }).write(to: file)
            let bytes = try file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize ?? 0
            let app = InstalledApp(url: url, bundleIdentifier: identifier, name: name, teamIdentifier: team)
            return (app, Int64(bytes))
        }

        func clone(_ original: URL, to copy: URL) throws {
            try FileManager.default.createDirectory(
                at: copy.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try #require(clonefile(original.path(percentEncoded: false), copy.path(percentEncoded: false), 0) == 0)
        }

        func copyItKeeps(of app: InstalledApp) throws -> URL {
            let name = "\(try #require(app.bundleIdentifier)).code_sign_clone"
            let copy = folder.appending(path: "X/\(name)", directoryHint: .isDirectory)
            try clone(app.url, to: copy.appending(path: "code_sign_clone.tKdILk/Browser.app.bundle"))
            return copy
        }
    }

    @Test func theListSizesABrowserWithTheCopyItKeepsOfItself() async throws {
        let place = try Place()
        defer { place.forget() }
        let (browser, bytes) = try place.app("Tide", identifier: "org.example.tide")
        _ = try place.copyItKeeps(of: browser)
        let duplicated = try place.app("Reef", identifier: "org.example.reef").app
        try place.clone(duplicated.url, to: place.folder.appending(path: "Kept/Reef.app"))
        let environment = place.environment
        let library = AppLibrary(
            defaults: place.made.defaults,
            releaseNotesStore: ReleaseNotesStore(url: place.folder.appending(path: "notes.json")),
            appFolders: AppFolders(url: place.folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: place.folder.appending(path: "apps.json")), home: place.folder,
            scanning: { _, _ in AppScan(apps: [browser, duplicated]) },
            measuring: { await AppSize.measure($0, in: environment) }
        )
        await library.refresh()

        await library.loadSizes()

        #expect(library.sizes == [browser.id: bytes, duplicated.id: 0])
        #expect(library.sharingStorage == [duplicated.id])
    }

    @Test func theRowOfABrowserCountsTheCopyItLeftUntilThatIsDeselected() async throws {
        let place = try Place()
        defer { place.forget() }
        let (browser, bytes) = try place.app("Tide", identifier: "org.example.tide")
        let copy = try place.copyItKeeps(of: browser)
        let one = RemovalPlan(
            app: browser, environment: place.environment, defaults: place.made.defaults, jobsKeptRunning: { _ in [] },
            systemExtensions: { [] }, drawingIcons: { _ in }
        )
        let several = BulkRemovalPlan(
            apps: [browser], environment: place.environment, defaults: place.made.defaults, systemExtensions: { [] },
            drawingIcons: { _ in }
        )
        await one.refresh(installedApps: [browser], canUseHelper: false)
        await several.refresh(installedApps: [browser], canUseHelper: false)
        let row = try #require(several.applications.first)

        #expect(one.appSize == bytes && several.size(of: row) == bytes)
        one.select(one.selectedURLs.filter { $0.lastPathComponent != copy.lastPathComponent })
        several.select(several.selectedURLs.filter { $0.lastPathComponent != copy.lastPathComponent })
        #expect(one.isSelected(browser.url) && one.appSize == 0, "the copy that stays keeps it all")
        #expect(several.isSelected(browser.url) && several.size(of: row) == 0)
    }

    @Test func anAppPeelLeavesAloneHasTheSizeTheListGivesIt() async throws {
        let place = try Place()
        defer { place.forget() }
        // Its maker removes it with a step of its own, so nothing on its page is selected.
        let (vpn, bytes) = try place.app("ExpressVPN", identifier: "com.express.vpn", team: "TC292Y5427")
        _ = try place.copyItKeeps(of: vpn)
        let one = RemovalPlan(
            app: vpn, environment: place.environment, defaults: place.made.defaults, jobsKeptRunning: { _ in [] },
            systemExtensions: { [] }, drawingIcons: { _ in }
        )
        await one.refresh(installedApps: [vpn], canUseHelper: false)

        #expect(one.removedElsewhere != nil && one.selectedURLs.isEmpty)
        #expect(one.appSize == bytes)
    }
}
