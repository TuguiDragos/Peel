import Darwin
import Foundation
@testable import PeelCore
import Testing

struct VolumeInterfacesTests {
    /// The disk a Mac that runs macOS 26 keeps its temporary folder on is APFS.
    @Test func oneReadingOfAVolumeAnswersEveryQuestion() throws {
        let directory = try TemporaryDirectory()
        let interfaces = try #require(VolumeInterfaces(of: directory.url.path(percentEncoded: false)))

        #expect(interfaces.says(VOL_CAP_INT_CLONE) == true)
        #expect(interfaces.says(VOL_CAP_INT_SNAPSHOT) == true)
        #expect(interfaces.says(VOL_CAP_INT_EXTENDED_ATTR) == true)
    }

    @Test func onlyTheSystemVolumeMacOSStartsFromSaysItIsSealed() async throws {
        let directory = try TemporaryDirectory()
        let diskutilSays = await startupVolumeIsSealed()
        let isSealed = try #require(diskutilSays as Bool?)

        #expect(VolumeInterfaces(of: "/usr/libexec")?.isSealed == isSealed)
        #expect(VolumeInterfaces(of: directory.url.path(percentEncoded: false))?.isSealed == false)
    }

    @Test func aPathThatIsNotThereAnswersNothing() {
        #expect(VolumeInterfaces(of: "/org.example/not-there-\(UUID().uuidString)") == nil)
    }
}
