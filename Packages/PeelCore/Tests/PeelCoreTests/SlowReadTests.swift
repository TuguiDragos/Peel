import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

/// A folder a file provider owns can hold a read in the kernel for minutes, and no answer is not an empty folder.
struct SlowReadTests {
    @Test(.fillsAFolderPastALimit) func aFolderTooFullToReadIsNotKnown() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Crowded")
        for number in 0...ScanReads.entryLimit {
            FileManager.default.createFile(atPath: folder.appending(path: "\(number)").path, contents: nil)
        }

        #expect(await SlowRead.names(in: folder) == nil)
        #expect(await SlowRead.names(in: try directory.directory("Few")) == [])
    }

    /// The read returns only after the wait has been given up on, so a busy Mac makes the test slower, never
    /// wrong.
    @Test func givesUpOnAReadThatDoesNotComeBack() async {
        let release = DispatchSemaphore(value: 0)
        let answer = await SlowRead.answer(within: 0.05) { _ in
            release.wait()
            return ["late"]
        }
        release.signal()

        #expect(answer == nil)
    }

    /// A descriptor in an answer nobody takes anymore would stay open, so such an answer goes to `discarding`.
    @Test func anAnswerThatComesTooLateIsHandedToWhatDiscardsIt() async {
        let release = DispatchSemaphore(value: 0), discarded = DispatchSemaphore(value: 0)
        let late = Mutex<[Int]>([])
        let answer = await SlowRead.answer(within: 0.05, discarding: { value in
            late.withLock { $0.append(value) }
            discarded.signal()
        }) { _ in
            release.wait()
            return 7
        }
        release.signal()
        await withCheckedContinuation { done in DispatchQueue.global().async { discarded.wait(); done.resume() } }

        #expect(answer == nil)
        #expect(late.withLock { $0 } == [7])
    }

    @Test func aPlaceThatHasNotAnsweredIsAskedAgainOnlyOnceItHas() async throws {
        let place = "/Volumes/Silent \(UUID().uuidString)"
        let answer = DispatchSemaphore(value: 0), asked = Mutex(0)
        func read(within budget: TimeInterval) async -> Int? {
            await SlowRead.answer(about: place, within: budget) {
                asked.withLock { $0 += 1 }
                answer.wait()
                return 1
            }
        }

        #expect(await read(within: 0.1) == nil)
        #expect(await read(within: 3_600) == nil)
        #expect(asked.withLock { $0 } == 1)

        answer.signal()
        answer.signal()
        try await until("the disk answers") { await read(within: 60) == 1 }
        #expect(asked.withLock { $0 } == 2)
    }

    @Test func aPlaceWhoseReadWasStoppedIsAskedAgainOnceThatReadIsOver() async throws {
        let place = "/Volumes/Slow \(UUID().uuidString)"
        let disk = DispatchSemaphore(value: 0), asked = Mutex(0)
        func read(within budget: TimeInterval) async -> Int? {
            await SlowRead.answer(about: place, within: budget) {
                asked.withLock { $0 += 1 }
                disk.wait()
                return 1
            }
        }
        func stopAReadUnderWay() async throws {
            let already = asked.withLock { $0 }
            let stopped = Task { await read(within: 3_600) }
            try await until("the read starts") { asked.withLock { $0 } > already }
            stopped.cancel()
            #expect(await stopped.value == nil)
        }

        try await stopAReadUnderWay()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { disk.signal(); disk.signal() }
        try #require(await read(within: 3_600) == 1)

        try await stopAReadUnderWay()
        #expect(await read(within: 0.1) == nil)
        #expect(await read(within: 3_600) == nil)
        #expect(asked.withLock { $0 } == 3, "a disk that never answers costs one thread, whoever asks after a stop")
        disk.signal()
    }

    @Test func whoeverCannotWaitOnATaskWaitsOnceForAPlaceThatDoesNotAnswer() async throws {
        let silent = "/Volumes/Silent \(UUID().uuidString)"
        let answer = DispatchSemaphore(value: 0), asked = Mutex(0)
        let ask = { (budget: TimeInterval) in
            SlowRead.answersNow(about: ["/", silent], within: budget) { place in
                guard place == silent else { return 1 }
                asked.withLock { $0 += 1 }
                answer.wait()
                return 2
            }
        }

        #expect(ask(0.5).last == .some(nil))
        #expect(ask(3_600) == [1, nil])
        #expect(asked.withLock { $0 } == 1)

        answer.signal()
        answer.signal()
        try await until("the disk answers") { ask(60) == [1, 2] }
    }

    /// A read that works in steps stops once nobody waits for it.
    @Test func tellsAReadThatNobodyWaitsForAnymore() async throws {
        let started = DispatchSemaphore(value: 0)
        let stopped = Mutex(false)
        let asking = Task {
            await SlowRead.answer(within: 3_600) { isGivenUp in
                started.signal()
                let clock = ContinuousClock()
                let start = clock.now
                while !isGivenUp(), clock.now - start < .seconds(60) {
                    usleep(1_000)
                }
                stopped.withLock { $0 = isGivenUp() }
                return 0
            }
        }
        // A thread of its own cancels, since this test's own turn can come too late.
        Thread {
            started.wait()
            asking.cancel()
        }.start()
        #expect(await asking.value == nil)

        try await until("the read stops once nobody waits for it", pause: .milliseconds(5)) {
            stopped.withLock { $0 }
        }
    }

    @Test(arguments: [true, false])
    func namesWhatIsOnADiskThatDoesNotAnswerOrLeadsToOne(onTheNetwork: Bool) async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        for name in ["nas", "folder"] { try directory.directory("home/\(name)") }
        try directory.file("home/file")
        for (link, target) in [("films", "nas/films"), ("same", "films"), ("own", "folder"), ("nowhere", "gone")] {
            try FileManager.default.createSymbolicLink(
                atPath: home.appending(path: link).path(percentEncoded: false), withDestinationPath: target
            )
        }
        let names = try FolderEntries.names(at: home.path(percentEncoded: false))

        let silent = await UnansweringDisk.mounted(at: [home.appending(path: "nas")], onTheNetwork: onTheNetwork) {
            await SlowRead.silentEntries(among: names, in: home)
        }

        #expect(names.count == 7)
        #expect(silent == ["nas", "films", "same"])
        #expect(await SlowRead.silentEntries(among: names, in: home) == [])
    }

    /// A folder on this Mac stands in for a network disk that answers.
    private func networkDisk(at place: URL) -> MountTable.Mount {
        let path = PathPattern.comparablePath(of: place)
        return MountTable.Mount(
            place: PathComponents.of(PathPattern.locatedWithoutOpening(path) ?? path), isTheAutomounters: false,
            isOnTheNetwork: true
        )
    }

    @Test func oneWaitTellsOfEveryPlaceOnADisk() async throws {
        let directory = try TemporaryDirectory()
        let disk = networkDisk(at: try directory.directory("nas"))
        let release = DispatchSemaphore(value: 0)

        try await MountTable.$alsoMounted.withValue([disk]) {
            let films = await SlowRead.answer(about: "\(disk.path)/films", within: 0.05) {
                release.wait()
                return 1
            }
            #expect(films == nil)
            #expect(await SlowRead.answer(about: "\(disk.path)/music", within: 3_600) { 1 } == nil)
            #expect(await SlowRead.answer(about: directory.url.path(percentEncoded: false), within: 3_600) { 1 } == 1)

            release.signal()
            try await until("the disk is asked again", asking: {
                await SlowRead.answer(about: "\(disk.path)/music", within: 3_600) { 1 } == 1
            })
        }
    }

    @Test func aReadAboutADiskNeverWaitsForItself() async throws {
        let directory = try TemporaryDirectory()
        let disk = networkDisk(at: try directory.directory("nas"))

        let isSilent = await MountTable.$alsoMounted.withValue([disk]) {
            await SlowRead.answer(about: disk.path, within: 30) { SlowRead.isSilent(disk, unlessHeardWithin: .zero) }
        }

        #expect(isSilent == false)
    }

    @Test func answersWhatTheReadFound() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("folder/one")
        try directory.file("folder/two")
        let file = try directory.file("plain.txt")

        let names = try #require(await SlowRead.names(in: directory.url.appending(path: "folder")))
        #expect(Set(names) == ["one", "two"])
        // Anything that is not a folder holds nothing, which is an answer.
        #expect(await SlowRead.names(in: file) == [])
        #expect(await SlowRead.names(in: directory.url.appending(path: "missing")) == [])
    }

    /// Only a folder that is not there, or is not a folder, holds nothing. Any other error leaves what it holds
    /// unknown: a link that leads back to itself stands in for the errors a disk or a file provider can give.
    @Test func aFolderThatCouldNotBeListedIsNotEmpty() async throws {
        let directory = try TemporaryDirectory()
        let loop = directory.url.appending(path: "loop")
        let path = loop.path(percentEncoded: false)
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: "loop")

        #expect(await SlowRead.names(in: loop) == nil)
    }
}
