import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct HomebrewWhatStaysTests {
    @Test func aCaskUninstalledInTerminalSaysBesideItsCommandWhatItsAppLeaves() throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "HomebrewWhatStaysTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        for file in ["usr/local/bin/battery", "private/etc/sudoers.d/battery", "private/etc/paths.d/postgresapp"] {
            let url = root.appending(path: file)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data().write(to: url)
        }
        let environment = SearchEnvironment(homeDirectory: root.appending(path: "home"), rootDirectory: root)
        let battery = HomebrewPackage(name: "battery", kind: .cask, uninstallNeedsAnAdministrator: true)
        let postgres = HomebrewPackage(name: "postgres-app", kind: .cask)
        let said = { (package: HomebrewPackage) in
            HomebrewDetailView.besideTheCommand(
                package,
                commandToRunFirst: CommandToRunFirst.of(package, apps: [], environment: environment),
                leftInTheSystem: LeftInTheSystem.of(package, environment: environment), deletesForGood: []
            )
        }

        let first = try #require(CommandToRunFirst.of(battery, apps: [], environment: environment))
        let left = try #require(LeftInTheSystem.of(battery, environment: environment))
        #expect(said(battery) == .init(name: "battery", commandToRunFirst: first, leftInTheSystem: left))
        #expect(said(postgres) == nil, "a cask Peel uninstalls says it in its question")
    }

    @Test func aCaskThatRemovesALoginItemSaysWhereToRemoveItIfItStays() {
        let rectangle = HomebrewPackage(name: "rectangle", kind: .cask, uninstallLoginItems: ["Rectangle"])

        #expect(HomebrewDetailView.WhatStays(name: "rectangle", loginItems: rectangle.uninstallLoginItems).text != nil)
        #expect(HomebrewDetailView.WhatStays(name: "rectangle").text == nil)
        #expect(HomebrewDetailView.WhatStays.loginItemsNote(rectangle.uninstallLoginItems).contains("Rectangle"))
        #expect(HomebrewDetailView.WhatStays.loginItemsNote(["Rectangle"]) == String(localized: "Homebrew may not remove \("Rectangle") from your login items from here. If it still opens at login, remove it in System Settings > General > Login Items & Extensions."))
        #expect(HomebrewDetailView.WhatStays.loginItemsNote(["Rectangle", "Rectangle Pro"]) == String(localized: "Homebrew may not remove \(["Rectangle", "Rectangle Pro"].formatted(.list(type: .and))) from your login items from here. If one of them still opens at login, remove it in System Settings > General > Login Items & Extensions."))
    }

    @Test func aCaskThatDeletesWhatMayExistOnlyHereSaysSoBesideItsCommand() {
        let gpt4All = HomebrewPackage(name: "gpt4all", kind: .cask, uninstallNeedsAnAdministrator: true)
        let folder = URL(
            filePath: "/Users/example/Library/Application Support/nomic.ai/GPT4All", directoryHint: .isDirectory
        )
        let said = { (deleted: [URL]) in
            HomebrewDetailView.besideTheCommand(
                gpt4All, commandToRunFirst: nil, leftInTheSystem: nil, deletesForGood: deleted
            )
        }

        #expect(said([folder]) == .init(name: "gpt4all", deletesForGood: [folder]))
        #expect(said([folder])?.text != nil)
        #expect(said([]) == nil)
    }
}
