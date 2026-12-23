import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct ForgetReceiptQuestionTests {
    /// A package that left a tool or a driver, and no app, still loses its only list when its receipt goes.
    @Test func theQuestionGoesByWhatIsLeftOnDiskNotByTheApps() {
        let item = PackageReceipt.Item(url: URL(filePath: "/Library/Example/tool"), size: 1, requiresPrivileges: true)
        let leftATool = PackageReceipt(
            identifier: "org.example.pkg", version: nil, installDate: nil, volume: URL(filePath: "/"), items: [item]
        )
        var receiptOnly = PackageReceipt(
            identifier: "org.example.gone", version: nil, installDate: nil, volume: URL(filePath: "/"), items: []
        )
        receiptOnly.nothingLeftOnDisk = true

        #expect(ForgetReceiptDialog.returnKeepsTheReceipt(leftATool))
        #expect(ForgetReceiptDialog.message(for: leftATool).key.hasSuffix("so Package Receipts cannot list it anymore."))
        #expect(!ForgetReceiptDialog.returnKeepsTheReceipt(receiptOnly))
        #expect(ForgetReceiptDialog.message(for: receiptOnly).key.contains("Nothing on it is left on this Mac"))
    }

    @Test func aPackageOfACaskSaysHomebrewNeedsItsReceipt() {
        let receipt = PackageReceipt(
            identifier: "org.example.pkg", version: nil, installDate: nil, volume: URL(filePath: "/"), items: []
        )
        let plain = ForgetReceiptDialog.message(for: receipt, installedBy: nil)

        #expect(plain == String(localized: ForgetReceiptDialog.message(for: receipt)))
        #expect(ForgetReceiptDialog.message(for: receipt, installedBy: "example-pkg") == plain + " " + String(localized: "Homebrew installed it with the cask example-pkg, and without the receipt, Homebrew can no longer uninstall what the package installed."))

        var receiptOnly = receipt
        receiptOnly.nothingLeftOnDisk = true
        #expect(ForgetReceiptDialog.message(for: receiptOnly, installedBy: "example-pkg")
            == String(localized: ForgetReceiptDialog.nothingLeft), "nothing is left for Homebrew to uninstall")
    }

    @Test func theReceiptOnlySectionSaysWhatForgettingDoes() {
        #expect(PackageList.receiptOnlyNote.key == "macOS still counts these packages as installed, though nothing on their receipts is left. Forgetting moves the receipts to the Trash, and History can put them back.")
    }

    @Test func forgetAllSaysWhatStaysUntilTheHelperCanMoveIt() {
        let receipt = PackageReceipt(
            identifier: "org.example.solo", version: nil, installDate: nil, volume: URL.homeDirectory, items: []
        )
        let everything = ForgetReceiptsDialog.message(for: ForgetAll(receipts: [receipt], waitingForTheHelper: 0))
        let some = ForgetReceiptsDialog.message(for: ForgetAll(receipts: [receipt], waitingForTheHelper: 2))

        #expect(everything.contains("org.example.solo"))
        #expect(!everything.contains("helper"))
        #expect(some.hasPrefix(everything))
        #expect(some.contains("helper"))
    }

    @Test func forgetAllSpeaksOfOneReceiptAsOne() {
        let solo = PackageReceipt(
            identifier: "org.example.solo", version: nil, installDate: nil, volume: URL.homeDirectory, items: []
        )
        let duo = PackageReceipt(
            identifier: "org.example.duo", version: nil, installDate: nil, volume: URL.homeDirectory, items: []
        )

        let one = ForgetReceiptsDialog.message(for: ForgetAll(receipts: [solo], waitingForTheHelper: 1))
        let two = ForgetReceiptsDialog.message(for: ForgetAll(receipts: [solo, duo], waitingForTheHelper: 2))

        #expect(one == String(localized: ForgetReceiptDialog.nothingLeft) + "\n\norg.example.solo\n\n"
            + String(localized: "The receipt of a package installed for every account stays until the Peel helper can move it."))
        #expect(two.hasPrefix(String(localized: "Their receipts go to the Trash, so macOS no longer counts these packages as installed. Nothing on these receipts is left on this Mac, and History can put them back.\n\n\("org.example.solo\norg.example.duo")")))
        #expect(two.hasSuffix(String(localized: "The receipts of packages installed for every account stay until the Peel helper can move them.")))
    }

    @Test func asksToForgetOnlyOnceAMoveLeftNothingOfThePackage() {
        let item = PackageReceipt.Item(url: URL(filePath: "/Library/Example/tool"), size: 1, requiresPrivileges: false)
        let before = PackageReceipt(
            identifier: "org.example.pkg", version: nil, installDate: nil, volume: URL(filePath: "/"), items: [item]
        )
        var gone = PackageReceipt(
            identifier: "org.example.pkg", version: nil, installDate: nil, volume: URL(filePath: "/"), items: []
        )
        gone.nothingLeftOnDisk = true
        var other = PackageReceipt(
            identifier: "org.example.other", version: nil, installDate: nil, volume: URL(filePath: "/"), items: []
        )
        other.nothingLeftOnDisk = true

        #expect(PackageDetailView.toForgetNext(gone, after: before, mayForget: true)?.identifier == "org.example.pkg")
        #expect(PackageDetailView.toForgetNext(gone, after: before, mayForget: false) == nil)
        #expect(PackageDetailView.toForgetNext(before, after: before, mayForget: true) == nil)
        #expect(PackageDetailView.toForgetNext(other, after: before, mayForget: true) == nil)
        #expect(PackageDetailView.toForgetNext(nil, after: before, mayForget: true) == nil)
    }
}

