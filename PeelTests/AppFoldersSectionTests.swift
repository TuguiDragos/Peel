import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct AppFoldersSectionTests {
    @Test func aListWhoseFoldersAreAllLeftOutIsNotSaidToBeEmpty() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        func heard(listing folders: [String]) throws -> [String] {
            let list = AppFolders(url: made.folder.appending(path: "app-folders.json"))
            try JSONEncoder().encode(folders).write(to: list.url)
            let library = AppLibrary(
                defaults: made.defaults,
                releaseNotesStore: ReleaseNotesStore(url: made.folder.appending(path: "release-notes.json")),
                appFolders: list, appMemory: AppMemory(url: made.folder.appending(path: "apps.json"))
            )
            let section = Form { AppFoldersSection() }.groupedForm().environment(library)
            return VoiceOverHears(in: section, size: CGSize(width: 600, height: 600)).values
        }
        let empty = String(localized: "No folder is on this list yet.")
        let leftOut = String(localized: "Peel no longer looks in this folder, so the apps in it are not listed.")

        let none = try heard(listing: [])
        let one = try heard(listing: ["/Library/Application Support"])

        #expect(none.contains(empty) && !none.contains(leftOut))
        #expect(!one.contains(empty) && one.contains(leftOut))
    }
}
