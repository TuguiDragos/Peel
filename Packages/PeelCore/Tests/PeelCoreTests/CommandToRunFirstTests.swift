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
            name: "battery"
        )
        #expect(CommandToRunFirst.of(battery, environment: environment) == nil)

        try directory.file("root/usr/local/bin/battery")

        #expect(
            CommandToRunFirst.of(battery, environment: environment)
                == CommandToRunFirst(command: "battery uninstall", undoes: .chargingLimit)
        )
        #expect(
            CommandToRunFirst.of(HomebrewPackage(name: "battery", kind: .cask), environment: environment)?.command
                == "battery uninstall"
        )
        #expect(CommandToRunFirst.of(HomebrewPackage(name: "battery", kind: .formula), environment: environment) == nil)
        let other = InstalledApp(
            url: directory.url.appending(path: "root/Applications/Example.app"),
            bundleIdentifier: "org.example.battery",
            name: "Example"
        )
        #expect(CommandToRunFirst.of(other, environment: environment) == nil)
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
        let wireshark = InstalledApp(url: app, bundleIdentifier: "org.wireshark.Wireshark", name: "Wireshark")
        let cask = HomebrewPackage(name: "wireshark-app", kind: .cask, appTargets: ["/Applications/Wireshark.app"])
        #expect(CommandToRunFirst.of(wireshark, environment: environment) == nil)
        #expect(CommandToRunFirst.of(cask, environment: environment) == nil)

        try directory.file("root/Library/LaunchDaemons/org.wireshark.ChmodBPF.plist")

        let path = app.appending(path: package).path(percentEncoded: false)
        let command = "sudo installer -pkg '\(path)' -target /"
        #expect(
            CommandToRunFirst.of(wireshark, environment: environment)
                == CommandToRunFirst(command: command, undoes: .packetCaptureAccess)
        )
        #expect(CommandToRunFirst.of(cask, environment: environment)?.command == command)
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

    @Test func anUninstallOfBatterySaysToRunItsUninstallFirst() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        try directory.file("root/usr/local/bin/battery")
        let battery = InstalledApp(
            url: try directory.directory("root/Applications/battery.app"),
            bundleIdentifier: "co.palokaj.battery",
            name: "battery"
        )

        let plan = await Uninstallation.prepare(battery, installedApps: [battery], environment: environment)

        #expect(plan.commandToRunFirst?.command == "battery uninstall")
        #expect(UninstallCommand.warnings(
            moving: [battery.url], of: battery, uninstallsItself: nil, leftInTheSystem: nil,
            commandToRunFirst: plan.commandToRunFirst, resettingPrivacy: false
        ) == [
            "battery may have paused charging on this Mac at a limit. Before it goes, run `battery uninstall`, which turns charging back on and removes its tools from /usr/local/bin.",
        ])
    }
}
