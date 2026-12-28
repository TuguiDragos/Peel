import Foundation
@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct HomebrewUninstallRefusalTests {
    private func refusal(_ whoRemovesItsApps: [WhoRemoves?]) -> String? {
        HomebrewDetailView.uninstallRefusal(
            of: HomebrewPackage(name: "example", kind: .cask), homebrew: HomebrewLibrary(exclusions: { Exclusions() }),
            whoRemovesItsApps: whoRemovesItsApps
        )?.key
    }

    @Test func aCaskWaitsUntilItIsKnownWhoRemovesEachOfItsApps() {
        let guarded = RemovedElsewhere.onceItsSystemExtensionsAreOff(
            CarriedSystemExtensions(names: ["Example Guard"], inAnAppInside: ["Example Guard"])
        )

        #expect(refusal([]) == nil)
        #expect(refusal([.itsPage]) == nil)
        #expect(refusal([.itsPage, nil]) == "Checking…")
        #expect(refusal([nil, .elsewhere(guarded)]) == guarded.explanation.key)
    }

    @Test func aProductLeftToHomebrewIsUninstalledFromThePageOfItsCask() throws {
        let page = try #require(URL(string: "https://example.com/uninstall"))
        func app(leftToHomebrew: Bool) -> WhoRemoves {
            var made = MakersUninstaller(
                maker: "Example", step: .command("brew uninstall --cask example"), instructions: page, removes: nil
            )
            made.removedByHomebrew = leftToHomebrew
            return .elsewhere(.byItsMaker(made))
        }

        #expect(refusal([app(leftToHomebrew: true)]) == nil)
        #expect(refusal([app(leftToHomebrew: false)]) == "Left alone: use its own uninstaller.")
        #expect(refusal([app(leftToHomebrew: true), app(leftToHomebrew: false)]) == "Left alone: use its own uninstaller.")
    }
}
