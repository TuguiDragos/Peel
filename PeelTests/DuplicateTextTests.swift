import Foundation
@testable import Peel
import PeelCore
import Testing

struct DuplicateTextTests {
    @Test func theFoldersNoteSaysWhatMakesACopyInAFewSentences() {
        #expect(DuplicateScanForm.foldersNote.key == "Peel compares files by their full contents, and a folder is a copy only when every file in it matches. Repositories, projects, node_modules, and libraries such as Photos are left alone. A copy with its own tags or comment, or one that syncs, is never moved.")
    }

    @Test func theNoteOverTheCopiesSaysWhatStaysMeansOnlyWhereSomeStay() {
        #expect(DuplicateGroupView.staysNote(for: [nil, nil]) == nil)
        #expect(DuplicateGroupView.staysNote(for: [.inTheCloud, .inTheCloud]) == nil)
        #expect(DuplicateGroupView.staysNote(for: [nil, .holdsWhatAToolKeeps, .inAFolderYouKeep])?.key
            == "A copy marked Stays is never moved. Click its symbol to see why.")
    }

    @Test func thePageSaysHowManyFilesItCouldNotRead() {
        #expect(DuplicateList.leftOut(2).key == "Peel left out ^[%lld file](inflect: true) it could not read.")
    }
}
