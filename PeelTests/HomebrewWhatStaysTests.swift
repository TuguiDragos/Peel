import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct HomebrewWhatStaysTests {
    @Test func aCaskSaysWhatItsAppLeavesInTheSystem() throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "HomebrewWhatStaysTests-\(UUID().uuidString)", directoryHint: .isDirectory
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
        let battery = HomebrewPackage(name: "battery", kind: .cask, uninstallNeedsAnAdministrator: true)

        let first = try #require(CommandToRunFirst.of(battery, apps: [], environment: environment))
        let left = try #require(LeftInTheSystem.of(battery, environment: environment))
        let stays = HomebrewDetailView.WhatStays(name: "battery", commandToRunFirst: first, leftInTheSystem: left)
        #expect(stays.lines.count == 3, "what to run first, what stays, and how to remove it")
    }

    @Test func aCaskThatRemovesALoginItemSaysWhereToRemoveItIfItStays() {
        let rectangle = HomebrewPackage(name: "rectangle", kind: .cask, uninstallLoginItems: ["Rectangle"])

        #expect(HomebrewDetailView.loginItemsLeft(by: rectangle, inTerminal: false) == ["Rectangle"])
        #expect(HomebrewDetailView.loginItemsLeft(by: rectangle, inTerminal: true).isEmpty, "Terminal can remove them")
        #expect(HomebrewDetailView.WhatStays(name: "rectangle", loginItems: ["Rectangle"]).lines.count == 1)
        #expect(HomebrewDetailView.WhatStays(name: "rectangle").lines.isEmpty)
        #expect(HomebrewDetailView.WhatStays.loginItemsNote(rectangle.uninstallLoginItems).contains("Rectangle"))
        #expect(HomebrewDetailView.WhatStays.loginItemsNote(["Rectangle"]) == String(localized: "Homebrew may not remove \("Rectangle") from your login items from here. If it still opens at login, remove it in System Settings > General > Login Items & Extensions."))
        #expect(HomebrewDetailView.WhatStays.loginItemsNote(["Rectangle", "Rectangle Pro"]) == String(localized: "Homebrew may not remove \(["Rectangle", "Rectangle Pro"].formatted(.list(type: .and))) from your login items from here. If one of them still opens at login, remove it in System Settings > General > Login Items & Extensions."))
    }

    @Test func aCaskThatDeletesWhatThePersonMadeNamesIt() {
        let folder = URL(filePath: "/Applications/MAMP", directoryHint: .isDirectory)
        let environments = URL(filePath: "/opt/homebrew/Caskroom/miniconda/base/envs", directoryHint: .isDirectory)
        let said = { (deleted: HomebrewPackage.DeletedForGood) in
            HomebrewDetailView.WhatStays(name: "example", deletesForGood: deleted).lines.count
        }

        #expect(said(.init(places: [folder])) == 1)
        #expect(said(.init(environments: [environments])) == 1)
        #expect(said(.init(places: [folder], environments: [environments])) == 2)
        #expect(said(.init()) == 0)
        #expect(String(localized: HomebrewDetailView.WhatStays.environmentsNote([environments])) == String(localized: "Homebrew also deletes the environments in \("/opt/homebrew/Caskroom/miniconda/base/envs") for good. To keep one, save the list of its packages first, for example with `conda env export`."))
    }

    @Test func aCaskWhoseAppKeepsYourDataSaysItIsDeletedAndHowToKeepIt() {
        let data = DataInsideTheApp(app: URL(filePath: "/Applications/MultiMC.app"), appName: "MultiMC", folder: "Data")

        #expect(HomebrewDetailView.WhatStays(name: "multimc", goingToo: data.whatHomebrewDoes).lines
            == [Text(data.isDeletedByHomebrew), Text(data.stepToKeepIt)])
    }

    @Test func everyUninstallSaysFirstThatHomebrewDeletesForGood() {
        let uses = Text(verbatim: "It is in use.")
        let stays = HomebrewDetailView.WhatStays(name: "example", loginItems: ["Example"])
        let said = HomebrewDetailView.whatUninstallDoes(keepsDependencies: false, whatUsesIt: uses, stays: stays)

        #expect(said.count == 3)
        #expect(said.first == uses && said.last == stays.lines.last)
        #expect(said[1] == HomebrewDetailView.whatUninstallDoes(
            keepsDependencies: false, whatUsesIt: nil, stays: .init(name: "example")
        ).first)
        #expect(said[1] == Text("Homebrew deletes the package for good: nothing goes to the Trash, and History cannot put it back. It will not do this while another package needs it, and it also deletes every formula nothing needs anymore, whichever package brought it in."))
    }
}
