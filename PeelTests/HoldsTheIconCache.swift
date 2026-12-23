import Testing

/// Runs a test that reads or changes something the whole process has one of, while no other test that holds the same
/// runs: the tests of a run go in parallel.
nonisolated struct HoldsInTurn: SuiteTrait, TestTrait, TestScoping {
    fileprivate let turn: Turn

    func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @concurrent @Sendable () async throws -> Void
    ) async throws {
        try await turn.run(function)
    }

    fileprivate actor Turn {
        static let iconCache = Turn()
        static let skeletonShapes = Turn()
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

extension Trait where Self == HoldsInTurn {
    /// The icons `IconCache` holds, for a test that reads them, or empties them as a change of the icon style does.
    static var holdsTheIconCache: Self { Self(turn: .iconCache) }
    /// The shapes pages keep for their skeletons, for a test that shows a whole page.
    static var holdsTheSkeletonShapes: Self { Self(turn: .skeletonShapes) }
}
