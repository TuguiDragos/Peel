import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct HomebrewFindingRowTests {
    private final class Frame {
        var size: CGSize = .zero
    }

    private static let line = "Command-line tools using this file may accept forged TLS certificates:"

    /// The texts are Homebrew's own (`diagnostic.rb` in 7.0.22), broken as it breaks them.
    @Test func aSentenceHomebrewBrokeForTerminalIsWholeAgain() {
        #expect(HomebrewFindingRow.summaryAndDetails(of: """
            You have unlinked kegs in your Cellar.
            Leaving kegs unlinked can lead to build trouble and cause formulae that depend on
            those kegs to fail to run properly once built.

            """) == [
                "You have unlinked kegs in your Cellar.",
                "Leaving kegs unlinked can lead to build trouble and cause formulae that depend on those kegs to fail to run properly once built.",
            ])
        #expect(HomebrewFindingRow.summaryAndDetails(of: """
            Files in /usr/local/lib may affect Homebrew builds. If a build fails,
            check which software installed these files before moving or removing them.

            Unexpected dylibs:
              /usr/local/lib/libone.dylib
              /usr/local/lib/libtwo.dylib

            """) == [
                "Files in /usr/local/lib may affect Homebrew builds.",
                "If a build fails, check which software installed these files before moving or removing them.",
                "Unexpected dylibs:", "/usr/local/lib/libone.dylib", "/usr/local/lib/libtwo.dylib",
            ])
        #expect(HomebrewFindingRow.summaryAndDetails(of: "Homebrew's \"bin\" was not found in your PATH.\n")
            == ["Homebrew's \"bin\" was not found in your PATH."])
        #expect(HomebrewFindingRow.remedy("""
            Run `brew doctor` afterwards and after system updates, which can restore
            the roots.
            For details and software update plans, see:
              https://example.org/advisory

            """, above: []) == """
            Run brew doctor afterwards and after system updates, which can restore the roots. \
            For details and software update plans, see:
              https://example.org/advisory
            """)
    }

    @Test func theAdviceLeavesTheCommandsToTheRowsUnderIt() {
        #expect(HomebrewFindingRow.remedy("""
            Please remove it by running:
              brew untap homebrew/core

            """, above: ["brew untap homebrew/core"]) == "Please remove it by running:")
        #expect(HomebrewFindingRow.remedy("""
            Run `brew link` on these:
              harbor
              tide

            """, above: ["brew link harbor", "brew link tide"]) == "Run brew link on these:")

        let saysMore = """
            Run `brew link` on these:
              harbor
            `brew link` cannot be run on these while their conflicts are linked:
              tide (conflicts with tide@2)

            """
        #expect(HomebrewFindingRow.remedy(saysMore, above: ["brew link harbor"]) == """
            Run brew link on these:
              harbor
            brew link cannot be run on these while their conflicts are linked:
              tide (conflicts with tide@2)
            """)
    }

    @Test func aLineOfHomebrewsTextUnderItsSummaryIsShownWhole() async throws {
        let frame = Frame()
        let list = List {
            HomebrewFindingLine(line: Self.line)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { frame.size = $0 }
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: ListColumn.width, height: 400), styleMask: [.titled],
            backing: .buffered, defer: true
        )
        window.contentView = NSHostingView(rootView: list)

        try await until("the line is laid out", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return frame.size != .zero
        }

        let caption = NSFont.preferredFont(forTextStyle: .caption1).pointSize
        let needed = (Self.line as NSString).boundingRect(
            with: CGSize(width: frame.size.width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.monospacedSystemFont(ofSize: caption, weight: .regular)]
        ).height
        #expect(frame.size.width > 0)
        #expect(frame.size.height + 1 >= needed.rounded(.up))
    }
}
