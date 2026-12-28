import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
private final class Frames {
    var panel = CGRect.zero
    var buttons: [String: CGRect] = [:]
    var detail: CGRect?
}

private extension View {
    func measured(into frames: Frames) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named("page")) } action: { frames.panel = $0 }
            .coordinateSpace(.named("page"))
    }
}

@MainActor
private func button(_ title: String, into frames: Frames) -> some View {
    Button(title) {}
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("page")) } action: { frames.buttons[title] = $0 }
}

@MainActor
private func laidOut(
    _ view: some View, width: CGFloat, frames: Frames, buttons: Int, detail: Bool = false
) async throws -> Frames {
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: width, height: 600), styleMask: [.titled],
        backing: .buffered, defer: true
    )
    window.contentView = NSHostingView(rootView: view.frame(width: width))
    try await until("the panel and its buttons are laid out", pause: .milliseconds(5)) {
        window.layoutIfNeeded()
        return frames.buttons.count >= buttons && !frames.panel.isEmpty && (!detail || frames.detail != nil)
    }
    return frames
}

private let paragraph = "Peel couldn’t look inside /Library/Bluetooth, /Library/Trial and 16 more folders, so something "
    + "may be there that isn’t listed here. Give Peel Full Disk Access so it can read the folders macOS protects."

@MainActor
struct NoticeLayoutTests {
    private func notice(_ detail: String, width: CGFloat) async throws -> Frames {
        let frames = Frames()
        let view = Notice(title: Text(verbatim: "Some folders couldn’t be read"), detail: nil, step: "\(detail)") {
            button("Open System Settings", into: frames)
            button("Reopen Peel", into: frames)
        }
        .measured(into: frames)
        return try await laidOut(view, width: width, frames: frames, buttons: 2)
    }

    @Test func inANarrowColumnTheButtonsShareOneLineInTheMiddle() async throws {
        let frames = try await notice(
            "Peel couldn’t look inside /Library/Bluetooth and 16 more folders, so something may be there that isn’t listed.",
            width: 340
        )
        let settings = try #require(frames.buttons["Open System Settings"])
        let reopen = try #require(frames.buttons["Reopen Peel"])

        #expect(settings.minY == reopen.minY)
        #expect(settings.maxX < reopen.minX)
        #expect(abs((settings.minX + reopen.maxX) / 2 - frames.panel.midX) < 1)
    }

    @Test func aLongStepSendsItsButtonsUnderIt() async throws {
        let frames = try await notice([paragraph, paragraph, paragraph].joined(separator: "\n\n"), width: 900)
        let settings = try #require(frames.buttons["Open System Settings"])
        let reopen = try #require(frames.buttons["Reopen Peel"])

        #expect(settings.minY == reopen.minY)
        #expect(reopen.maxY > frames.panel.maxY - 48)
    }

    @Test func aShortNoticeHasItsButtonsInItsMiddle() async throws {
        let frames = try await notice("Give Peel Full Disk Access.", width: 900)
        let reopen = try #require(frames.buttons["Reopen Peel"])

        #expect(abs(reopen.midY - frames.panel.midY) < 1)
        #expect(abs(reopen.maxX - (frames.panel.maxX - 12)) < 1)
    }

    @Test func aDetailWaitsInTheCircledIRatherThanUnderTheTitle() async throws {
        func panel(_ detail: Text?) async throws -> CGRect {
            let frames = Frames()
            let view = Notice(title: Text(verbatim: "Some folders couldn’t be read"), detail: detail, kind: .note) {
                button("Open System Settings", into: frames)
            }
            .measured(into: frames)
            return try await laidOut(view, width: 600, frames: frames, buttons: 1).panel
        }

        let withDetail = try await panel(Text(verbatim: [paragraph, paragraph].joined(separator: "\n\n")))
        let without = try await panel(nil)

        #expect(withDetail.height == without.height, "the detail took lines under the title")
    }

    @Test func aNoticesCircledIIsCalledMoreInfoSinceItsTitleIsASentence() {
        let note = InfoNote(about: Text(verbatim: "Full Disk Access is off"), detail: Text(verbatim: "Why"), isAlbum: false)

        #expect(note.label == Text("More Info"))
    }

    @Test(arguments: [Notice<EmptyView>.Kind.note, .caution, .problem], [true, false])
    func aPlainNoteHasOneCircledIWhichOpensWhatMoreThereIs(kind: Notice<EmptyView>.Kind, hasMore: Bool) {
        let more = hasMore ? Text(verbatim: "Why") : nil
        let notice = Notice(title: Text(verbatim: "Nothing is listed"), detail: more, kind: kind) { EmptyView() }

        let heard = VoiceOverHears(in: notice, size: CGSize(width: 400, height: 60))

        let mark = kind == .note ? "Info" : "Warning"
        #expect(heard.buttons == (hasMore ? ["More Info"] : []))
        #expect(heard.inOrder == (kind == .note && hasMore ? [] : [mark])
            + ["Nothing is listed"] + (hasMore ? ["More Info"] : []))
    }

    @Test func aStepThatWrapsBesideALongButtonLeavesItInTheMiddle() async throws {
        let frames = Frames()
        let view = Notice(
            title: Text(verbatim: "Peel couldn’t read your exclusions"), detail: nil,
            step: "Peel removes nothing and puts nothing back until it can read your exclusions or you start the list over in Settings."
        ) {
            button("Open Peel Settings", into: frames)
        }
        .measured(into: frames)
        let laid = try await laidOut(view, width: 560, frames: frames, buttons: 1)
        let open = try #require(laid.buttons["Open Peel Settings"])

        #expect(abs(open.midY - frames.panel.midY) < 1)
        #expect(abs(open.maxX - (frames.panel.maxX - 12)) < 1)
    }

    private func waitingNotice(
        copying lines: [String], isAlbum: Bool = false, into frames: Frames = Frames()
    ) -> some View {
        Notice(
            title: Text(verbatim: "Still waiting after a restart"), detail: nil, isAlbum: isAlbum,
            step: "Run this in Terminal, then restart.", commandLines: lines
        ) {
            button("Open Settings", into: frames)
        }
    }

    @Test(arguments: [false, true]) func aCommandToCopyLeavesTheNoticeAsItIsWithoutOne(isAlbum: Bool) async throws {
        func laid(copying lines: [String]) async throws -> Frames {
            let frames = Frames()
            let view = waitingNotice(copying: lines, isAlbum: isAlbum, into: frames).measured(into: frames)
            return try await laidOut(view, width: 600, frames: frames, buttons: 1)
        }
        let alone = try await laid(copying: [])
        let withCommand = try await laid(copying: ["example reset"])
        let before = try #require(alone.buttons["Open Settings"])
        let after = try #require(withCommand.buttons["Open Settings"])

        #expect(abs(after.midY - before.midY) < 1, "the command moved the button of the notice")
        #expect(after.maxX == before.maxX)
        #expect(withCommand.panel.height > alone.panel.height + 20)
    }

    private func panels(in pixels: Rendered, at x: CGFloat) -> [Range<Int>] {
        let column = Int(x * pixels.scale)
        return (0..<pixels.lines).filter { pixels.gray(column, $0) < 254 }.reduce(into: []) { panels, y in
            if let last = panels.last, last.upperBound == y {
                panels[panels.count - 1] = last.lowerBound..<(y + 1)
            } else {
                panels.append(y..<(y + 1))
            }
        }
    }

    @Test func aCommandToCopyStandsInAPanelOfItsOwnUnderTheNoticeWithCopyAtItsEdge() throws {
        let alone = try Rendered(inAWindowOf: waitingNotice(copying: []), width: 600)
        let pixels = try Rendered(inAWindowOf: waitingNotice(copying: ["example reset"]), width: 600)

        #expect(panels(in: alone, at: 28).count == 1)
        let panels = panels(in: pixels, at: 28)
        try #require(panels.count == 2, "\(panels)")
        let middle = (panels[1].lowerBound + panels[1].upperBound) / 2
        let edge = try #require((0..<pixels.columns).last { pixels.gray($0, middle) < 254 })
        let fill = pixels.gray(edge - 2, middle)
        let copy = try #require((0..<edge).last { abs(pixels.gray($0, middle) - fill) > 3 })
        #expect(abs(CGFloat(edge - copy) / pixels.scale - 12) <= 1, "Copy ends \(edge - copy) pixels in")
    }

    @Test func inAGroupedFormACommandToCopyStandsInASectionOfItsOwn() throws {
        func boxes(copying lines: [String]) throws -> Int {
            let form = Form { Section { waitingNotice(copying: lines) } }.groupedForm().frame(height: 200)
            return panels(in: try Rendered(inAWindowOf: form, width: 500), at: 48).count
        }

        #expect(try boxes(copying: []) == 1)
        #expect(try boxes(copying: ["example reset"]) == 2)
    }

    @Test func aNoticeInAGroupedFormStandsInItsSectionsBoxAsARowDoes() throws {
        let form = Form {
            Section { LabeledContent("Kind") { Text(verbatim: "Daemon") } }
            Section { Notice(title: Text(verbatim: "Note"), detail: nil, kind: .note) {} }
        }
        .groupedForm()
        .frame(height: 160)

        let pixels = try Rendered(inAWindowOf: form, width: 360, scale: 2)

        let inked = (0..<pixels.lines).filter { y in (0..<pixels.columns).contains { pixels.gray($0, y) < 90 } }
        let gap = try #require(zip(inked, inked.dropFirst()).first { $1 - $0 > 10 })
        // What lies just before a line's words: the box its row stands in.
        func boxBeforeWords(from top: Int, to bottom: Int) throws -> Int {
            let middle = (top + bottom) / 2
            let first = try #require((0..<pixels.columns).first { pixels.gray($0, middle) < 90 })
            return pixels.gray(first - 8, middle)
        }
        let row = try boxBeforeWords(from: try #require(inked.first), to: gap.0)
        let notice = try boxBeforeWords(from: gap.1, to: try #require(inked.last))
        #expect(abs(row - notice) <= 3, "the notice stands on \(notice), the rows of its section on \(row)")
    }
}

@MainActor
struct UpdatePanelLayoutTests {
    private func panel(_ detail: String, width: CGFloat) async throws -> Frames {
        let frames = Frames()
        let view = UpdatePanel(version: "2.0", notes: .notAskedYet, link: nil) {
            Text(verbatim: detail)
        } action: {
            button("Open Tidewater", into: frames)
        }
        .measured(into: frames)
        return try await laidOut(view, width: width, frames: frames, buttons: 1)
    }

    @Test func inANarrowColumnTheButtonStandsAtTheRightEdge() async throws {
        let frames = try await panel("Tidewater updates itself. Open it and choose Check for Updates in its menu.", width: 340)
        let open = try #require(frames.buttons["Open Tidewater"])

        #expect(abs(open.maxX - (frames.panel.maxX - 12)) < 1)
    }

    @Test func homebrewsUpgradeKeepsItsButtonBesideItsWords() async throws {
        let frames = Frames()
        let view = UpdatePanel(version: "2.0", notes: .notAskedYet, link: nil) {
            SentenceLines("Homebrew has it. Peel can run the upgrade for you.")
        } action: {
            Button(String(localized: AppPageHeader.homebrewUpgrade)) {}
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("page")) } action: {
                    frames.buttons["upgrade"] = $0
                }
        }
        .measured(into: frames)
        let laid = try await laidOut(view, width: 500, frames: frames, buttons: 1)
        let upgrade = try #require(laid.buttons["upgrade"])

        #expect(upgrade.minY < frames.panel.midY)
    }

    @Test func underALongTextTheButtonStandsBelowIt() async throws {
        let frames = try await panel([paragraph, paragraph, paragraph].joined(separator: "\n\n"), width: 900)
        let open = try #require(frames.buttons["Open Tidewater"])

        #expect(abs(open.maxY - (frames.panel.maxY - 12)) < 1)
        #expect(abs(open.maxX - (frames.panel.maxX - 12)) < 1)
    }

    @Test func theNotesAndTheLinkTakeNoLineOfTheirOwn() async throws {
        let site = ReleaseNotesLink(
            url: try #require(URL(string: "https://example.com")), title: "Website", leadsToTheNotes: false
        )
        let notes = try #require(ReleaseNotes("Fixes a crash when the window closes.\n\nAdds a setting.", format: .plainText))
        func height(_ standing: ReleaseNotesMemory.Standing, link: ReleaseNotesLink?) async throws -> CGFloat {
            let frames = Frames()
            let view = UpdatePanel(version: "2.0", notes: standing, link: link) {
                Text(verbatim: "The maker has it. Update from inside the app.")
            } action: {
                button("Open Tidewater", into: frames)
            }
            .measured(into: frames)
            return try await laidOut(view, width: 700, frames: frames, buttons: 1).panel.height
        }
        let alone = try await height(.notAskedYet, link: nil)

        let standings: [ReleaseNotesMemory.Standing] = [
            .found(notes), .onPage(site.url), .notGiven, .unanswered, .notAskedYet,
        ]
        for standing in standings {
            let withLink = try await height(standing, link: site)
            #expect(withLink < alone + 10, "\(standing) took a line of its own")
        }
    }

    @Test(arguments: [1.0, 2.0]) func theTitleItsNotesAndItsLinkAreDrawnOnOneBaseline(scale: CGFloat) throws {
        let site = ReleaseNotesLink(
            url: try #require(URL(string: "https://example.com")), title: "Homepage", leadsToTheNotes: false
        )
        let notes = try #require(ReleaseNotes("Fixes a crash.", format: .plainText))
        let isInk: (Int) -> Bool = { $0 < 200 }
        for standing in [ReleaseNotesMemory.Standing.found(notes), .onPage(site.url), .notGiven, .unanswered] {
            let panel = UpdatePanel(version: "2.0", notes: standing, link: site) {
                Text(verbatim: "The maker has it. Update from inside the app.")
            } action: {
                Button("Open Tidewater") {}
            }
            let image = try Rendered(inAWindowOf: panel, width: 760, scale: scale)
            let words = Int(60 * scale)..<Int(600 * scale)
            let top = try #require((0..<image.lines).first { y in words.contains { isInk(image.gray($0, y)) } })
            let line = top..<top + Int(15 * scale)
            let phrases = image.runs(in: words, line, isInk: isInk).reduce(into: [[Int]]()) { phrases, run in
                if let last = phrases.last?.last, let first = run.first, CGFloat(first - last) < 6 * scale {
                    phrases[phrases.count - 1] += run
                } else {
                    phrases.append(run)
                }
            }
            let baselines = phrases.filter { CGFloat($0.count) > 4 * scale }
                .map { image.baseline(of: $0, in: line, isInk: isInk) }

            #expect(baselines.count >= 3 && Set(baselines).count == 1, "\(standing): \(baselines)")
        }
    }

    @Test func theWordsStayBesideTheMarkAtEveryWidth() async throws {
        func wordsEdge(at width: CGFloat) async throws -> CGFloat {
            let frames = Frames()
            let view = UpdatePanel(version: "2.0", notes: .notAskedYet, link: nil) {
                Text(verbatim: "Homebrew has it in its catalog, but this copy came from elsewhere. Open Tidewater to update.")
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("page")) } action: { frames.detail = $0 }
            } action: {
                button("Open Tidewater", into: frames)
            }
            .measured(into: frames)
            _ = try await laidOut(view, width: width, frames: frames, buttons: 1, detail: true)
            let detail = try #require(frames.detail)
            return detail.minX - frames.panel.minX
        }
        let beside = try await wordsEdge(at: 1400)

        for width in stride(from: 400, through: 1000, by: 20) {
            let edge = try await wordsEdge(at: CGFloat(width))
            #expect(abs(edge - beside) < 0.5, "at \(width) the words stood \(edge - beside) points off the mark")
        }
    }

    @Test func wordsThatWouldFitAloneWrapBesideTheButtonRatherThanSendItUnder() async throws {
        for width in stride(from: 600, through: 720, by: 20) {
            let frames = try await panel(
                "Homebrew has it in its catalog, but this copy came from elsewhere. Open Tidewater to update.",
                width: CGFloat(width)
            )
            let open = try #require(frames.buttons["Open Tidewater"])
            #expect(abs(open.midY - frames.panel.midY) < 1, "at \(width) the button went under the words")
        }
    }
}
