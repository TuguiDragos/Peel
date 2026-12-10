import Testing

/// Runs a test that reads the icons `IconCache` holds, or empties them as a change of the icon style does, while no
/// other such test runs: the cache is one for the whole process, and the tests of a run go in parallel.
nonisolated struct HoldsTheIconCache: SuiteTrait, TestTrait, TestScoping {
    func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @concurrent @Sendable () async throws -> Void
    ) async throws {
        try await Turn.shared.run(function)
    }

    private actor Turn {
        static let shared = Turn()
        private var isTaken = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func run(_ body: @concurrent @Sendable () async throws -> Void) async throws {
            if isTaken {
                await withCheckedContinuation { waiting.append($0) }
            } else {
                isTaken = true
            }
            defer {
                if waiting.isEmpty { isTaken = false } else { waiting.removeFirst().resume() }
            }
            try await body()
        }
    }
}

extension Trait where Self == HoldsTheIconCache {
    static var holdsTheIconCache: Self { Self() }
}
