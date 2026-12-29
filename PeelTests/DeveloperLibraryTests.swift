import Foundation
@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct DeveloperLibraryTests {
    /// The test host is a program called Peel, so it stands in for a tool that runs.
    @Test func anOlderVersionOfAToolCanGoWhileTheToolRuns() async throws {
        let versions = URL(filePath: "/Users/you/.local/share/tide/versions", directoryHint: .isDirectory)
        func row(_ url: URL, _ kind: DeveloperEnvironment.ContentKind) -> DeveloperEnvironment.Location {
            DeveloperEnvironment.Location(url: url, kind: kind, size: 1, source: "")
        }
        let cache = row(URL(filePath: "/Users/you/.tide/cache"), .cache)
        let older = row(versions.appending(path: "2.1.2"), .environments)
        let library = DeveloperLibrary { _ in
            [DeveloperEnvironment(
                id: "tide", name: "Tide", systemImage: "terminal", appBundleIdentifiers: [], locations: [cache, older],
                programs: ["Peel"], versionFolders: [versions]
            )]
        }
        await library.refresh()
        func quitting(toMove urls: Set<URL>) throws -> String? {
            library.selectedURLs = urls
            return library.appToQuit(for: try #require(library.carriedParts.first))
        }

        #expect(try quitting(toMove: [cache.url]) == "Peel")
        #expect(try quitting(toMove: [cache.url, older.url]) == "Peel")
        #expect(try quitting(toMove: [older.url]) == nil)
    }
}
