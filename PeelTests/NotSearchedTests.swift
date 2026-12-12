import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct NotSearchedTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func aPlaceThatIsALinkSaysWhereItLeads() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let elsewhere = folder.appending(path: "elsewhere/Caches")
        let home = folder.appending(path: "home")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home.appending(path: "Caches"), withDestinationURL: elsewhere)

        let place = LinkedPlace(home.appending(path: "Caches"), home: home)

        let leadsTo = NotSearched.leadsTo(place, writing: try #require(place.target?.abbreviatedPath))
        #expect(leadsTo.key == "A link to %@")
        #expect(String(localized: leadsTo).hasSuffix("elsewhere/Caches"))
        #expect(NotSearched.whyNot(place).symbol == "link")
        #expect(NotSearched.whyNot(place).detail.contains("elsewhere/Caches"))
    }

    @Test func aPlaceInsideALinkNamesTheLink() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let elsewhere = folder.appending(path: "elsewhere/minikube")
        let home = folder.appending(path: "home")
        try FileManager.default.createDirectory(at: elsewhere.appending(path: "machines"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home.appending(path: ".minikube"), withDestinationURL: elsewhere)

        let place = LinkedPlace(home.appending(path: ".minikube/machines"), home: home)

        let leadsTo = NotSearched.leadsTo(place, writing: try #require(place.target?.abbreviatedPath))
        #expect(leadsTo.key == "In %@, a link to %@")
        #expect(String(localized: leadsTo).contains(".minikube, a link to"))
    }
}
