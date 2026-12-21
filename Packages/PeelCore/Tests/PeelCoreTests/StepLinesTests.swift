import CoreGraphics
@testable import PeelCore
import Testing

struct StepLinesTests {
    /// The lines of `text` in a room `room` characters wide, a character and a space each one wide, a word joiner none.
    private func lines(_ text: String, room: Int, language: String = "en") -> [String]? {
        let pieces = StepLines.pieces(of: text, language: language)
        let widths = pieces.map { CGFloat(text[$0.range].filter { $0 != "\u{2060}" }.count) }
        return StepLines.lines(of: pieces, widths: widths, space: 1, room: CGFloat(room))?.lines.map {
            String(text[pieces[$0.lowerBound].range.lowerBound..<pieces[$0.upperBound - 1].range.upperBound])
        }
    }

    @Test func aStepThatFitsStaysWhole() {
        let step = "Repair installs the helper that matches this version of Peel."
        #expect(lines(step, room: 80) == [step])
    }

    @Test func twoSentencesBreakWhereTheFirstEnds() {
        let first = "Turn on Peel under App Management, or add it with +."
        let second = "Then click Quit and try again."
        #expect(lines(first + " " + second, room: 60) == [first, second])
    }

    @Test func aSentenceBreaksAtItsCommaBeforeItBreaksBetweenWords() {
        #expect(lines("In the list that opens, under Background App Activity, turn on the switch beside Peel.", room: 60) == [
            "In the list that opens, under Background App Activity,", "turn on the switch beside Peel.",
        ])
    }

    @Test func theFewestLinesComeBeforeTheMarks() {
        #expect(lines("Aaaa bbbb cccc, dddd eeee ffff, gggg hhhh iiii jjjj.", room: 30) == [
            "Aaaa bbbb cccc, dddd eeee", "ffff, gggg hhhh iiii jjjj.",
        ])
    }

    @Test func aShortWordNeverEndsALine() {
        #expect(lines("Aaaaa bbbbb und ccccc auf ddddd eeeee.", room: 20) == ["Aaaaa bbbbb", "und ccccc", "auf ddddd eeeee."])
        let russian = "Если Вы выбрали папки, Peel его не получил. Попробуйте еще раз и нажмите кнопку."
        for room in 30...60 {
            #expect(lines(russian, room: room, language: "ru")?.contains { $0.hasSuffix(" не") || $0.hasSuffix(" и") } != true)
        }
    }

    @Test func aNameKeptWholeIsNeverBroken() {
        let name = "Turn\u{00A0}On\u{00A0}Full\u{00A0}Disk\u{00A0}Access"
        #expect(lines("Click \(name) and then restart the Mac.", room: 25) == ["Click", name, "and then restart the Mac."])
    }

    @Test func aBreakBetweenWordsComesRightAfterANameThatEndsItsPhrase() {
        let name = "Xxxx\u{00A0}Yyyy".map(String.init).joined(separator: "\u{2060}")
        let step = "Aaaa bbbb \(name) cccc dddd eeee ffff."
        #expect(lines(step, room: 30) == ["Aaaa bbbb \(name)", "cccc dddd eeee ffff."])
        #expect(lines(step, room: 30, language: "tr") == ["Aaaa bbbb \(name) cccc", "dddd eeee ffff."])
        let command = "xxxx\u{00A0}yyyy"
        #expect(lines("Aaaa bbbb \(command) cccc dddd eeee ffff.", room: 30) == [
            "Aaaa bbbb \(command) cccc", "dddd eeee ffff.",
        ])
    }

    @Test func aLineBeforeTheLastKeepsMoreThanAWordOrTwoWhereItCan() {
        #expect(lines("aaaa bbbb cccc dddd eeee ffff gggg, hhhh iiii jjjj kkkk llll mmmm.", room: 30) == [
            "aaaa bbbb cccc dddd", "eeee ffff gggg,", "hhhh iiii jjjj kkkk llll mmmm.",
        ])
    }

    @Test func noLastLineHoldsAWordOrTwo() {
        let step = "When it is ready, restart it."
        #expect(lines(step, room: 20) == nil)
        #expect(lines(step, room: 29) == [step])
    }

    @Test func aLineBrokenByHandStaysBrokenThereAndEachPartBreaksOnItsOwn() {
        let first = "Click Full Disk Access and turn on Peel."
        let second = "When macOS offers folders, click Bypass System Protections, then Turn On Full Disk Access."
        #expect(lines(first + "\n" + second, room: 60) == [
            first, "When macOS offers folders, click Bypass System Protections,", "then Turn On Full Disk Access.",
        ])
    }

    @Test func aSentenceThatStartsWithMacOSIsASentenceToo() {
        let first = "Il déplace ce qui nécessite un administrateur."
        let second = "macOS vous demande une seule fois de l’autoriser."
        #expect(lines(first + " " + second, room: 60, language: "fr") == [first, second])
    }

    @Test func aCommandAfterAColonGoesToALineOfItsOwn() {
        let command = "sudo\u{00A0}chown\u{00A0}-R\u{00A0}dragos\u{00A0}/opt/homebrew"
        #expect(lines("Give it back to this account by running this in Terminal: \(command)", room: 60) == [
            "Give it back to this account by running this in Terminal:", command,
        ])
    }

    @Test func chineseAndJapaneseBreakOnlyWhereTheSystemLetsALineBreak() throws {
        let kept = "完全ディスクアクセス".map(String.init).joined(separator: "\u{2060}")
        let step = "開いたリストで、「\(kept)」の下にある Peel のスイッチをオンにします。"
        let pieces = StepLines.pieces(of: step, language: "ja")
        #expect(pieces.dropFirst().allSatisfy { !"、。」）".contains(step[$0.range].first ?? " ") })
        #expect(pieces.contains { step[$0.range].contains(kept) && $0.boundary == .word })
        #expect(pieces.contains { step[$0.range].hasSuffix("、") && $0.boundary == .mark })
        let chinese = "只有管理员才能移动这些项目，Peel的帮助程序也无法移动它们。"
        let broken = try #require(lines(chinese, room: 12, language: "zh-Hans"))
        #expect(broken.count > 1)
        #expect(broken.joined() == chinese)
        #expect(broken.dropFirst().allSatisfy { !"，。".contains($0.first ?? " ") })
    }

    @Test func theLayoutsNarrowBestFirstAndEachIsTheBestForItsRooms() throws {
        let step = "If you chose folders, Peel did not get it. Try again and click Bypass System Protections."
        let pieces = StepLines.pieces(of: step, language: "en")
        let widths = pieces.map { CGFloat(step[$0.range].count) }
        let layouts = StepLines.layouts(of: pieces, widths: widths, space: 1)
        #expect(layouts.first?.lines.count == 1)
        for (wider, narrower) in zip(layouts, layouts.dropFirst()) {
            #expect(narrower.width < wider.width)
            for room in stride(from: narrower.width, to: wider.width, by: 0.5) {
                #expect(StepLines.lines(of: pieces, widths: widths, space: 1, room: room) == narrower)
            }
        }
        let narrowest = try #require(layouts.last)
        #expect(StepLines.lines(of: pieces, widths: widths, space: 1, room: narrowest.width.nextDown) == nil)
    }
}
