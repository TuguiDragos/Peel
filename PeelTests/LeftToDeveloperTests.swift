import Foundation
@testable import Peel
import PeelCore
import SwiftUI
import Testing

struct LeftToDeveloperTests {
    @Test func theTitleSaysWhatDeveloperToolsHoldOncePeelKnows() {
        #expect(SpaceDetailView.developerTitle(SizeTotal([nil, nil])).key == "Part of this folder belongs to developer tools")
        #expect(SpaceDetailView.developerTitle(SizeTotal([376_000_000])).key == "%@ of this folder belongs to developer tools")
        #expect(
            SpaceDetailView.developerTitle(SizeTotal([376_000_000, nil])).key
                == "%@ of this folder belongs to developer tools"
        )
    }

    @MainActor @Test func theNoticeKeepsItsHeightInEveryLanguageOnceTheFoldersAreMeasured() {
        let tools = URL(filePath: "/Users/you/Library/Caches/org.example.tools", directoryHint: .isDirectory)
        let builds = URL(filePath: "/Users/you/Library/Caches/org.example.builds", directoryHint: .isDirectory)
        var everyHeight: Set<[Double]> = []
        for language in Bundle.main.localizations where language != "Base" {
            func heights(_ sizes: [URL: Int64]) -> [Double] {
                let notice = SpaceDetailView.developerNotice([tools, builds], sizes: sizes)
                    .environment(\.locale, Locale(identifier: language))
                let host = NSHostingController(rootView: notice)
                return stride(from: 440, through: 700, by: 10).map {
                    host.sizeThatFits(in: CGSize(width: $0, height: 1_000)).height
                }
            }
            let unmeasured = heights([:])
            #expect(heights([tools: 461_000_000, builds: 8_000]) == unmeasured, "\(language)")
            #expect(heights([tools: 888_880_000_000]) == unmeasured, "\(language), only one folder measured")
            everyHeight.insert(unmeasured)
        }
        #expect(everyHeight.count > 1, "every language measured alike, so the locale never reached the words")
    }

    @Test func copyDetailsHoldsEveryFolderWithItsSizeWhenKnown() {
        let tools = URL(filePath: "/Library/Caches/org.example.tools", directoryHint: .isDirectory)
        let builds = URL(filePath: "/Library/Caches/org.example.builds", directoryHint: .isDirectory)

        let details = FolderListPopover.details(of: [tools, builds], sizes: [tools: 376_000_000])

        #expect(details == "\(String(localized: "\(tools.abbreviatedPath) (\(Int64(376_000_000).byteCount))"))\n\(builds.abbreviatedPath)")
    }
}
