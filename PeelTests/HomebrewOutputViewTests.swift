@testable import Peel
import SwiftUI
import Testing

@MainActor
struct HomebrewOutputViewTests {
    @Test func theSheetIsAsTallAsWhatItSaysUntilThatScrolls() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let helper = HelperModel.notAsking()
        let home = HomeModel(helper: helper, defaults: madeUp.defaults)
        func height(of output: String) async throws -> Double {
            let sheet = HomebrewOutputView(result: HomebrewLibrary.CommandResult(ending: .finished, output: output))
            return try await OwnSize.of(sheet.environment(home).environment(helper)).height
        }
        func lines(_ count: Int) -> String { Array(repeating: "a line", count: count).joined(separator: "\n") }

        let one = try await height(of: "Already up-to-date.")
        #expect(try await height(of: "") == one)
        #expect(try await height(of: "Already up-to-date.\n") == one, "Homebrew ends each line it writes")
        #expect(try await height(of: "\n") == one)
        let more = try await height(of: lines(10))
        #expect(more - one > 100 && more - one < 200, "\(one) and \(more)")
        let most = try await height(of: lines(40))
        #expect(most > more)
        #expect(try await height(of: lines(400)) == most)
    }

    @Test func onlyWhatHomebrewWroteIsInTheTypeOfATerminal() async throws {
        func width(isHomebrews: Bool) async throws -> Double {
            let thin = String(repeating: "i", count: 40)
            return try await OwnSize.of(HomebrewOutputText(output: thin, isHomebrews: isHomebrews)).width
        }
        #expect(try await width(isHomebrews: true) > 1.5 * width(isHomebrews: false))
    }
}
