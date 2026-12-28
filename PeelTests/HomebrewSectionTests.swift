import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct HomebrewSectionTests {
    @Test func offersTheUsualPlacesWhileSettingsNamesABrew() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let brew = try StandInBrew()
        defer { brew.goAway() }
        let choice = made.folder.appending(path: "homebrew.json")
        func offersThem(choosing chosen: Data?) throws -> Bool {
            try chosen?.write(to: choice)
            let homebrew = HomebrewChoice.$standIn.withValue(choice) { HomebrewLibrary(defaults: made.defaults) }
            let section = Form { HomebrewSection() }.groupedForm().environment(homebrew)
            return VoiceOverHears(in: section, size: CGSize(width: 600, height: 300)).buttons
                .contains(String(localized: "Use the Usual Places"))
        }

        #expect(try !offersThem(choosing: nil))
        #expect(try offersThem(choosing: JSONEncoder().encode(brew.url.path(percentEncoded: false))))
        #expect(try offersThem(choosing: JSONEncoder().encode("/org.example/bin/brew")), "nothing is there now")
        #expect(try offersThem(choosing: Data("{".utf8)), "which one was chosen cannot be read")
    }
}
