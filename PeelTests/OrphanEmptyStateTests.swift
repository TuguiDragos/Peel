import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct OrphanEmptyStateTests {
    private static func placeThroughALink(in folder: URL) throws -> LinkedPlace {
        let elsewhere = folder.appending(path: "elsewhere/Caches")
        let home = folder.appending(path: "home")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home.appending(path: "Caches"), withDestinationURL: elsewhere)
        return LinkedPlace(home.appending(path: "Caches"), home: home)
    }

    @Test func aPlaceNotSearchedKeepsThePageAListEvenWithNothingFound() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let place = try Self.placeThroughALink(in: folder)

        #expect(!OrphanList.listsNothing(OrphanScan(groups: [], unreadableLocations: [], keptElsewhere: [place])))
        #expect(OrphanList.listsNothing(OrphanScan(groups: [], unreadableLocations: [])))
    }

    @Test func onlyAPageOfPlacesNotSearchedOpensWithWhatItFoundAndItOffersNoSearch() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let placesOnly = OrphanScan(
            groups: [], unreadableLocations: [], keptElsewhere: [try Self.placeThroughALink(in: folder)]
        )
        let nothing = OrphanScan(groups: [], unreadableLocations: [])

        #expect(!OrphanList.offersSearch(placesOnly))
        #expect(OrphanList.opensWithNothingFound(placesOnly))
        #expect(!OrphanList.opensWithNothingFound(nothing))
        #expect(OrphanList.phase(of: placesOnly, searchText: "typed before", leavesARow: false) == .content)
        #expect(OrphanList.phase(of: nothing, searchText: "", leavesARow: false) == .message)
    }

    @Test func aFolderTooFullToReadIsNotNoOrphanedFiles() {
        let caches = SearchLocation(kind: .caches, url: URL(filePath: "/Users/me/Library/Caches"))
        let crowded = CrowdedFolder(url: caches.url, entries: 48_213)

        for (scan, sentences) in [
            (OrphanScan(groups: [], unreadableLocations: [], crowdedFolders: [crowded]), 1),
            (OrphanScan(groups: [], unreadableLocations: [], cutShortLocations: [caches]), 1),
            (OrphanScan(groups: [], unreadableLocations: [caches]), 0),
        ] {
            #expect(scan.unread.title == "Not Everything Could Be Read")
            #expect(scan.unread.passedBy.filter { $0.contains("/Users/me/Library/Caches,") }.count == sentences)
            #expect(!OrphanList.offersSearch(scan), "a notice over the list would say it twice")
        }
        #expect(OrphanScan(groups: [], unreadableLocations: []).unread.title == nil)
    }

    @Test func aSearchThatLeavesNoRowIsTheMessageOfThePage() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = OrphanItem(
            url: URL(filePath: "/Users/me/Library/Containers/org.example.tide"), kind: .containers, size: 10,
            modificationDate: nil, requiresPrivileges: false
        )
        let scan = OrphanScan(
            groups: [OrphanGroup(identifier: "org.example.tide", items: [container])], unreadableLocations: [],
            keptElsewhere: [try Self.placeThroughALink(in: folder)]
        )

        #expect(OrphanList.offersSearch(scan))
        #expect(!OrphanList.opensWithNothingFound(scan))
        #expect(OrphanList.phase(of: scan, searchText: "zzz", leavesARow: false) == .message)
        #expect(OrphanList.phase(of: scan, searchText: "tide", leavesARow: true) == .content)
    }

    /// The first words a new Mac shows on the page, so they name no identifiers and read one way.
    @Test func theEmptyPageSaysWhatShowsUpInPlainWords() {
        #expect(OrphanList.nothingYet.key.hasSuffix("files named for an app that is not installed, and files of apps Peel saw removed."))
    }
}
