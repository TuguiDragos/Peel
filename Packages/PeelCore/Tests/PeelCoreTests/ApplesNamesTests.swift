import Foundation
@testable import PeelCore
import Testing

struct ApplesNamesTests {
    private static let macOSsOwn = [
        "Preferences/com.apple.dock.plist", "Preferences/com.apple.finder.plist",
        "Preferences/com.apple.symbolichotkeys.plist", "Preferences/com.apple.HIToolbox.plist",
        "Preferences/com.apple.controlcenter.plist", "Preferences/com.apple.systempreferences.plist",
        "Preferences/com.apple.Safari.plist", "Containers/com.apple.Safari/data", "Containers/com.apple.Notes/data",
        "Group Containers/group.com.apple.notes/data", "Group Containers/group.com.apple.calendar/data",
        "Application Support/Apple/data",
    ]
    private static let ownPlaces: Set<String> = [
        "Containers/com.apple.quarry", "Preferences/com.apple.quarry.plist", "Caches/com.apple.quarry",
        "Saved Application State/com.apple.quarry.savedState",
    ]

    private func environment(in directory: borrowing TemporaryDirectory) -> SearchEnvironment {
        SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory),
            userCacheDirectory: directory.url.appending(path: "var/C", directoryHint: .isDirectory),
            userTemporaryDirectory: directory.url.appending(path: "var/T", directoryHint: .isDirectory)
        )
    }

    private func places(_ urls: some Sequence<URL>) -> Set<String> {
        Set(urls.map { $0.deletingLastPathComponent().lastPathComponent + "/" + $0.lastPathComponent })
    }

    @Test func anAppWithApplesIdentifierTakesOnlyItsOwnNamesAndOnlyWhenAppleOrTheAppStoreSignedIt() async throws {
        let directory = try TemporaryDirectory()
        for place in Self.macOSsOwn + [
            "Containers/com.apple.quarry/data", "Preferences/com.apple.quarry.plist", "Caches/com.apple.quarry/data",
            "Saved Application State/com.apple.quarry.savedState/data", "Caches/com.apple.quarry.helper/data",
            "Caches/com.apple/data",
        ] {
            try directory.file("home/Library/\(place)", bytes: 64)
        }
        func quarry(team: String?, appStore: Bool) -> InstalledApp {
            InstalledApp(
                url: URL(filePath: "/Applications/Quarry.app", directoryHint: .isDirectory),
                bundleIdentifier: "com.apple.quarry", name: "Quarry", teamIdentifier: team,
                isFromAppStore: appStore, isSignedByTheAppStore: appStore
            )
        }
        let signatures = [
            (app: quarry(team: "ABCDE12345", appStore: true), isAppleOrTheAppStore: true),
            (app: quarry(team: "59GAB85EFG", appStore: false), isAppleOrTheAppStore: true),
            (app: quarry(team: nil, appStore: false), isAppleOrTheAppStore: false),
        ]

        for (app, isAppleOrTheAppStore) in signatures {
            let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment(in: directory))
            let suggested = plan.suggestedSelection(canUseHelper: false).subtracting([app.url])

            #expect(places(plan.scan.leftovers.map(\.url)) == (isAppleOrTheAppStore ? Self.ownPlaces : []))
            #expect(places(suggested) == (isAppleOrTheAppStore ? Self.ownPlaces : []))

            let gone = RememberedApp(
                bundleIdentifier: "com.apple.quarry", name: "Quarry", teamIdentifier: app.teamIdentifier,
                lastSeen: .now, lastPath: "/Applications/Quarry.app", isSignedByTheAppStore: app.isSignedByTheAppStore
            )
            let orphans = await OrphanScanner(environment: environment(in: directory)) { [] }
                .scan(installedApps: [], remembered: [gone])
            let isFromTheAppStore = app.isSignedByTheAppStore
            #expect(orphans.groups.map(\.identifier) == (isFromTheAppStore ? ["com.apple.quarry"] : []))
            #expect(places(orphans.groups.flatMap(\.items).map(\.url)) == (isFromTheAppStore ? Self.ownPlaces : []))
        }
    }

    @Test func aHelperOrAnAppCalledPreferencesTakesNoFolderOfThatName() async throws {
        let directory = try TemporaryDirectory()
        func plist(_ values: [String: String]) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
        }
        try directory.file(
            "Applications/Host.app/Contents/Info.plist",
            contents: plist(["CFBundleIdentifier": "org.example.host", "CFBundleName": "Host"])
        )
        try directory.file(
            "Applications/Host.app/Contents/Helpers/Preferences.app/Contents/Info.plist",
            contents: plist(["CFBundleIdentifier": "org.example.host.preferences", "CFBundleName": "Preferences"])
        )
        let folders = ["home/Library/Preferences", "root/Library/Preferences", "root/Users/Shared/Library/Preferences"]
        for folder in folders {
            try directory.file("\(folder)/org.example.unrelated.plist", bytes: 64)
        }
        try directory.file("home/Library/Application Support/Other/Preferences/settings.json", bytes: 64)
        let environment = environment(in: directory)
        let bundle = directory.url.appending(path: "Applications/Host.app")
        let host = try #require(AppInspector.inspect(bundle, home: environment.homeDirectory))
        let calledPreferences = InstalledApp(
            url: URL(filePath: "/Applications/Preferences.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.preferences", name: "Preferences"
        )

        #expect(host.embeddedBundleIdentifiers.contains("org.example.host.preferences"))
        for app in [host, calledPreferences] {
            let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)
            let named = plan.scan.leftovers.map(\.url).filter { $0.lastPathComponent == "Preferences" }

            #expect(named.allSatisfy { $0.deletingLastPathComponent().lastPathComponent == "Other" })
            #expect(plan.suggestedSelection(canUseHelper: false).isDisjoint(with: named))
        }
    }
}
