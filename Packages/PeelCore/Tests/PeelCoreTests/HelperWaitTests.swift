import Foundation
@testable import PeelCore
import Testing

struct HelperWaitTests {
    private let began = Date(timeIntervalSince1970: 1_000)

    private func wait(
        shownAfter shown: TimeInterval?, readAfter read: TimeInterval, stillSince still: TimeInterval? = nil,
        bootedAfter booted: TimeInterval? = -100
    ) -> HelperWait {
        HelperWait(
            waitingSince: began, readAt: began + read, systemSettingsShownAt: shown.map { began + $0 },
            stillWaitingSince: still.map { began + $0 }, bootedAt: booted.map { began + $0 }
        )
    }

    @Test func aWaitIsToBeAllowedUntilPeelReadsItAgainAfterSystemSettingsCameForward() {
        #expect(wait(shownAfter: nil, readAfter: 60) == .toBeAllowed)
        #expect(wait(shownAfter: -10, readAfter: 60) == .toBeAllowed)
        #expect(wait(shownAfter: 30, readAfter: 20) == .toBeAllowed)
        #expect(wait(shownAfter: 30, readAfter: 60) == .afterSystemSettings)
    }

    @Test func aWaitKeptFromSystemSettingsIsAfterARestartOnlyOnceTheMacStartedAgain() {
        #expect(wait(shownAfter: nil, readAfter: 0, stillSince: 60, bootedAfter: -100) == .afterSystemSettings)
        #expect(wait(shownAfter: nil, readAfter: 0, stillSince: 60, bootedAfter: 90) == .afterARestart)
        #expect(wait(shownAfter: nil, readAfter: 0, stillSince: 60, bootedAfter: nil) == .afterSystemSettings)
    }

    @Test func theMacStartedBeforeNowAndAboutAsLongAgoAsItHasBeenAwakeOrLonger() throws {
        let booted = try #require(SystemBoot.date)
        #expect(booted > Date(timeIntervalSince1970: 0))
        #expect(booted < .now)
        #expect(booted <= Date.now.addingTimeInterval(60 - ProcessInfo.processInfo.systemUptime))
    }
}
