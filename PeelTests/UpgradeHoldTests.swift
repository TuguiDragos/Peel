import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
@Suite(.holdsTheSkeletonShapes)
struct UpgradeHoldTests {
    @Test(.untilItIsAHang, arguments: [PageAtRestTests.Page.appPage, .severalApps])
    func moveToTrashWaitsWhileHomebrewUpgradesAnAppOfThePage(page: PageAtRestTests.Page) async throws {
        let cask = #"{"token":"atlas","installed":"1.0","version":"2.0","outdated":true,"artifacts":[]}"#
        let brew = try StandInBrew(info: #"echo '{"formulae":[],"casks":[\#(cask)]}'"#)
        defer { brew.goAway() }
        var installed: [InstalledApp] = []
        let homebrew = HomebrewLibrary(appsOfCask: { _ in installed }, exclusions: { .none })
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        let atlas = try #require(homebrew.packages?.first)
        let pages = try await MadeUpPages(homebrew: homebrew)
        defer { pages.forget() }
        try pages.fillTheHome()
        installed = [pages.app("Atlas")]
        let made = try await pages.pageOfOneThing(page)
        let stopListening = VoiceOverHears.listen()
        defer { stopListening() }
        let window = VoiceOverHears.window(showing: made.view, size: CGSize(width: 706, height: 900))
        defer { window.contentView = nil }
        let pause = Duration.milliseconds(60)
        func mayMove() -> Bool {
            let heard = VoiceOverHears(in: window)
            return heard.buttons.contains("Move to Trash") && !heard.dimmedButtons.contains("Move to Trash")
        }

        try await until("the page has its rows", pause: pause) { made.hasAnswer() && mayMove() }
        homebrew.runningCommand = .upgrade(atlas.id)
        try await until("Move to Trash waits", pause: pause) { !mayMove() }
        if page == .severalApps {
            let says = { VoiceOverHears(in: window).inOrder.contains("Upgrading\u{2026}") }
            try await until("the bar says why", pause: pause, says)
        }
        homebrew.runningCommand = nil
        try await until("Move to Trash is back", pause: pause) { mayMove() }
    }
}
