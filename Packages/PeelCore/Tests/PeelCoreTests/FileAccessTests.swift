import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct FileAccessTests {
    @Test func anItemInAFolderOfOnesOwnNeedsNoAdministrator() throws {
        let directory = try TemporaryDirectory()
        #expect(!FileAccess.requiresPrivilegesToRemove(try directory.file("Folder/file.txt")))
        #expect(!FileAccess.requiresPrivilegesToRemove(try directory.directory("Folder/Inner")))
    }

    @Test(.permissionsHold) func anItemInAFolderThatCannotBeWrittenNeedsAnAdministrator() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("Locked/file.txt")
        try directory.setPermissions(0o555, of: "Locked")
        defer { try? directory.setPermissions(0o755, of: "Locked") }

        #expect(FileAccess.requiresPrivilegesToRemove(file))
    }

    @Test(.permissionsHold) func countsWhatItsPermissionsKeepThisAccountFromReading() async throws {
        let directory = try TemporaryDirectory()
        let closedFolder = try directory.directory("Closed")
        let notSearchable = try directory.directory("NotSearchable")
        let closedFile = try directory.file("closed.txt")
        let open = try directory.directory("Open")
        let openFile = try directory.file("open.txt")
        try directory.setPermissions(0o000, of: "Closed")
        try directory.setPermissions(0o400, of: "NotSearchable")
        try directory.setPermissions(0o000, of: "closed.txt")
        defer {
            try? directory.setPermissions(0o755, of: "Closed")
            try? directory.setPermissions(0o755, of: "NotSearchable")
        }

        #expect(await FileAccess.closedByPermissions(among: [closedFolder, notSearchable, closedFile]) == 3)
        #expect(await FileAccess.closedByPermissions(among: [closedFolder, open, openFile]) == 1)
        #expect(await FileAccess.closedByPermissions(among: [open, directory.url.appending(path: "gone")]) == 0)
    }

    @Test func aFolderWhoseDiskDoesNotAnswerIsNotCountedAsClosed() async throws {
        let disk = DispatchSemaphore(value: 0)
        defer { disk.signal() }
        let answered = Mutex(false)
        let silent = URL(filePath: "/nowhere/Silent")

        let count = await FileAccess.closedByPermissions(among: [silent, URL(filePath: "/nowhere/Closed")], within: 3) {
            guard $0 == silent else { return true }
            _ = disk.wait(timeout: .now() + 3_600)
            answered.withLock { $0 = true }
            return true
        }

        #expect(count == 1)
        #expect(!answered.withLock { $0 }, "the count waited for a disk that does not answer")
    }

    /// macOS answers `EPERM` both for an item its privacy protection keeps from this process, as it keeps another
    /// developer's app from a process without App Management, and for one that is locked. Only the first is a
    /// permission the person can give.
    @Test func tellsAPrivacyRefusalFromALock() throws {
        #expect(FileAccess.isProtectedByPrivacy(accessError: EPERM, isLocked: false))
        #expect(!FileAccess.isProtectedByPrivacy(accessError: EPERM, isLocked: true))
        #expect(!FileAccess.isProtectedByPrivacy(accessError: EACCES, isLocked: false))
        #expect(!FileAccess.isProtectedByPrivacy(accessError: nil, isLocked: false))

        let directory = try TemporaryDirectory()
        let locked = try directory.directory("Locked.app")
        #expect(chflags(locked.path(percentEncoded: false), UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(locked.path(percentEncoded: false), 0) }
        #expect(!FileAccess.isProtectedByPrivacy(locked))
        #expect(!FileAccess.isProtectedByPrivacy(try directory.directory("Plain.app")))
    }

    @Test func aLinkToAFolderIsNoRealFolderHoweverItIsNamed() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Folder")
        let link = directory.url.appending(path: "Link", directoryHint: .notDirectory)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)

        #expect(FileAccess.isARealFolder(folder))
        #expect(FileAccess.isARealFolder(directory.url.appending(path: "Folder", directoryHint: .notDirectory)))
        #expect(!FileAccess.isARealFolder(link))
        #expect(!FileAccess.isARealFolder(directory.url.appending(path: "Link", directoryHint: .isDirectory)))
    }

    @Test func whatMacOSOwnsTheAccountCannotMove() {
        let calculator = URL(filePath: "/System/Applications/Calculator.app")
        // With System Integrity Protection off, the sealed disk answers first that it can only be read.
        let isOnAReadOnlyDisk = ParentAccess(calculator.deletingLastPathComponent()).isOnAReadOnlyDisk
        #expect(FileAccess.requiresPrivilegesToRemove(calculator) || isOnAReadOnlyDisk)
    }
}
