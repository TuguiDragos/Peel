import Foundation
@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct DuplicateLibraryTests {
    @Test func keepsItsFoldersInTheDefaultsItIsGiven() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let folder = URL(filePath: "/Users/me/Pictures", directoryHint: .isDirectory)

        DuplicateLibrary(defaults: made.defaults).folders = [folder]

        #expect(made.defaults.stringArray(forKey: "duplicateFolders") == ["/Users/me/Pictures/"])
        #expect(DuplicateLibrary(defaults: made.defaults).folders == [folder])
    }

    @Test func keepsTheFoldersWhoseCopiesStayOnlyWhileTheyAreScanned() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let pictures = URL(filePath: "/Users/me/Pictures", directoryHint: .isDirectory)
        let music = URL(filePath: "/Users/me/Music", directoryHint: .isDirectory)
        let library = DuplicateLibrary(defaults: made.defaults)
        library.folders = [pictures, music]

        library.keepCopies(true, in: music)

        #expect(library.scanOptions.keptFolders == [music])
        #expect(DuplicateLibrary(defaults: made.defaults).keptFolders == [music])
        library.folders = [pictures]
        #expect(library.keptFolders.isEmpty)
        #expect(DuplicateLibrary(defaults: made.defaults).keptFolders.isEmpty)
    }

    @Test(.untilItIsAHang) func aFolderKeptAfterAScanLosesItsSelectedCopies() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let folders = ["Documents", "Pictures"].map { URL(filePath: "/Users/me/\($0)", directoryHint: .isDirectory) }
        let copies = folders.map { folder in
            DuplicateFile(
                url: folder.appending(path: "a.jpg"), size: 200_000, reclaimableSize: 200_000, allocatedSize: 200_000,
                identity: FileIdentity(stat())
            )
        }
        let nowhere = URL(filePath: "/nowhere")
        let exclusions = ExclusionsStore(store: ExclusionStore(url: nowhere.appending(path: "exclusions.json")))
        let apps = AppLibrary(
            defaults: made.defaults, releaseNotesStore: ReleaseNotesStore(url: nowhere.appending(path: "notes.json")),
            appFolders: AppFolders(url: nowhere.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: nowhere.appending(path: "apps.json"))
        )
        let library = DuplicateLibrary(defaults: made.defaults, exclusions: exclusions) { _, _, _ in
            DuplicateScan(groups: [DuplicateGroup(id: "a", files: copies)], unreadableLocations: [])
        }
        library.folders = folders
        library.startScan()
        try await until("the scan ends") { library.scan != nil && !library.isScanning }
        #expect(library.selectedURLs == [copies[1].url])
        let part = try #require(library.carriedParts.first)

        library.keepCopies(true, in: folders[1])
        let moved = try #require(await library.move(part, apps: apps))

        #expect(moved.trashed.isEmpty && moved.failures.isEmpty, "the copy just kept was asked to go")
        #expect(library.selectedURLs == [copies[0].url])
        #expect(library.scan?.groups.first?.files.last?.heldBack == .inAFolderYouKeep)

        library.keepCopies(false, in: folders[1])
        try await until("the list follows") { library.selectedURLs == [copies[1].url] }
    }

    @Test(.untilItIsAHang) func aScanTheExclusionsHeldBackRunsOnceTheyCanBeRead() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let file = made.folder.appending(path: "exclusions.json")
        try Data("{".utf8).write(to: file)
        let exclusions = ExclusionsStore(store: ExclusionStore(url: file))
        await exclusions.load()
        let library = DuplicateLibrary(defaults: made.defaults, exclusions: exclusions) { _, exclusions, _ in
            DuplicateScan(groups: [], unreadableLocations: [], exclusionsNotKnown: !exclusions.isKnown)
        }
        library.folders = [URL(filePath: "/Users/me/Documents", directoryHint: .isDirectory)]
        library.startScan()
        try await until("the scan ends") { library.scan != nil && !library.isScanning }
        #expect(library.scan?.exclusionsNotKnown == true)

        await exclusions.startOver()
        await library.leaveOut(exclusions.exclusions)

        try await until("the scan asked for runs") { library.scan?.exclusionsNotKnown == false }
    }

    @Test func aFolderKeepsItsNameWhileItsDiskDoesNotAnswer() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let folder = URL(filePath: "/Library/Sounds", directoryHint: .isDirectory)
        let library = DuplicateLibrary(defaults: made.defaults)
        library.folders = [folder]

        await library.lookAtFolders()
        let name = try #require(library.names[folder])
        #expect(library.reasons[folder] == .outsideTheHome)
        await SlowRead.$isSilent.withValue({ _ in true }) { await library.look(at: folder) }

        #expect(library.names[folder] == name)
        #expect(library.reasons[folder] == .unreachable(.didNotAnswer))
    }
}
