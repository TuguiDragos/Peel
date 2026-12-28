import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct HomebrewProgressViewTests {
    @Test(.untilItIsAHang) func theOutputStartsAtTheTopAndItsEndIsFollowedOnceItFillsThePage() async throws {
        let outdated = #"{"formulae":[{"name":"tool","installed":[{"version":"1.0"}],"versions":{"stable":"2.0"},"outdated":true}],"casks":[]}"#
        // Writes two lines, a page and more once `fills` is there, and ends once it is gone, or this `brew` is.
        let brew = try StandInBrew(
            info: "echo '\(outdated)'", config: "echo 'HOMEBREW_NO_INSTALL_CLEANUP: set'",
            upgrade: #"""
            echo one; echo two; while [ -e "$0" ] && [ ! -e "$0.fills" ]; do sleep 0.05; done
            i=0; while [ $i -lt 200 ]; do echo "line $i"; i=$((i + 1)); done; echo last
            while [ -e "$0.fills" ]; do sleep 0.05; done
            """#
        )
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary(exclusions: { .none })
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        let tool = try #require(homebrew.packages?.first)
        let (window, host) = shown(HomebrewProgressView().environment(homebrew))
        defer { window.contentView = nil }
        let upgrade = Homebrew.$standIn.withValue(brew.url) {
            Task { await homebrew.run(.upgrade(tool.id), showsResult: false) }
        }

        try await until("the first lines are drawn", pause: .milliseconds(20)) {
            homebrew.progress?.contains("two") == true && !inkedRows(of: host).isEmpty
        }
        #expect(try #require(inkedRows(of: host).last) < 0.25, "they stand in the first quarter of the page")

        let fills = brew.url.appendingPathExtension("fills")
        try Data().write(to: fills)
        try await until("the page shows the end of the output", pause: .milliseconds(20)) {
            guard homebrew.progress?.contains("last") == true, let scroll = window.views(NSScrollView.self).first,
                  let document = scroll.documentView
            else { return false }
            window.layoutIfNeeded()
            return document.bounds.height > scroll.documentVisibleRect.height
                && abs(scroll.documentVisibleRect.maxY - document.bounds.maxY) <= 1
        }

        try FileManager.default.removeItem(at: fills)
        #expect(await upgrade.value?.ending == .finished)
    }

    /// macOS 27 blurs what scrolls under a bar of the page, and nothing under words in the title bar.
    @available(macOS 27, *)
    @Test(.untilItIsAHang) func whatRunsIsSaidInABarOfThePage() async throws {
        let page = HomebrewProgressView().environment(HomebrewLibrary()).environment(\.titleBarHeight, 52)
        let (window, host) = shown(page)
        defer { window.contentView = nil }

        try await until("the words are drawn", pause: .milliseconds(20)) { !inkedRows(of: host).isEmpty }
        #expect(try #require(inkedRows(of: host).last) * host.bounds.height < 52, "with no output yet")
    }

    private func shown(_ page: some View) -> (NSWindow, NSView) {
        let host = NSHostingView(rootView: page.background(.white).environment(\.colorScheme, .light))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        return (window, host)
    }

    /// Where dark marks stand, from 0 at the top of the view to 1 at its foot.
    private func inkedRows(of view: NSView) -> [Double] {
        view.layoutSubtreeIfNeeded()
        guard let drawn = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return [] }
        view.cacheDisplay(in: view.bounds, to: drawn)
        return stride(from: 0, to: drawn.pixelsHigh, by: 2).filter { y in
            stride(from: 0, to: drawn.pixelsWide, by: 2).contains { x in
                (drawn.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.brightnessComponent ?? 1) < 0.5
            }
        }.map { Double($0) / Double(drawn.pixelsHigh) }
    }
}
