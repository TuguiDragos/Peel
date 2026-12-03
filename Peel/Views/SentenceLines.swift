import SwiftUI

/// Words on one line while they fit there, else each sentence on a line of its own, and a sentence too long for its
/// line broken after its commas, so a line breaks inside a sentence only where no comma lets it fit. Paragraphs keep
/// a blank line between them.
struct SentenceLines: View {
    private let paragraphs: [AttributedString]

    init(_ words: LocalizedStringResource) {
        paragraphs = [AttributedString(localized: words)]
    }

    init(paragraphs: [LocalizedStringResource]) {
        self.paragraphs = paragraphs.map { AttributedString(localized: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(paragraphs.indices, id: \.self) { index in
                if index > 0 {
                    Text(verbatim: " ")
                        .accessibilityHidden(true)
                }
                ViewThatFits(in: .horizontal) {
                    Text(paragraphs[index])
                    eachSentenceOnALine(paragraphs[index])
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func eachSentenceOnALine(_ paragraph: AttributedString) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Self.sentences(of: paragraph).enumerated()), id: \.offset) { _, sentence in
                ViewThatFits(in: .horizontal) {
                    ForEach(Array(Self.lines(of: sentence).enumerated()), id: \.offset) { _, lines in
                        Text(lines)
                    }
                }
            }
        }
    }

    /// The paragraph's sentences, found by macOS's own rules for every language, without the spaces between them.
    static func sentences(of paragraph: AttributedString) -> [AttributedString] {
        let words = String(paragraph.characters)
        var starts: [Int] = []
        words.enumerateSubstrings(in: words.startIndex..., options: .bySentences) { _, sentence, _, _ in
            starts.append(words.distance(from: words.startIndex, to: sentence.lowerBound))
        }
        let characters = Array(words)
        return zip([0] + starts.dropFirst(), starts.dropFirst() + [characters.count]).map { start, end in
            var end = end
            while end > start, characters[end - 1].isWhitespace { end -= 1 }
            return AttributedString(paragraph[paragraph.characters.index(paragraph.startIndex, offsetBy: start)
                ..< paragraph.characters.index(paragraph.startIndex, offsetBy: end)])
        }
    }

    /// The sentence whole, then broken after one, two or three of its commas, the fewest breaks first and the most
    /// even lines first among those, then whole again, which is what shows when none of them fits.
    static func lines(of sentence: AttributedString) -> [AttributedString] {
        let characters = Array(sentence.characters)
        let breaks: [Range<Int>] = characters.indices.compactMap { index in
            let next = characters[(index + 1)...].firstIndex { !$0.isWhitespace } ?? characters.count
            guard next < characters.count else { return nil }
            switch characters[index] {
            case ",", ";", ":": return next > index + 1 ? index + 1 ..< next : nil
            case "、", "，", "；", "：": return index + 1 ..< next
            default: return nil
            }
        }
        guard !breaks.isEmpty else { return [sentence] }
        var choices: [[Range<Int>]] = [[]]
        for cut in breaks {
            choices += choices.filter { $0.count < 3 }.map { $0 + [cut] }
        }
        func longestLine(_ cuts: [Range<Int>]) -> Int {
            zip([0] + cuts.map(\.upperBound), cuts.map(\.lowerBound) + [characters.count]).map { $1 - $0 }.max() ?? 0
        }
        let broken = choices.dropFirst()
            .sorted { ($0.count, longestLine($0), -$0[0].lowerBound) < ($1.count, longestLine($1), -$1[0].lowerBound) }
            .map { cuts in
                cuts.reversed().reduce(into: sentence) { lines, cut in
                    lines.replaceSubrange(
                        lines.characters.index(lines.startIndex, offsetBy: cut.lowerBound)
                            ..< lines.characters.index(lines.startIndex, offsetBy: cut.upperBound),
                        with: AttributedString("\n")
                    )
                }
            }
        return [sentence] + broken + [sentence]
    }
}
