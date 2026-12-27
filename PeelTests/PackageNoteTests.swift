import Foundation
@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct PackageNoteTests {
    @Test func anItemOnlyAnAdministratorCanMoveSaysEveryReasonItStays() {
        let link = URL(filePath: "/Library/Frameworks/Example.framework/Versions/Current")
        var item = PackageReceipt.Item(url: link, size: 0, requiresPrivileges: true, heldBack: .beyondTheHelper)
        let administrator = String(localized: HoldBack.beyondTheHelper.explanation)
        let another = String(localized: HoldBack.listedByAnotherPackage.explanation)
        #expect(administrator != another)

        #expect(PackageDetailView.note(for: item, mayNeedFullDiskAccess: false) == administrator)
        item.alsoHeldBack = .listedByAnotherPackage
        #expect(PackageDetailView.note(for: item, mayNeedFullDiskAccess: false) == "\(administrator)\n\n\(another)")
    }

    @Test func theStepIsOnlyForWhatShowInFinderSelects() {
        #expect(PackageDetailView.howToRemove.key == "Only an administrator can move what Show in Finder selects, and the Peel\u{00A0}helper cannot. To remove it, drag it from there to the Trash, and enter an administrator name and password. Finder can delete it for good instead of keeping it in the Trash, and asks first.")
    }
}
