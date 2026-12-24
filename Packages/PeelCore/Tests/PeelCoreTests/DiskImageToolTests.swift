import Foundation
import Synchronization
import Testing

struct DiskImageToolTests {
    @Test func aDiskThatCantBeMadeSaysWhatHdiutilAnswered() async throws {
        let directory = try TemporaryDirectory()

        let error = await #expect(throws: (any Error).self) {
            try await ScratchVolume(fileSystem: "No Such File System", mountedAt: directory.url.appending(path: "Disk"))
        }

        #expect(String(describing: error).contains("hdiutil: create failed"))
    }

    @Test func aDiskWhoseProcessEndedIsDetachedByTheNextAndNoOtherIs() async throws {
        let directory = try TemporaryDirectory()
        let left = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Left"))
        let kept = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Kept"))
        try left.leaveAsIfItsProcessEnded()

        await ScratchVolume.detachTheLeftovers()

        #expect(!left.isAttached)
        #expect(kept.isAttached)
    }

    /// While disks come and go, `hdiutil` now and then leaves an attached image out of its list and says nothing.
    @Test func aLeftoverMissingFromOneListIsStillDetached() async throws {
        let directory = try TemporaryDirectory()
        let left = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Left"))
        try left.leaveAsIfItsProcessEnded()
        let asked = Mutex(0)

        await ScratchVolume.detachTheLeftovers {
            let images = await DiskImageTool.attachedImages()
            return asked.withLock { $0 += 1; return $0 } == 1 ? [] : images
        }

        #expect(!left.isAttached)
    }

    @Test func aRecordOfADiskThatLeftIsNotTakenForALeftover() {
        let gone: [String: Any] = [
            "image-path": "/tmp/gone/\(ScratchVolume.imageName)",
            "system-entities": [["dev-entry": "/dev/disk12"], ["dev-entry": "/dev/disk12s1"]],
        ]
        let left: [String: Any] = [
            "image-path": "/tmp/left/\(ScratchVolume.imageName)",
            "system-entities": [["dev-entry": "/dev/disk14"], ["dev-entry": "/dev/disk15s1", "mount-point": "/tmp/left/Disk"]],
        ]
        let alive: [String: Any] = [
            "image-path": "/tmp/alive/\(ScratchVolume.imageName)",
            "system-entities": [["dev-entry": "/dev/disk16s1", "mount-point": "/tmp/alive/Disk"]],
        ]

        let places = ScratchVolume.mountPointsOfLeftovers(
            among: [gone, left, alive],
            owner: { $0.path.contains("/alive/") ? "42 1.1" : "999999 0.0" },
            identity: { $0 == 42 ? "42 1.1" : nil }
        )

        #expect(places == ["/tmp/left/Disk"])
    }

    @Test func thePartOfTheTestsSaidToMakeNoDisksRefusesOne() {
        #expect(DiskImageTool.refusal(in: [:]) == nil)
        #expect(DiskImageTool.refusal(in: ["PEEL_TESTS_WITHOUT_DISKS": "1"]) != nil)
    }

    @Test func aListHdiutilCouldNotFinishIsAskedForAgain() async throws {
        func answer(_ image: [String: Any], complaint: String) throws -> (output: Data, errors: Data) {
            let list = try PropertyListSerialization.data(
                fromPropertyList: ["images": [image]], format: .xml, options: 0
            )
            return (list, Data(complaint.utf8))
        }
        let mounted: [String: Any] = [
            "image-path": "/tmp/left/\(ScratchVolume.imageName)",
            "system-entities": [["dev-entry": "/dev/disk15s1", "mount-point": "/tmp/left/Disk"]],
        ]
        let answers = Mutex([
            try answer(["image-path": "/tmp/left/\(ScratchVolume.imageName)"], complaint: "hdiutil: info: cannot find IO media\n"),
            try answer(mounted, complaint: ""),
        ])

        let images = await DiskImageTool.attachedImages { answers.withLock { $0.removeFirst() } }

        #expect(images.count == 1)
        #expect((images.first?["system-entities"] as? [[String: Any]])?.count == 1, "the list cut short was believed")
    }

    @Test func aDiskIsTakenAwayByACommandMacOSDoesNotCallDeprecated() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))

        let said = try disk.eject()

        #expect(!said.localizedCaseInsensitiveContains("deprecated"), "\(said)")
        #expect(!disk.isAttached)
    }

    @Test func aDiskThatLeavesUnderItsTestIsKnownToHaveLeft() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))
        #expect(!disk.leftUnderItsTest)

        try DiskImageTool.eject(disk.url.path)

        #expect(disk.leftUnderItsTest)
        // Said here, so the disk's own end has nothing left to report.
        _ = try? disk.eject()
    }

    @Test func aDiskMountedElsewhereBehindItsTestSaysWhere() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))
        let elsewhere = directory.url.appending(path: "Elsewhere", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let answer = try await DiskImageTool.diskutil("info", "-plist", disk.url.path)
        let info = try PropertyListSerialization.propertyList(from: answer, format: nil) as? [String: Any]
        let device = try #require(info?["DeviceIdentifier"] as? String)

        try await DiskImageTool.diskutil("unmount", disk.url.path)
        try await DiskImageTool.diskutil("mount", "nobrowse", "-mountPoint", elsewhere.path, device)

        #expect(disk.leftUnderItsTest)
        #expect(disk.whereabouts.contains(elsewhere.path), "\(disk.whereabouts)")
        try DiskImageTool.eject(elsewhere.path)
        // Said here, so the disk's own end has nothing left to report.
        _ = try? disk.eject()
    }

    @Test(arguments: ["APFS", "Case-sensitive APFS", "HFS+", "ExFAT", "MS-DOS FAT32"])
    func aDiskTakesRoomOnlyForWhatItHoldsAndComesBackWithIt(fileSystem: String) async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: fileSystem, mountedAt: directory.url.appending(path: "First"))
        #expect(try disk.roomTaken() < 16 << 20)
        try Data("kept".utf8).write(to: disk.url.appending(path: "note.txt"))
        let kept = { try String(contentsOf: disk.url.appending(path: "note.txt"), encoding: .utf8) }

        try await disk.remount(at: directory.url.appending(path: "Second"), readOnly: true)
        #expect(try kept() == "kept")
        try disk.eject()
        try await disk.attach(at: directory.url.appending(path: "Third"))
        #expect(try kept() == "kept")
    }

    private static let refusal = DiskImageTool.Failure(
        command: "diskutil eject", status: 1, said: "Volume failed to eject"
    )

    @Test(arguments: ["APFS", "Case-sensitive APFS", "HFS+", "ExFAT", "MS-DOS FAT32"])
    func aDiskUnmountedButNotEjectedIsAskedForAgainByItsDevice(fileSystem: String) async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: fileSystem, mountedAt: directory.url.appending(path: "Disk"))
        try Data("kept".utf8).write(to: disk.url.appending(path: "note.txt"))
        let place = disk.url.path
        let volume = try #require(DiskImageTool.MountedVolume(at: place))
        let asked = Mutex([[String]]())

        try disk.eject { arguments in
            guard asked.withLock({ $0.append(arguments); return $0.count }) == 1 else {
                return try DiskImageTool.diskutilOnThisThread(arguments)
            }
            _ = try DiskImageTool.diskutilOnThisThread(["unmount", "force", place])
            throw Self.refusal
        }

        let about = ["info", "-plist", volume.node], byDevice = ["eject", "force", volume.node]
        let asks = asked.withLock { $0 }
        #expect(Array(asks.prefix(3)) == [["eject", "force", place], about, byDevice])
        // macOS itself may refuse the device at first.
        #expect(asks.dropFirst(3).allSatisfy { $0 == about || $0 == byDevice })
        #expect(volume.standing(asking: DiskImageTool.diskutilOnThisThread) == .gone, "the disk is still attached")
        try await disk.attach(at: directory.url.appending(path: "Again"))
        #expect(try String(contentsOf: disk.url.appending(path: "note.txt"), encoding: .utf8) == "kept")
    }

    @Test func aDiskStillMountedAfterARefusalIsAskedForAgainWhereItIs() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))
        let place = disk.url.path
        let asked = Mutex([[String]]())

        try disk.eject { arguments in
            guard asked.withLock({ $0.append(arguments); return $0.count }) == 1 else {
                return try DiskImageTool.diskutilOnThisThread(arguments)
            }
            throw Self.refusal
        }

        #expect(Array(asked.withLock { $0 }.prefix(2)) == [["eject", "force", place], ["eject", "force", place]])
        #expect(!disk.isAttached)
    }

    @Test func aDiskThatNeverLeavesIsAskedForAFewTimesAndThenSaysSo() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))
        let asked = Mutex(0)

        let failure = #expect(throws: DiskImageTool.Failure.self) {
            try disk.eject { _ in
                asked.withLock { $0 += 1 }
                throw Self.refusal
            }
        }

        #expect(asked.withLock { $0 } == DiskImageTool.ejectAsks)
        #expect(failure?.said.contains(Self.refusal.said) == true)
        #expect(disk.isAttached)
    }

    @Test func aDeviceThatNamesAnotherVolumeByThenIsLeftAlone() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))
        let place = disk.url.path
        let volume = try #require(DiskImageTool.MountedVolume(at: place))
        let another = try PropertyListSerialization.data(
            fromPropertyList: ["VolumeUUID": UUID().uuidString], format: .xml, options: 0
        )
        let asked = Mutex([[String]]())

        try disk.eject { arguments in
            guard asked.withLock({ $0.append(arguments); return $0.count }) == 1 else { return (another, Data()) }
            _ = try DiskImageTool.diskutilOnThisThread(["unmount", "force", place])
            throw Self.refusal
        }

        #expect(asked.withLock { $0 } == [["eject", "force", place], ["info", "-plist", volume.node]])
        // The disk is still attached, under the device taken for another.
        try DiskImageTool.eject(volume.node)
    }

    @Test func aDeviceDiskutilDidNotAnswerAboutIsAskedAboutAgain() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))
        let place = disk.url.path
        let volume = try #require(DiskImageTool.MountedVolume(at: place))
        let asked = Mutex([[String]]())

        try disk.eject { arguments in
            switch asked.withLock({ $0.append(arguments); return $0.count }) {
            case 1:
                _ = try DiskImageTool.diskutilOnThisThread(["unmount", "force", place])
                throw Self.refusal
            case 2: throw Self.refusal
            default: return try DiskImageTool.diskutilOnThisThread(arguments)
            }
        }

        let about = ["info", "-plist", volume.node]
        let asks = asked.withLock { $0 }
        #expect(Array(asks.prefix(3)) == [["eject", "force", place], about, ["eject", "force", place]])
        #expect(asks.contains(["eject", "force", volume.node]))
        #expect(volume.standing(asking: DiskImageTool.diskutilOnThisThread) == .gone, "the disk is still attached")
    }

    @Test func aPlaceWithNothingMountedIsAskedForOnceAndTheAnswerStands() throws {
        let directory = try TemporaryDirectory()
        let asked = Mutex(0)

        #expect(throws: DiskImageTool.Failure.self) {
            try DiskImageTool.eject(directory.url.path) { _ in
                asked.withLock { $0 += 1 }
                throw Self.refusal
            }
        }

        #expect(asked.withLock { $0 } == 1)
    }

    @Test func disksMadeTogetherHaveVolumesOfTheirOwn() async throws {
        let directory = try TemporaryDirectory()
        let places = ["First", "Second"].map { directory.url.appending(path: $0, directoryHint: .isDirectory) }

        let volumes = try await withThrowingTaskGroup(of: String?.self) { group in
            for place in places {
                group.addTask {
                    let disk = try await ScratchVolume(fileSystem: "ExFAT", mountedAt: place)
                    return try withExtendedLifetime(disk) {
                        try disk.url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
                    }
                }
            }
            return try await group.reduce(into: [String?]()) { $0.append($1) }
        }

        #expect(volumes.count == 2 && !volumes.contains(nil) && Set(volumes).count == 2, "\(volumes)")
    }
}
