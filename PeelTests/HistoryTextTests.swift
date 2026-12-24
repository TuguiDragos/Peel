import Foundation
@testable import Peel
import Testing

struct HistoryTextTests {
    @Test func theQuestionBeforeAPutBackIntoAGuardedPlaceSaysHowManyItemsItIsAbout() {
        #expect(
            HistoryDetailView.guardedQuestion(items: 1, places: ["Documents"])
                == "Peel cannot tell whether one item was in Documents before it moved to the Trash, and another program may be sending it there. Put it back only if it was there."
        )
        #expect(
            HistoryDetailView.guardedQuestion(items: 3, places: ["Desktop", "Documents"])
                == "Peel cannot tell whether 3 items were in Desktop and Documents before they moved to the Trash, and another program may be sending them there. Put them back only if they were there."
        )
    }

    @Test func saysToConnectTheDiskForOneItemOrForSeveral() {
        #expect(HistoryDetailView.connectTheDisk(for: 1) == "Connect the disk to put it back from its Trash.")
        #expect(HistoryDetailView.connectTheDisk(for: 2) == "Connect the disk to put them back from its Trash.")
    }

    @Test func forgettingWhatIsOnADiskNotConnectedSpeaksOfOneItemAsOne() {
        #expect(HistoryDetailView.forgettingAway(1) == "History stops listing it. If the disk comes back, what is in its Trash can only be dragged out in Finder.")
        #expect(HistoryDetailView.forgettingAway(2) == "History stops listing them. If the disk comes back, what is in its Trash can only be dragged out in Finder.")
    }

    @Test func theNotesSayWhatFollows() {
        #expect(HistoryList.unreadableNote.key == "Peel removes nothing until it can read History or you start over, so that everything it moves can be put back. Starting over keeps the old file beside the new one, and what it lists comes back only from the Trash in Finder.")
        #expect(HistoryList.journalSetAside.key == "A removal may be missing from History")
        #expect(HistoryList.journalSetAsideNote.key == "Peel could not read its record of a removal under way. Peel kept that file aside. If a removal was cut short, what it moved is in the Trash but is not listed here: you can drag it back out in Finder.")
    }
}
