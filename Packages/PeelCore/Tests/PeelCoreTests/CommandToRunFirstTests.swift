import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import Testing

@Suite struct CommandToRunFirstTests {
    @Test func namesBatterysUninstallOnlyWhileItsToolIsThere() throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let battery = InstalledApp(
            url: directory.url.appending(path: "root/Applications/battery.app"),
            bundleIdentifier: "co.palokaj.battery",
            name: "battery",
            teamIdentifier: "CAWM399GFD"
        )
        #expect(CommandToRunFirst.of(battery, environment: environment) == nil)

        try directory.file("root/usr/local/bin/battery")

        #expect(
            CommandToRunFirst.of(battery, environment: environment)
                == CommandToRunFirst(command: "battery uninstall", undoes: .chargingLimit)
        )
        #expect(
            CommandToRunFirst.of(HomebrewPackage(name: "battery", kind: .cask), apps: [], environment: environment)?
                .command == "battery uninstall"
        )
        let formula = HomebrewPackage(name: "battery", kind: .formula)
        #expect(CommandToRunFirst.of(formula, apps: [], environment: environment) == nil)
        let other = InstalledApp(
            url: directory.url.appending(path: "root/Applications/Example.app"),
            bundleIdentifier: "co.palokaj.battery",
            name: "Example",
            teamIdentifier: "A1B2C3D4E5"
        )
        #expect(CommandToRunFirst.of(other, environment: environment) == nil, "its maker did not sign it")
    }

    @Test func namesThePackageOnlyInsideAnAppItsMakerSignedWhoseSealHolds() throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let app = try directory.directory("root/Applications/Wireshark.app")
        try directory.file("root/Applications/Wireshark.app/Contents/Resources/Extras/Uninstall ChmodBPF.pkg")
        try directory.file("root/Library/LaunchDaemons/org.wireshark.ChmodBPF.plist")
        func command(team: String?, isSealIntact: Bool?) -> CommandToRunFirst? {
            let wireshark = InstalledApp(
                url: app, bundleIdentifier: "org.wireshark.Wireshark", name: "Wireshark", teamIdentifier: team,
                isSealIntact: isSealIntact
            )
            return CommandToRunFirst.of(wireshark, environment: environment)
        }

        #expect(command(team: "7Z6EMTD2C6", isSealIntact: true) != nil)
        #expect(command(team: "A1B2C3D4E5", isSealIntact: true) == nil)
        #expect(command(team: nil, isSealIntact: true) == nil)
        #expect(command(team: "7Z6EMTD2C6", isSealIntact: false) == nil)
        #expect(command(team: "7Z6EMTD2C6", isSealIntact: nil) == nil)
    }

    @Test func namesThePackageWiresharkCarriesForChmodBPFOnlyWhileChmodBPFIsThere() throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let package = "Contents/Resources/Extras/Uninstall ChmodBPF.pkg"
        let app = try directory.directory("root/Applications/Wireshark.app")
        try directory.file("root/Applications/Wireshark.app/\(package)")
        let wireshark = InstalledApp(
            url: app, bundleIdentifier: "org.wireshark.Wireshark", name: "Wireshark", teamIdentifier: "7Z6EMTD2C6",
            isSealIntact: true
        )
        let cask = HomebrewPackage(name: "wireshark-app", kind: .cask, appTargets: ["/Applications/Wireshark.app"])
        #expect(CommandToRunFirst.of(wireshark, environment: environment) == nil)
        #expect(CommandToRunFirst.of(cask, apps: [wireshark], environment: environment) == nil)

        try directory.file("root/Library/LaunchDaemons/org.wireshark.ChmodBPF.plist")

        let path = app.appending(path: package).path(percentEncoded: false)
        let command = "sudo installer -pkg '\(path)' -target /"
        #expect(
            CommandToRunFirst.of(wireshark, environment: environment)
                == CommandToRunFirst(command: command, undoes: .packetCaptureAccess)
        )
        #expect(CommandToRunFirst.of(cask, apps: [wireshark], environment: environment)?.command == command)
        // Only the app standing where the cask puts its own counts, and only with the same proof.
        let elsewhere = InstalledApp(
            url: directory.url.appending(path: "root/Users/Shared/Wireshark.app"),
            bundleIdentifier: "org.wireshark.Wireshark", name: "Wireshark", teamIdentifier: "7Z6EMTD2C6",
            isSealIntact: true
        )
        let unsealed = InstalledApp(
            url: app, bundleIdentifier: "org.wireshark.Wireshark", name: "Wireshark", teamIdentifier: "7Z6EMTD2C6",
            isSealIntact: false
        )
        #expect(CommandToRunFirst.of(cask, apps: [elsewhere], environment: environment) == nil)
        #expect(CommandToRunFirst.of(cask, apps: [unsealed], environment: environment) == nil)
        #expect(CommandToRunFirst.of(cask, apps: [], environment: environment) == nil)
        let said = "ChmodBPF from Wireshark lets members of the access_bpf group capture the network traffic of this Mac."
            + " Before Wireshark goes, run `\(command)`, which removes ChmodBPF and the access_bpf group."
        for isAdministrator in [true, false] {
            #expect(UninstallCommand.warnings(
                moving: [wireshark.url], of: wireshark, uninstallsItself: nil, leftInTheSystem: nil,
                commandToRunFirst: CommandToRunFirst.of(wireshark, environment: environment), resettingPrivacy: false,
                isAdministrator: isAdministrator
            ) == [isAdministrator ? said : said + " " + UninstallCommand.administratorRunsIt])
        }
    }

    /// The app is unsigned here, so its seal no longer holds, though it was listed while it did.
    @Test func namesNoPackageInAnAppThatChangedSinceItWasListed() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        try directory.file("root/Applications/Wireshark.app/Contents/Resources/Extras/Uninstall ChmodBPF.pkg")
        try directory.file("root/Library/LaunchDaemons/org.wireshark.ChmodBPF.plist")
        let listed = InstalledApp(
            url: try directory.directory("root/Applications/Wireshark.app"),
            bundleIdentifier: "org.wireshark.Wireshark", name: "Wireshark", teamIdentifier: "7Z6EMTD2C6",
            isSealIntact: true
        )
        let cask = HomebrewPackage(name: "wireshark-app", kind: .cask, appTargets: ["/Applications/Wireshark.app"])
        try #require(CommandToRunFirst.of(listed, environment: environment) != nil)

        let plan = await Uninstallation.prepare(listed, installedApps: [listed], environment: environment)
        let left = await LeftByHomebrew.of(cask, apps: [listed], environment: environment)

        #expect(plan.commandToRunFirst(moving: [listed.url]) == nil)
        #expect(left.commandToRunFirst == nil)
    }

    @Test func anUninstallOfBatterySaysToRunItsUninstallFirst() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        ).knowing(copies: [])
        try directory.file("root/usr/local/bin/battery")
        let battery = InstalledApp(
            url: try directory.directory("root/Applications/battery.app"),
            bundleIdentifier: "co.palokaj.battery",
            name: "battery",
            teamIdentifier: "CAWM399GFD"
        )

        let plan = await Uninstallation.prepare(battery, installedApps: [battery], environment: environment)

        let first = plan.commandToRunFirst(moving: [battery.url])
        #expect(first?.command == "battery uninstall")
        #expect(UninstallCommand.warnings(
            moving: [battery.url], of: battery, uninstallsItself: nil, leftInTheSystem: nil,
            commandToRunFirst: first, resettingPrivacy: false
        ) == [
            "battery may have paused charging on this Mac at a limit. Before it goes, run `battery uninstall`, which turns charging back on and removes its tools from /usr/local/bin.",
        ])
    }
}
