import Foundation

/// Reads HTML into the blocks of release notes, the way a browser lays it out in the large: headings, paragraphs, line
/// breaks, and lists, with bold, italic, code, and https links. What only loads or runs something is left out, and
/// nothing is fetched. No tree is built, so a tag left open costs no more than any other.
struct HTMLNotes {
    /// Left out with what they hold.
    private static let leftOut: Set<String> = [
        "title", "script", "style", "noscript", "template", "noembed", "noframes", "iframe", "object", "svg", "video",
        "audio", "canvas", "form", "button", "select", "textarea",
    ]
    /// What stands on lines of its own, beside headings and lists (html.spec.whatwg.org/multipage/rendering.html).
    private static let separate: Set<String> = [
        "address", "article", "aside", "blockquote", "caption", "center", "dd", "details", "dialog", "div", "dl", "dt",
        "fieldset", "figcaption", "figure", "footer", "header", "hgroup", "hr", "legend", "main", "nav", "p", "pre",
        "search", "section", "summary", "table", "tr",
    ]

    private enum Element {
        case list, item, heading
    }

    /// How many of each are open around the words being read.
    private struct Style {
        var bold = 0
        var italic = 0
        var code = 0
        var link: URL?
    }

    private var blocks: [ReleaseNotes.Block] = []
    private var line = AttributedString()
    /// True where more white space adds nothing: at the start of a line and after a space.
    private var endsInSpace = true
    /// What is open, the innermost last, with the block the words right in it make.
    private var open: [(element: Element, block: (AttributedString) -> ReleaseNotes.Block)] = []
    private var lists = 0
    private var style = Style()
    private var styleAtLineStart = Style()

    static func blocks(of html: String) -> [ReleaseNotes.Block] {
        var notes = HTMLNotes()
        var tokens = HTMLTokens(html)
        while let token = tokens.next() {
            switch token {
            case .text(let text): notes.add(text)
            case .start(let name, _) where leftOut.contains(name): tokens.skip(toTheEndOf: name)
            case .start(let name, let href): notes.start(name, href: href)
            case .end(let name): notes.end(name)
            }
        }
        notes.endLine()
        return notes.blocks
    }

    private mutating func start(_ name: String, href: String?) {
        switch name {
        case "br": breakLine()
        case "td", "th": add(" ")
        case "a": style.link = Self.link(to: href)
        case "b", "strong": style.bold += 1
        case "i", "em": style.italic += 1
        case "code", "tt", "kbd", "samp": style.code += 1
        case "h1", "h2", "h3", "h4", "h5", "h6":
            endHeading()
            endLine()
            open.append((.heading, ReleaseNotes.Block.heading))
        case "li":
            endItem()
            endLine()
            let depth = max(lists - 1, 0)
            open.append((.item, { .item($0, depth: depth) }))
        case "ul", "ol", "menu", "dir":
            endLine()
            open.append((.list, open.last?.block ?? ReleaseNotes.Block.paragraph))
            lists += 1
        default:
            if Self.separate.contains(name) { endLine() }
        }
    }

    private mutating func end(_ name: String) {
        switch name {
        // A browser reads `</br>` as `<br>`.
        case "br": breakLine()
        case "a": style.link = nil
        case "b", "strong": style.bold = max(style.bold - 1, 0)
        case "i", "em": style.italic = max(style.italic - 1, 0)
        case "code", "tt", "kbd", "samp": style.code = max(style.code - 1, 0)
        case "h1", "h2", "h3", "h4", "h5", "h6": endHeading()
        case "li": endItem()
        case "ul", "ol", "menu", "dir":
            guard lists > 0 else { return }
            endItem()
            endBlock()
            open.removeLast()
            lists -= 1
        default:
            if Self.separate.contains(name) { endBlock() }
        }
    }

    private static func link(to address: String?) -> URL? {
        guard let address, let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https"
        else { return nil }
        return url
    }

    private mutating func endHeading() {
        guard open.last?.element == .heading else { return }
        endBlock()
        open.removeLast()
    }

    /// Ends what is open since the last list began, as a new item does with no end tag before it.
    private mutating func endItem() {
        while let last = open.last, last.element != .list {
            endBlock()
            open.removeLast()
        }
    }

    /// Ends the line with the block around it. A bold, an italic, or a link opened there and never closed ends too,
    /// so one forgotten end tag does not reach the rest of the notes.
    private mutating func endBlock() {
        style.bold = min(style.bold, styleAtLineStart.bold)
        style.italic = min(style.italic, styleAtLineStart.italic)
        style.code = min(style.code, styleAtLineStart.code)
        if styleAtLineStart.link == nil { style.link = nil }
        endLine()
    }

    private mutating func endLine() {
        if let words = line.trimmed {
            blocks.append((open.last?.block ?? ReleaseNotes.Block.paragraph)(words))
        }
        line = AttributedString()
        endsInSpace = true
        styleAtLineStart = style
    }

    private mutating func breakLine() {
        if line.characters.last == " " { line.characters.removeLast() }
        line.append(AttributedString("\n", attributes: attributes))
        endsInSpace = true
    }

    /// Adds text as a browser shows it: every run of white space is one space, and none starts a line.
    private mutating func add(_ text: String) {
        var words = String.UnicodeScalarView()
        for character in text.unicodeScalars {
            let isSpace = character.properties.isWhitespace
            if !isSpace { words.append(character) } else if !endsInSpace { words.append(" ") }
            endsInSpace = isSpace
        }
        guard !words.isEmpty else { return }
        line.append(AttributedString(String(words), attributes: attributes))
    }

    private var attributes: AttributeContainer {
        var intent = InlinePresentationIntent()
        if style.bold > 0 { intent.insert(.stronglyEmphasized) }
        if style.italic > 0 { intent.insert(.emphasized) }
        if style.code > 0 { intent.insert(.code) }
        var attributes = AttributeContainer()
        attributes.inlinePresentationIntent = intent.isEmpty ? nil : intent
        attributes.link = style.link
        return attributes
    }
}
