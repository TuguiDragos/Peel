@testable import Peel
import Testing

@MainActor
struct WaitingPermissionsTests {
    @Test func namesTheHelperAsSystemSettingsDoes() {
        typealias Waiting = HomeModel.Permission.Waiting
        let named = HomeModel.Permission.inSystemSettings

        #expect(named([.helper]) == Waiting(allowsPeel: true, others: [], appManagement: false))
        let both = Waiting(allowsPeel: true, others: [.fullDiskAccess], appManagement: false)
        #expect(named([.fullDiskAccess, .helper]) == both)
        #expect(named([.fullDiskAccess]) == Waiting(allowsPeel: false, others: [.fullDiskAccess], appManagement: false))
        #expect(named([.helper, .appManagement]) == Waiting(allowsPeel: true, others: [], appManagement: true))
    }
}
