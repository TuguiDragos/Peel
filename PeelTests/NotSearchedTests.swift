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

    @Test func aPlaceWhoseDiskDoesNotAnswerSaysSo() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let named = "/private" + folder.resolvingSymlinksInPath().path(percentEncoded: false)
        let disk = MountTable.Mount(
            place: named.split(separator: "/").map(String.init), isTheAutomounters: false, isOnTheNetwork: true
        )

        let place = MountTable.$alsoMounted.withValue([disk]) {
            SlowRead.$isSilent.withValue({ _ in true }) {
                LinkedPlace(folder, home: folder.deletingLastPathComponent())
            }
        }

        #expect(NotSearched.whyNot(place).symbol == "externaldrive.badge.xmark")
        #expect(NotSearched.whyNot(place).detail == String(localized: "The disk there did not answer."))
        let (refusal, failure) = (GuardRefusal.diskDidNotAnswer, RestoreFailure.diskDidNotAnswer)
        #expect(refusal.explanation.key == "Peel did not move this: the disk it is on did not answer.")
        #expect(failure.explanation(for: 2) != failure.explanation(for: 1))
    }
}
