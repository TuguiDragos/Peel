import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct OrphansTextTests {
    @Test func theStatesAreShortWithTheRestInTheirNote() {
        #expect(OrphanList.ownersUnreadable.key == "Peel cannot read which app owns these files")
        #expect(OrphanList.ownersUnreadableNote.key == "Files you said belong to an app or a tool are listed here again until Peel can read their list or you start it over in the Exclusions tab of Settings.")
        #expect(OrphanList.appsNotKnown.key == "Peel cannot tell which apps are installed")
        #expect(OrphanList.placesUnread(3).key == "It did not read ^[%lld place](inflect: true) where apps are. Nothing is listed, since the files of an app it cannot see would look orphaned.")
        #expect(OrphanDetailView.temporaryCopyNote.key == "It was a temporary copy, such as one an installer opens.")
        #expect(AdministratorItemsView.howToRemove.key == "Only an administrator can move these, and the Peel\u{00A0}helper cannot. To remove one, show it in Finder, drag it to the Trash, and enter an administrator name and password. Finder can delete it for good instead of keeping it in the Trash, and asks first.")
    }

    @Test func aPageNeverSaysNothingClaimsWhatItsBadgeSaysMayBeInUse() {
        func said(_ reason: OrphanConfidence.Reason) -> String? {
            var group = OrphanGroup(identifier: "org.example.tide", items: [])
            group.confidence = OrphanConfidence(level: .unsure, reasons: [reason])
            return OrphanDetailView.nobodyClaims(group)?.key
        }

        for named in [OrphanConfidence.Reason.running("Tide"), .namedLikeAnInstalledApp(name: "Tide"), .loadedByOtherApps] {
            #expect(said(named) == nil)
        }
        #expect(said(.nothingClaimsIt) == "No app installed on this Mac claims these files. A tool, or an app under another name, may still use them.")
        #expect(said(.untouched(months: 14)) == "No app installed on this Mac claims these files.")
    }
}
