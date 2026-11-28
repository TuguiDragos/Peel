import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct HomeContentTests {
    @Test func theGreetingWaitsForTheMacsDetailsSoItNeverMovesWhenTheyArrive() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let helper = HelperModel.notAsking()
        let home = HomeModel(helper: helper, defaults: madeUp.defaults)
        let stats = LifetimeStats(
            defaults: madeUp.defaults,
            history: FileManager.default.temporaryDirectory.appending(path: "org.example.home-content/removals.json")
        )
        let host = NSHostingController(rootView: HomeContent().environment(home).environment(helper).environment(stats))

        let size = host.sizeThatFits(in: CGSize(width: HomeArrangement.summaryWidth, height: 2_000))
        let spinner = NSHostingController(rootView: ProgressView().controlSize(.small))
            .sizeThatFits(in: CGSize(width: 2_000, height: 2_000))
        let margins = HomeArrangement.summaryMargins

        #expect(home.device == nil)
        #expect(size.height == spinner.height + margins.top + margins.bottom)
    }
}
