import Foundation
@testable import Peel
import PeelCore
import Testing

struct HomeBannerTests {
    @Test func theTitleSaysTheStepAndTheCircledIWhatElseThereIs() {
        #expect(MissingPermissionsNotice.setUp.title(missing: "Full Disk Access").key == "Set up %@ below")
        #expect(MissingPermissionsNotice.setUpWithHelperOfAnotherCopy.title(missing: "X").key == "Set up %@ below")
        #expect(
            MissingPermissionsNotice.setUpAndRepairTheHelper.title(missing: "X").key
                == "Set up %@ below and repair the Peel helper"
        )
        #expect(MissingPermissionsNotice.repairTheHelper.title(missing: "").key == "The Peel helper is not answering")
        #expect(
            MissingPermissionsNotice.helperOfAnotherCopy.title(missing: "").key == "The Peel helper belongs to another copy"
        )

        #expect(
            MissingPermissionsNotice.repairTheHelper.detail(otherCopy: "", reopens: false)
                == "Until you repair it below, Peel cannot move anything that needs an administrator."
        )
        #expect(MissingPermissionsNotice.helperOfAnotherCopy.detail(otherCopy: "Another copy.", reopens: false) == "Another copy.")
        #expect(
            MissingPermissionsNotice.setUpWithHelperOfAnotherCopy.detail(otherCopy: "Another copy.", reopens: true)
                == "Another copy.\n\n\(HomeModel.reopenForFullDiskAccess)"
        )
        #expect(MissingPermissionsNotice.setUpAndRepairTheHelper.detail(otherCopy: "", reopens: false) == nil)
    }

    @Test func whatWaitsInSystemSettingsIsTheTitle() {
        let helper = HomeModel.Permission.Waiting(allowsPeel: true, others: [], appManagement: false)
        #expect(helper.title(others: "").key == "Allow Peel in Login Items & Extensions")
        let isMacOS27Point3 = ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
        )
        #expect(helper.detail(others: "", refusal: nil) == (isMacOS27Point3
            ? "Allow Peel in System Settings > General > Login Items & Extensions, under Background App Activity."
            : "Allow Peel in System Settings > General > Login Items & Extensions."))

        let others = HomeModel.Permission.Waiting(allowsPeel: false, others: [.fullDiskAccess], appManagement: false)
        #expect(others.title(others: "Full Disk Access").key == "Check %@ in System Settings")
        #expect(others.detail(others: "Full Disk Access", refusal: nil) == nil)

        let both = HomeModel.Permission.Waiting(allowsPeel: true, others: [.fullDiskAccess], appManagement: false)
        #expect(both.detail(others: "Full Disk Access", refusal: nil)?.hasSuffix("Check Full Disk Access in System Settings.") == true)
    }

    @Test func afterARefusalAppManagementWaitsForTheNextUninstall() {
        let waiting = HomeModel.Permission.inSystemSettings([.appManagement])
        #expect(waiting.others.isEmpty)
        #expect(waiting.title(others: "").key == "Peel checks App Management again at the next uninstall")
        let refusal = HomeModel.AppManagementRefusal(app: "Editor", day: Date(timeIntervalSinceReferenceDate: 800_000_000))
        let detail = waiting.detail(others: "", refusal: refusal)
        #expect(detail?.hasPrefix(refusal.sentence + " ") == true)
        #expect(refusal.sentence.contains("Editor"))
        #expect(detail?.contains("System Settings > Privacy & Security > App Management") == true)
        #expect(waiting.detail(others: "", refusal: nil)?.hasPrefix("If Peel is off") == true, "nothing unknown is said")

        let withTheHelper = HomeModel.Permission.inSystemSettings([.helper, .appManagement])
        #expect(withTheHelper.title(others: "").key == "Allow Peel in Login Items & Extensions")
        #expect(withTheHelper.detail(others: "", refusal: refusal)?.contains(refusal.sentence) == true)
    }

    @Test func theCircledINotesSayWhatEachPermissionDoes() {
        #expect(HomeModel.Permission.helper.detail.key == "Moves the leftovers that sit in folders only an administrator can change. macOS asks you to approve it once, in Login Items & Extensions.")
        #expect(HomeModel.Permission.notifications.detail.key == "Tells you about app updates and Homebrew upgrades and, if you turn them on in Settings, about apps you move to the Trash and a disk that is almost full.")
    }
}
