import Foundation
@testable import Peel
@testable import PeelCore
import Testing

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
}
