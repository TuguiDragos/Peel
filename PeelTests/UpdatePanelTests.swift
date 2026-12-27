import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct UpdatePanelTests {
    @Test func releaseNotesStandsForNotesPeelHasAndALinkToTheNotesForNotesItHasNot() throws {
        let page = try #require(URL(string: "https://example.com/notes"))
        let toTheNotes = ReleaseNotesLink(url: page, title: "Release Notes", leadsToTheNotes: true)
        let elsewhere = ReleaseNotesLink(url: page, title: "Website", leadsToTheNotes: false)
        let notes = try #require(ReleaseNotes("Fixes a crash.", format: .plainText))
        func line(_ standing: ReleaseNotesMemory.Standing, _ link: ReleaseNotesLink?) -> (NotesMention?, Bool?) {
            let line = standing.line(beside: link)
            return (line.mention, line.link?.leadsToTheNotes)
        }

        #expect(line(.found(notes), toTheNotes) == (.notes(notes), nil))
        #expect(line(.found(notes), elsewhere) == (.notes(notes), false))
        #expect(line(.found(notes), nil) == (.notes(notes), nil))
        #expect(line(.onPage(page), toTheNotes) == (nil, true))
        #expect(line(.onPage(page), elsewhere) == (.onPage(page), false))
        #expect(line(.notGiven, toTheNotes) == (nil, true))
        #expect(line(.notGiven, elsewhere) == (.noneCame, false))
        #expect(line(.notGiven, nil) == (.noneCame, nil))
        #expect(line(.unanswered, toTheNotes) == (nil, true))
        #expect(line(.unanswered, elsewhere) == (.unanswered, false))
        #expect(line(.unanswered, nil) == (.unanswered, nil))
        #expect(line(.notAskedYet, elsewhere) == (nil, false))
        #expect(line(.notAskedYet, nil) == (nil, nil))
    }

    @Test func theNotesStandOnThePageFromItsFirstFrame() throws {
        let notes = try #require(ReleaseNotes("<ul><li>New search</li><li>Fixed a crash</li></ul>", format: .html))
        let page = NSHostingView(rootView: ReleaseNotesView(notes: notes, version: "2.0").frame(width: 400))

        #expect(page.fittingSize.height > 20)
    }

    @Test func anItemNestedThousandsDeepStillReadsOnItsLine() throws {
        func height(_ lists: Int) throws -> CGFloat {
            let html = String(repeating: "<ul>", count: lists) + "<li>Fixed a crash"
            let notes = try #require(ReleaseNotes(html, format: .html))
            return NSHostingView(rootView: ReleaseNotesView(notes: notes, version: "2.0").frame(width: 400))
                .fittingSize.height
        }

        #expect(try height(4_000) == height(1))
    }
}
