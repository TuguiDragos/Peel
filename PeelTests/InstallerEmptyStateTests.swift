import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct InstallerEmptyStateTests {
    @Test func aPageWithNothingFoundStaysAListForThePlacesNotSearchedOnMacOS27() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let elsewhere = folder.appending(path: "elsewhere/Caches")
        let home = folder.appending(path: "home")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home.appending(path: "Caches"), withDestinationURL: elsewhere)
        let place = LinkedPlace(home.appending(path: "Caches"), home: home)
        let isMacOS27 = ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0)
        )

        #expect(InstallerList.staysAListWithNothingFound(notSearched: [place]) == isMacOS27)
        #expect(!InstallerList.staysAListWithNothingFound(notSearched: []))
    }

    @Test(arguments: [Tool.installers, .projects])
    func aPageThatFoundNothingNamesTheFolderTooFullToRead(tool: Tool) async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        defaults.defaults.set(["/Users/you/Code"], forKey: "projectFolders")
        func page(crowded: [CrowdedFolder]) async throws -> (picture: Rendered, spoken: LocalizedStringResource?) {
            let installers = InstallerLibrary { _, _ in
                InstallerScan(items: [], unreadableLocations: [], crowded: crowded)
            }
            let projects = ProjectLibrary(defaults: defaults.defaults, scanning: { _, _ in
                ProjectArtifacts.Scan(crowded: crowded)
            })
            await installers.refresh(installedApps: [])
            await projects.refresh()
            let list = tool == .installers
                ? AnyView(InstallerList().environment(installers)) : AnyView(ProjectList().environment(projects))
            return (
                try Rendered(inAWindowOf: madeUp.inPeel(list).frame(height: 600), width: ListColumn.width),
                tool == .installers ? installers.unread.title : projects.unread.title
            )
        }
        let downloads = CrowdedFolder(url: URL(filePath: "/Users/you/Downloads"), entries: 48_213)

        let named = try await page(crowded: [downloads])
        let nothing = try await page(crowded: [])

        #expect(named.spoken == "Not Everything Could Be Read" && nothing.spoken == nil)
        #expect(!named.picture.looksLike(nothing.picture))
        #expect(try await page(crowded: []).picture.looksLike(nothing.picture), "the pictures differ by themselves")
    }
}
