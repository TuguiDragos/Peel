import Foundation
@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct HomebrewUpgradeWarningTests {
    @Test func anAppsPagePromisesNoProgressOrStopItDoesNotShow() {
        let onAnAppsPage = HomebrewUpgradeWarning.sentences(deletesAnApp: true, and: [], on: .appPage).map(\.key)
        let onTheHomebrewPage = HomebrewUpgradeWarning.sentences(deletesAnApp: true, and: [], on: .homebrewPage)
            .map(\.key)

        #expect(onAnAppsPage == [HomebrewUpgradeWarning.deletesTheApp.key])
        #expect(onTheHomebrewPage == [HomebrewUpgradeWarning.takesLong.key, HomebrewUpgradeWarning.deletesTheApp.key])
        #expect(
            HomebrewUpgradeWarning.sentences(deletesAnApp: false, and: [], on: .homebrewPage).map(\.key)
                == [HomebrewUpgradeWarning.takesLong.key]
        )
    }

    @Test func anUpgradeSaysItDeletesTheDataAnAppKeepsInsideAndHowToKeepIt() {
        let data = DataInsideTheApp(
            app: URL(filePath: "/Applications/Blender.app"), appName: "Blender", folder: "Contents/Resources/portable"
        )
        let said = HomebrewUpgradeWarning.sentences(deletesAnApp: true, and: data.whatHomebrewDoes, on: .appPage)
            .map { String(localized: $0) }

        #expect(said.count == 3)
        #expect(said[1].hasPrefix("Blender") && said[2].contains("Contents/Resources/portable"))
    }

    @Test func aFolderHomebrewDeletesIsNamedWithTheFirstFewThingsAddedToIt() {
        let place = URL(filePath: "/Applications/Example 5.1", directoryHint: .isDirectory)
        let said = { (added: [String]?) in
            FolderHomebrewDeletes(folder: place, added: added).whatHomebrewDoes.map { String(localized: $0) }
        }
        let many = said(["projects", "a", "b", "c", "d", "e"])

        #expect(many.count == 2 && many[0].contains("/Applications/Example 5.1") && many[0].contains("projects"))
        #expect(!many[0].contains("5.1/") && !many[0].contains(" e") && many[1] == said(nil)[1])
        #expect(said(nil)[0].contains("/Applications/Example 5.1") && said(nil)[0] != said(["projects"])[0])
    }
}
