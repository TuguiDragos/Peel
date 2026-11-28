@testable import PeelCore
import Testing

struct TweakSectionsTests {
    @Test func theDockAutohideAndTheTwoSwitchesUnderItMakeASectionOfTheirOwn() throws {
        let sections = TweakSections.of(TweakCatalog.dock)

        #expect(sections.count == 2)
        #expect(try #require(sections.first).map(\.id) == ["dock-autohide", "dock-autohide-delay", "dock-autohide-time"])
        #expect(sections.dropFirst().first?.allSatisfy { $0.onlyWhile == nil } == true)
    }

    @Test(arguments: Tweak.Group.allCases)
    func everyTweakOfAGroupIsInOneSectionInItsOrder(group: Tweak.Group) {
        let tweaks = TweakCatalog.all.filter { $0.group == group }

        #expect(TweakSections.of(tweaks).flatMap { $0 }.map(\.id) == tweaks.map(\.id))
    }

    @Test func aGroupWithNoSwitchUnderAnotherIsOneSection() {
        let screenshots = TweakCatalog.all.filter { $0.group == .screenshots }

        #expect(TweakSections.of(screenshots).count == 1)
    }
}
