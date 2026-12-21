import Foundation
@testable import Peel
import PeelCore
import Testing

struct AppPageTextTests {
    @Test func whileTheAppStaysItsFilesAreFoundWithItNotRecommended() {
        #expect(AppDetailView.firstTable(appStays: false).title.key == "Recommended")
        #expect(AppDetailView.firstTable(appStays: false).note.key == AppDetailView.recommendedNote.key)
        #expect(AppDetailView.firstTable(appStays: true).title.key == "Found with the App")
        #expect(AppDetailView.firstTable(appStays: true).note.key == "The app stays on this Mac, so these files are not leftovers, and Peel recommends none of them.")
    }

    @Test func theNotesOfAnAppsPageAreShort() {
        #expect(AppDetailView.recommendedNote.key == "Everything selected here goes to the Trash together. History can put it back while it is in the Trash.")
        #expect(AppDetailView.reviewNote.key == "Peel is less sure about these, another app uses them too, or a row says why Peel held it back. Nothing here is selected for you.")
        #expect(AppDetailView.removesItselfNote.key == "Remove Peel, in Settings > General, also removes its helper and login item, which a move from here would leave behind.")
        #expect(AppDetailView.webAppNote("Safari").key == "Moving it to the Trash takes away only this shortcut, and the app stays in %@. To remove the app itself, uninstall it in %@.")
        #expect(AppPageHeader.homebrewNeedsTerminal.key == "Homebrew needs an administrator password for this, and only Terminal can ask for it. Copy the command and run it in Terminal.")
        #expect(MoreAboutSection.receiptsNote.key == "macOS keeps a receipt of the files a package installed. The ones outside the app are listed only to show them, since other software may rely on them. Forgetting the receipt, from the More menu, moves it to the Trash and leaves the files in place.")
        #expect(MoreAboutSection.linksNote.key == "These links open with this app now. Once it is gone, they open with the app Peel shows; to choose another, use System Settings or that app.")
    }

    @Test func theUpdateBadgeSaysWhyInFewerWords() {
        #expect(UpdateStatusBadge.reason(.namesNoFeed, name: "Example", brew: "brew").key == "%@ does not say where it updates from in a way Peel can read. Look for an update inside the app. Peel does not ask Apple about every app, since that would send Apple a list of what you have.")
        #expect(UpdateStatusBadge.reason(.notInTheAppStore, name: "Example", brew: "brew").key == "The App Store gives Peel no version of %@ to compare, as for an app it no longer sells or does not sell in your region. The App Store app knows when there is an update.")
        #expect(UpdateStatusBadge.reason(.dependsOnTheLicense, name: "Microsoft Excel", brew: "brew").key == "The catalog of Microsoft AutoUpdate lists an update for this build of %@ only for some Office licenses, and Peel does not read which license this Mac has.")
    }

    @Test func anUpdateFromMicrosoftIsLeftToMicrosoftAutoUpdate() {
        let office = InstalledApp(
            url: URL(filePath: "/Applications/Microsoft OneNote.app"), bundleIdentifier: "com.microsoft.onenote.mac",
            name: "Microsoft OneNote", updateFeed: .microsoftAutoUpdate(URL(filePath: "/catalog.xml"))
        )
        let other = InstalledApp(
            url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "org.example.app", name: "Example",
            updateFeed: .sparkle(URL(filePath: "/appcast.xml"))
        )
        #expect(AppPageHeader.updateFromTheMaker(office).key == "Microsoft has it. Update with Microsoft AutoUpdate.")
        #expect(AppPageHeader.updateFromTheMaker(other).key == "The maker has it. Update from inside the app.")
        #expect(AppPageHeader.withoutAutoUpdate.key == "Microsoft has it, but Microsoft AutoUpdate is not on this Mac.")
    }

    @Test func anUpdateOfOfficeGoesThroughWhatThisMacHasToInstallIt() {
        let office = InstalledApp(
            url: URL(filePath: "/Applications/Microsoft OneNote.app"), bundleIdentifier: "com.microsoft.onenote.mac",
            name: "Microsoft OneNote", updateFeed: .microsoftAutoUpdate(URL(filePath: "/catalog.xml"))
        )
        let other = InstalledApp(
            url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "org.example.app", name: "Example",
            updateFeed: .sparkle(URL(filePath: "/appcast.xml"))
        )
        let autoUpdate = URL(filePath: "/Library/Application Support/Microsoft/MAU2.0/Microsoft AutoUpdate.app")
        let way = { (url: URL?, homebrew: Bool) in
            AppPageHeader.officeUpdate(of: office, autoUpdate: url, installedByHomebrew: homebrew)
        }

        #expect(way(autoUpdate, true) == .autoUpdate(autoUpdate))
        #expect(way(nil, true) == .homebrew)
        #expect(way(nil, false) == .microsoftPage)
        #expect(AppPageHeader.officeUpdate(of: other, autoUpdate: autoUpdate, installedByHomebrew: true) == nil)
        #expect(AppPageHeader.source(.automatic, office: .homebrew) == .homebrew)
        #expect(AppPageHeader.source(.developer, office: .homebrew) == .homebrew)
        #expect(AppPageHeader.source(.developer, office: .autoUpdate(autoUpdate)) == .developer)
        #expect(AppPageHeader.source(.automatic, office: .microsoftPage) == .automatic)
        #expect(AppPageHeader.source(.appStore, office: .homebrew) == .appStore)
    }

    @Test func anAppInTheTrashSaysHowToResetItsPermissionsOnlyWhereThatWouldResetThem() {
        let long = "Already in the Trash. What it left behind can still go. To reset its privacy permissions, put the app back and uninstall it with Peel."
        let short = "Already in the Trash. What it left behind can still go."
        let gone = { (identifier: String?) in
            InstalledApp(
                url: URL(filePath: "/Users/example/.Trash/Gone.app", directoryHint: .isDirectory),
                bundleIdentifier: identifier, name: "Gone"
            )
        }
        let said = { (app: InstalledApp?, copies: [URL], stays: Bool) in
            AppDetailView.inTheTrash(app, otherCopies: copies, stays: stays).key
        }

        #expect(said(gone("org.example.gone"), [], false) == long)
        #expect(said(gone("org.example.gone"), [URL(filePath: "/Applications/Gone.app")], false) == short)
        #expect(said(gone("org.example.gone"), [], true) == short)
        #expect(said(gone("com.apple.gone"), [], false) == short)
        #expect(said(gone("com.tuguidragos.Peel"), [], false) == short)
        #expect(said(gone(nil), [], false) == short)
        #expect(said(nil, [], false) == short)
    }

    @Test func theResetSheetIsShort() {
        #expect(ResetSheet.changeOfMindNote.key == "The old settings were saved before they were cleared. Put them back from here, or later from Settings > General > Saved Settings, where the copy stays until you move it to the Trash. History will not put the old files back once the app has written new ones in their place.")
        #expect(ResetSheet.privacyNote("Example").key == "Peel clears what %@ was allowed to access, such as the camera or the microphone, so it asks you again. History cannot bring that back.")
        #expect(AppReset.Group.settings.explanation.key == "The app writes these again the next time it opens. A license key or an account it remembered here may go too.")
    }
}
