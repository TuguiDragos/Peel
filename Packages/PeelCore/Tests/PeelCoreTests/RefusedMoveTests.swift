import Darwin
import Foundation
@testable import PeelCore
import Testing

struct RefusedMoveTests {
    private func service(
        in directory: borrowing TemporaryDirectory, refusingWith error: (any Error & Sendable)? = nil,
        teamOf: @escaping @Sendable (URL) -> String? = { _ in nil }
    ) throws -> TrashService {
        let trash = try directory.directory("home/.Trash")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let removalGuard = RemovalGuard(environment: environment)
        return TrashService(environment: environment, teamOf: teamOf) { url in
            if let error { throw error }
            return try TrashService.moveToSystemTrash(url, trash: { _ in trash }, refusal: removalGuard.refusal(of:))
        }
    }

    @Test(.permissionsHold) func whatThePermissionsKeepNeedsAnAdministrator() async throws {
        let directory = try TemporaryDirectory()
        let service = try service(in: directory)
        let inAClosedFolder = try directory.file("home/Library/Caches/org.example.closed/kept")
        let closedItself = try directory.directory("home/Library/Caches/org.example.folder")
        let keptByARule = try directory.file("home/Library/Caches/org.example.ruled")
        try directory.setPermissions(0o555, of: "home/Library/Caches/org.example.closed")
        try directory.setPermissions(0o555, of: closedItself)
        try denyDeletion(true, of: keptByARule)
        defer {
            try? directory.setPermissions(0o755, of: "home/Library/Caches/org.example.closed")
            try? directory.setPermissions(0o755, of: closedItself)
            try? denyDeletion(false, of: keptByARule)
        }

        let result = await FullDiskAccess.$listing.withValue(FullDiskAccess.keeping([], closedWith: .missing)) {
            await service.trash([inAClosedFolder, closedItself, keptByARule])
        }

        #expect(result.failures.map(\.url) == [inAClosedFolder, closedItself, keptByARule])
        #expect(result.failures.allSatisfy { $0.reason == .needsAnAdministrator }, "\(result.failures.map(\.reason))")
    }

    /// `FileManager` moves the first item a disk's Trash ever takes, and its error names no cause.
    @Test(.permissionsHold) func aRefusalThatNamesNoCauseIsAskedOfTheDisk() async throws {
        let directory = try TemporaryDirectory()
        let service = try service(in: directory, refusingWith: CocoaError(.fileWriteNoPermission))
        let kept = try directory.file("home/Library/Caches/org.example.closed/kept")
        try directory.setPermissions(0o555, of: "home/Library/Caches/org.example.closed")
        defer { try? directory.setPermissions(0o755, of: "home/Library/Caches/org.example.closed") }

        #expect(await service.trash([kept]).failures.map(\.reason) == [.needsAnAdministrator])
    }

    /// An append only file answers with `EPERM`, as what macOS guards for privacy does, which no test can bring about.
    @Test(arguments: [AccessState.granted, .missing, .unknown])
    func aRefusalNothingExplainsNamesAPermissionOnlyWhileOneMayBeMissing(access: AccessState) async throws {
        let directory = try TemporaryDirectory()
        let service = try service(in: directory)
        let kept = try directory.file("home/Library/Caches/org.example.kept")
        let path = kept.path(percentEncoded: false)
        #expect(chflags(path, UInt32(UF_APPEND)) == 0)
        defer { chflags(path, 0) }

        let result = await FullDiskAccess.$listing.withValue(FullDiskAccess.keeping([], closedWith: access)) {
            await service.trash([kept])
        }

        #expect(result.failures.map(\.reason) == [access == .granted ? .notPermitted : .needsAPermission])
        #expect(!result.failures.contains(where: AppManagement.refused))
    }

    @Test func anotherTeamsAppNeedsAPermissionWithFullDiskAccessOnToo() async throws {
        let directory = try TemporaryDirectory()
        let service = try service(in: directory) { _ in "OTHERTEAM1" }
        let app = try directory.directory("home/Applications/Example.app")
        let path = app.path(percentEncoded: false)
        #expect(chflags(path, UInt32(UF_APPEND)) == 0)
        defer { chflags(path, 0) }

        let result = await FullDiskAccess.$listing.withValue(FullDiskAccess.keeping([], closedWith: .granted)) {
            await service.trash([app])
        }

        #expect(result.failures.map(\.reason) == [.needsAPermission])
        await AppManagement.$stopsAMove.withValue(true) {
            #expect(result.failures.allSatisfy(AppManagement.refused))
            #expect(await AppManagement.state(after: result, appBundles: [app]) == .missing)
        }
    }

    /// Turning App Management on changes nothing for these, so neither Home nor the alert asks for it.
    @Test(.permissionsHold) func aLockedAppOrOneInAClosedFolderSaysNothingOfAppManagement() async throws {
        let directory = try TemporaryDirectory()
        let service = try service(in: directory) { _ in "OTHERTEAM1" }
        let locked = try directory.directory("home/Applications/Locked.app")
        let closed = try directory.directory("home/Closed/Example.app")
        let path = locked.path(percentEncoded: false)
        #expect(chflags(path, UInt32(UF_IMMUTABLE)) == 0)
        try directory.setPermissions(0o555, of: "home/Closed")
        defer {
            chflags(path, 0)
            try? directory.setPermissions(0o755, of: "home/Closed")
        }

        let result = await service.trash([locked, closed])

        #expect(result.failures.map(\.reason) == [.locked, .needsAnAdministrator])
        await AppManagement.$stopsAMove.withValue(true) {
            #expect(!result.failures.contains(where: AppManagement.refused))
            #expect(await AppManagement.state(after: result, appBundles: [locked, closed]) == nil)
        }
    }
}
