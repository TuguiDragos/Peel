import Foundation
@testable import PeelCore
import Testing

struct HelperWaitTests {
    private let began = Date(timeIntervalSince1970: 1_000)

    private func wait(
        shownAfter shown: TimeInterval?, readAfter read: TimeInterval, stillIn: String? = nil, start: String? = "one"
    ) -> HelperWait {
        HelperWait(
            waitingSince: began, readAt: began + read, systemSettingsShownAt: shown.map { began + $0 },
            stillWaitingIn: stillIn, start: start
        )
    }

    @Test func aWaitIsToBeAllowedUntilPeelReadsItAgainAfterSystemSettingsCameForward() {
        #expect(wait(shownAfter: nil, readAfter: 60) == .toBeAllowed)
        #expect(wait(shownAfter: -10, readAfter: 60) == .toBeAllowed)
        #expect(wait(shownAfter: 30, readAfter: 20) == .toBeAllowed)
        #expect(wait(shownAfter: 30, readAfter: 60) == .afterSystemSettings)
    }

    @Test func aWaitKeptFromSystemSettingsIsAfterARestartOnlyOnceTheMacStartedAgain() {
        #expect(wait(shownAfter: nil, readAfter: 0, stillIn: "one", start: "one") == .afterSystemSettings)
        #expect(wait(shownAfter: nil, readAfter: 0, stillIn: "one", start: "two") == .afterARestart)
        #expect(wait(shownAfter: nil, readAfter: 0, stillIn: "one", start: nil) == .afterSystemSettings)
    }

    /// Its time would not do: the kernel moves it with the clock, so a clock set forward would read as a restart.
    @Test func everyStartOfTheMacHasANameOfItsOwn() throws {
        let session = try #require(SystemBoot.session)
        #expect(UUID(uuidString: session) != nil)
        #expect(SystemBoot.session == session)
    }
}
