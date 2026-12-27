import Foundation
@testable import PeelCore
import Testing

struct UninstallWarningTests {
    @Test(.launchdHasEveryJob) func onlyAnAppThatGoesWarnsAndOnlyOfWhatHasNoWayBack() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let mullvad = InstalledApp(
            url: try directory.directory("root/Applications/Mullvad VPN.app"),
            bundleIdentifier: "net.mullvad.vpn", name: "Mullvad VPN"
        )
        try directory.file(
            "root/Library/LaunchDaemons/net.mullvad.daemon.plist",
            contents: PropertyListSerialization.data(
                fromPropertyList: ["Label": "net.mullvad.daemon"], format: .xml, options: 0
            )
        )
        func plan(
            _ identifier: String, team: String? = nil, _ change: (inout Uninstallation) -> Void = { _ in }
        ) -> Uninstallation {
            var plan = Uninstallation(
                app: InstalledApp(
                    url: URL(filePath: "/Applications/\(identifier).app"), bundleIdentifier: identifier, name: identifier,
                    teamIdentifier: team
                ),
                appSize: 1, appRequiresPrivileges: false, scan: LeftoverScan(leftovers: [], unreadableLocations: [])
            )
            change(&plan)
            return plan
        }
        let uninstallsItself = try #require(await UninstallsItself.of(mullvad, environment: environment))
        let plain = plan("org.example.plain")
        let warning = [
            plan("org.example.leaves") { $0.leftInTheSystem = LeftInTheSystem.found(["/etc/example"]) { _ in true } },
            plan("org.example.first") {
                $0.commandToRunFirst = CommandToRunFirst(command: "example uninstall", undoes: .chargingLimit)
            },
            plan("org.example.itself") { $0.uninstallsItself = uninstallsItself },
            plan("com.xk72.Charles", team: "9A5PCU4FSD"),
        ]

        #expect(!plain.warns(moving: [plain.app.url]))
        for plan in warning {
            #expect(plan.warns(moving: [plan.app.url]), "\(plan.app.name)")
            #expect(!plan.warns(moving: [URL(filePath: "/Users/me/Library/Caches/a")]), "\(plan.app.name) stays")

            let both = BulkUninstallation(uninstallations: [plain, plan])
            #expect(both.warns(moving: [plan.app.url]) && !both.warns(moving: [plain.app.url]))
        }
    }
}
