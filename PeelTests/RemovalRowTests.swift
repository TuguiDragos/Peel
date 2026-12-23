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

    @Test func aBadgeStaysBesideAPathCutShortWhileThePathKeepsRoomToBeRead() {
        let long = "/private/var/folders/xl/ts3ckjjj0xgfv2c3l2b6hg7r0000gn/T/com.apple.WebKit.GPU+org.example.app"
        #expect(badgedHeight(of: long, atWidth: 600) == badgedHeight(of: long, atWidth: 2_000))
        #expect(badgedHeight(of: long, atWidth: 360) > badgedHeight(of: long, atWidth: 2_000))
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

    @Test func aRowWithABadgeIsNeverWiderThanItsTable() async throws {
        for hasKind in [true, false] {
            let limit = RemovalRow.compactBelow(hasKind: hasKind)
            for width in [limit - 8, limit, limit + 4, limit + 40] {
                for badge in ["locked", "excluded", "left alone"] {
                    let row = RemovalRow(
                        url: URL(filePath: "/Library/LaunchDaemons/org.example.vendor.helper.plist"),
                        icon: .symbol("gearshape.2"), detail: nil, kind: hasKind ? "Launch Daemon" : nil, size: 4_096,
                        isLocked: badge == "locked", isExcluded: badge == "excluded", isLeftAlone: badge == "left alone",
                        selection: Rows(), isSelected: false
                    )
                    try await Self.settles(row, within: width, "\(badge), kind \(hasKind), in \(width)")
                }
            }
        }
    }

    private final class Measured {
        var width: CGFloat = 0
    }

    /// Lays `row` out in a window `width` wide until its own measuring has brought it within that width, then lays it
    /// out again as often as it once was and asks again, since that measuring can still change it.
    private static func settles(_ row: RemovalRow, within width: CGFloat, _ which: String) async throws {
        let measured = Measured()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 120), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(
            rootView: row
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { measured.width = $0 }
                .frame(width: width, alignment: .leading)
        )
        try await until("\(which): the row comes within its table", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return measured.width > 0 && measured.width <= width + 0.5
        }
        for _ in 0..<20 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(measured.width <= width + 0.5, "\(which): \(measured.width) wide once laid out again")
    }

    @Test func theNoteOfASelectedRowKeepsTheReasonAndNoLongerSaysItIsUnselected() {
        let reason = " a wallet is inside. Not selected: twice."
        let shared = "Also used by Tide."
        let warning = "\(shared)\n\n" + String(localized: "Not selected:") + reason
        func caution(isSelected: Bool) -> String? {
            RemovalRow(
                url: URL(filePath: "/Users/me/Library/org.example.app"), icon: .symbol("folder"), detail: nil,
                warning: warning, size: 1_000, selection: Rows(), isSelected: isSelected
            ).caution
        }

        #expect(caution(isSelected: false) == warning)
        #expect(caution(isSelected: true) == "\(shared)\n\n" + String(localized: "Not recommended:") + reason)
    }

    private func badgedHeight(of path: String, atWidth width: CGFloat) -> CGFloat {
        let row = RemovalRow(
            url: URL(filePath: path), icon: .symbol("folder"), detail: nil, size: 1_000, isLeftAlone: true,
            selection: Rows(), isSelected: false
        )
        return NSHostingView(rootView: row.frame(width: width)).fittingSize.height
    }
}
