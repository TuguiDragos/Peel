import Foundation
@testable import PeelCore
import Testing

struct InstalledNamesTests {
    private static func app(_ name: String, _ identifier: String?, isSystemProtected: Bool = false) -> InstalledApp {
        InstalledApp(
            url: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory),
            bundleIdentifier: identifier, name: name, isSystemProtected: isSystemProtected
        )
    }

    private let names = InstalledNames([
        app("Tide", "net.tidemakers.tide"), app("Reef Browser for Shells", "net.sourceforge.reefbrowser"),
        app("Dune Nightly", "org.example.dune.nightly"), app("Kelp 4", "org.example.kelp4"),
        app("Pier", "org.example.pier.desktop"), app("Arc", "org.example.arc"), app("Cove", "md.cove-notes"),
        app("Notes", "com.apple.Notes", isSystemProtected: true), app("Peel", "com.tuguidragos.Peel"),
    ])

    @Test("The part of an identifier that names an installed app is found", arguments: [
        ("org.example-group.Tide", "Tide"), ("unity.ExampleGames.Tide", "Tide"), ("group.com.former.tide", "Tide"),
        ("S8EX82NJP6.com.former.tide", "Tide"), ("com.former.TideSetup", "Tide"), ("com.electron.tide-ui", "Tide"),
        ("com.reefbrowser.reefbrowser", "Reef Browser for Shells"), ("com.former.Dune", "Dune Nightly"),
        ("com.former.Kelp", "Kelp 4"), ("com.former.arc", "Arc"), ("com.former.cove-notes", "Cove"),
    ])
    func findsTheAppAnIdentifierIsNamedLike(identifier: String, app: String) {
        #expect(names.app(namedLike: identifier) == app)
    }

    @Test("A maker, a platform, a longer word, macOS's own apps, and Peel say nothing", arguments: [
        "org.tidemakers.sonar", "com.former.desktop", "com.former.Tidewatch", "com.former.ArcGIS", "com.former.notes",
        "com.former.app", "org.former.peel", "com.electron.sonar",
    ])
    func whatNamesNoInstalledAppIsLeftAsItWas(identifier: String) {
        #expect(names.app(namedLike: identifier) == nil)
    }
}
