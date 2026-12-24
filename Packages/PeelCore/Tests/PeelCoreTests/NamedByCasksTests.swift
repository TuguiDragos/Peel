import Foundation
@testable import PeelCore
import Testing

struct NamedByCasksTests {
    private static func tide(leaving patterns: [String], quitting: [String] = []) -> HomebrewPackage {
        HomebrewPackage(
            name: "tide", kind: .cask, appNames: ["Tide.app"], leftoverPatterns: patterns,
            quitIdentifiers: ["net.tidemakers.tide"] + quitting
        )
    }

    private let installed = [
        InstalledApp(
            url: URL(filePath: "/Applications/Tide.app"), bundleIdentifier: "net.tidemakers.tide", name: "Tide"
        ),
    ]

    @Test("What a path ends with names an identifier, whatever the kind of file", arguments: [
        ("~/Library/Preferences/com.former.shoal.plist", "com.former.shoal"),
        ("~/Library/Preferences/com.former.shoal.plist", "com.former.shoal.helper"),
        ("~/Library/Preferences/com.former.Shoal.plist", "com.former.shoal"),
        ("~/Library/Saved Application State/com.former.shoal.savedState", "com.former.shoal"),
        ("~/Library/HTTPStorages/com.former.shoal.binarycookies", "com.former.shoal"),
        ("~/Library/Application Support/com.apple.sharedfilelist/Recent/com.former.shoal.sfl*", "com.former.shoal"),
        ("~/Library/Preferences/ByHost/com.former.shoal.*.plist", "com.former.shoal"),
        ("~/Library/Caches/com.former.shoal*", "com.former.shoal-updater"),
        ("~/Library/Preferences/com.former.shoal*.plist", "com.former.shoal2"),
        ("~/Library/Group Containers/*.com.former.shoal", "S8EX82NJP6.com.former.shoal"),
        ("~/Library/Group Containers/*.group.com.former.shoal", "com.former.shoal"),
        ("~/Library/Application Scripts/S8EX82NJP6.com.former.shoal*", "com.former.shoal.share"),
        ("~/Library/Containers/com.former*", "group.com.former"),
        ("/Library/Application Support/com.former", "com.former.shoal"),
    ])
    func namesWhatThePathsOfItsCaskEndWith(path: String, identifier: String) {
        #expect(NamedByCasks([Self.tide(leaving: [path])], installedApps: installed).names(identifier))
    }

    @Test func namesWhatItsCaskQuits() {
        let named = NamedByCasks([Self.tide(leaving: [], quitting: ["com.former.tide-agent"])], installedApps: installed)
        #expect(named.names("com.former.tide-agent") && !named.names("com.former.shoal"))
    }

    @Test("A longer name, a folder on the way, and a wildcard that names no maker say nothing", arguments: [
        ("~/Library/Preferences/com.former.shoal.plist", "com.former.shoaling"),
        ("~/Library/Caches/com.former.shoal/Updates", "com.former.shoal"),
        ("~/Library/Application Support/Shoal", "com.former.shoal"),
        ("~/Library/Caches/com.*", "com.former.shoal"),
        ("~/Library/Caches/*", "com.former.shoal"),
    ])
    func leavesTheRest(path: String, identifier: String) {
        #expect(!NamedByCasks([Self.tide(leaving: [path])], installedApps: installed).names(identifier))
    }

    @Test func theCaskOfAnAppThatIsNotInstalledNamesNothing() {
        let cask = Self.tide(leaving: ["~/Library/Preferences/com.former.shoal.plist"])
        let reef = InstalledApp(
            url: URL(filePath: "/Applications/Reef.app"), bundleIdentifier: "org.example.reef", name: "Reef"
        )
        #expect(!NamedByCasks([cask], installedApps: [reef]).names("com.former.shoal"))
    }
}
