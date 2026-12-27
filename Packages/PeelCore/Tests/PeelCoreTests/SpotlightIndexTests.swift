import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct SpotlightIndexTests {
    @Test func readsWhatMdutilPrints() {
        #expect(SpotlightIndex.state(mdutil: "/:\n\tIndexing enabled. \n") == .indexing)
        #expect(SpotlightIndex.state(mdutil: "/System/Volumes/Data:\n\tIndex is read-only.\n") == .readOnly)
        #expect(SpotlightIndex.state(mdutil: "/Volumes/Backup:\n\tIndexing disabled.\n") == .notIndexing)
        #expect(SpotlightIndex.state(mdutil: "/Volumes/Backup:\n\tIndexing and searching disabled.\n") == .notIndexing)
        let neverIndexed = "/Volumes/Backup:\n\tIndexing and searching disabled because of \".metadata_never_index\" "
            + "file at root of volume.\n"
        #expect(SpotlightIndex.state(mdutil: neverIndexed) == .notIndexing)
        #expect(SpotlightIndex.state(mdutil: "/Volumes/Backup:\n\tNo index.\n") == .notIndexing)
        #expect(SpotlightIndex.state(mdutil: "/:\n\tSpotlight server is disabled.\n") == .notIndexing)
        #expect(SpotlightIndex.state(mdutil: "/Users/someone:\n\tError: unknown indexing state.\n") == nil)
        #expect(SpotlightIndex.state(mdutil: "Error: invalid path `/nowhere'.\n") == nil)
    }

    @Test func asksMdutilAboutAVolumeAndNothingElse() async throws {
        let directory = try TemporaryDirectory()

        #expect(await SpotlightIndex.state(URL(filePath: "/System/Volumes/Data")) != nil)
        #expect(await SpotlightIndex.state(directory.url) == nil)
    }

    @Test func searchesTypedOneAfterAnotherAskMdutilOnce() async throws {
        let directory = try TemporaryDirectory()
        let other = directory.url.appending(path: "Other")
        let asked = Mutex<[URL]>([])

        await SpotlightIndex.$mdutilStandIn.withValue({ volume in
            asked.withLock { $0.append(volume) }
            return volume == other ? nil : .readOnly
        }) {
            for _ in 1...3 {
                #expect(await SpotlightIndex.recentState(directory.url) == .readOnly)
                #expect(await SpotlightIndex.recentState(other) == nil)
            }
        }

        #expect(asked.withLock { $0 } == [directory.url, other])
    }

    @Test func aDiskImageMountedReadOnlyIsNotSearched() async throws {
        let directory = try TemporaryDirectory()
        let place = directory.url.appending(path: "Installer", directoryHint: .isDirectory)
        let disk = try await ScratchVolume(fileSystem: "HFS+", mountedAt: place)
        func isSearched() throws -> Bool {
            let path = try #require(PathPattern.locatedWithoutOpening(PathPattern.comparablePath(of: place)))
            var mounted = try #require(MountTable.now().mounts.last { $0.path == path })
            // A test keeps its disks out of Finder.
            mounted.isHidden = false
            return SpotlightIndex.isSearched(mounted)
        }
        #expect(try isSearched())

        try await disk.remount(at: place, readOnly: true)

        #expect(try !isSearched())
        withExtendedLifetime(disk) {}
    }

    @Test func aSearchReadsTheLocalDisksOfTheKernelsTable() throws {
        let directory = try TemporaryDirectory()
        func disk(_ name: String, onTheNetwork: Bool = false, hidden: Bool = false, triggers: Bool = false) throws
            -> MountTable.Mount {
            MountTable.Mount(
                place: PathComponents.of(try directory.directory(name).path(percentEncoded: false)),
                isTheAutomounters: triggers, isOnTheNetwork: onTheNetwork, isHidden: hidden
            )
        }
        let mounts = try [
            disk("Local"), disk("Share", onTheNetwork: true), disk("Preboot", hidden: true), disk("Net", triggers: true),
        ]

        let disks = MountTable.$alsoMounted.withValue(mounts) {
            SpotlightIndex.disks(in: .computer, home: directory.url)
        }

        #expect(disks.map(\.volume.path).filter { $0.hasPrefix(directory.url.path) } == [mounts[0].path])
    }

    @Test func theStartupDiskIsAskedThroughTheVolumeThatHoldsThePersonsFiles() throws {
        let directory = try TemporaryDirectory()

        let home = SpotlightIndex.disks(in: .home, home: directory.url)
        let everywhere = SpotlightIndex.disks(in: .computer, home: directory.url)

        #expect(home.map(\.volume.path) == ["/System/Volumes/Data"])
        #expect(everywhere.first?.volume.path == "/System/Volumes/Data")
        #expect(Set(everywhere.map(\.volume)).count == everywhere.count)
    }
}
