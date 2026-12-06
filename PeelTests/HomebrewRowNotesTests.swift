import Foundation
@testable import Peel
import Testing

struct HomebrewRowNotesTests {
    private let unreadable: LocalizedStringResource = "Exclusions can’t be read: see Settings"
    private let checking: LocalizedStringResource = "Checking…"

    @Test func whyAButtonIsOffStandsRightBeforeItOnceForBoth() {
        typealias Notes = HomebrewDetailView.RowNotes

        #expect(HomebrewDetailView.rowNotes(underWay: nil, uninstallRefusal: unreadable, upgradeRefusal: unreadable)
            == Notes(beforeUninstall: .off(unreadable)))
        #expect(HomebrewDetailView.rowNotes(underWay: nil, uninstallRefusal: nil, upgradeRefusal: checking)
            == Notes(beforeUpgrade: .off(checking)))
        #expect(HomebrewDetailView.rowNotes(underWay: nil, uninstallRefusal: unreadable, upgradeRefusal: checking)
            == Notes(beforeUninstall: .off(unreadable), beforeUpgrade: .off(checking)))
        #expect(HomebrewDetailView.rowNotes(underWay: nil, uninstallRefusal: nil, upgradeRefusal: nil) == Notes())
    }

    @Test func whatIsUnderWayStandsBeforeBothButtons() {
        let uninstalling: LocalizedStringResource = "Uninstalling…"

        #expect(HomebrewDetailView.rowNotes(underWay: uninstalling, uninstallRefusal: unreadable, upgradeRefusal: nil)
            == HomebrewDetailView.RowNotes(beforeUninstall: .underWay(uninstalling)))
    }
}
