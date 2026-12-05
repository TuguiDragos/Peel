import Foundation
@testable import Peel
import PeelCore
import Testing

struct TweakTextTests {
    @Test func aScreenshotNameWithALineBreakSaysWhy() {
        #expect(ScreenshotName.Problem.controlCharacter.message.key == "A name cannot hold a line break, a tab, or another control character.")
    }

    @Test func theBarSaysHowManySettingsPeelChanged() {
        #expect(TweakPage.explanation(changed: 3).key == "Peel changed ^[%lld setting](inflect: true).")
    }

    @Test func turningAllOffSpeaksOfOneSettingAsOne() {
        #expect(TweakPage.whatTurningAllOffDoes(changed: 1).key.hasPrefix("It goes back to how it was before Peel,"))
        #expect(TweakPage.whatTurningAllOffDoes(changed: 2).key.hasPrefix("They go back to how they were before Peel,"))
    }

    @Test func theCircledINotesAreShort() {
        #expect(TweakState.Elsewhere.thisMac.why.key == "This Mac has its own value for this setting, which macOS reads first. Peel does not change it.")
        #expect(TweakState.Elsewhere.everyAccount.why.key == "An administrator set this for every account on this Mac. Peel leaves it as it is.")
        #expect(TweakState.Elsewhere.everyApp.why.key == "This is set for every app at once, in the global settings of macOS, so this switch for one app would change nothing.")
        #expect(Tweak.Restart.relaunchApps.sentence?.key == "Apps already open keep the old setting until you reopen them.")
        #expect(Tweak.Restart.dock.sentence?.key == "The Dock restarts, which brings minimized windows back onto the screen.")
        #expect(TweakRow.followsMacOSsControl.key == "Changes made to it in macOS show here too.")
        #expect(TweakRow.leftToMacOS.key == "Screenshots now go to the Desktop")
        #expect(TweakRow.leftToMacOSNote.key == "The folder you chose before can no longer take them, so macOS saves them on the Desktop.")
        #expect(SleepNotice.whyItCannotSleep.key == "Something turned sleep off, even with the lid closed. It stays after a restart, and System Settings does not show it.")
    }

    @Test func appleIntelligenceRowsShowThePathAndKeepTheRestInTheirNote() {
        #expect(AppleIntelligenceSwitch.siri.words.place.key == "System Settings > Siri > Turn Off Siri")
        #expect(AppleIntelligenceSwitch.siri.words.note?.key == "To keep Siri without Siri AI, turn Siri on again and select Use Siri Classic.")
        #expect(AppleIntelligenceSwitch.screenTime.words.place.key == "System Settings > Screen Time > Content & Privacy > Siri")
        #expect(AppleIntelligenceSwitch.screenTime.words.note?.key == "Turn off Siri AI there, or block capabilities such as Writing Assistance.")
        #expect(AppleIntelligenceSwitch.notificationSummaries.words.note == nil)
    }
}
