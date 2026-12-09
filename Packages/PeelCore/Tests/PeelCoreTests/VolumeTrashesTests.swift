import Darwin
import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

struct VolumeTrashesTests {
    /// An app thrown away from another disk lands in that disk's own Trash, so that is where the watch looks. An
    /// app on the home's disk lands in the home's Trash, which is watched already.
    @Test func watchesTheTrashOfEachOtherDiskAnAppIsOn() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))
        let app = disk.url.appending(path: "Applications/Example.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let calculator = URL(filePath: "/System/Applications/Calculator.app", directoryHint: .isDirectory)

        let folders = VolumeTrashes.folders(forAppsAt: [app, calculator, app], home: .homeDirectory)

        let top = try #require(PrivilegedPathPolicy.resolvedPath(disk.url.path(percentEncoded: false)))
        let trash = PathPattern.comparablePath(of: URL(filePath: top + "/.Trashes/\(getuid())"))
        #expect(folders.map(PathPattern.comparablePath) == [trash])
    }
}
