import AppKit
import Foundation
@testable import Peel
import Testing

@Suite(.serialized, .holdsTheIconCache) struct IconStyleTests {
    @Test func iconsAreMadeAgainWhenTheIconStyleChanges() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let style = IconStyle(defaults: made.defaults)
        let app = URL(filePath: "/System/Applications/Calculator.app", directoryHint: .isDirectory)
        let earlier = await built(app)
        #expect(IconCache.icon(for: app) === earlier)

        made.defaults.set("ClearLight", forKey: "AppleIconAppearanceTheme")
        for _ in 0..<10_000 where style.revision == 0 { await Task.yield() }

        #expect(style.revision > 0)
        #expect(await built(app) !== earlier)
    }

    @Test func anAppsOwnIconIsBuiltAwayFromTheMainThread() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let app = folder.appending(path: "Example.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        #expect(IconCache.icon(for: app) === IconCache.anyApp, "the row waited for the app's own icon")
        #expect(await built(app) !== IconCache.anyApp)
    }

    /// The icon `IconCache` gives `app` once its own, built away from the main thread, has arrived: the icon of another
    /// app arriving first, from a test running beside this one, wakes the wait without ending it.
    private func built(_ app: URL) async -> NSImage {
        for await icon in Observations({ IconCache.icon(for: app) }) where icon !== IconCache.anyApp {
            return icon
        }
        return IconCache.icon(for: app)
    }
}
