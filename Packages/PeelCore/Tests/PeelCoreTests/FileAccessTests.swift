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

    /// Without Full Disk Access, macOS keeps such a folder from a program that runs as root too.
    @Test(.permissionsHold) func whatMacOSKeepsClosedNeedsAPermissionAndNoAdministrator() throws {
        let directory = try TemporaryDirectory()
        let closed = try directory.directory("Closed"), inside = try directory.directory("Closed/Cache")
        try directory.setPermissions(0o555, of: "Closed")
        defer { try? directory.setPermissions(0o755, of: "Closed") }
        func whyItStays(_ item: URL) -> HoldBack? {
            ParentAccess(item.deletingLastPathComponent()).whyItStays(item)
        }

        #expect(FileAccess.requiresPrivilegesToRemove(closed) && FileAccess.requiresPrivilegesToRemove(inside))
        #expect(whyItStays(closed) == .beyondTheHelper && whyItStays(inside) == .beyondTheHelper)
        FullDiskAccess.$listing.withValue(FullDiskAccess.keeping([closed], closedWith: .missing)) {
            #expect(!FileAccess.requiresPrivilegesToRemove(closed) && !FileAccess.requiresPrivilegesToRemove(inside))
            #expect(whyItStays(closed) == .couldNotLookInside && whyItStays(inside) == .couldNotLookInside)
        }
    }

    /// App Management answers `access(2)` with `EPERM` for another developer's app, which no test can bring about.
    @Test(.permissionsHold, arguments: [true, false])
    func anAppThatAppManagementLetsMoveNeedsAnAdministratorOnlyByItsPermissions(isStopped: Bool) throws {
        let directory = try TemporaryDirectory()
        try directory.file("Editor.app/Contents/Info.plist")
        let app = directory.url.appending(path: "Editor.app"), folder = try directory.directory("Editor")
        func need(_ url: URL) -> ParentAccess.Need {
            ParentAccess.need(ofAFolder: url, refusedWriting: EPERM, appManagementStopsAMove: isStopped)
        }

        #expect(need(app) == (isStopped ? .anAdministrator : .nothing))
        #expect(need(folder) == .anAdministrator)
        try directory.setPermissions(0o555, of: app)
        defer { try? directory.setPermissions(0o755, of: app) }
        #expect(need(app) == .anAdministrator)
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

        let gone = directory.url.appending(path: "gone")
        #expect(await FileAccess.closed(among: [closedFolder, notSearchable, closedFile]) == .init(byPermissions: 3))
        #expect(await FileAccess.closed(among: [closedFolder, open, openFile]) == .init(byPermissions: 1))
        #expect(await FileAccess.closed(among: [open, gone]) == .init())
        let keptPrivate = FullDiskAccess.keeping([open], closedWith: .granted)
        let closed = await FullDiskAccess.$listing.withValue(keptPrivate) {
            await FileAccess.closed(among: [closedFolder, open, openFile])
        }
        #expect(closed == .init(byPermissions: 1, byPrivacy: 1))
    }

    @Test func saysFullDiskAccessMayOpenWhatPrivacyClosesOnlyWhileItMayBeMissing() async throws {
        let directory = try TemporaryDirectory()
        let kept = try directory.directory("Kept")
        let open = try directory.directory("Open")
        func mayOpen(_ folder: URL, with access: AccessState) async -> Bool {
            await FullDiskAccess.$listing.withValue(FullDiskAccess.keeping([kept], closedWith: access)) {
                await FileAccess.closed(among: [folder]).mayOpenWithFullDiskAccess
            }
        }

        #expect(await !mayOpen(kept, with: .granted))
        #expect(await mayOpen(kept, with: .missing))
        #expect(await mayOpen(kept, with: .unknown))
        #expect(await !mayOpen(open, with: .missing))
    }

    @Test func aFolderWhoseDiskDoesNotAnswerIsNotCountedAsClosed() async throws {
        let disk = DispatchSemaphore(value: 0)
        defer { disk.signal() }
        let answered = Mutex(false)
        let silent = URL(filePath: "/nowhere/Silent")

        let closed = await FileAccess.closed(among: [silent, URL(filePath: "/nowhere/Closed")], within: 3) {
            guard $0 == silent else { return .permissions }
            _ = disk.wait(timeout: .now() + 3_600)
            answered.withLock { $0 = true }
            return .permissions
        }

        #expect(closed == .init(byPermissions: 1))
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

    /// macOS refuses what it guards itself with `EPERM`, as it does what privacy closes.
    @Test(.permissionsHold) func whatMacOSGuardsIsNotSaidToNeedAnAdministrator() {
        let (library, apple) = (URL(filePath: "/Library"), URL(filePath: "/Library/Apple"))
        // With System Integrity Protection off, only the permissions close it.
        let isGuarded = access("/Library/Apple", W_OK) != 0 && errno == EPERM

        let guarded = ParentAccess(apple).whyItStays(apple.appending(path: "usr"))
        #expect(guarded == (isGuarded ? nil : .beyondTheHelper))
        #expect(ParentAccess(library).whyItStays(library.appending(path: "Caches")) == .beyondTheHelper)
    }

    /// macOS keeps no Trash on a network disk, unless the home folder and its `.Trash` are on it.
    @Test func nothingLeavesANetworkDiskButTheOneThatHoldsTheHome() throws {
        let directory = try TemporaryDirectory()
        let nas = try directory.directory("nas"), film = try directory.file("nas/film.mov")
        let home = URL.homeDirectory

        let (there, atHome) = UnansweringDisk.mounted(at: [nas, home], while: { false }) {
            (FileAccess.whyNobodyCanMove(film), FileAccess.whyNobodyCanMove(home.appending(path: "org.example.film")))
        }

        #expect(there == .onADiskWithoutATrash && atHome == nil)
        #expect(there?.cannotBeMoved == true && there?.cannotLeaveItsFolder == true)
        #expect(FileAccess.whyNobodyCanMove(film) == nil)
    }

    @Test func asksNothingAgainAboutWhatAScanGaveUpOn() async {
        let silent = URL(filePath: "/Volumes/org.example.Silent"), other = URL(filePath: "/Library")

        await SlowRead.$isSilent.withValue({ $0 == "/Volumes/org.example.Silent" }) {
            #expect(FileAccess.answering([silent, other]) == [other])
            let closed = await FileAccess.closed(among: [silent, other], within: 60) { _ in .permissions }
            #expect(closed == .init(byPermissions: 1))
        }
        await UnansweringDisk.mounted(at: [silent]) {
            let closed = await FileAccess.closed(among: [silent, other], within: 60) { _ in .permissions }
            #expect(closed == .init(byPermissions: 1, onASilentDisk: [silent]))
        }
    }
}
