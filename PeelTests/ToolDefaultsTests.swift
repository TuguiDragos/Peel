import Foundation
@testable import Peel
import Testing

struct ToolDefaultsTests {
    @Test func showsICloudDriveByDefaultOnlyWhereItIsSetUp() {
        #expect(Tool.cloud.isShownByDefault(homebrewIsInstalled: true, hasICloudDrive: true))
        #expect(!Tool.cloud.isShownByDefault(homebrewIsInstalled: true, hasICloudDrive: false))
        #expect(!Tool.homebrew.isShownByDefault(homebrewIsInstalled: false, hasICloudDrive: true))
        #expect(Tool.duplicates.isShownByDefault(homebrewIsInstalled: false, hasICloudDrive: false))
    }

    @Test func showsTheSystemToolsInAGroupThatStartsClosed() {
        let system = Tool.allCases.filter { $0.group == .system }

        #expect(system.allSatisfy { $0.isShownByDefault(homebrewIsInstalled: false, hasICloudDrive: false) })
        #expect(!Tool.Group.system.isExpandedByDefault)
        #expect(Tool.Group.apps.isExpandedByDefault && Tool.Group.storage.isExpandedByDefault)
        #expect([Tool.projects, .intel, .terminal].allSatisfy {
            !$0.isShownByDefault(homebrewIsInstalled: true, hasICloudDrive: true)
        })
    }
}
