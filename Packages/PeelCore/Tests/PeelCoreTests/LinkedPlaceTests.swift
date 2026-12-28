import Foundation
@testable import PeelCore
import Testing

struct LinkedPlaceTests {
    @Test func namesTheLinkItselfAndWhereItLeads() throws {
        let directory = try TemporaryDirectory()
        let elsewhere = try directory.directory("elsewhere/Caches")
        let home = try directory.directory("home")
        try directory.directory("home/Library")
        let caches = home.appending(path: "Library/Caches", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: caches, withDestinationURL: elsewhere)

        let place = LinkedPlace(caches, home: home)

        #expect(place.isTheLink)
        #expect(PathPattern.comparablePath(of: place.link) == PathPattern.comparablePath(of: caches))
        #expect(place.target.map(PathPattern.comparablePath) == PathPattern.comparablePath(of: elsewhere))
    }

    @Test func putsARelativeTargetOnTheFolderThatHoldsTheLink() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("home/elsewhere/Logs")
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.directory("home/Library")
        let logs = home.appending(path: "Library/Logs")
        try FileManager.default.createSymbolicLink(
            atPath: logs.path(percentEncoded: false), withDestinationPath: "../elsewhere/Logs"
        )

        let place = LinkedPlace(logs, home: home)

        let elsewhere = home.appending(path: "elsewhere/Logs")
        #expect(place.target.map(PathPattern.comparablePath) == PathPattern.comparablePath(of: elsewhere))
    }

    @Test func namesTheFolderAboveThatIsTheLink() throws {
        let directory = try TemporaryDirectory()
        let elsewhere = try directory.directory("elsewhere/minikube")
        try directory.directory("elsewhere/minikube/machines")
        let home = try directory.directory("home")
        let minikube = home.appending(path: ".minikube")
        try FileManager.default.createSymbolicLink(at: minikube, withDestinationURL: elsewhere)

        let place = LinkedPlace(home.appending(path: ".minikube/machines", directoryHint: .isDirectory), home: home)

        #expect(!place.isTheLink)
        #expect(PathPattern.comparablePath(of: place.link) == PathPattern.comparablePath(of: minikube))
        #expect(place.target.map(PathPattern.comparablePath) == PathPattern.comparablePath(of: elsewhere))
    }

    /// The disk writes the name past the link with a capital, which reading it would show.
    @Test func asksNothingPastTheLink() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("elsewhere/Machines")
        let home = try directory.directory("home")
        try FileManager.default.createSymbolicLink(
            at: home.appending(path: ".Minikube"), withDestinationURL: directory.url.appending(path: "elsewhere")
        )

        let place = LinkedPlace(home.appending(path: ".minikube/machines"), home: home)

        #expect(place.spelled.pathComponents.suffix(2) == [".Minikube", "machines"])
    }

    @Test func namesTheDiskThatDoesNotAnswerByWhereItIsMounted() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let films = try directory.directory("home/nas/films")
        let nas = home.appending(path: "nas")

        let (behind, itself) = UnansweringDisk.mounted(at: [nas]) {
            (LinkedPlace(films, home: home), LinkedPlace(nas, home: home))
        }

        for place in [behind, itself] {
            #expect(place.isOnASilentDisk)
            #expect(place.target == nil)
            #expect(PathPattern.comparablePath(of: place.link) == PathPattern.comparablePath(of: nas))
        }
        #expect(itself.isTheLink && !behind.isTheLink)
        #expect(!LinkedPlace(nas, home: home).isOnASilentDisk)
    }

    @Test func aLinkOnADiskThatDoesNotAnswerIsNamedWithoutBeingRead() throws {
        let directory = try TemporaryDirectory()
        let link = try directory.directory("nas").appending(path: "var")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: directory.url)
        let place = { LinkedPlace(link, home: directory.url.appending(path: "home")) }

        let silent = UnansweringDisk.mounted(at: [directory.url.appending(path: "nas")], place)
        #expect(silent.isOnASilentDisk && silent.target == nil)
        #expect(place().target != nil)
    }

    @Test func namesWhereALinkLeadsWhenNothingIsThere() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let logs = home.appending(path: "Logs")
        try FileManager.default.createSymbolicLink(
            atPath: logs.path(percentEncoded: false), withDestinationPath: "/Volumes/A Disk Not Connected/Logs"
        )

        let place = LinkedPlace(logs, home: home)

        #expect(place.target?.path(percentEncoded: false) == "/Volumes/A Disk Not Connected/Logs")
    }

    @Test func namesOnlyWhatALinkToALinkSays() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("folder")
        let home = try directory.directory("home")
        let between = directory.url.appending(path: "between")
        try FileManager.default.createSymbolicLink(at: between, withDestinationURL: folder)
        let caches = home.appending(path: "Caches")
        try FileManager.default.createSymbolicLink(at: caches, withDestinationURL: between)

        let place = LinkedPlace(caches, home: home)

        #expect(place.target.map(PathPattern.comparablePath) == PathPattern.comparablePath(of: between))
    }
}
