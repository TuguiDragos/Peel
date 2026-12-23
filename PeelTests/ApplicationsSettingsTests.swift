import Foundation
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct ApplicationsSettingsTests {
    /// Reads and changes the preferences of the whole run, so it never waits in between.
    @Test func aMoveIsAskedAboutUntilThePersonTurnsItOffAndAgainOnceRestored() {
        defer { SettingsKey.restoreApplicationsDefaults() }
        let keys = [SettingsKey.asksBeforeMoving, SettingsKey.asksBeforeQuitting, SettingsKey.asksBeforeSelectingAll]
        #expect(UninstallQuestions.chosen == UninstallQuestions())
        for key in keys { PeelPreferences.store.set(false, forKey: key) }
        #expect(UninstallQuestions.chosen == UninstallQuestions(beforeMoving: false))

        SettingsKey.restoreApplicationsDefaults()
        #expect(UninstallQuestions.chosen == UninstallQuestions())
        #expect(keys.allSatisfy { PeelPreferences.store.object(forKey: $0) == nil })
    }

    @Test(arguments: [640.0, 300])
    func theWarningIsCenteredWithItsSymbolRightBeforeTheFirstWord(width: Double) throws {
        let pixels = try Rendered(of: ApplicationsSettingsView.warning.foregroundStyle(.black), width: width)
        let isOrange = { (x: Int, y: Int) in pixels.color(x, y).red - pixels.color(x, y).blue > 90 }
        let symbol = (0..<pixels.lines).filter { y in (0..<pixels.columns).contains { isOrange($0, y) } }
        let line = try #require(symbol.first)..<(try #require(symbol.last)) + 1

        let inked = (0..<pixels.columns).filter { x in line.contains { pixels.gray(x, $0) < 200 || isOrange(x, $0) } }
        let orange = inked.filter { x in line.contains { isOrange(x, $0) } }
        let words = try #require(inked.first { $0 > orange.last! })
        #expect(inked.first == orange.first && CGFloat(words - orange.last!) < 7 * pixels.scale)
        #expect(abs(inked.first! + inked.last! - pixels.columns) < Int(3 * pixels.scale))
    }
}
