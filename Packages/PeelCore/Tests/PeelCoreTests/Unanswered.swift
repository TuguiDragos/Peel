import Foundation
import Synchronization
@testable import PeelCore
import Testing

/// Stand-in measures for folders that never answer until the task that asked is canceled. A folder a file
/// provider holds can keep `FileSize` waiting like this until its budget runs out. A scan stopped while it
/// waits on one must return at once and ask about nothing more, or Stop would leave it walking the disk.
final class Unanswered: Sendable {
    private let asked = Mutex(0)
    private let finished = Mutex(false)

    var count: Int { asked.withLock { $0 } }

    var measure: FileSize.Measure {
        { [self] _ in
            await wait()
            return nil
        }
    }

    var walk: LeftoverScanner.Measure {
        { [self] _ in
            await wait()
            return nil
        }
    }

    var gather: FileSearch.Gather {
        { [self] _ in
            await wait()
            return nil
        }
    }

    var pkgutil: PackageReceipts.Pkgutil {
        { [self] _ in
            await wait()
            return nil
        }
    }

    var teamsOfDaemons: @Sendable ([String]) async -> [String: String]? {
        { [self] _ in
            await wait()
            return nil
        }
    }

    private func wait() async {
        asked.withLock { $0 += 1 }
        try? await Task.sleep(for: .seconds(3_600))
    }

    /// The stand-ins answer after an hour, so a scan back within a minute returned for the cancel, even on a busy Mac.
    static let returnsForTheCancel: Duration = .seconds(60)

    /// Runs `scan` and cancels it 50 ms after its first request, once everything it asks at the same time is
    /// waiting. Returns how long the scan took to return after the cancel, and how many folders it asked about
    /// before and after it. The scan runs at the priority SwiftUI gives a page's task, as a page's scan does, and is
    /// timed where it returns, so the other tests running beside it do not stretch what is measured.
    func stop(
        _ scan: @escaping @Sendable () async -> Void
    ) async throws -> (took: Duration, askedBefore: Int, askedAfter: Int) {
        let clock = ContinuousClock()
        let running = Task(priority: .userInitiated) { [self] in
            await scan()
            finished.withLock { $0 = true }
            return clock.now
        }
        try await until("the scan asks about a folder", pause: .milliseconds(2)) {
            count > 0 || finished.withLock { $0 }
        }
        guard count > 0 else {
            Issue.record("the scan finished without asking about a folder")
            return (.zero, 0, 0)
        }
        try await Task.sleep(for: .milliseconds(50))
        let before = count
        let stopped = clock.now
        running.cancel()
        let returned = await running.value
        return (returned - stopped, before, count - before)
    }
}
