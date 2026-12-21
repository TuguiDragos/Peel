import Darwin
import Testing

/// The processor time `work` takes on this thread, which other tests taking the processor do not stretch.
func processorTime(of work: () -> Void) -> Duration {
    let started = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    work()
    return .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - started))
}

/// Runs `work` at user-initiated priority and times it where it returns. A task at the default priority resumes only
/// once every test queued before it has had a thread, and that wait would be counted too.
func timedWhereItRuns<Value: Sendable>(
    _ work: @escaping @Sendable () async -> Value
) async -> (value: Value, took: Duration) {
    await Task.detached(priority: .userInitiated) {
        let clock = ContinuousClock()
        let start = clock.now
        let value = await work()
        return (value, clock.now - start)
    }.value
}

/// How long a test waits for what it expects before it fails, under the patience of `Scripts/test_package.sh`, so the
/// wait fails alone.
let waitLimit: Duration = .seconds(600)

/// Waits until `condition` holds, and fails the test with `what` once `limit` has passed: a test never waits for good.
func until(
    _ what: Comment, limit: Duration = waitLimit, pause: Duration = .milliseconds(1), yielding: Bool = false,
    isolation: isolated (any Actor)? = #isolation, sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () -> Bool
) async throws {
    let held = try await holds(within: limit, pause: pause, yielding: yielding, isolation: isolation, condition)
    try #require(held, what, sourceLocation: sourceLocation)
}

func holds(
    within limit: Duration, pause: Duration = .milliseconds(1), yielding: Bool = false,
    isolation: isolated (any Actor)? = #isolation, _ condition: () -> Bool
) async throws -> Bool {
    let deadline = ContinuousClock.now + limit
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        if yielding { await Task.yield() } else { try await Task.sleep(for: pause) }
    }
    return true
}

/// The same wait for an answer that is asked for asynchronously.
func until(
    _ what: Comment, limit: Duration = waitLimit, pause: Duration = .milliseconds(1),
    isolation: isolated (any Actor)? = #isolation, sourceLocation: SourceLocation = #_sourceLocation,
    asking condition: () async -> Bool
) async throws {
    let held = try await holds(within: limit, pause: pause, isolation: isolation, asking: condition)
    try #require(held, what, sourceLocation: sourceLocation)
}

func holds(
    within limit: Duration, pause: Duration = .milliseconds(1), isolation: isolated (any Actor)? = #isolation,
    asking condition: () async -> Bool
) async throws -> Bool {
    let deadline = ContinuousClock.now + limit
    while !(await condition()) {
        guard ContinuousClock.now < deadline else { return false }
        try await Task.sleep(for: pause)
    }
    return true
}

/// The same wait on a thread that cannot suspend; false once `limit` has passed.
@discardableResult
func untilNow(
    _ what: Comment, limit: Duration = waitLimit, pause: Duration = .milliseconds(1),
    sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool
) -> Bool {
    let held = holdsNow(within: limit, pause: pause, condition)
    if !held { Issue.record(what, sourceLocation: sourceLocation) }
    return held
}

func holdsNow(within limit: Duration, pause: Duration = .milliseconds(1), _ condition: () -> Bool) -> Bool {
    let deadline = ContinuousClock.now + limit
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        usleep(useconds_t(pause.components.attoseconds / 1_000_000_000_000 + pause.components.seconds * 1_000_000))
    }
    return true
}
