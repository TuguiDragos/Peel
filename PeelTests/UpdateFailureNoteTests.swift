import Foundation
@testable import Peel
import PeelCore
import Testing

struct UpdateFailureNoteTests {
    @Test func saysAnUpdateForSomeOfficeLicensesAfterWhoWasAsked() {
        let failure = UpdateFailure(asked: .server("res.public.onecdn.static.microsoft"), cause: .dependsOnTheLicense)
        #expect(
            failure.explanation(about: "Microsoft Excel")
                == "Peel asked res.public.onecdn.static.microsoft whether Microsoft Excel has an update. It lists an update for this build only for some Office licenses, and Peel does not read which one this Mac has."
        )
    }
}
