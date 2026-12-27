import Darwin
import Foundation
@testable import PeelCore
import Testing

struct ParentAccessTests {
    private static let ofOtherAccountsInStickyFolders: [URL] = ["/private/tmp", "/private/var/tmp", "/Library/Caches"]
        .flatMap { folder in
            (try? FileManager.default.contentsOfDirectory(
                at: URL(filePath: folder), includingPropertiesForKeys: nil
            )) ?? []
        }
        .filter { url in
            var info = stat()
            return lstat(url.path(percentEncoded: false), &info) == 0 && info.st_uid != getuid() && info.st_flags == 0
        }

    /// `man 7 sticky`: in a sticky folder, an item can be removed only by its owner, the folder's owner, or root.
    @Test(.permissionsHold, .enabled(if: !ofOtherAccountsInStickyFolders.isEmpty))
    func whatAnotherAccountPutInAStickyFolderNeedsAnAdministrator() {
        #expect(Self.ofOtherAccountsInStickyFolders.allSatisfy(FileAccess.requiresPrivilegesToRemove))
    }

    /// The same rule on the disk: the user can remove anything from a sticky folder the user owns.
    @Test func aStickyFolderOfTheUsersOwnNeedsNoAdministrator() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Shared")
        let item = try directory.file("Shared/item.txt")
        #expect(chmod(folder.path(percentEncoded: false), 0o1755) == 0)

        #expect(!ParentAccess(folder).requiresPrivileges(toRemove: item))
    }

    @Test(.permissionsHold) func whatAnAccessRuleKeepsNeedsAnAdministrator() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Caches")
        let ruled = try directory.file("Caches/ruled"), free = try directory.file("Caches/free")
        let ruledFolder = try directory.directory("Caches/folder")
        let inside = try directory.file("Caches/folder/inside")
        let link = folder.appending(path: "link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: ruled)
        for url in [ruled, ruledFolder] { try denyDeletion(true, of: url) }
        defer { for url in [ruled, ruledFolder] { try? denyDeletion(false, of: url) } }

        for url in [ruled, ruledFolder, inside] {
            #expect(FileAccess.requiresPrivilegesToRemove(url), "\(url.lastPathComponent)")
            #expect(ParentAccess(url.deletingLastPathComponent()).whyItStays(url) == .beyondTheHelper)
        }
        #expect(!FileAccess.requiresPrivilegesToRemove(free))
        #expect(!FileAccess.requiresPrivilegesToRemove(link), "a rule on what a link leads to says nothing of the link")
    }

    @Test(.permissionsHold) func aFolderLockedInFinderIsLockedForAnAdministratorToo() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("home/Library/Caches/org.example.locked")
        try directory.file("home/Library/Caches/org.example.locked/cache.db")
        let path = folder.path(percentEncoded: false)
        #expect(chflags(path, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(path, 0) }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let trash = try directory.directory("Trash")
        let service = TrashService(environment: environment) { url in
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }

        #expect(!ParentAccess(folder.deletingLastPathComponent()).requiresPrivileges(toRemove: folder))
        #expect(!FileAccess.requiresPrivilegesToRemove(folder))
        let result = await service.trash([folder], usingHelperFor: [])
        #expect(result.failures.map(\.reason) == [.locked])
        #expect(!folder.isMissing)
        let inside = folder.appending(path: "cache.db")
        #expect(!FileAccess.requiresPrivilegesToRemove(inside))
        #expect(await service.trash([inside], usingHelperFor: []).failures.map(\.reason) == [.folderLocked])
    }
}
