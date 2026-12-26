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

        library.keptFolders = [music]

        #expect(library.scanOptions.keptFolders == [music])
        #expect(DuplicateLibrary(defaults: made.defaults).keptFolders == [music])
        library.folders = [pictures]
        #expect(library.keptFolders.isEmpty)
        #expect(DuplicateLibrary(defaults: made.defaults).keptFolders.isEmpty)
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
