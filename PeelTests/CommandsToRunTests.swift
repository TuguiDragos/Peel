import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct CommandsToRunTests {
    /// The question before the move can't be copied from, so its commands are on the page, and those still to run
    /// once the app is gone are in the alert after it, with Copy Details.
    @Test func anAppsCommandsAreOnItsPageAndThoseForAfterTheMoveReachTheAlert() throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "CommandsToRunTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        for file in ["usr/local/bin/battery", "private/etc/sudoers.d/battery"] {
            let url = root.appending(path: file)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data().write(to: url)
        }
        let environment = SearchEnvironment(homeDirectory: root.appending(path: "home"), rootDirectory: root)
        let cask = HomebrewPackage(name: "battery", kind: .cask, uninstallNeedsAnAdministrator: true)
        let first = try #require(CommandToRunFirst.of(cask, apps: [], environment: environment))
        let left = try #require(LeftInTheSystem.of(cask, environment: environment))
        let app = InstalledApp(url: URL(filePath: "/Applications/battery.app"), bundleIdentifier: nil, name: "battery")

        let commands = CommandToRun.of(
            app, first: first, leftInTheSystem: left, cask: cask, brew: "brew", isAdministrator: true, naming: "battery"
        )
        let forAStandardAccount = CommandToRun.of(
            app, first: first, leftInTheSystem: left, cask: cask, brew: "brew", isAdministrator: false,
            naming: "battery"
        )
        let elsewhere = CommandToRun.of(
            app, first: nil, leftInTheSystem: nil, cask: cask, brew: "/opt/brew/bin/brew", isAdministrator: true
        )

        #expect(commands.map(\.command) == [first.command, left.command, "brew uninstall --cask battery"])
        #expect(elsewhere.map(\.command) == ["/opt/brew/bin/brew uninstall --cask battery"])
        #expect(commands.map(\.isForAfterwards) == [false, true, true])
        #expect(forAStandardAccount[1].said != commands[1].said, "a standard account reads who runs the sudo command")
        let outcome = RemovalOutcome()
        outcome.report(
            TrashResult(),
            commandsLeft: commands.filter(\.isForAfterwards).map(\.left)
        )
        #expect(!outcome.isEmpty)
        #expect(RemovalFailureAlert.message(for: outcome) == "battery: \(left.command)\n\nbattery: brew uninstall --cask battery")
        #expect(!RemovalFailureAlert.offersDetails(for: outcome))
        #expect(RemovalFailureAlert.commandsToCopy(for: outcome) == "\(left.command)\nbrew uninstall --cask battery")
        #expect(RemovalFailureAlert.details(for: outcome).hasPrefix(String(localized: "Run these commands in Terminal to finish.")))
    }

    @Test func theCommandThatDeletesAFolderSaysWhatGoesWithItBeforeAndAfterTheMove() {
        let app = InstalledApp(url: URL(filePath: "/Applications/Tide 5.1/Tide.app"), bundleIdentifier: nil, name: "Tide")
        let cask = HomebrewPackage(name: "tide", kind: .cask, installedVersion: "5.1")
        let folder = FolderHomebrewDeletes(folder: URL(filePath: "/Applications/Tide 5.1"), added: ["projects"])
        let command = { (folders: [FolderHomebrewDeletes]) in
            CommandToRun.of(
                app, first: nil, leftInTheSystem: nil, cask: cask, folders: folders, brew: "brew", isAdministrator: true
            )[0]
        }
        let outcome = RemovalOutcome()
        outcome.report(TrashResult(), commandsLeft: [command([folder]).left])

        #expect(command([folder]).said != command([]).said && command([]).left.deletes.isEmpty)
        #expect(RemovalFailureAlert.message(for: outcome).components(separatedBy: "\n\n")
            == ["Tide: brew uninstall --cask tide"] + folder.whatHomebrewDoes.map { String(localized: $0) })
        #expect(RemovalFailureAlert.commandsToCopy(for: outcome) == "brew uninstall --cask tide")
    }

    @Test func aStepBeforeTheMoveThatRunsSudoSaysWhoRunsIt() {
        let app = InstalledApp(url: URL(filePath: "/Applications/Wireshark.app"), bundleIdentifier: nil, name: "Wireshark")
        let first = CommandToRunFirst(command: "sudo installer -pkg Example.pkg -target /", undoes: .packetCaptureAccess)
        let said = { (isAdministrator: Bool) in
            CommandToRun.of(
                app, first: first, leftInTheSystem: nil, cask: nil, brew: "brew", isAdministrator: isAdministrator
            )[0].said
        }

        #expect(said(false) != said(true))
    }

    @Test func eachSentenceLeavesItsCommandToTheLineUnderIt() throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "CommandsToRunTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        for file in ["usr/local/bin/battery", "private/etc/sudoers.d/battery"] {
            let url = root.appending(path: file)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data().write(to: url)
        }
        let environment = SearchEnvironment(homeDirectory: root.appending(path: "home"), rootDirectory: root)
        let cask = HomebrewPackage(name: "battery", kind: .cask, uninstallNeedsAnAdministrator: true)
        let first = try #require(CommandToRunFirst.of(cask, apps: [], environment: environment))
        let left = try #require(LeftInTheSystem.of(cask, environment: environment))
        let app = InstalledApp(url: URL(filePath: "/Applications/battery.app"), bundleIdentifier: nil, name: "battery")

        let commands = CommandToRun.of(
            app, first: first, leftInTheSystem: left, cask: cask, brew: "brew", isAdministrator: true
        )

        let above = [first.noteAboveItsCommand(for: "battery"), CommandToRun.homebrewKeepsListingIt]
        let wanted = [
            Text(verbatim: String(localized: above[0])), left.whatStays(after: "battery"),
            Text(verbatim: String(localized: above[1])),
        ]
        #expect(commands.count == wanted.count)
        for (command, words) in zip(commands, wanted) {
            let saysIt = try Rendered(of: command.said).looksLike(Rendered(of: words))
            #expect(saysIt, "\(command.command)")
        }
        #expect(!String(localized: above[0]).contains(first.command))
        #expect(!String(localized: above[1]).contains("uninstall --cask"))
        #expect(!String(localized: TrustedRoot.stepAboveItsCommand).contains("`"))
    }

    @Test func anAppLeftToItsMakerGivesWhatItsUninstallerLeaves() throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "CommandsToRunTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let rule = root.appending(path: "private/etc/sudoers.d/battery")
        try FileManager.default.createDirectory(at: rule.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: rule)
        let environment = SearchEnvironment(homeDirectory: root.appending(path: "home"), rootDirectory: root)
        let cask = HomebrewPackage(name: "battery", kind: .cask, uninstallNeedsAnAdministrator: true)
        let left = try #require(LeftInTheSystem.of(cask, environment: environment))
        let app = InstalledApp(url: URL(filePath: "/Applications/battery.app"), bundleIdentifier: nil, name: "battery")
        let page = try #require(URL(string: "https://example.com/uninstall"))
        var uninstaller = MakersUninstaller(maker: "Example", step: .notOnTheMac, instructions: page, removes: nil)

        #expect(CommandToRun.of(app, removedBy: uninstaller, isAdministrator: true).isEmpty)
        uninstaller.leftBehind = left
        let commands = CommandToRun.of(app, removedBy: uninstaller, isAdministrator: true)
        #expect(commands.map(\.command) == [left.command])
        #expect(commands.map(\.isForAfterwards) == [true])
    }

    @Test func commandsLeftBesideAFailureComeUnderTheirOwnLine() {
        let outcome = RemovalOutcome()
        outcome.report(
            TrashResult(failures: [TrashFailure(url: URL(filePath: "/Applications/Example.app"), reason: .locked)]),
            commandsLeft: [.init(app: "Example", command: "sudo rm /etc/example")]
        )

        let paragraphs = RemovalFailureAlert.message(for: outcome).components(separatedBy: "\n\n")

        #expect(paragraphs.suffix(2) == [String(localized: "Run this command in Terminal to finish."), "Example: sudo rm /etc/example"])
    }
}
