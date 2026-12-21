import Foundation
@testable import Peel
import Testing

struct PrivacyWordsTests {
    /// The App Store is asked about every app installed from it, free ones too.
    @Test func thePaneSaysWhichAppsTheAppStoreIsAskedAboutAndWhenHomebrewGoesOnline() throws {
        let checks = try #require(PrivacySettingsView.whatPeelSends.first { $0.what.key == "Update checks" })
        #expect(checks.detail.key.contains("the App Store for an app installed from it"))
        #expect(PrivacySettingsView.homebrewGoesOnlineWhenAsked.key.contains("Homebrew then goes online only when you ask it to: Repair Taps, the vulnerability scan, and Update Homebrew when Homebrew has to update before Peel can read it"))
    }

    @Test func eachThingPeelSendsIsARowUnderItsOwnName() {
        #expect(PrivacySettingsView.whatPeelSends.map(\.what.key) == [
            "Usage data", "Update checks", "Homebrew vulnerability scan", "Report an Issue",
        ])
    }
}
