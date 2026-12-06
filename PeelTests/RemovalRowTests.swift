import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct RemovalRowTests {
    private final class Rows: RowSelection {
        var selectedURLs: Set<URL> = []
    }

    private func height(atWidth width: CGFloat) -> CGFloat {
        let row = RemovalRow(
            url: URL(filePath: "/org.example/file.txt"), icon: .symbol("doc"), detail: nil, kind: "Application",
            size: 1_000, selection: Rows(), isSelected: false
        )
        return NSHostingView(rootView: row.frame(width: width)).fittingSize.height
    }

    @available(macOS 27, *)
    @Test func aRowTooNarrowForItsColumnsIsAsTallAsItsSecondLineFromItsFirstLayout() {
        #expect(height(atWidth: 300) > height(atWidth: 900))
    }

    @Test func aBadgeGoesUnderAPathItWouldCutShort() {
        let long = "/private/var/folders/xl/ts3ckjjj0xgfv2c3l2b6hg7r0000gn/T/com.apple.WebKit.GPU+org.example.app"
        #expect(badgedHeight(of: long, atWidth: 600) > badgedHeight(of: long, atWidth: 2_000))
        #expect(badgedHeight(of: "/org.example/a.plist", atWidth: 600) == badgedHeight(of: "/org.example/a.plist", atWidth: 2_000))
    }

    @Test func anItemInsideAListedFolderShowsItsWholePathOnOneLine() {
        func height(insideListed: String?) -> CGFloat {
            let row = RemovalRow(
                url: URL(filePath: "/Library/Application Support/org.example.vendor/org.example.app"),
                insideListed: insideListed, icon: .symbol("folder"), detail: nil, kind: "Application Support",
                size: 1_000, selection: Rows(), isSelected: false
            )
            return NSHostingView(rootView: row.frame(width: 900)).fittingSize.height
        }

        #expect(height(insideListed: "/Library/Application Support/org.example.vendor") == height(insideListed: nil))
    }

    private func badgedHeight(of path: String, atWidth width: CGFloat) -> CGFloat {
        let row = RemovalRow(
            url: URL(filePath: path), icon: .symbol("folder"), detail: nil, size: 1_000, isLeftAlone: true,
            selection: Rows(), isSelected: false
        )
        return NSHostingView(rootView: row.frame(width: width)).fittingSize.height
    }
}
