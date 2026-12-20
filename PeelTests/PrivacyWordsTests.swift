import Foundation
@testable import Peel
import Testing

struct PrivacyWordsTests {
    /// The App Store is asked about every app installed from it, free ones too.
    @Test func thePaneSaysWhichAppsTheAppStoreIsAskedAboutAndWhereUpgradeIs() throws {
        let checks = try #require(PrivacySettingsView.whatPeelSends.first { $0.what.key == "Update checks" })
        #expect(checks.detail.key.contains("the App Store for an app installed from it"))
        #expect(PrivacySettingsView.homebrewGoesOnlineWhenAsked.key.contains("Upgrade (on the Homebrew page or on the page of an app)"))
    }

    @Test func eachThingPeelSendsIsARowUnderItsOwnName() {
        #expect(PrivacySettingsView.whatPeelSends.map(\.what.key) == [
            "Usage data", "Update checks", "Homebrew vulnerability scan", "Report an Issue",
        ])
    }
}
