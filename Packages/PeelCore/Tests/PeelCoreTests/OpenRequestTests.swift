import Foundation
@testable import PeelLink
import Testing

/// What Peel's own notifications and the Finder menu send: `peel://open?path=` and the path of a bundle.
struct OpenRequestTests {
    private func link(for app: URL) throws -> URL {
        try #require(OpenRequest.link(toApplicationAt: app.path(percentEncoded: false)))
    }

    /// A bundle is a folder, and a folder URL's path ends in a slash, which is the form every sender uses.
    @Test func opensABundleHoweverItsPathIsWritten() throws {
        let asAFolder = URL(filePath: "/Users/x/.Trash/Foo.app", directoryHint: .isDirectory)
        let plain = URL(filePath: "/Applications/Foo Bar.app")
        #expect(asAFolder.path(percentEncoded: false).hasSuffix("/"))

        for app in [asAFolder, plain] {
            let opened = try #require(OpenRequest.applicationURL(from: try link(for: app)), "\(app.path(percentEncoded: false)) was refused")
            #expect(opened.pathExtension == "app")
            #expect(opened.lastPathComponent == app.lastPathComponent)
            #expect(OpenRequest.applicationURL(from: app) == app)
        }
    }

    @Test func opensTheAppItsLinkNamesWhateverItsName() throws {
        for name in ["Tom & Jerry.app", "a=b.app", "C++ #1 100%.app", "Ünïcode ?.app", "plus+sign.app"] {
            let app = URL(filePath: "/Applications/\(name)", directoryHint: .isDirectory)
            let opened = try #require(OpenRequest.applicationURL(from: try link(for: app)), "\(name) was refused")
            #expect(opened.path(percentEncoded: false) == app.path(percentEncoded: false))
        }
    }

    @Test func refusesWhatIsNotABundleOrNotALinkOfPeels() throws {
        #expect(OpenRequest.applicationURL(from: try link(for: URL(filePath: "/Users/x/Documents/notes.txt"))) == nil)
        #expect(OpenRequest.applicationURL(from: try link(for: URL(filePath: "/Users/x/Foo.app/Contents"))) == nil)
        #expect(OpenRequest.applicationURL(from: try #require(URL(string: "peel://open?path=relative/Foo.app"))) == nil)
        #expect(OpenRequest.applicationURL(from: try #require(URL(string: "peel://other?path=/Applications/Foo.app"))) == nil)
        #expect(OpenRequest.applicationURL(from: try #require(URL(string: "https://example.com/Foo.app"))) == nil)
        #expect(OpenRequest.applicationURL(from: URL(filePath: "/Users/x/Documents/notes.txt")) == nil)
    }

    /// macOS hands Peel a link whatever the case of its scheme and host, which RFC 3986 says are case insensitive.
    @Test func opensALinkWhateverTheCaseOfItsSchemeAndHost() throws {
        for text in ["PEEL://open?path=/Applications/Foo.app", "Peel://OPEN?path=/Applications/Foo.app"] {
            let link = try #require(URL(string: text))
            let opened = try #require(OpenRequest.applicationURL(from: link), "\(text) was refused")
            #expect(opened.lastPathComponent == "Foo.app")
        }
    }

    @Test func refusesALinkWhosePathHoldsAControlCharacter() throws {
        for name in ["Foo\n.app", "Fo\u{7F}o.app", "Foo\u{0}.app", "Foo\u{85}.app"] {
            let app = URL(filePath: "/Users/x/Downloads/\(name)", directoryHint: .isDirectory)
            #expect(OpenRequest.applicationURL(from: try link(for: app)) == nil, "\(name.debugDescription) was opened")
        }
    }

    @Test func refusesALinkWhosePathIsLongerThanAFilesCanBe() throws {
        let longest = URL(filePath: "/" + String(repeating: "a", count: 1_018) + ".app", directoryHint: .isDirectory)
        let longer = URL(filePath: "/" + String(repeating: "a", count: 2_000) + ".app", directoryHint: .isDirectory)

        #expect(OpenRequest.applicationURL(from: try link(for: longest)) != nil)
        #expect(OpenRequest.applicationURL(from: try link(for: longer)) == nil)
    }

    @Test func theFinderMenuIsForExactlyOneApp() {
        let app = URL(filePath: "/Applications/Foo.app", directoryHint: .isDirectory)
        let other = URL(filePath: "/Applications/Bar.app", directoryHint: .isDirectory)
        let document = URL(filePath: "/Users/x/Documents/notes.txt")

        #expect(OpenRequest.application(amongSelected: [app]) == app)
        #expect(OpenRequest.application(amongSelected: []) == nil)
        #expect(OpenRequest.application(amongSelected: [document]) == nil)
        #expect(OpenRequest.application(amongSelected: [app, other]) == nil)
        #expect(OpenRequest.application(amongSelected: [app, document]) == nil)
    }

    @Test func offersNothingForAnAppOfTheSealedSystem() {
        func offered(_ path: String) -> Bool {
            OpenRequest.application(amongSelected: [URL(filePath: path, directoryHint: .isDirectory)]) != nil
        }

        #expect(!offered("/System/Applications/Calculator.app"))
        #expect(!offered("/System/Library/CoreServices/Finder.app"))
        #expect(offered("/System/Volumes/Data/Applications/Foo.app"))
        // Safari in Applications is a link into the system, and the item goes by where it leads.
        #expect(!offered("/Applications/Safari.app"))
    }

    @Test func offersTheItemForALinkToAnAppOfThePersons() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("Apps/Tide.app")
        let link = directory.url.appending(path: "Tide.app", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app)

        #expect(OpenRequest.application(amongSelected: [link]) == link)
    }

    @Test func theLinkGoesToTheCopyThatHoldsTheExtension() {
        let inside = URL(filePath: "/Applications/Peel.app/Contents/PlugIns/PeelFinder.appex")
        let alone = URL(filePath: "/Users/x/Build/Products/Debug/PeelFinder.appex")

        #expect(OpenRequest.hostApplication(ofExtensionAt: inside) == URL(filePath: "/Applications/Peel.app/"))
        #expect(OpenRequest.hostApplication(ofExtensionAt: alone) == nil)
    }

    @Test func watchesAnotherDiskOnlyInsideItsApplicationsFolder() {
        let volumes = [
            (url: URL(filePath: "/", directoryHint: .isDirectory), isReadOnly: true, isLocal: true),
            (url: URL(filePath: "/Volumes/Work", directoryHint: .isDirectory), isReadOnly: false, isLocal: true),
            (url: URL(filePath: "/Volumes/Example Installer", directoryHint: .isDirectory), isReadOnly: true, isLocal: true),
        ]
        let home = URL(filePath: "/Users/example", directoryHint: .isDirectory)

        #expect(OpenRequest.foldersToWatch(volumes, home: home) == [
            URL(filePath: "/", directoryHint: .isDirectory),
            URL(filePath: "/Volumes/Work/Applications", directoryHint: .isDirectory),
        ])
    }

    @Test func watchesTheHomeFoldersApplicationsOnTheDiskItIsOn() {
        let volumes = [
            (url: URL(filePath: "/", directoryHint: .isDirectory), isReadOnly: true, isLocal: true),
            (url: URL(filePath: "/Volumes/Home", directoryHint: .isDirectory), isReadOnly: false, isLocal: true),
            (url: URL(filePath: "/Volumes/Work", directoryHint: .isDirectory), isReadOnly: false, isLocal: true),
        ]
        let home = URL(filePath: "/Volumes/Home/Users/example", directoryHint: .isDirectory)

        #expect(OpenRequest.foldersToWatch(volumes, home: home) == [
            URL(filePath: "/", directoryHint: .isDirectory),
            URL(filePath: "/Volumes/Home/Applications", directoryHint: .isDirectory),
            URL(filePath: "/Volumes/Home/Users/example/Applications", directoryHint: .isDirectory),
            URL(filePath: "/Volumes/Work/Applications", directoryHint: .isDirectory),
        ])
    }

    @Test func theVolumesNowAreThoseFinderShowsWithTheirFlags() throws {
        let volumes = OpenRequest.volumesNow()

        let startup = try #require(volumes.first { $0.url.path == "/" })
        #expect(startup.isLocal && startup.isReadOnly)
        #expect(!volumes.contains { $0.url.path.hasPrefix("/System/Volumes/") })
        #expect(OpenRequest.foldersToWatchNow().contains(URL(filePath: "/", directoryHint: .isDirectory)))
    }

    /// Nothing moves from a network share, where macOS keeps no Trash unless the home folder is on it.
    @Test func watchesANetworkShareOnlyWhenTheHomeIsOnIt() {
        let volumes = ["Office", "Homes"].map { name in
            (url: URL(filePath: "/Volumes/\(name)", directoryHint: .isDirectory), isReadOnly: false, isLocal: false)
        }
        let home = URL(filePath: "/Volumes/Homes/example", directoryHint: .isDirectory)

        #expect(OpenRequest.foldersToWatch(volumes, home: home) == [
            URL(filePath: "/", directoryHint: .isDirectory),
            URL(filePath: "/Volumes/Homes/Applications", directoryHint: .isDirectory),
            URL(filePath: "/Volumes/Homes/example/Applications", directoryHint: .isDirectory),
        ])
    }
}

