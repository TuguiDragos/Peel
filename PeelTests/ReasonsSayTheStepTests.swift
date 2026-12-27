import Foundation
@testable import Peel
import PeelCore
import Testing

struct ReasonsSayTheStepTests {
    /// A reason that stops at what happened leaves the person without the next step, so each says it.
    @Test func eachReasonEndsWithWhatToDo() {
        let needsAPermission = String(localized: "macOS did not allow it and did not say why. Home shows which permissions Peel is missing.")
        let needsHelper = String(localized: "It needs administrator access, which the Peel helper provides. Settings > Helper says what the helper needs.")

        #expect(TrashFailure.Reason.lastCopy.explanation == String(localized: "The copy Peel was keeping has changed or moved since the scan, so this one may be the last, and Peel left it. Scan again to review it."))
        #expect(TrashFailure.Reason.needsAPermission.explanation == needsAPermission)
        #expect(RestoreFailure.needsAPermission.explanation == needsAPermission)
        #expect(TrashFailure.Reason.needsHelper.explanation == needsHelper)
        #expect(RestoreFailure.needsHelper.explanation == needsHelper)
    }

    @Test func whatNoPermissionOfPeelsExplainsLeadsToFinder() {
        #expect(TrashFailure.Reason.notPermitted.explanation(for: 1)
            == String(localized: "macOS did not allow it and did not say why. Drag it to the Trash in Finder."))
        #expect(TrashFailure.Reason.notPermitted.explanation(for: 2)
            == String(localized: "macOS did not allow them and did not say why. Drag them to the Trash in Finder."))
        #expect(TrashFailure.Reason.needsAnAdministrator.explanation(for: 1)
            == String(localized: "It needs administrator access. Drag it to the Trash in Finder, which asks for an administrator name and password, and can delete it for good."))
        #expect(TrashFailure.Reason.needsAnAdministrator.explanation(for: 2)
            == String(localized: "They need administrator access. Drag them to the Trash in Finder, which asks for an administrator name and password, and can delete them for good."))
        #expect(RestoreFailure.notPermitted.explanation(for: 1)
            == String(localized: "macOS did not allow it and did not say why. You can drag it out of the Trash in Finder."))
        #expect(RestoreFailure.notPermitted.explanation(for: 2)
            == String(localized: "macOS did not allow them and did not say why. You can drag them out of the Trash in Finder."))
    }

    @Test func theLinkAndTwoFileReasonsSayWhy() {
        let target = "/Applications/Example.app"

        #expect(TrashFailure.Reason.stillLeadsTo(target).explanation == String(localized: "It is a link that still leads to \(URL(filePath: target).abbreviatedPath), and from this folder the Peel helper removes only links that lead nowhere."))
        #expect(FixedSentence.translated("It still leads to something on this Mac.") == String(localized: "It is a link that still leads to something on this Mac, and from that folder the Peel helper removes only links that lead nowhere."))
        #expect(FixedSentence.translated("Two files declare this job.") == String(localized: "Two files in /Library/LaunchDaemons declare this job, so the Peel helper cannot tell which one to load. Move one of them to the Trash first."))
    }

    @Test func onceRemovePeelHasMovedPeelTheStepsLeadToFinder() {
        for reason in [TrashFailure.Reason.notPermitted, .needsAPermission] {
            #expect(reason.explanationOncePeelIsGone(for: 1, in: nil)
                == "macOS did not allow it and did not say why. Drag it to the Trash in Finder.")
            #expect(reason.explanationOncePeelIsGone(for: 2, in: nil)
                == "macOS did not allow them and did not say why. Drag them to the Trash in Finder.")
        }
        #expect(TrashFailure.Reason.needsHelper.explanationOncePeelIsGone(for: 1, in: nil)
            == "It needs administrator access. Drag it to the Trash in Finder, which asks for an administrator name and password.")
        #expect(TrashFailure.Reason.needsHelper.explanationOncePeelIsGone(for: 2, in: nil)
            == "They need administrator access. Drag them to the Trash in Finder, which asks for an administrator name and password.")
        #expect(TrashFailure.Reason.locked.explanationOncePeelIsGone(for: 1, in: nil)
            == "It is locked. In Finder, choose File > Get Info and deselect Locked, then drag it to the Trash.")
        #expect(TrashFailure.Reason.locked.explanationOncePeelIsGone(for: 2, in: nil)
            == "They are locked. In Finder, choose File > Get Info for each and deselect Locked, then drag them to the Trash.")
        #expect(TrashFailure.Reason.folderLocked.explanationOncePeelIsGone(for: 1, in: nil)
            == "The folder it is in is locked. In Finder, choose File > Get Info for that folder and deselect Locked, then drag it to the Trash.")
        #expect(TrashFailure.Reason.folderLocked.explanationOncePeelIsGone(for: 2, in: nil)
            == "The folder each is in is locked. In Finder, choose File > Get Info for that folder and deselect Locked, then drag them to the Trash.")
        #expect(TrashFailure.Reason.heldOpen(by: ["Example"]).explanationOncePeelIsGone(for: 1, in: nil)
            == "It is in use by Example. Quit Example, then drag it to the Trash in Finder.")
        #expect(TrashFailure.Reason.heldOpenByAJob(by: ["Example"]).explanationOncePeelIsGone(for: 2, in: nil)
            == "They are in use by Example. Quit Example, then drag them to the Trash in Finder.")
        #expect(TrashFailure.Reason.noRoomOnItsDisk.explanationOncePeelIsGone(for: 1, in: nil)
            == TrashFailure.Reason.noRoomOnItsDisk.explanation)
    }
}
