import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import Testing

@Suite struct LeftInTheSystemTests {
    private struct Mac: ~Copyable {
        let directory: TemporaryDirectory
        let environment: SearchEnvironment

        init() throws {
            directory = try TemporaryDirectory()
            environment = SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ).knowing(copies: [])
        }

        func left(_ identifier: String, team: String?) -> LeftInTheSystem? {
            let app = InstalledApp(
                url: directory.url.appending(path: "root/Applications/Example.app"),
                bundleIdentifier: identifier,
                name: "Example",
                teamIdentifier: team
            )
            return LeftInTheSystem.of(app, environment: environment)
        }

        func left(cask token: String, kind: HomebrewPackage.Kind = .cask) -> LeftInTheSystem? {
            LeftInTheSystem.of(HomebrewPackage(name: token, kind: kind), environment: environment)
        }
    }

    @Test func namesBatterysRuleForSudoOnlyWhileItIsThere() throws {
        let mac = try Mac()
        #expect(mac.left("co.palokaj.battery", team: "CAWM399GFD") == nil)

        try mac.directory.file("root/private/etc/sudoers.d/battery")
        let found = mac.left("co.palokaj.battery", team: "CAWM399GFD")
        let left = try #require(found)

        #expect(left.paths == ["/etc/sudoers.d/battery"])
        #expect(left.ruleForSudo == "/etc/sudoers.d/battery")
        #expect(left.command == "sudo rm /etc/sudoers.d/battery")
    }

    @Test func removesRancherDesktopsFolderAndItsRuleInOneCommand() throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/sudoers.d/zzzzz-rancher-desktop-lima")
        try mac.directory.directory("root/opt/rancher-desktop/bin")

        let found = mac.left("io.rancherdesktop.app", team: "2Q6FHJR3H3")
        let left = try #require(found)

        #expect(left.paths == ["/etc/sudoers.d/zzzzz-rancher-desktop-lima", "/opt/rancher-desktop"])
        #expect(left.command == "sudo rm -r /etc/sudoers.d/zzzzz-rancher-desktop-lima /opt/rancher-desktop")
    }

    @Test func namesOnlyWhatIsOnThisMac() throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/paths.d/Wireshark")

        let found = mac.left("org.wireshark.Wireshark", team: "7Z6EMTD2C6")
        let left = try #require(found)

        #expect(left.paths == ["/etc/paths.d/Wireshark"])
        #expect(left.ruleForSudo == nil)
        #expect(left.command == "sudo rm /etc/paths.d/Wireshark")
    }

    @Test func namesWhatXQuartzLeavesInOptAndInThePathsOfTheShell() throws {
        let mac = try Mac()
        try mac.directory.directory("root/opt/X11/bin")
        try mac.directory.file("root/private/etc/paths.d/40-XQuartz")
        try mac.directory.file("root/private/etc/manpaths.d/40-XQuartz")

        let found = mac.left("org.xquartz.X11", team: "NA574AWV7E")
        let left = try #require(found)

        #expect(left.paths == ["/opt/X11", "/etc/paths.d/40-XQuartz", "/etc/manpaths.d/40-XQuartz"])
        #expect(left.command == "sudo rm -r /opt/X11 /etc/paths.d/40-XQuartz /etc/manpaths.d/40-XQuartz")
        #expect(mac.left(cask: "xquartz")?.paths == ["/opt/X11"])
        #expect(mac.left(cask: "xquartz")?.command == "sudo rm -r /opt/X11")
    }

    @Test func namesThePathPrivilegesLeavesForItsCommandLineTool() throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/paths.d/PrivilegesCLI")

        #expect(mac.left("corp.sap.privileges", team: "7R5ZEU67FQ")?.command == "sudo rm /etc/paths.d/PrivilegesCLI")
    }

    @Test func namesNothingForAnAppItDoesNotKnow() throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/paths.d/postgresapp")

        #expect(mac.left("com.postgresapp.Postgres2", team: "ZF84SJ5A3G")?.paths == ["/etc/paths.d/postgresapp"])
        #expect(mac.left("org.example.postgres", team: "ZF84SJ5A3G") == nil)
    }

    @Test func anUninstallSaysWhatTheAppLeavesThereAndListsNoneOfItAsARow() async throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/paths.d/postgresapp")
        let bundle = try mac.directory.directory("root/Applications/Postgres.app")
        let app = InstalledApp(
            url: bundle, bundleIdentifier: "com.postgresapp.Postgres2", name: "Postgres", teamIdentifier: "ZF84SJ5A3G"
        )

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: mac.environment)

        let left = plan.leftInTheSystem(moving: [app.url])
        #expect(left?.paths == ["/etc/paths.d/postgresapp"])
        #expect(!plan.scan.leftovers.contains { $0.url.path(percentEncoded: false).contains("/etc/") })
        #expect(UninstallCommand.warnings(
            moving: [app.url], of: app, uninstallsItself: nil,
            leftInTheSystem: left, commandToRunFirst: nil,
            resettingPrivacy: false
        ) == [
            "Postgres leaves /etc/paths.d/postgresapp on this Mac after it goes, which only an administrator can remove. To remove it, run `sudo rm /etc/paths.d/postgresapp`.",
        ])
        let standard = UninstallCommand.warnings(
            moving: [app.url], of: app, uninstallsItself: nil,
            leftInTheSystem: left, commandToRunFirst: nil,
            resettingPrivacy: false, isAdministrator: false
        )
        #expect(standard.last?.hasSuffix(" " + UninstallCommand.administratorRunsIt) == true)
    }

    @Test func peelUninstallSaysWhatARuleForSudoLetsAnyoneDo() throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/sudoers.d/zzzzz-rancher-desktop-lima")
        try mac.directory.directory("root/opt/rancher-desktop/bin")
        let app = InstalledApp(
            url: mac.directory.url.appending(path: "root/Applications/Rancher Desktop.app"),
            bundleIdentifier: "io.rancherdesktop.app",
            name: "Rancher Desktop",
            teamIdentifier: "2Q6FHJR3H3"
        )
        let left = LeftInTheSystem.of(app, environment: mac.environment)

        #expect(UninstallCommand.warnings(
            moving: [app.url], of: app, uninstallsItself: nil,
            leftInTheSystem: left, commandToRunFirst: nil, resettingPrivacy: false
        ) == [
            "Rancher Desktop leaves /etc/sudoers.d/zzzzz-rancher-desktop-lima and /opt/rancher-desktop on this Mac after it goes, which only an administrator can remove. /etc/sudoers.d/zzzzz-rancher-desktop-lima is a rule that lets anyone run the programs it names as an administrator, without a password. To remove them, run `sudo rm -r /etc/sudoers.d/zzzzz-rancher-desktop-lima /opt/rancher-desktop`.",
        ])
        #expect(UninstallCommand.warnings(
            moving: [], of: app, uninstallsItself: nil,
            leftInTheSystem: left, commandToRunFirst: nil, resettingPrivacy: false
        ).isEmpty)
    }

    @Test func namesTheFolderAnyDeskKeepsInEtc() throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/anydesk/service.conf")

        #expect(mac.left("com.philandro.anydesk", team: "KHRWM533LU")?.command == "sudo rm -r /etc/anydesk")
        #expect(mac.left(cask: "anydesk")?.paths == ["/etc/anydesk"])
    }

    @Test func namesNothingForAnAppItsMakerDidNotSign() throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/anydesk/service.conf")

        #expect(mac.left("com.philandro.anydesk", team: "A1B2C3D4E5") == nil)
        #expect(mac.left("com.philandro.anydesk", team: nil) == nil)
    }

    @Test func saysNothingOfItWhileAnotherCopyOfTheAppStays() async throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/anydesk/service.conf")
        func copy(in folder: String) throws -> InstalledApp {
            InstalledApp(
                url: try mac.directory.directory("\(folder)/AnyDesk.app"), bundleIdentifier: "com.philandro.anydesk",
                name: "AnyDesk", teamIdentifier: "KHRWM533LU"
            )
        }
        let installed = try copy(in: "root/Applications"), older = try copy(in: "home/Downloads")

        let plan = await Uninstallation.prepare(
            older, installedApps: [installed, older], environment: mac.environment
        )

        #expect(!plan.warns(moving: [older.url]))
        #expect(plan.leftInTheSystem(moving: [older.url]) == nil)
        #expect(plan.leftInTheSystem(moving: [older.url, installed.url])?.paths == ["/etc/anydesk"])
        #expect(plan.leftInTheSystem(moving: [installed.url]) == nil, "this copy stays")
    }

    @Test func saysBeforeItsCommandThatTheFolderOfAnyDeskHoldsTheIDOfThisMac() throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/anydesk/service.conf")
        try mac.directory.file("root/private/etc/sudoers.d/battery")
        let app = InstalledApp(
            url: mac.directory.url.appending(path: "root/Applications/AnyDesk.app"),
            bundleIdentifier: "com.philandro.anydesk",
            name: "AnyDesk",
            teamIdentifier: "KHRWM533LU"
        )
        let left = try #require(LeftInTheSystem.of(app, environment: mac.environment))

        #expect(left.holdingTheIDOfThisMac == ["/etc/anydesk"])
        #expect(mac.left("co.palokaj.battery", team: "CAWM399GFD")?.holdingTheIDOfThisMac == [])
        #expect(UninstallCommand.warnings(
            moving: [app.url], of: app, uninstallsItself: nil,
            leftInTheSystem: left, commandToRunFirst: nil, resettingPrivacy: false
        ) == [
            "AnyDesk leaves /etc/anydesk on this Mac after it goes, which only an administrator can remove. /etc/anydesk holds the ID and alias AnyDesk gave this Mac, and removing it deletes them for good. To keep them for when you install AnyDesk again, back them up first. To remove it, run `sudo rm -r /etc/anydesk`.",
        ])
    }

    @Test func namesWhatACasksOwnUninstallStepsLeave() throws {
        let mac = try Mac()
        try mac.directory.file("root/private/etc/sudoers.d/battery")
        try mac.directory.file("root/private/etc/sudoers.d/zzzzz-rancher-desktop-lima")

        #expect(mac.left(cask: "battery")?.paths == ["/etc/sudoers.d/battery"])
        #expect(mac.left(cask: "rancher") == nil, "Homebrew's uninstall of Rancher Desktop deletes its rule")
        #expect(mac.left(cask: "battery", kind: .formula) == nil)
    }
}
