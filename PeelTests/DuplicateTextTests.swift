import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct DuplicateTextTests {
    @Test func theFoldersNoteSaysWhatMakesACopyInAFewSentences() {
        #expect(DuplicateScanForm.foldersNote.key == "Peel compares files by their full contents, and a folder is a copy only when every file in it matches. Repositories, projects, node_modules, and libraries such as Photos are left alone. A copy with its own tags or comment, or one that syncs, is never moved.")
    }

    @Test func theCheckboxThatKeepsAFolderNamesIt() {
        #expect(String(localized: DuplicateScanForm.keepName(of: "Films")) == "Keep the copies in Films")
    }

    @Test func theNoteOverTheCopiesSaysWhatStaysMeansOnlyWhereSomeStay() {
        #expect(DuplicateGroupView.staysNote(for: [nil, nil]) == nil)
        #expect(DuplicateGroupView.staysNote(for: [.inTheCloud, .inTheCloud]) == nil)
        #expect(DuplicateGroupView.staysNote(for: [nil, .holdsWhatAToolKeeps, .inAFolderYouKeep])?.key
            == "A copy marked Stays is never moved. Click its symbol to see why.")
    }

    @Test func thePageSaysWhyEveryCopyOfAGroupStays() throws {
        func scan(_ copies: [(HoldBack, CopyKeeper?)], unreadable: [URL] = []) -> DuplicateScan {
            let files = copies.enumerated().map { index, copy in
                DuplicateFile(
                    url: URL(filePath: "/Users/me/\(index)"), size: 1, reclaimableSize: 1, allocatedSize: 1,
                    identity: FileIdentity(stat()), heldBack: copy.0, keptBy: copy.1
                )
            }
            return DuplicateScan(groups: [DuplicateGroup(id: "a", files: files)], unreadableLocations: unreadable)
                .judged(keeping: [])
        }
        let vault = scan(
            [(.holdsWhatAToolKeeps, .app(.zotero)), (.holdsWhatAToolKeeps, .app(.obsidian))],
            unreadable: [URL(filePath: "/Users/me/Locked")]
        )
        #expect(DuplicateList.whyEveryCopyStays(in: try #require(vault.leftOut))
            == "A copy stays where an app or a tool looks for it by name: Obsidian and Zotero.")
        #expect(DuplicateList.summary(of: vault, found: nil).map { String($0.characters) }
            == "Peel couldn’t look in 1 folder. Left out: 1 group in which every copy stays")
        #expect(DuplicateList.summary(of: DuplicateScan(groups: [], unreadableLocations: []), found: nil) == nil)
        let mixed = scan([(.inTheCloud, nil), (.inAFolderYouKeep, nil), (.locked, nil), (.inALockedFolder, nil)])
        #expect(DuplicateList.whyEveryCopyStays(in: try #require(mixed.leftOut)) == """
            A copy stays in a folder whose copies you keep, as you chose in Scan Settings.
            A copy that syncs to your other devices stays.
            A copy that nothing can move stays, such as one that is locked or on a disk that can only be read.
            """)
    }

    @Test func thePageSaysHowManyFilesItCouldNotRead() {
        #expect(DuplicateList.leftOut(2).key == "Peel left out ^[%lld file](inflect: true) it could not read.")
    }
}
