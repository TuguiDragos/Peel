import Foundation
@testable import PeelCore
import Testing

struct ScreenshotNameTests {
    @Test func theRowOffersSaveOnlyWhileTheTypedNameDiffersFromTheSavedOne() {
        #expect(!ScreenshotName.isEdited(draft: nil, saved: "Capture"))
        #expect(!ScreenshotName.isEdited(draft: "Capture", saved: "Capture"))
        #expect(!ScreenshotName.isEdited(draft: "  Capture ", saved: "Capture"))
        #expect(!ScreenshotName.isEdited(draft: "", saved: nil))
        #expect(ScreenshotName.isEdited(draft: "Capture 2", saved: "Capture"))
        #expect(ScreenshotName.isEdited(draft: "Capture", saved: nil))
        #expect(ScreenshotName.isEdited(draft: "", saved: "Capture"))
    }

    @Test func aSaveSaysSoOnlyWhenTheNameTookAndNothingWasTypedSince() {
        #expect(ScreenshotName.afterSaving("Captura", draftNow: "Captura", refused: false) == .saved)
        #expect(ScreenshotName.afterSaving("", draftNow: "", refused: false) == .saved)
        #expect(ScreenshotName.afterSaving("Captura", draftNow: "Captura", refused: true) == .refused)
        #expect(ScreenshotName.afterSaving("Captura", draftNow: "Captura 2", refused: false) == .typedOn)
        #expect(ScreenshotName.afterSaving("Captura", draftNow: "Captura 2", refused: true) == .typedOn)
    }

    @Test func namesAScreenshotInTheLanguageOfTheMacNotOfThisProcess() {
        let romanian = ScreenshotName.macOSDefault(preferring: ["ro-RO", "en"])
        let german = ScreenshotName.macOSDefault(preferring: ["de-DE"])
        let english = ScreenshotName.macOSDefault(preferring: ["en"])

        #expect(english == "Screenshot")
        #expect(romanian != nil && romanian != english)
        #expect(german != nil && german != english && german != romanian)
    }

    @Test func aNameIsAFileNameMacOSCanWriteAndShow() {
        #expect(ScreenshotName.problem(with: "ss") == nil)
        #expect(ScreenshotName.problem(with: "Captură de ecran") == nil)
        #expect(ScreenshotName.problem(with: "a/b") == .separator)
        #expect(ScreenshotName.problem(with: "a:b") == .separator)
        #expect(ScreenshotName.problem(with: ".shot") == .hidden)
        #expect(ScreenshotName.problem(with: String(repeating: "ă", count: 101)) == .tooLong)
        #expect(ScreenshotName.problem(with: "Zz Probe\nSecond line") == .controlCharacter)
        #expect(ScreenshotName.problem(with: "Zz\u{0}") == .controlCharacter)
        #expect(ScreenshotName.problem(with: "Zz\tTab") == .controlCharacter)
        #expect(ScreenshotName.problem(with: String(repeating: "a", count: 200)) == nil)
    }

    @Test func readsTheNameMacOSGivesScreenshots() throws {
        let name = try #require(ScreenshotName.macOSDefault)
        #expect(!name.isEmpty)
    }

    @Test func screenshotsCanBeGivenAName() throws {
        let tweak = try #require(TweakCatalog.all.first { $0.domain == "com.apple.screencapture" && $0.key == "name" })
        #expect(tweak.kind == .name)
        #expect(tweak.group == .screenshots)
    }
}
