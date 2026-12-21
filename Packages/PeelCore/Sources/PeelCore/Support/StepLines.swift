public import CoreGraphics
import Foundation
import NaturalLanguage

/// Where a notice's step line breaks, as a person would break it: in the fewest lines, at the ends of sentences, then
/// at marks, then between words; never inside a name kept whole, after a short word, or before a last word or two.
public enum StepLines {
    /// How a line may end after a piece.
    public enum Boundary: Sendable, Equatable {
        case sentence, mark, word
        /// Right after a name of macOS kept whole, where a break between words goes first.
        case name
        /// After a word of at most three letters with no mark after it, such as a preposition, a line never ends.
        case never
        /// Where the text breaks its line itself.
        case forced
        case end
    }

    /// A word of the text, a name kept whole by spaces that do not break, or in Chinese and Japanese the characters
    /// between two places a line may break.
    public struct Piece: Sendable, Equatable {
        public let range: Range<String.Index>
        public let boundary: Boundary
        /// How many words it holds, as the system counts them.
        public let words: Int
        public let isFollowedByASpace: Bool
    }

    /// Lines for the pieces, each a range of their indices, and the width of the widest.
    public struct Layout: Sendable, Equatable {
        public let lines: [Range<Int>]
        public let width: CGFloat
    }

    /// The pieces of `text`, which is in `language`.
    public static func pieces(of text: String, language: String?) -> [Piece] {
        let sentenceEnds = Set(endsOfSentences(in: text, language: language))
        let joints = placesBetweenCJK(in: text, language: language)
        let namesEndTheirPhrase = aNameEndsItsPhrase(in: language)
        var wordStarts = startsOfWords(in: text)[...]
        var pieces: [Piece] = []
        var start = text.startIndex
        func close(at end: String.Index, forced: Bool, spaced: Bool) {
            guard start < end else {
                if forced, let last = pieces.indices.last { pieces[last] = pieces[last].ending(.forced) }
                return
            }
            let piece = text[start..<end]
            let boundary: Boundary = forced ? .forced
                : sentenceEnds.contains(end) ? .sentence
                : piece.last.map { ",:;，、：；".contains($0) } == true ? .mark
                : spaced && namesEndTheirPhrase && holdsAName(piece) ? .name
                : isShortWord(piece) ? .never
                : .word
            let before = wordStarts.count
            wordStarts = wordStarts.drop { $0 < end }
            let count = max(before - wordStarts.count, 1)
            pieces.append(Piece(range: start..<end, boundary: boundary, words: count, isFollowedByASpace: spaced))
        }
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if character == " " || character.isNewline {
                close(at: index, forced: character.isNewline, spaced: character == " ")
                start = next
            } else if joints.contains(next) {
                close(at: next, forced: false, spaced: false)
                start = next
            }
            index = next
        }
        close(at: text.endIndex, forced: false, spaced: false)
        if let last = pieces.indices.last { pieces[last] = pieces[last].ending(.end) }
        return pieces
    }

    /// The best lines no wider than `room`, or nil: the fewest, the fewest breaks between words, then at marks, the
    /// fewest of one word, then of two, before a paragraph ends, the most after a name of macOS, the latest breaks.
    public static func lines(of pieces: [Piece], widths: [CGFloat], space: CGFloat, room: CGFloat) -> Layout? {
        guard widths.count == pieces.count else { return nil }
        var best = [Choice?](repeating: nil, count: pieces.count + 1)
        best[pieces.count] = Choice(
            lines: 0, wordBreaks: 0, markBreaks: 0, oneWordLines: 0, twoWordLines: 0, nameBreaks: 0, end: pieces.count,
            width: 0
        )
        for start in pieces.indices.reversed() {
            let startsAParagraph = start == 0 || pieces[start - 1].boundary == .forced
            var width: CGFloat = 0
            var words = 0
            for end in start..<pieces.count {
                if end > start, pieces[end - 1].isFollowedByASpace { width += space }
                width += widths[end]
                words += pieces[end].words
                guard width <= room else { break }
                let boundary = pieces[end].boundary
                let endsAParagraph = boundary == .forced || boundary == .end
                if boundary != .never, !endsAParagraph || startsAParagraph || words > 2, let rest = best[end + 1] {
                    let choice = Choice(
                        lines: rest.lines + 1,
                        wordBreaks: rest.wordBreaks + (boundary == .word || boundary == .name ? 1 : 0),
                        markBreaks: rest.markBreaks + (boundary == .mark ? 1 : 0),
                        oneWordLines: rest.oneWordLines + (!endsAParagraph && words == 1 ? 1 : 0),
                        twoWordLines: rest.twoWordLines + (!endsAParagraph && words == 2 ? 1 : 0),
                        nameBreaks: rest.nameBreaks + (boundary == .name ? 1 : 0),
                        end: end + 1, width: max(width, rest.width)
                    )
                    if best[start].map({ choice.isBetter(than: $0) }) ?? true { best[start] = choice }
                }
                if endsAParagraph { break }
            }
        }
        guard let first = best[0] else { return nil }
        var lines: [Range<Int>] = []
        var start = 0
        while start < pieces.count, let choice = best[start] {
            lines.append(start..<choice.end)
            start = choice.end
        }
        return Layout(lines: lines, width: first.width)
    }

    /// Every layout `lines(of:widths:space:room:)` gives as the room narrows, best first: the best one for a room stays
    /// the best until the room is narrower than its widest line.
    public static func layouts(of pieces: [Piece], widths: [CGFloat], space: CGFloat) -> [Layout] {
        var layouts: [Layout] = []
        var room = CGFloat.infinity
        while let layout = lines(of: pieces, widths: widths, space: space, room: room), layout.width > 0 {
            layouts.append(layout)
            room = layout.width.nextDown
        }
        return layouts
    }

    /// The best lines from a piece on: how many, how they break, where the first ends, and the widest. Two choices that
    /// end their first line alike go on alike, so the later first break is the later breaks.
    private struct Choice {
        let lines: Int
        let wordBreaks: Int
        let markBreaks: Int
        let oneWordLines: Int
        let twoWordLines: Int
        let nameBreaks: Int
        let end: Int
        let width: CGFloat

        func isBetter(than other: Choice) -> Bool {
            if lines != other.lines { return lines < other.lines }
            if wordBreaks != other.wordBreaks { return wordBreaks < other.wordBreaks }
            if markBreaks != other.markBreaks { return markBreaks < other.markBreaks }
            if oneWordLines != other.oneWordLines { return oneWordLines < other.oneWordLines }
            if twoWordLines != other.twoWordLines { return twoWordLines < other.twoWordLines }
            if nameBreaks != other.nameBreaks { return nameBreaks > other.nameBreaks }
            return end > other.end
        }
    }

    /// Whether `piece` holds a name of macOS, which is kept whole with a word joiner between its letters.
    private static func holdsAName(_ piece: Substring) -> Bool {
        piece.contains("\u{2060}")
    }

    /// False where the word a name belongs to comes after it, as Turkish `bölümünde` and Korean `아래에서` do.
    private static func aNameEndsItsPhrase(in language: String?) -> Bool {
        let code = language.flatMap { Locale.Language(identifier: $0).languageCode?.identifier }
        return !["ja", "ko", "tr", "zh"].contains(code ?? "")
    }

    /// A word of at most three letters, in a script that puts spaces between its words, with no mark after it.
    private static func isShortWord(_ piece: Substring) -> Bool {
        guard let last = piece.last, last.isLetter || last.isNumber else { return false }
        return !piece.contains(where: \.isCJK) && piece.filter(\.isLetter).count <= 3
    }

    /// The places between two characters of Chinese or Japanese where the system lets a line break, as the index of
    /// the character after each: `CFStringTokenizer` follows UAX #14, so never before a closing mark such as 、 or 。.
    private static func placesBetweenCJK(in text: String, language: String?) -> Set<String.Index> {
        guard text.contains(where: \.isCJK) else { return [] }
        let length = text.utf16.count
        let tokenizer = CFStringTokenizerCreate(
            nil, text as CFString, CFRange(location: 0, length: length), kCFStringTokenizerUnitLineBreak,
            Locale(identifier: language ?? "en") as CFLocale
        )
        var places = Set<String.Index>()
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let offset = token.location + token.length
            guard offset < length,
                  let place = text.utf16.index(text.utf16.startIndex, offsetBy: offset).samePosition(in: text),
                  place > text.startIndex, text[text.index(before: place)].isCJK, text[place].isCJK
            else { continue }
            places.insert(place)
        }
        return places
    }

    /// Where the sentences of `text` end, before the spaces after them, as the system finds them for `language`. A
    /// letter after the end of a sentence is read as a capital, since macOS starts a sentence in lowercase.
    private static func endsOfSentences(in text: String, language: String?) -> [String.Index] {
        let read = asCapitalsAfterTheEndsOfSentences(text)
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = read
        if let language { tokenizer.setLanguage(NLLanguage(rawValue: language)) }
        return tokenizer.tokens(for: read.startIndex..<read.endIndex).map { sentence in
            let offset = read.distance(from: read.startIndex, to: sentence.upperBound)
            var end = text.index(text.startIndex, offsetBy: offset)
            while end > text.startIndex, text[text.index(before: end)].isWhitespace { end = text.index(before: end) }
            return end
        }
    }

    /// `text` with each lowercase ASCII letter that follows `.`, `!` or `?` and a space made a capital, one character
    /// for one, so the indices stay where they were.
    private static func asCapitalsAfterTheEndsOfSentences(_ text: String) -> String {
        var read = ""
        var mark = false
        var spaceAfterAMark = false
        for character in text {
            let isCapitalized = spaceAfterAMark && character.isASCII && character.isLowercase
            read += isCapitalized ? character.uppercased() : String(character)
            spaceAfterAMark = (mark || spaceAfterAMark) && character.isWhitespace
            mark = ".!?".contains(character)
        }
        return read
    }

    /// Where each word of `text` starts, as the system finds its words.
    private static func startsOfWords(in text: String) -> [String.Index] {
        var starts: [String.Index] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            starts.append(range.lowerBound)
        }
        return starts
    }
}

extension StepLines.Piece {
    fileprivate func ending(_ boundary: StepLines.Boundary) -> Self {
        Self(range: range, boundary: boundary, words: words, isFollowedByASpace: isFollowedByASpace)
    }
}

extension Character {
    /// Han, kana, or the marks and full-width forms of Chinese and Japanese, which put no spaces between words.
    fileprivate var isCJK: Bool {
        unicodeScalars.contains {
            switch $0.value {
            case 0x3000...0x30FF, 0x31F0...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF,
                 0x20000...0x3FFFF: true
            default: false
            }
        }
    }
}
