import Foundation
@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct HomebrewUpgradeWarningTests {
    @Test func anAppsPagePromisesNoProgressOrStopItDoesNotShow() {
        let onAnAppsPage = HomebrewUpgradeWarning.sentences(deletesAnApp: true, with: [], on: .appPage).map(\.key)
        let onTheHomebrewPage = HomebrewUpgradeWarning.sentences(deletesAnApp: true, with: [], on: .homebrewPage)
            .map(\.key)

        #expect(onAnAppsPage == [HomebrewUpgradeWarning.deletesTheApp.key])
        #expect(onTheHomebrewPage == [HomebrewUpgradeWarning.takesLong.key, HomebrewUpgradeWarning.deletesTheApp.key])
        #expect(
            HomebrewUpgradeWarning.sentences(deletesAnApp: false, with: [], on: .homebrewPage).map(\.key)
                == [HomebrewUpgradeWarning.takesLong.key]
        )
    }

    @Test func anUpgradeSaysItDeletesTheDataAnAppKeepsInsideAndHowToKeepIt() {
        let data = DataInsideTheApp(
            app: URL(filePath: "/Applications/Blender.app"), appName: "Blender", folder: "Contents/Resources/portable"
        )
        let said = HomebrewUpgradeWarning.sentences(deletesAnApp: true, with: [data], on: .appPage)
            .map { String(localized: $0) }

        #expect(said.count == 3)
        #expect(said[1].hasPrefix("Blender") && said[2].contains("Contents/Resources/portable"))
    }
}
