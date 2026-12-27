import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct FileSearchTextTests {
    @Test func theFiltersNoteIsShort() {
        #expect(FileSearchForm.filtersNote.key == "Peel searches the Spotlight index of the disks of this Mac, not network volumes. Folders, apps, and system files are left out. What apps keep in a Library folder is listed last, and Select Recommended leaves it out.")
    }

    /// VoiceOver hears these in place of "Nothing found.", which is not known while Full Disk Access is missing.
    @Test func anEmptySearchSaysWhatMissingAccessMayHide() {
        var results = FileSearchResults()
        #expect(FileSearchList.message(for: results) == nil)
        results.needsFullDiskAccess = true
        #expect(FileSearchList.message(for: results)?.key == "Without Full Disk Access, files in folders such as Documents may be missing here.")
        results.leftOut = [.excluded: 1]
        #expect(FileSearchList.message(for: results)?.key == "All Results Left Out")
        results.didRun = false
        #expect(FileSearchList.message(for: results)?.key == "Spotlight Didn’t Answer")
    }

    @Test func eachLineOfWhatWasLeftOutIsShortWithWhyInItsCircledI() {
        #expect(LeftOutLines.title(for: .syncs, count: 3).key == "Left out: ^[%lld file](inflect: true) in a place that syncs to your other devices")
        #expect(LeftOutLines.note(for: .syncs)?.key == "Peel never moves what syncs, since moving it to the Trash would also remove it from your other devices.")
        #expect(LeftOutLines.title(for: .protected, count: 3).key == "Left out: ^[%lld file](inflect: true) in places Peel never moves from")
        #expect(LeftOutLines.note(for: .protected)?.key == "Such as macOS itself, Mail, Messages, or a photo library.")
        #expect(LeftOutLines.title(for: .exclusionsNotKnown, count: 3).key == "Left out: ^[%lld file](inflect: true) until Peel can read your exclusions.")
        #expect(LeftOutLines.note(for: .exclusionsNotKnown) == nil)
        #expect(LeftOutLines.note(for: .excluded) == nil)
    }
}
