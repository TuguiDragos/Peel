import AppKit
import Foundation
@testable import PeelCore
import Synchronization
import Testing
import UniformTypeIdentifiers

struct FolderIconTests {
    private static func picture(of image: NSImage) -> Data? {
        var frame = CGRect(x: 0, y: 0, width: 18, height: 18)
        return image.cgImage(forProposedRect: &frame, context: nil, hints: nil)?.dataProvider?.data as Data?
    }

    private static func isShownAsAnyFolder(_ folder: URL) -> Bool {
        let workspace = NSWorkspace.shared
        let own = picture(of: workspace.icon(forFile: folder.path(percentEncoded: false)))
        return own != nil && own == picture(of: workspace.icon(for: .folder))
    }

    @Test func aFolderWithAnEndingThatMeansNothingLooksLikeAnyFolder() throws {
        let home = try TemporaryDirectory()
        for name in ["com.example.Tide", "org.example.tide.sync", "Tide 2.1"] {
            let folder = try home.directory("Caches/\(name)")
            #expect(IconDrawing.looksLikeAnyFolder(folder), "\(name)")
            #expect(Self.isShownAsAnyFolder(folder), "\(name)")
        }
    }

    @Test func aFolderMacOSShowsOtherwiseKeepsItsOwnIcon() throws {
        let home = try TemporaryDirectory()
        let library = try home.directory("Caches/Tide.photoslibrary")
        let own = try home.directory("Caches/com.example.own")
        let caution = try #require(NSImage(named: NSImage.cautionName))
        try #require(NSWorkspace.shared.setIcon(caution, forFile: own.path(percentEncoded: false)))
        let closed = try home.directory("Caches/com.example.closed")
        try home.setPermissions(0, of: closed)
        defer { try? home.setPermissions(0o700, of: closed) }
        let locked = try home.directory("Caches/com.example.locked").path(percentEncoded: false)
        try #require(chflags(locked, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(locked, 0) }

        for folder in [library, own, closed, URL(filePath: locked, directoryHint: .isDirectory)] {
            #expect(!IconDrawing.looksLikeAnyFolder(folder), "\(folder.lastPathComponent)")
            #expect(!Self.isShownAsAnyFolder(folder), "\(folder.lastPathComponent)")
        }
    }

    @Test func theIconOfAFolderOnAnotherDiskIsAskedOfThatDisk() async throws {
        // Every Mac mounts its data volume here as well, and Finder draws this folder with an icon of its own.
        let users = URL(filePath: "/System/Volumes/Data/Users", directoryHint: .isDirectory)
        let library = URL(filePath: "/System/Volumes/Data/private/var/db", directoryHint: .isDirectory)
        let anyFolder = Self.picture(of: NSWorkspace.shared.icon(for: .folder))
        let asked = Mutex<[String]>([])

        let silent = await SlowRead.$isSilent.withValue({ disk in asked.withLock { $0.append(disk) }; return true }) {
            await AppInspector.icon(elsewhere: users)
        }

        #expect(silent == nil && asked.withLock { $0 } == ["/System/Volumes/Data"])
        #expect(await AppInspector.icon(elsewhere: library).flatMap(Self.picture) == anyFolder)
        #expect(await AppInspector.icon(elsewhere: users).flatMap(Self.picture) != anyFolder)
    }

    @Test func onlyAFolderWithAnEndingIsJudged() throws {
        let home = try TemporaryDirectory()
        // The home folder and Downloads have icons of their own, which their place alone tells.
        #expect(!IconDrawing.looksLikeAnyFolder(try home.directory("Downloads")))
        #expect(!IconDrawing.looksLikeAnyFolder(try home.directory("Tide.app")))
        #expect(!IconDrawing.looksLikeAnyFolder(try home.file("Caches/com.example.tide")))
        #expect(!IconDrawing.looksLikeAnyFolder(home.url.appending(path: "com.example.gone")))
    }
}
