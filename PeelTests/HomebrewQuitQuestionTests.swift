import Foundation
@testable import Peel
import Testing

struct HomebrewQuitQuestionTests {
    @Test(arguments: [
        (true, "Quit these apps before upgrading.", "Quit %@ before upgrading."),
        (false, "Quit these apps before uninstalling.", "Quit %@ before uninstalling."),
    ])
    func theTitleSpeaksOfSeveralAppsWithoutNamingThem(upgrading: Bool, several: String, one: String) {
        #expect(HomebrewQuitQuestion.title(names: "Alpha and Beta", several: true, upgrading: upgrading).key == several)
        #expect(HomebrewQuitQuestion.title(names: "Alpha", several: false, upgrading: upgrading).key == one)
    }

    @Test(arguments: [true, false])
    func theTextNamesSeveralAppsAndSpeaksOfThemAll(upgrading: Bool) {
        let several = HomebrewQuitQuestion.text(names: "Alpha and Beta", several: true, upgrading: upgrading)
        let one = HomebrewQuitQuestion.text(names: "Alpha", several: false, upgrading: upgrading)

        #expect(several == "Alpha and Beta\n\n" + String(localized: HomebrewQuitQuestion.reason(several: true, upgrading: upgrading)))
        #expect(HomebrewQuitQuestion.reason(several: true, upgrading: upgrading).key.contains("quits these apps first"))
        #expect(!one.contains("Alpha"))
        #expect(HomebrewQuitQuestion.reason(several: false, upgrading: upgrading).key.contains("quits it first"))
    }
}
