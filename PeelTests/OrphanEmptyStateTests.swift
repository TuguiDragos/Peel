import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct OrphanEmptyStateTests {
    @Test func aPlaceNotSearchedKeepsThePageAListEvenWithNothingFound() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let elsewhere = folder.appending(path: "elsewhere/Caches")
        let home = folder.appending(path: "home")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home.appending(path: "Caches"), withDestinationURL: elsewhere)
        let place = LinkedPlace(home.appending(path: "Caches"), home: home)

        #expect(!OrphanList.listsNothing(OrphanScan(groups: [], unreadableLocations: [], keptElsewhere: [place])))
        #expect(OrphanList.listsNothing(OrphanScan(groups: [], unreadableLocations: [])))
    }

    /// The first words a new Mac shows on the page, so they name no identifiers and read one way.
    @Test func theEmptyPageSaysWhatShowsUpInPlainWords() {
        #expect(OrphanList.nothingYet.key.hasSuffix("files named for an app that is not installed, and files of apps Peel saw removed."))
    }
}
