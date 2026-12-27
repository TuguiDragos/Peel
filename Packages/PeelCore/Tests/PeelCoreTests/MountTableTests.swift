import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

struct MountTableTests {
    @Test func aPlaceOnAShareTheAutomounterHasNotMountedIsOnADiskNotConnected() async throws {
        let mounted = try await Self.mountedNow()
        #expect(MountTable.now().mounts.contains { $0.place.isEmpty })
        let triggers = mounted.filter { $0.type == "autofs" }.map(\.place).filter { place in
            !mounted.contains { $0.place == place && $0.type != "autofs" }
        }
        for trigger in triggers {
            #expect(URL(filePath: trigger + "/org.example.nobody/tool").isOnADiskNotConnected, "\(trigger)")
        }
        #expect(!URL.homeDirectory.appending(path: "org.example.nobody/tool").isOnADiskNotConnected)
    }

    @Test func onlyATriggerWithNothingMountedOnItHidesWhatIsThere() {
        let table = MountTable(mounts: [
            .init(place: [], isTheAutomounters: false),
            .init(place: ["Users", "me", "auto"], isTheAutomounters: true),
            .init(place: ["net"], isTheAutomounters: true),
            .init(place: ["net", "host", "export"], isTheAutomounters: false),
            .init(place: ["Users", "me", "mounted"], isTheAutomounters: true),
            .init(place: ["Users", "me", "mounted"], isTheAutomounters: false),
        ])

        #expect(table.isBehindAnUnmountedTrigger("/Users/me/auto/share/tool"))
        #expect(table.isBehindAnUnmountedTrigger("/net/other/export/tool"))
        #expect(!table.isBehindAnUnmountedTrigger("/net/host/export/tool"))
        #expect(!table.isBehindAnUnmountedTrigger("/Users/me/mounted/tool"))
        #expect(!table.isBehindAnUnmountedTrigger("/Users/me/automatic/tool"))
        #expect(!table.isBehindAnUnmountedTrigger("/Users/me/Documents"))
        #expect(MountTable(mounts: [], isKnown: false).isBehindAnUnmountedTrigger("/Users/me/Documents"))
    }

    @Test func theDiskOfEachItemOfAFolderIsKnownFromOneLook() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.file("home/nas/films/Tide.mov")
        try FileManager.default.createSymbolicLink(
            atPath: home.appending(path: "films").path(percentEncoded: false), withDestinationPath: "nas/films"
        )
        let path = PathPattern.comparablePath(of: home)
        let nas = MountTable.Mount(
            place: PathComponents.of((PathPattern.locatedWithoutOpening(path) ?? path) + "/nas"),
            isTheAutomounters: false, isOnTheNetwork: true
        )

        MountTable.$alsoMounted.withValue([nas]) {
            var held = OwnDisks.Held()
            for _ in 1...2 {
                for name in ["nas", "nas/", "nas/films/Tide.mov", "films", "films/Tide.mov", "gone/../nas/films"] {
                    #expect(held.networkDisk(of: "\(path)/\(name)")?.path == nas.path, "\(name)")
                }
                #expect(held.networkDisk(of: "\(path)/films", followingALinkThere: false) == nil)
                #expect(held.networkDisk(of: "\(path)/nasty") == nil)
                #expect(held.networkDisk(of: path) == nil && held.networkDisk(of: "/") == nil)
            }
        }
    }

    @Test func theDiskMountedLastAtAPlaceIsTheOneThere() {
        let table = MountTable(mounts: [
            .init(place: [], isTheAutomounters: false),
            .init(place: ["Users", "me", "nas"], isTheAutomounters: true),
            .init(place: ["Users", "me", "nas"], isTheAutomounters: false, isOnTheNetwork: true),
        ])

        #expect(table.mount(holding: "/Users/me/nas/films")?.isOnTheNetwork == true)
        #expect(table.mount(holding: "/Users/me/nasty")?.path == "/")
        #expect(table.hasAMount(at: "/Users/me/nas"))
        #expect(!table.hasAMount(at: "/Users/me/nas/films"))
        #expect(MountTable.now().mount(holding: "/")?.isOnTheNetwork == false)
    }

    /// Foundation asks each disk whether it is hidden, and a network disk that stopped answering never says.
    @Test func noSourceAsksFoundationWhichDisksAreNotHidden() throws {
        let asking = try LineLengthTests.swiftFiles().filter { file in
            try String(contentsOf: file, encoding: .utf8).contains("skipHidden" + "Volumes")
        }
        #expect(asking.isEmpty, "Read the kernel's table: \(asking.map(\.lastPathComponent))")
    }

    /// Each file system `mount(8)` lists, by where it is mounted and its type.
    private static func mountedNow() async throws -> [(place: String, type: String)] {
        let output = try await Subprocess.run("/sbin/mount", [], timeout: nil).get()
        return output.text.split(separator: "\n").compactMap { line in
            guard let on = line.range(of: " on "), let open = line.range(of: " (", options: .backwards) else {
                return nil
            }
            let type = line[open.upperBound...].prefix { $0 != "," && $0 != ")" }
            return (String(line[on.upperBound..<open.lowerBound]), String(type))
        }
    }
}
