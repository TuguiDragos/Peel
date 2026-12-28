import Foundation
@testable import PeelCore
import Testing

/// Runs a test as on a Mac with no Homebrew, so what this Mac's has installed never decides its result.
struct WithoutHomebrew: SuiteTrait, TestTrait, TestScoping {
    func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @concurrent @Sendable () async throws -> Void
    ) async throws {
        let nowhere = URL(filePath: "/org.example.nowhere/bin/brew")
        try await Homebrew.$standIn.withValue(nowhere) { try await function() }
    }
}

extension Trait where Self == WithoutHomebrew {
    static var withoutHomebrew: Self { Self() }
}
