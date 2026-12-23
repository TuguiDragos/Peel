import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct NoticeRowLineTests {
    @Test func homebrewsSettingsNotesDrawNoRowLineUnderTheirBoxes() throws {
        let notes = HomebrewSettingsNotes(
            overrides: [.cleansUp], settingsFolders: [], leavesChangesToTerminal: true,
            unreadSettingsFile: URL(filePath: "/Users/Shared/org.example/brew.env")
        )
        #expect(try Self.rowLines(under: notes) == 1)
    }

    @Test func aMakersUninstallerNoticeDrawsNoRowLineUnderItsBox() throws {
        let page = try #require(URL(string: "https://example.com/uninstall"))
        let notice = MakersUninstallerNotice(
            app: "Tidewater",
            uninstaller: MakersUninstaller(maker: "Example", step: .notOnTheMac, instructions: page, removes: nil)
        )
        .environment(HelperModel.notAsking())
        #expect(try Self.rowLines(under: notice) == 1)
    }

    @Test func aNoticeThatBeginsASkeletonDrawsNoRowLineUnderItsBox() throws {
        let notices = SkeletonNotices(rows: SkeletonRow.rows([SkeletonNotice.notLookedInside.rawValue]), begins: true)
            .environment(\.skeletonBeginning, SkeletonBeginning(placement: SkeletonPlacement(), isShown: false))
        #expect(try Self.rowLines(under: notices) == 1)
    }

    /// The row lines of a list holding `notices` and then two rows, which draw the one line between them.
    private static func rowLines(under notices: some View) throws -> Int {
        let list = List {
            notices
            Section {
                Text(verbatim: "Update Homebrew")
                Text(verbatim: "Clean Up")
            }
        }
        .frame(height: 520)
        let pixels = try Rendered(inAWindowOf: list, width: 360, scale: 2)
        let across = Int(Double(pixels.columns) * 0.35)..<Int(Double(pixels.columns) * 0.85)
        // A line is a pixel row unlike the rows two pixels above and below it, the whole way across.
        let lineRows = (2..<pixels.lines - 2).filter { y in
            across.allSatisfy { x in
                abs(pixels.gray(x, y) - pixels.gray(x, y - 2)) > 2 && abs(pixels.gray(x, y) - pixels.gray(x, y + 2)) > 2
            }
        }
        return lineRows.indices.count { $0 == 0 || lineRows[$0] - lineRows[$0 - 1] > 1 }
    }
}
