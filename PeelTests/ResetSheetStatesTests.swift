@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct ResetSheetStatesTests {
    private static let nothing = "Peel found no settings on this Mac that are certainly Tide’s own."
    private static let container = URL(
        filePath: "/Users/me/Library/Containers/org.example.tide", directoryHint: .isDirectory
    )
    private static let settings = AppReset.Item(
        url: URL(filePath: "/Users/me/Library/Preferences/org.example.tide.plist"), kind: .preferences,
        group: .settings, size: 4096
    )
    private static let leftWhole = AppReset.LeftWhole(url: container, size: 90_000_000, why: .holdsMessageHistory)

    /// An app of Apple's has no permissions to reset, so its sheet can have nothing at all.
    private func words(
        ofAppleS isApples: Bool = false, items: [AppReset.Item] = [], leftWhole: [AppReset.LeftWhole] = [],
        staysClosed: Bool = false
    ) async throws -> String {
        let pages = try await MadeUpPages()
        defer { pages.forget() }
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Tide.app", directoryHint: .isDirectory),
            bundleIdentifier: isApples ? "com.apple.tide" : "org.example.tide", name: "Tide"
        )
        let plan = ResetPlan(app: app, announcing: { _ in }, preparing: { app, _, _ in
            AppReset(
                app: app, items: items, keepsAppData: false, needsFullDiskAccess: false,
                staysClosedWithFullDiskAccess: staysClosed, leftWhole: leftWhole
            )
        })
        #expect(!plan.foundNothing, "it has not looked yet")
        await plan.refresh(installedApps: [])
        let sheet = pages.inPeel(ResetSheet(plan: plan, changedFiles: .constant(false)))
        let size = CGSize(width: 560, height: 520)
        let rows = try await VoiceOverHears(inTheRowsOf: sheet, size: size)
        let around = VoiceOverHears(in: sheet, size: size)
        return (rows.inOrder + rows.hints + around.inOrder).joined(separator: "\n")
    }

    @Test func saysThatItFoundNothingAboveThePermissions() async throws {
        let words = try await words()
        #expect(words.contains(Self.nothing))
        #expect(words.contains("Also reset privacy permissions"))
        #expect(try await self.words(ofAppleS: true).contains("Nothing to Reset"))
        #expect(try await !self.words(items: [Self.settings]).contains(Self.nothing))
    }

    @Test func saysNothingOfWhatItCouldNotLookInto() async throws {
        for isApples in [false, true] {
            let words = try await words(ofAppleS: isApples, staysClosed: true)
            #expect(words.contains("Peel did not read some places"))
            #expect(!words.contains(Self.nothing) && !words.contains("Nothing to Reset"))
        }
    }

    @Test func listsAContainerItLeavesWholeWithWhy() async throws {
        let words = try await words(leftWhole: [Self.leftWhole])
        #expect(words.contains("What the App Keeps for You"))
        #expect(words.contains(Self.container.lastPathComponent))
        #expect(words.contains("it holds message history that may exist only on this Mac"))
        #expect(!words.contains(Self.nothing))
    }
}
