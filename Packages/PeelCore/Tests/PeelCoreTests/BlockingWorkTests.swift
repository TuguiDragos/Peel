import Dispatch
import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct BlockingWorkTests {
    private let film = URL(filePath: "/Volumes/org.example.Films/film.mov")

    @Test func aReadOnADiskThatFallsSilentIsLetGo() async {
        let isSilent = Mutex(false)
        let disk = DispatchSemaphore(value: 0)
        defer { disk.signal() }

        let read = await UnansweringDisk.mounted(
            at: [film.deletingLastPathComponent()], while: { isSilent.withLock { $0 } }
        ) {
            await BlockingWork.run(onTheDiskOf: film) { _ in
                isSilent.withLock { $0 = true }
                _ = disk.wait(timeout: .now() + 3_600)
                return 1
            }
        }

        #expect(read == nil)
    }

    @Test func aReadOnASilentDiskNeverBegins() async {
        let hasBegun = Mutex(false)

        let read = await UnansweringDisk.mounted(at: [film.deletingLastPathComponent()]) {
            await BlockingWork.run(onTheDiskOf: film) { _ in
                hasBegun.withLock { $0 = true }
                return 1
            }
        }

        #expect(read == nil && !hasBegun.withLock { $0 })
    }

    @Test func aSlowReadOnADiskThatAnswersIsWaitedFor() async {
        let read = await UnansweringDisk.mounted(at: [film.deletingLastPathComponent()], while: { false }) {
            await BlockingWork.run(onTheDiskOf: film) { _ in
                Thread.sleep(forTimeInterval: 2.5)
                return 1
            }
        }

        #expect(read == 1)
    }
}
