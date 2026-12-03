import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct UpdatePanelTests {
    @Test func releaseNotesStandsForNotesPeelHasAndALinkToTheNotesForNotesItHasNot() throws {
        let page = try #require(URL(string: "https://example.com/notes"))
        let toTheNotes = ReleaseNotesLink(url: page, title: "Release Notes", leadsToTheNotes: true)
        let elsewhere = ReleaseNotesLink(url: page, title: "Website", leadsToTheNotes: false)
        let notes = try #require(ReleaseNotes(plainText: "Fixes a crash."))
        func line(_ standing: ReleaseNotesMemory.Standing, _ link: ReleaseNotesLink?) -> (NotesMention?, Bool?) {
            let line = standing.line(beside: link)
            return (line.mention, line.link?.leadsToTheNotes)
        }

        #expect(line(.found(notes), toTheNotes) == (.notes(notes), nil))
        #expect(line(.found(notes), elsewhere) == (.notes(notes), false))
        #expect(line(.found(notes), nil) == (.notes(notes), nil))
        #expect(line(.notGiven, toTheNotes) == (nil, true))
        #expect(line(.notGiven, elsewhere) == (.noneCame, false))
        #expect(line(.notGiven, nil) == (.noneCame, nil))
        #expect(line(.unanswered, toTheNotes) == (nil, true))
        #expect(line(.unanswered, elsewhere) == (.unanswered, false))
        #expect(line(.unanswered, nil) == (.unanswered, nil))
        #expect(line(.notAskedYet, elsewhere) == (nil, false))
        #expect(line(.notAskedYet, nil) == (nil, nil))
    }
}
