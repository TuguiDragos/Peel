public import Foundation

/// What a release says is new, read once as it comes from its store, its feed, or its notes page.
public struct ReleaseNotes: Sendable, Hashable {
    public enum Format: String, Sendable, Hashable, Codable {
        case plainText
        case markdown
        case html
    }

    /// A block of the notes as they are shown: a heading, a paragraph, or an item of a list nested `depth` deep.
    public enum Block: Sendable, Hashable, Codable {
        case heading(AttributedString)
        case paragraph(AttributedString)
        case item(AttributedString, depth: Int)
    }

    /// The most characters read of one release's notes. A feed or a page can hold a whole history, which the box has no
    /// room for, so the rest stays behind the link.
    static let limit = 20_000
    /// Each list inside another stands further in, and deeper ones would leave their words no room.
    private static let deepest = 6

    public let blocks: [Block]

    /// Nil for notes that show nothing once what cannot be shown is left out: images, scripts and styles.
    public init?(_ text: String, format: Format) {
        blocks = Self.blocks(of: text, format)
        if blocks.isEmpty { return nil }
    }

    static func depth(inLists lists: Int) -> Int {
        min(max(lists - 1, 0), deepest)
    }

    /// Whether a link in the notes stays one. Any but an https one is only its words.
    static func keeps(_ link: URL) -> Bool {
        link.scheme?.lowercased() == "https"
    }

    private static func blocks(of text: String, _ format: Format) -> [Block] {
        // A page can start with the mark of its encoding, which shows nothing.
        let around = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        // One character can hold any number of marks, so its bytes are counted too.
        let read = text.trimmingCharacters(in: around).prefix(limit).utf8.prefix(4 * limit)
        let text = String(decoding: read, as: UTF8.self)
        return switch format {
        case .plainText: plainTextBlocks(text)
        case .markdown: markdownBlocks(text)
        case .html: HTMLNotes.blocks(of: text)
        }
    }

    /// Each line is a paragraph or, after a bullet, a list item, and an indented line goes on with the one above,
    /// the way plain text wraps a long item.
    private static func plainTextBlocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var goesOn = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let words = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if words.isEmpty {
                goesOn = false
            } else if let mark = words.first, "•-*".contains(mark), words.dropFirst().first?.isWhitespace ?? true {
                let item = words.dropFirst().trimmingCharacters(in: .whitespaces)
                if !item.isEmpty {
                    blocks.append(.item(AttributedString(item), depth: 0))
                }
                goesOn = !item.isEmpty
            } else if goesOn, line.first?.isWhitespace == true, let last = blocks.popLast() {
                blocks.append(last.goingOn(with: words))
            } else {
                blocks.append(.paragraph(AttributedString(words)))
                goesOn = true
            }
        }
        return blocks
    }

    private static func markdownBlocks(_ text: String) -> [Block] {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            return plainTextBlocks(text)
        }
        return parsed.runs[\.presentationIntent].compactMap { intent, range in
            var kept = AttributedString()
            for run in parsed[range].runs where run.imageURL == nil {
                var piece = AttributedString(parsed[run.range])
                piece.presentationIntent = nil
                piece.link = run.link.flatMap { keeps($0) ? $0 : nil }
                kept.append(piece)
            }
            guard let words = kept.trimmed else { return nil }
            let kinds = intent?.components.map(\.kind) ?? []
            if kinds.contains(where: { if case .header = $0 { true } else { false } }) {
                return .heading(words)
            }
            if kinds.contains(where: { if case .listItem = $0 { true } else { false } }) {
                let lists = kinds.count { $0 == .orderedList || $0 == .unorderedList }
                return .item(words, depth: depth(inLists: lists))
            }
            return .paragraph(words)
        }
    }
}

extension ReleaseNotes.Block {
    fileprivate var words: AttributedString {
        switch self {
        case .heading(let words), .paragraph(let words), .item(let words, _): words
        }
    }

    /// The block with `words` after its own, as one line wrapped onto the next.
    fileprivate func goingOn(with words: String) -> ReleaseNotes.Block {
        switch self {
        case .heading(let text): .heading(text + AttributedString(" " + words))
        case .paragraph(let text): .paragraph(text + AttributedString(" " + words))
        case .item(let text, let depth): .item(text + AttributedString(" " + words), depth: depth)
        }
    }
}

extension AttributedString {
    /// The text without the white space around it, or nil when nothing else is left.
    var trimmed: AttributedString? {
        let characters = self.characters
        guard let first = characters.firstIndex(where: { !$0.isWhitespace }),
              let last = characters.lastIndex(where: { !$0.isWhitespace })
        else { return nil }
        return AttributedString(self[first...last])
    }
}

extension ReleaseNotes: Codable {
    private enum CodingKeys: CodingKey {
        case blocks, format, text
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let blocks = try container.decodeIfPresent([Block].self, forKey: .blocks) else {
            // Peel 1.4.1 and earlier kept the text as it came.
            let text = try container.decode(String.self, forKey: .text)
            self.blocks = Self.blocks(of: text, try container.decode(Format.self, forKey: .format))
            return
        }
        // Any program of the account can write the file they are kept in.
        guard Self.canBeRead(as: blocks) else {
            throw DecodingError.dataCorruptedError(
                forKey: .blocks, in: container, debugDescription: "no notes are read into these"
            )
        }
        self.blocks = blocks
    }

    private static func canBeRead(as blocks: [Block]) -> Bool {
        let text = blocks.map { String($0.words.characters) }.joined()
        return text.count <= limit && text.utf8.count <= 4 * limit && blocks.allSatisfy { block in
            if case .item(_, let depth) = block, !(0...deepest).contains(depth) { return false }
            return block.words.runs.allSatisfy { $0.link.map(keeps) ?? true }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(blocks, forKey: .blocks)
    }
}
