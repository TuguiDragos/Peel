import Foundation
@testable import PeelCore
import Testing

struct FileSizeOnOtherDisksTests {
    /// FAT32 answers each file's allocated size with zero in a folder walk's prefetched values, while `stat` gives its
    /// blocks, so a stick's folders read as empty.
    @Test func aFolderOnAFAT32DiskWeighsWhatItsFilesTake() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "MS-DOS FAT32", mountedAt: directory.url.appending(path: "Stick"))
        let folder = disk.url.appending(path: "project/node_modules", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 200_000).write(to: folder.appending(path: "index.js"))
        try Data().write(to: folder.appending(path: "empty.js"))

        let contents = try #require(await FileSize.contents(of: folder))

        #expect(contents.size >= 200_000)
        #expect(contents.taken >= 200_000)
    }
}
