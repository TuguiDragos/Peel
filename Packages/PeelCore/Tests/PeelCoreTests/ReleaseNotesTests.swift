import Foundation
@testable import PeelCore
import Testing

struct ReleaseNotesTests {
    /// Each block as one line: its kind, a list item's depth, and its words.
    private func outline(_ html: String) -> [String] {
        outline(ReleaseNotes(html, format: .html))
    }

    private func outline(_ notes: ReleaseNotes?) -> [String] {
        (notes?.blocks ?? []).map { block in
            switch block {
            case .heading(let text): "h " + String(text.characters)
            case .paragraph(let text): "p " + String(text.characters)
            case .item(let text, let depth): "i\(depth) " + String(text.characters)
            }
        }
    }

    private func links(_ notes: ReleaseNotes?) -> [URL] {
        (notes?.blocks ?? []).flatMap { block -> [URL] in
            let text = switch block {
            case .heading(let text), .paragraph(let text), .item(let text, _): text
            }
            return text.runs.compactMap(\.link)
        }
    }

    @Test func readsPlainTextLineByLine() {
        let notes = ReleaseNotes("What’s new:\n\n• Faster search\n- Fixed a crash\n\nThanks for using it!", format: .plainText)

        #expect(outline(notes) == ["p What’s new:", "i0 Faster search", "i0 Fixed a crash", "p Thanks for using it!"])
    }

    @Test func joinsTheIndentedLinesThatContinueAnItem() {
        let text = "Bug Fixes:\r\n- Fixed the API not reporting\n  hyperlinks.\n- Fixed a crash\n- \nLine one\nLine two"

        #expect(outline(ReleaseNotes(text, format: .plainText)) == [
            "p Bug Fixes:", "i0 Fixed the API not reporting hyperlinks.", "i0 Fixed a crash", "p Line one", "p Line two",
        ])
    }

    @Test func readsMarkdownBlocksAndKeepsOnlySecureLinks() {
        let markdown = """
        ## 2.0

        A new **search**.

        - One
          - Nested
        - [Site](HTTPS://example.com) and [script](javascript:alert(1)) and [plain](http://example.com)

        ![Tracker](https://example.com/pixel.png)
        """

        let notes = ReleaseNotes(markdown, format: .markdown)

        #expect(outline(notes) == ["h 2.0", "p A new search.", "i0 One", "i1 Nested", "i0 Site and script and plain"])
        #expect(links(notes) == [URL(string: "HTTPS://example.com")!])
    }

    @Test func readsHTMLBlocksAndLeavesOutWhatWouldLoadOrRun() {
        let html = """
        <h2>New</h2><p>Fast <b>search</b>.<br>Second line</p>
        <ul><li>One<ul><li>Two</li></ul></li>
        <li><a href="https://example.com">Site</a> and <a href="http://example.com">plain</a></li></ul>
        <script>alert(1)</script><style>p { color: red }</style><img src="https://example.com/pixel.gif">
        """

        let notes = ReleaseNotes(html, format: .html)

        #expect(outline(notes) == ["h New", "p Fast search.\nSecond line", "i0 One", "i1 Two", "i0 Site and plain"])
        #expect(links(notes) == [URL(string: "https://example.com")!])
    }

    /// Each block's runs with what they carry: `b` strong, `i` emphasized, `c` code, `l` a link.
    private func styles(_ html: String) -> [String] {
        (ReleaseNotes(html, format: .html)?.blocks ?? []).map { block in
            let text = switch block {
            case .heading(let text), .paragraph(let text), .item(let text, _): text
            }
            return text.runs.map { run in
                let intent = run.inlinePresentationIntent ?? []
                let marks = (intent.contains(.stronglyEmphasized) ? "b" : "") + (intent.contains(.emphasized) ? "i" : "")
                    + (intent.contains(.code) ? "c" : "") + (run.link == nil ? "" : "l")
                return "[\(marks)]" + String(text[run.range].characters)
            }.joined()
        }
    }

    @Test func readsNestedBlocksInTheOrderAndStyleABrowserShowsThem() {
        let html = """
        Before<div>In <b>bold <i>both <a href="https://example.com/a">linked</a></i></b> after<h3>Head <code>code</code></h3>
        tail<ol><li>One <em>more</em><ul><li>Two<blockquote>Quoted<br>line</blockquote>rest</li><li>Three</li></ul>
        end</li><li><p>Four</p><p>Five</p></li></ol><table><tr><td>Cell</td><td><strong>Next</strong></td></tr></table>
        <iframe src="https://example.com">hidden <b>too</b></iframe></div>After
        """

        #expect(outline(html) == [
            "p Before", "p In bold both linked after", "h Head code", "p tail", "i0 One more", "i1 Two", "i1 Quoted\nline",
            "i1 rest", "i1 Three", "i0 end", "i0 Four", "i0 Five", "p Cell Next", "p After",
        ])
        #expect(styles(html) == [
            "[]Before", "[]In [b]bold [bi]both [bil]linked[] after", "[]Head [c]code", "[]tail", "[]One [i]more", "[]Two",
            "[]Quoted\nline", "[]rest", "[]Three", "[]end", "[]Four", "[]Five", "[]Cell [b]Next", "[]After",
        ])
    }

    @Test(arguments: ["<ul><li>", "<div>", "<dl>", "<blockquote>", "<q>"])
    func readsNotesNestedAsDeepAsTheLimitAllows(tags: String) {
        let levels = (ReleaseNotes.limit - 5) / tags.count
        let html = String(repeating: tags, count: levels) + "words"

        #expect(outline(html) == [tags == "<ul><li>" ? "i6 words" : "p words"])
    }

    /// macOS's own reader took minutes over the first two: it opens a `<font>` left open again in every block.
    @Test(arguments: [
        "<font><ul>", "<font><p>", "<ul><li>", "<ul><h1></ul>", "</b><i>", "<a href=\"", "<!--", "<svg>", "</", "&", "&#1",
    ])
    func readsHTMLInTheTimeItsLengthTakes(repeated: String) {
        let html = String(repeating: repeated, count: ReleaseNotes.limit / repeated.count)

        let took = processorTime { _ = ReleaseNotes(html, format: .html) }

        #expect(took < .seconds(1))
    }

    @Test(arguments: [
        ("<ul><li>One<li>Two<ul><li>Three</ul><li>Four</ul>Five", ["i0 One", "i0 Two", "i1 Three", "i0 Four", "p Five"]),
        ("<li>One</li>Two<ul>Three<li>Four</ul></ul>Five", ["i0 One", "p Two", "p Three", "i0 Four", "p Five"]),
        ("<p>One<p>Two </br> three</p><h2>Four</h3>Five", ["p One", "p Two\nthree", "h Four", "p Five"]),
        ("a < b, 5<6 & c</ li>, d<", ["p a < b, 5<6 & c, d"]),
        ("One<!-- two > --> three<!-->, four<!-- five", ["p One three, four"]),
        ("<table><tr><th>One<th>Two<tr><td>Three</table>", ["p One Two", "p Three"]),
        ("<details><summary>One</summary>Two</details><center>Three</center>Four", ["p One", "p Two", "p Three", "p Four"]),
        ("One<input value=x> two<video>three</video><SVG><style></style>four</SVG >", ["p One two"]),
        (
            "\u{FEFF}<?xml version=\"1.0\"?><!DOCTYPE html><html><head><title>One</title></head><body><h1>Two</h1></html>",
            ["h Two"]
        ),
    ])
    func readsHTMLTheWayABrowserMendsIt(html: String, shown: [String]) {
        #expect(outline(html) == shown)
    }

    @Test func aListNestedThousandsDeepStandsNoFurtherInThanItsWordsHaveRoom() {
        let deepest = ReleaseNotes.Block.item(AttributedString("Fixed a crash"), depth: 6)
        let html = String(repeating: "<ul>", count: 4_000) + "<li>Fixed a crash"
        let markdown = (0..<40).map { String(repeating: "  ", count: $0) + "- " + "Level \($0)" }.joined(separator: "\n")

        #expect(ReleaseNotes(html, format: .html)?.blocks == [deepest])
        let depths = ReleaseNotes(markdown, format: .markdown)?.blocks.map { block in
            if case .item(_, let depth) = block { depth } else { -1 }
        }
        #expect(depths?.prefix(8) == [0, 1, 2, 3, 4, 5, 6, 6])
        #expect(depths?.max() == 6)
    }

    @Test func aStyleLeftOpenEndsWithItsBlock() {
        #expect(styles("<p>One <b>two</p><p>three</p>") == ["[]One [b]two", "[]three"])
        #expect(styles("<ul><li>One <i>two<i><li>three</ul>") == ["[]One [i]two", "[]three"])
        #expect(styles("<b><p>One</p><p>two</p></b>three") == ["[b]One", "[b]two", "[]three"])
        #expect(styles("<p><b>One <i>two</b> three</i> four") == ["[b]One [bi]two[i] three[] four"])
    }

    @Test func readsAnAddressHoweverItIsQuoted() {
        let html = """
        <a href='https://example.com/1'>1</a> <A HREF = https://example.com/2>2</A> <a id=x\nhref=" HTTPS://example.com/3 ">3</a>
        <a title="a > b" href="https://example.com/?a=1&amp;b=2&copy=3" href="https://example.com/no">4</a>
        <a href="javascript:alert(1)">5</a> <a href="/6">6</a> <a>7</a>
        """

        #expect(links(ReleaseNotes(html, format: .html)).map(\.absoluteString) == [
            "https://example.com/1", "https://example.com/2", "HTTPS://example.com/3", "https://example.com/?a=1&b=2&copy=3",
        ])
    }

    @Test func readsTheCharactersHTMLWritesByNameAndByNumber() {
        let html = "&ldquo;One&rdquo; &uuml; &#8217;&#x2019;&#146 &nbsp&copy 2026 R&D &unknown; &#0;&#xFFFFFFFFF;"

        #expect(outline(html) == ["p \u{201C}One\u{201D} ü \u{2019}\u{2019}\u{2019} © 2026 R&D &unknown; \u{FFFD}\u{FFFD}"])
    }

    /// Two of macOS's own are older than the standard's, and two it leaves out.
    @Test func eachCharacterNameIsTheOneMacOSReads() throws {
        let names = HTMLNames.characters.filter { !["lang", "rang", "zwj", "zwnj"].contains($0.key) }.sorted { $0.key < $1.key }
        let html = names.map { "<p>[&\($0.key);]</p>" }.joined()

        let read = try XMLDocument(xmlString: html, options: .documentTidyHTML).nodes(forXPath: "//p").map(\.stringValue)

        #expect(names.count == 249 && read == names.map { "[\($0.value)]\n" })
    }

    @Test func keepsWhatItReadAndNotTheText() throws {
        let html = "<h2>New</h2><p>Fast <b>search</b></p><ul><li><a href=\"https://example.com\">Site</a></li></ul>"
        let notes = try #require(ReleaseNotes(html, format: .html))

        let kept = try JSONEncoder().encode(notes)

        #expect(try JSONDecoder().decode(ReleaseNotes.self, from: kept) == notes)
        #expect(!String(decoding: kept, as: UTF8.self).contains("<"))
    }

    /// Any program of the account can write the file they are kept in.
    @Test func believesNoKeptNotesThatNoReaderGives() throws {
        func kept(_ words: AttributedString) throws -> Data {
            try JSONEncoder().encode(["blocks": [ReleaseNotes.Block.paragraph(words)]])
        }
        var linked = AttributedString("Site")
        linked.link = URL(string: "https://example.com")
        #expect(try JSONDecoder().decode(ReleaseNotes.self, from: kept(linked)).blocks == [.paragraph(linked)])

        linked.link = URL(string: "smb://example.com/share")
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ReleaseNotes.self, from: kept(linked)) }

        let long = AttributedString(String(repeating: "a", count: ReleaseNotes.limit + 1))
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ReleaseNotes.self, from: kept(long)) }

        let marked = AttributedString("e" + String(repeating: "\u{301}", count: 2 * ReleaseNotes.limit))
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ReleaseNotes.self, from: kept(marked)) }
        for depth in [-1, 4_000] {
            let block = ReleaseNotes.Block.item(AttributedString("Fixed a crash"), depth: depth)
            let kept = try JSONEncoder().encode(["blocks": [block]])
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(ReleaseNotes.self, from: kept) }
        }
    }

    @Test func readsTheNotesAnEarlierPeelKept() throws {
        let html = "<ul><li>New search</li></ul>" + String(repeating: " word", count: ReleaseNotes.limit)
        let kept = try JSONEncoder().encode(["format": "html", "text": html])

        let notes = try JSONDecoder().decode(ReleaseNotes.self, from: kept)

        #expect(notes == ReleaseNotes(html, format: .html))
        #expect(outline(notes).first == "i0 New search")
    }

    @Test func boundsTheBytesOfCharactersThatCarryManyMarks() {
        let marked = "e" + String(repeating: "\u{301}", count: 100)

        let shown = outline(ReleaseNotes(String(repeating: marked, count: 2_000), format: .plainText)).joined()

        #expect((1...5 * ReleaseNotes.limit).contains(shown.utf8.count))
    }

    @Test func readsTextBesideBlocksInAnAppcastsDescription() {
        let html = "v2.0.2: Fixes a couple of issues <p>v2.0:</p> <ul> <li>The UI has been redesigned</li> </ul>"

        #expect(outline(ReleaseNotes(html, format: .html)) == ["p v2.0.2: Fixes a couple of issues", "p v2.0:", "i0 The UI has been redesigned"])
    }

    @Test func readsHTMLWrittenInAnyLanguage() {
        #expect(outline(ReleaseNotes("<p>Café déjà vu, 日本語, Ελληνικά</p>", format: .html)) == ["p Café déjà vu, 日本語, Ελληνικά"])
    }

    @Test func readsNoEntityAPageDeclares() {
        let laughs = (1...5).map { level in
            "<!ENTITY l\(level) \"" + String(repeating: "&l\(level - 1);", count: 10) + "\">"
        }.joined()
        let bomb = "<!DOCTYPE html [<!ENTITY l0 \"laugh\">\(laughs)]><p>&l5;</p>"
        let outside = "<!DOCTYPE html [<!ENTITY secret SYSTEM \"file:///etc/passwd\">]><p>Notes &secret;</p>"

        let words = outline(bomb) + outline(outside)
        #expect(words.joined().count < 100)
        #expect(!words.joined().contains("root"))
    }

    @Test func readsTextWithNoTagAsAParagraph() {
        #expect(outline(ReleaseNotes("New   search\nand more", format: .html)) == ["p New search and more"])
    }

    @Test func keepsNothingFromNotesWithNoWords() {
        #expect(ReleaseNotes(" \n\t", format: .plainText) == nil)
        #expect(ReleaseNotes("<p> </p><img src=\"https://example.com/a.png\">", format: .html) == nil)
        #expect(ReleaseNotes("![Screenshot](https://example.com/a.png)", format: .markdown) == nil)
    }

    @Test func keepsAtMostTheLimit() {
        let long = String(repeating: "word ", count: ReleaseNotes.limit)

        #expect(outline(ReleaseNotes(long, format: .plainText)) == ["p " + long.prefix(ReleaseNotes.limit - 1)])
    }
}
