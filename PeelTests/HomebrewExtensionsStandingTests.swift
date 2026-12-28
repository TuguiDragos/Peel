import Foundation
@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct HomebrewExtensionsStandingTests {
    @Test func aCaskPageWaitsOnlyForAppsCarryingAnExtensionInTheirOwnFolder() {
        let plain = InstalledApp(
            url: URL(filePath: "/Applications/Plain.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.plain", name: "Plain"
        )
        let carrying = InstalledApp(
            url: URL(filePath: "/Applications/Filter.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.filter", name: "Filter", carriesSystemExtensions: true
        )
        let kept = RemovedElsewhere.onceItsSystemExtensionsAreOff(
            CarriedSystemExtensions(names: ["Example Guard"], inAnAppInside: ["Example Guard"])
        )

        #expect(HomebrewDetailView.extensionsStanding(of: [plain], answer: nil) == .known(nil))
        #expect(HomebrewDetailView.extensionsStanding(of: [plain], answer: ([plain.url], kept)) == .known(kept))
        #expect(HomebrewDetailView.extensionsStanding(of: [carrying], answer: nil) == .waiting)
        #expect(
            HomebrewDetailView.extensionsStanding(of: [carrying], answer: ([plain.url], nil)) == .waiting,
            "an answer about other apps"
        )
    }

    @Test func aProductLeftToHomebrewIsUninstalledFromThePageOfItsCask() throws {
        let page = try #require(URL(string: "https://example.com/uninstall"))
        func app(leftToHomebrew: Bool) -> RemovedElsewhere {
            var made = MakersUninstaller(
                maker: "Example", step: .command("brew uninstall --cask example"), instructions: page, removes: nil
            )
            made.removedByHomebrew = leftToHomebrew
            return .byItsMaker(made)
        }
        func refusal(_ apps: [RemovedElsewhere]) -> String? {
            HomebrewDetailView.uninstallRefusal(
                of: HomebrewPackage(name: "example", kind: .cask), homebrew: HomebrewLibrary(exclusions: { Exclusions() }),
                removedElsewhere: apps, extensions: .known(nil)
            )?.key
        }

        #expect(refusal([app(leftToHomebrew: true)]) == nil)
        #expect(refusal([app(leftToHomebrew: false)]) == "Left alone: use its own uninstaller.")
        #expect(refusal([app(leftToHomebrew: true), app(leftToHomebrew: false)]) == "Left alone: use its own uninstaller.")
    }
}
