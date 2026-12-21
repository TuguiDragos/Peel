import Observation
import Testing

extension Trait where Self == TimeLimitTrait {
    /// The limit of a test that would wait for good when what it waits for never comes. It counts the test's wait for
    /// the main thread too, which every hosted test shares, so it is far above what the whole suite takes on a slow
    /// Mac. A test past its limit also costs the run every test still going: xcodebuild stops the app and starts it
    /// again. The Checks workflow reads the number: it warns once the suite takes half of it.
    static var untilItIsAHang: Self { .timeLimit(.minutes(30)) }
}

/// How long a test waits for what it expects before it fails, under `untilItIsAHang`, so the wait fails alone.
nonisolated let waitLimit: Duration = .seconds(600)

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

/// The same wait, told each change through `Observations`; answers the value that met `condition`.
@discardableResult
func until<Value: Sendable>(
    _ what: Comment, limit: Duration = waitLimit, sourceLocation: SourceLocation = #_sourceLocation,
    observing value: @escaping @MainActor @Sendable () -> Value,
    _ condition: @escaping @MainActor @Sendable (Value) -> Bool
) async throws -> Value {
    try #require(await observed(within: limit, observing: value, condition), what, sourceLocation: sourceLocation)
}

func observed<Value: Sendable>(
    within limit: Duration, observing value: @escaping @MainActor @Sendable () -> Value,
    _ condition: @escaping @MainActor @Sendable (Value) -> Bool
) async -> Value? {
    let observing = Task { @MainActor () -> Value? in
        for await seen in Observations(value) where condition(seen) { return seen }
        return nil
    }
    let timer = Task {
        try? await Task.sleep(for: limit)
        observing.cancel()
    }
    let found = await observing.value
    timer.cancel()
    return found
}
