import Foundation
@testable import PeelCore
import Testing

struct OwnDisksTests {
    private static let mounts = MountTable(mounts: [
        .init(place: [], isTheAutomounters: false),
        .init(place: ["Volumes", "Home"], isTheAutomounters: false),
        .init(place: ["Volumes", "NAS"], isTheAutomounters: false),
    ])

    @Test func theyAreTheDisksOfMacOSAndOfTheHome() {
        let disks = OwnDisks(home: "/Volumes/Home/me", mounts: Self.mounts)

        #expect(disks.hold("/Applications"))
        #expect(disks.hold("/Volumes/Home/me/Movies"))
        #expect(disks.hold("/Volumes/NAS copy/Movies"))
        #expect(!disks.hold("/Volumes/NAS/Movies"))
        #expect(!OwnDisks(home: "/Users/me", mounts: Self.mounts).hold("/Volumes/Home/me"))
        #expect(!OwnDisks(home: "/Users/me", mounts: MountTable(mounts: [], isKnown: false)).hold("/Users/me"))
    }

    @Test func aLinkIsFollowedToTheDiskItLeadsTo() throws {
        let directory = try TemporaryDirectory()
        for (link, target) in [("Movies", "/Volumes/NAS/Movies"), ("Films", "Movies/New")] {
            try FileManager.default.createSymbolicLink(
                atPath: directory.url.appending(path: link).path(percentEncoded: false), withDestinationPath: target
            )
        }
        let films = directory.url.appending(path: "Films/Tide.mov").path(percentEncoded: false)
        let disks = OwnDisks(home: "/Users/me", mounts: Self.mounts)

        #expect(disks.end(of: films) == "/Volumes/NAS/Movies/New/Tide.mov")
        #expect(disks.mountPoint(of: films) == "/Volumes/NAS")
        #expect(disks.mountPoint(of: directory.url.path(percentEncoded: false)) == "/")
    }
}
