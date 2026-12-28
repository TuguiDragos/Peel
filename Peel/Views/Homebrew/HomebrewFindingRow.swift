import PeelCore
import SwiftUI

/// A row showing one thing `brew doctor` found.
///
/// The first line of Homebrew's text is the summary, and the lines after it, paths or Homebrew's own sentences, are
/// listed under it. Then come Homebrew's advice and each command it suggests, with a Copy button beside each command.
struct HomebrewFindingRow: View {
    let finding: HomebrewFinding

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .frame(width: 20)
                .besideWords(in: Self.summaryFont)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: summary)
                    .font(Self.summaryFont)
                    .textSelection(.enabled)
                ForEach(Array(details.enumerated()), id: \.offset) { _, line in
                    HomebrewFindingLine(line: line)
                }
                if let remedy = finding.remedy {
                    Text(verbatim: Self.remedy(remedy, above: finding.commands))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 1)
                }
                ForEach(Array(finding.commands.enumerated()), id: \.offset) { _, command in
                    MarksAfterLines(spacing: 8) {
                        Text(verbatim: command)
                            .font(.caption.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: .rect(cornerRadius: 6))
                    } marks: {
                        CopyButton(text: command)
                            .buttonStyle(keptAtRest: .bordered)
                            .controlSize(.small)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private static let summaryFont = Font.callout.weight(.medium)

    private var summary: String { Self.summaryAndDetails(of: finding.text).first ?? finding.text }

    private var details: ArraySlice<String> { Self.summaryAndDetails(of: finding.text).dropFirst() }

    /// The first sentence, then what follows it, a paragraph or a line set in each.
    static func summaryAndDetails(of text: String) -> [String] {
        let lines = lines(of: text).map(\.text)
        guard let first = lines.first, let sentence = first.firstMatch(of: #/^(.+?[.!?])\s+(?=[^a-z])/#) else {
            return lines
        }
        return [String(sentence.1), String(first[sentence.range.upperBound...])] + lines.dropFirst()
    }

    /// Homebrew's advice, above rows with its `commands`: without the list at its end when those rows say all of it.
    static func remedy(_ text: String, above commands: [String]) -> String {
        var lines = lines(of: text)
        let list = lines.reversed().prefix(while: \.isSetIn)
        let isSaidBelow = list.allSatisfy { item in
            commands.contains { $0 == item.text || $0.hasSuffix(" " + item.text) }
        }
        if isSaidBelow, list.count < lines.count { lines.removeLast(list.count) }
        return words(of: lines)
    }

    /// Homebrew's words whole again, without the backticks it puts around commands.
    static func words(_ text: String) -> String { words(of: lines(of: text)) }

    private static func words(of lines: [(text: String, isSetIn: Bool)]) -> String {
        lines.map { $0.isSetIn ? "  " + $0.text : $0.text }.joined(separator: "\n")
            .replacingOccurrences(of: "`", with: "")
    }

    /// Homebrew breaks its lines for Terminal. One at the margin goes on with the one above it, and one set in, such as
    /// a file, a command, or an address, stands on its own.
    private static func lines(of text: String) -> [(text: String, isSetIn: Bool)] {
        var lines: [(text: String, isSetIn: Bool)] = []
        var goesOn = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let words = line.trimmingCharacters(in: .whitespaces)
            let isSetIn = line.first?.isWhitespace == true
            if goesOn, !isSetIn, !words.isEmpty {
                lines[lines.count - 1].text += " " + words
            } else if !words.isEmpty {
                lines.append((words, isSetIn))
            }
            goesOn = !words.isEmpty && !isSetIn
        }
        return lines
    }
}

/// A line of Homebrew's text under a finding's summary, shown whole: it can be a sentence as well as a path.
struct HomebrewFindingLine: View {
    let line: String

    var body: some View {
        Text(verbatim: line)
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}
