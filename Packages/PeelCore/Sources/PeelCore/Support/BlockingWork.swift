import Foundation
import Synchronization

/// Runs work that may wait in the kernel, such as reads on a network volume that stopped answering, on a queue of its
/// own rather than on the threads Swift's tasks share, as `SlowRead` does with a thread, at a fraction of its cost per
/// item and with no budget. The task waits until the work answers or the task is canceled; the work can check
/// `isGivenUp` and stop, and whatever it gives after that is dropped.
enum BlockingWork {
    private static let queue = DispatchQueue(
        label: "com.tuguidragos.Peel.blocking-work", qos: .userInitiated, attributes: .concurrent
    )

    static func run<T: Sendable>(
        _ work: @escaping @Sendable (_ isGivenUp: @escaping @Sendable () -> Bool) -> T
    ) async -> T? {
        guard !Task.isCancelled else { return nil }
        let answer = SlowRead.Answer<T>()
        queue.async { answer.give(work { answer.isGivenUp }) }
        return await answer.wait(nil)
    }

    /// The same for work on the disk of `place`, which says it goes on each time it asks `isGivenUp`. Nil too once it
    /// says nothing and that disk, a network one, does not answer. A read begun on a disk that does not answer keeps
    /// the whole process from ending until it does, so the disk is asked first.
    static func run<T: Sendable>(
        onTheDiskOf place: URL, _ work: @escaping @Sendable (_ isGivenUp: @escaping @Sendable () -> Bool) -> T
    ) async -> T? {
        guard let disk = OwnDisks.networkDisk(of: PathPattern.comparablePath(of: place)) else { return await run(work) }
        guard await !SlowRead.fellSilent(disk) else { return nil }
        let steps = Steps()
        return await withTaskGroup(of: T?.self) { group in
            group.addTask {
                await run { isGivenUp in
                    work {
                        steps.count.wrappingAdd(1, ordering: .relaxed)
                        return isGivenUp()
                    }
                }
            }
            group.addTask {
                var seen = -1
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    let taken = steps.count.load(ordering: .relaxed)
                    if taken == seen, await SlowRead.fellSilent(disk) { return nil }
                    seen = taken
                }
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    private final class Steps: Sendable {
        let count = Atomic<Int>(0)
    }
}
