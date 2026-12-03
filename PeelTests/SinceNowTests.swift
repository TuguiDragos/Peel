import Foundation
@testable import Peel
import Testing

struct SinceNowTests {
    private let locale = Locale(identifier: "en_US")

    @Test func aPastDateIsSaidFromNowAsBefore() {
        let earlier = Date.now.addingTimeInterval(-3 * 24 * 60 * 60)

        let before = earlier.formatted(.relative(presentation: .named).locale(locale))
        #expect(earlier.formatted(SinceNow().locale(locale)) == before)
    }

    @Test func aDateLaterThanNowIsSaidAsItsDayNeverAsAFuture() {
        let later = Date.now.addingTimeInterval(300 * 24 * 60 * 60)
        let said = later.formatted(SinceNow().locale(locale))

        #expect(said == later.formatted(.dateTime.day().month(.abbreviated).year().locale(locale)))
        #expect(!said.contains("in "), "\(said)")
        #expect(SinceNow.isLater(later))
    }

    @Test func aMomentLaterThanNowIsNow() {
        let moment = Date.now.addingTimeInterval(30)

        let now = Date.now.formatted(.relative(presentation: .named).locale(locale))
        #expect(moment.formatted(SinceNow().locale(locale)) == now)
        #expect(!SinceNow.isLater(moment))
    }
}
