import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct BackgroundItemShowInFinderTests {
    private static func job(program: String, isFileGone: Bool) -> BackgroundItem {
        var item = BackgroundItem(
            label: "org.example.agent", kind: .agent, source: .userLibrary,
            plistURL: URL(filePath: "/org.example/org.example.agent.plist"), program: program, runsAtLoad: true,
            keepsAlive: false, ownerBundleIdentifier: nil, ownerName: nil, ownerURL: nil, isOrphan: true,
            state: .running(pid: 42), isDisabled: false
        )
        item.isFileGone = isFileGone
        return item
    }

    @Test func aJobWhoseFileIsGoneShowsItsProgramOnlyWhileItIsOnTheDisk() {
        let gone = Self.job(program: "/org.example/Gone.app/Contents/MacOS/agent", isFileGone: true)
        let there = Self.job(program: "/bin/sh", isFileGone: true)

        #expect(BackgroundItemDetailView.finderURL(of: gone) == nil)
        #expect(BackgroundItemDetailView.finderURL(of: there) == URL(filePath: "/bin/sh"))
    }
}
