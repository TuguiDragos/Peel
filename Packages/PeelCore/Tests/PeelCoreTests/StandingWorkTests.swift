@testable import PeelCore
import Testing

@MainActor
struct StandingWorkTests {
    /// Remove Peel pauses the work Peel keeps running, a folder watcher among it, so nothing writes Peel's files again
    /// while they go to the Trash, and resumes it when Peel stays where it was.
    @Test func pausesEveryPieceAndResumesThem() async throws {
        var started = 0
        var ended = 0
        let (changes, _) = AsyncStream<Void>.makeStream()
        let work = StandingWork(scans: RunningScans())
        work.start([{
            started += 1
            for await _ in changes {}
            ended += 1
        }])
        try await until("the piece starts", yielding: true) { started == 1 }

        work.pause()
        try await until("the piece ends with the pause", yielding: true) { ended == 1 }

        work.resume()
        try await until("the piece starts again", yielding: true) { started == 2 }
        work.start([{ started += 10 }])
        await giveTheMainActorItsTurns()
        #expect(started == 2, "a second start ran the work again")
        work.pause()
    }

    @Test func aPauseStopsEveryPagesScanAndWhatItWasGivenToStop() async throws {
        let scans = RunningScans()
        let work = StandingWork(scans: scans)
        let run = ScanRun(among: scans)
        let finished = ScanRun(among: scans)
        var stopped = 0
        _ = await finished.run { true }
        let (never, _) = AsyncStream<Void>.makeStream()
        work.start([{}], stoppingWithIt: [{ stopped += 1 }])
        let scan = Task {
            await run.run {
                for await _ in never {}
                return true
            }
        }
        try await until("the scan runs", yielding: true) { run.isRunning }

        work.pause()

        #expect(!run.isRunning)
        #expect(run.wasStopped)
        #expect(!finished.wasStopped)
        #expect(stopped == 1)
        #expect(await scan.value == nil)
    }

    @Test func aScanOfAnotherListKeepsRunningThroughAPause() async throws {
        let work = StandingWork(scans: RunningScans())
        let run = ScanRun(among: RunningScans())
        let (never, _) = AsyncStream<Void>.makeStream()
        let scan = Task {
            await run.run {
                for await _ in never {}
                return true
            }
        }
        try await until("the scan runs", yielding: true) { run.isRunning }

        work.pause()

        #expect(run.isRunning)
        run.stop()
        _ = await scan.value
    }

    /// Work started from the main actor runs in the order it was queued there, so these turns give it time to start.
    private func giveTheMainActorItsTurns() async {
        for _ in 0..<1_000 {
            await Task.yield()
        }
    }
}
