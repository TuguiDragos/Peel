import Foundation
@testable import Peel
import Testing

struct SponsorLinkTests {
    @Test func sponsorPeelOpensThePageOfTheAccountFundingNames() throws {
        let funding = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: ".github/FUNDING.yml")
        let lines = try String(contentsOf: funding, encoding: .utf8).split(separator: "\n")
        let account = try #require(lines.lazy.compactMap { line -> String? in
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return parts.count == 2 && parts[0] == "github" ? parts[1] : nil
        }.first)

        #expect(Links.sponsor == URL(string: "https://github.com/sponsors/\(account)"))
    }
}
