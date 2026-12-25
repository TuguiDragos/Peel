import Foundation
@testable import Peel
import Testing

@MainActor
struct FrontmostAppTests {
    @Test func remembersThatSystemSettingsWasInFront() {
        let frontmost = FrontmostApp(observing: false)

        let shown = Date(timeIntervalSince1970: 1_000)
        frontmost.note("org.example.other")
        frontmost.note("com.apple.systempreferences", at: shown)
        frontmost.note("org.example.other", at: shown.addingTimeInterval(60))

        #expect(frontmost.systemSettingsShows == 1)
        #expect(frontmost.mayHaveTurnedOnFullDiskAccess)
        #expect(frontmost.systemSettingsLastShown == shown)
        #expect(frontmost.bundleIdentifier == "org.example.other")
    }

    @Test func systemSettingsInFrontWhenPeelStartsHasNotComeToTheFrontSince() {
        let frontmost = FrontmostApp(observing: false, frontmost: "com.apple.systempreferences")

        #expect(frontmost.bundleIdentifier == "com.apple.systempreferences")
        #expect(!frontmost.mayHaveTurnedOnFullDiskAccess)
    }

    @Test func systemSettingsOpenedByPeelForSomethingElseSaysNothingOfFullDiskAccess() {
        let frontmost = FrontmostApp(observing: false)
        for place in [SystemSettings.loginItems, .finderExtensions, .page(URL(filePath: "/"))] {
            frontmost.peelOpens(place)
            frontmost.note("com.apple.systempreferences")
            frontmost.note("org.example.peel")
        }
        #expect(frontmost.systemSettingsShows == 3)
        #expect(!frontmost.mayHaveTurnedOnFullDiskAccess)

        frontmost.peelOpens(.fullDiskAccess)
        frontmost.note("com.apple.systempreferences")
        #expect(frontmost.mayHaveTurnedOnFullDiskAccess)
    }

    /// It may never open, and the person may then go there by hand.
    @Test func onlyTheNextAppInFrontIsWhatPeelOpened() {
        let frontmost = FrontmostApp(observing: false)
        frontmost.peelOpens(.loginItems)
        frontmost.note("org.example.other")
        frontmost.note("com.apple.systempreferences")
        #expect(frontmost.mayHaveTurnedOnFullDiskAccess)
    }

    /// A place opened any other way would count as a visit to Full Disk Access.
    @Test func systemSettingsOpensInOnePlaceAlone() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let sources = try #require(FileManager.default.enumerator(
            at: root.appending(path: "Peel"), includingPropertiesForKeys: nil
        )).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" && $0.lastPathComponent != "SystemSettings.swift" }
        let ways = [
            "openSystemSettingsLoginItems", "showExtensionManagementInterface", "PrivilegedHelper.openLoginItemsSettings",
        ]
        let addresses = /\.open\((?:\w+\.)?(?:settingsURL|storageSettingsURL|aboutURL)\b/

        #expect(sources.count > 100)
        for source in sources {
            let text = try String(contentsOf: source, encoding: .utf8)
            let found = ways.filter(text.contains) + text.matches(of: addresses).map { String($0.output) }
            #expect(found.isEmpty, "\(source.lastPathComponent)")
        }
    }
}
