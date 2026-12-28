import Foundation
@testable import Peel
import Testing

@MainActor
struct OutputFollowerTests {
    @Test(.untilItIsAHang) func theEndOfABurstShowsThoughNothingComesAfterIt() async throws {
        var shown: [String] = []
        let output = OutputFollower { shown.append($0) }
        output.add(Data("one\n".utf8))
        try await until("the first line shows") { shown == ["one\n"] }

        output.add(Data("two\n".utf8))
        output.add(Data("three\n".utf8))
        try await until("the end of the burst shows") { shown.last == "one\ntwo\nthree\n" }

        #expect(shown.count == 2, "a burst shows once")
        #expect(output.finish() == "one\ntwo\nthree\n")
    }
}
