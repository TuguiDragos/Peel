import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct SentenceLinesTests {
    private static let messages = [
        "The App Store has it. Update from the App Store.",
        "Homebrew has it, but did not install this copy. Update from the app or its homepage.",
        "Homebrew has it. Peel can run the upgrade for you.",
        "The maker has it. Update from inside the app.",
        "Homebrew needs an administrator password for this, and only Terminal can ask for it. Copy the command and run it in Terminal.",
        "Peel upgrades and uninstalls only with a Homebrew where Homebrew installs itself, and the one chosen in Settings is elsewhere. Copy the command, then run it in Terminal.",
        "This account is not an administrator, so `sudo` refuses it and Homebrew stops at the password. The command works from an account that is an administrator and can change this Homebrew.",
    ]

    @Test func inEveryLanguageEachMessageHasTwoSentencesThatBreakOnlyAfterTheirCommas() throws {
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        #expect(languages.count == 18)
        for language in languages {
            let bundle = try #require(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
            for message in Self.messages {
                let words = bundle.localizedString(forKey: message, value: nil, table: nil)
                let sentences = SentenceLines.sentences(of: AttributedString(words)).map { String($0.characters) }
                #expect(sentences.count == 2, "\(language): \(words)")
                #expect(sentences.joined().filter { !$0.isWhitespace } == words.filter { !$0.isWhitespace }, "\(language)")
                for sentence in sentences {
                    for lines in SentenceLines.lines(of: AttributedString(sentence)) {
                        let lines = String(lines.characters).components(separatedBy: "\n")
                        #expect(lines.joined().filter { !$0.isWhitespace } == sentence.filter { !$0.isWhitespace })
                        #expect(lines.dropLast().allSatisfy { ",;:、，；：".contains($0.last ?? " ") }, "\(language): \(lines)")
                    }
                }
            }
        }
    }

    private func size(_ view: some View, width: CGFloat) -> CGSize {
        NSHostingController(rootView: view.font(.callout)).sizeThatFits(in: CGSize(width: width, height: 1000))
    }

    @Test func aSentenceTooLongForItsLineBreaksAtItsCommaRatherThanAnywhere() {
        let words: LocalizedStringResource = """
            Peel upgrades and uninstalls only with a Homebrew where Homebrew installs itself, and the one chosen in \
            Settings is elsewhere. Copy the command, then run it in Terminal.
            """
        let firstPart = size(
            Text(verbatim: "Peel upgrades and uninstalls only with a Homebrew where Homebrew installs itself,"), width: 2000
        )
        let wholeSentence = size(
            Text(verbatim: """
                Peel upgrades and uninstalls only with a Homebrew where Homebrew installs itself, and the one chosen in \
                Settings is elsewhere.
                """),
            width: 2000
        )
        let lines = size(SentenceLines(words), width: (firstPart.width + wholeSentence.width) / 2)

        #expect(lines.height == 3 * firstPart.height)
        #expect(lines.width <= firstPart.width + 1, "the sentence broke where no comma falls")
    }

    @Test func paragraphsKeepABlankLineBetweenThem() {
        let line = size(Text(verbatim: "Copy the command."), width: 2000)
        let paragraphs = size(SentenceLines(paragraphs: ["Copy the command.", "Run it in Terminal."]), width: 2000)

        #expect(paragraphs.height == 3 * line.height)
    }

    @Test func theWordsKeepOneLineWhileItFitsElseEachSentenceBeginsALine() {
        let words: LocalizedStringResource = "Homebrew has it, but did not install this copy. Update from the app or its homepage."
        let oneLine = size(SentenceLines(words), width: 2000)
        let roomy = size(SentenceLines(words), width: oneLine.width + 1)
        let tight = size(SentenceLines(words), width: oneLine.width - 20)
        let wrapped = size(Text(words), width: oneLine.width - 20)

        #expect(roomy.height == oneLine.height)
        #expect(tight.height == wrapped.height)
        #expect(tight.width < wrapped.width - 100, "a sentence broke where the next could have begun")
    }
}
