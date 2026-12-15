@testable import Peel
import SwiftUI
import Testing

@MainActor
struct SettingSwitchRowTests {
    @Test func aSettingAProfileSetsSaysSoAndItsSwitchIsOff() throws {
        // Settings shows its rows in a grouped form, where the switch is a checkbox at the row's end.
        let row = { (isForced: Bool) in
            Form {
                SettingSwitchRow(
                    title: "Hxe setting", isOn: .constant(true), detail: "What it does.", isForced: isForced
                )
            }
            .formStyle(.grouped)
            .frame(height: 90)
        }
        let plain = try Rendered(inAWindowOf: row(false), width: 480)
        let forced = try Rendered(inAWindowOf: row(true), width: 480)
        // Between the title and the switch: the words a locked setting says, and nothing for any other.
        let between = Int(200 * plain.scale)..<Int(455 * plain.scale)
        let words = { (pixels: Rendered) in
            between.contains { x in (0..<pixels.lines).contains { pixels.gray(x, $0) < 160 } }
        }
        let switchColumns = Int(462 * plain.scale)..<Int(495 * plain.scale)
        let switchDrawnAlike = switchColumns.allSatisfy { x in
            (0..<min(plain.lines, forced.lines)).allSatisfy { plain.gray(x, $0) == forced.gray(x, $0) }
        }

        #expect(!words(plain))
        #expect(words(forced))
        #expect(!switchDrawnAlike, "a locked setting's switch is drawn off")
    }

    @Test func aLockedSettingsRowIsAsTallAsAnyOther() throws {
        let rows = { (isForced: Bool) in
            Form {
                SettingSwitchRow(
                    title: "Hxe setting", isOn: .constant(true), detail: "What it does.", isForced: isForced
                )
                SettingSwitchRow(title: "Hxe next", isOn: .constant(false), detail: "What it does.")
            }
            .formStyle(.grouped)
            .frame(height: 150)
        }
        let plain = try Rendered(inAWindowOf: rows(false), width: 480)
        let forced = try Rendered(inAWindowOf: rows(true), width: 480)
        // The lines the two titles are drawn on.
        let titleLines = { (pixels: Rendered) in
            let columns = Int(25 * pixels.scale)..<Int(100 * pixels.scale)
            return (0..<pixels.lines).filter { y in columns.contains { pixels.gray($0, y) < 160 } }
        }

        #expect(titleLines(forced) == titleLines(plain))
    }

    @Test func aSettingMacOSHasNotAnsweredSaysSoWhereItsSwitchStandsAndShowsNoGuessOfItsValue() throws {
        let row = { (isOn: Bool, isChecking: Bool) in
            Form {
                SettingSwitchRow(
                    title: "Hxe setting", isOn: .constant(isOn), detail: "What it does.", isChecking: isChecking
                )
                SettingSwitchRow(title: "Hxe next", isOn: .constant(false), detail: "What it does.")
            }
            .formStyle(.grouped)
            .frame(height: 150)
        }
        let plain = try Rendered(inAWindowOf: row(false, false), width: 480)
        let checked = try Rendered(inAWindowOf: row(true, false), width: 480)
        let on = try Rendered(inAWindowOf: row(true, true), width: 480)
        let off = try Rendered(inAWindowOf: row(false, true), width: 480)
        let titleLines = { (pixels: Rendered) in
            let columns = Int(25 * pixels.scale)..<Int(100 * pixels.scale)
            return (0..<pixels.lines).filter { y in columns.contains { pixels.gray($0, y) < 160 } }
        }
        // Where what is drawn right of the titles on the first row ends: its darkest ink, then the pale ring a checked
        // switch has around it.
        let firstTitle = titleLines(plain).prefix { $0 - (titleLines(plain).first ?? 0) < Int(20 * plain.scale) }
        let band = (firstTitle.min() ?? 0) - Int(6 * plain.scale)...(firstTitle.max() ?? 0) + Int(6 * plain.scale)
        let rightEnd = { (pixels: Rendered) -> Int? in
            let inked = { (x: Int, below: Int) in band.contains { Int(pixels.gray(x, $0)) < below } }
            let right = Int(300 * pixels.scale)..<pixels.columns
            guard var end = right.last(where: { inked($0, 160) }) else { return nil }
            while end + 1 < pixels.columns, inked(end + 1, 240) { end += 1 }
            return end
        }
        try #require(on.columns == off.columns && on.lines == off.lines)
        let alike = (0..<on.columns).allSatisfy { (x: Int) -> Bool in
            (0..<on.lines).allSatisfy { (y: Int) -> Bool in on.gray(x, y) == off.gray(x, y) }
        }

        #expect(rightEnd(plain) == nil)
        let switchEnd = try #require(rightEnd(checked))
        let wordsEnd = try #require(rightEnd(on))
        #expect(abs(wordsEnd - switchEnd) <= Int(on.scale), "the words end within a point of where the switch ends")
        #expect(alike, "a row waiting for macOS draws the same whatever value it holds")
        #expect(titleLines(on) == titleLines(plain))
    }
}
