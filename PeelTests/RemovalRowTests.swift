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

    @Test func aRowWithABadgeIsNeverWiderThanItsTable() async {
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
                    let laidOut = await Self.width(of: row, in: width)
                    #expect(laidOut <= width + 0.5, "\(badge), kind \(hasKind), in \(width): \(laidOut) wide")
                }
            }
        }
    }

    private final class Measured {
        var width: CGFloat = 0
    }

    /// How wide `row` lays itself out in a window `width` wide, once its own measuring has settled.
    private static func width(of row: RemovalRow, in width: CGFloat) async -> CGFloat {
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
        for _ in 0..<20 {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(5))
        }
        return measured.width
    }

    private func badgedHeight(of path: String, atWidth width: CGFloat) -> CGFloat {
        let row = RemovalRow(
            url: URL(filePath: path), icon: .symbol("folder"), detail: nil, size: 1_000, isLeftAlone: true,
            selection: Rows(), isSelected: false
        )
        return NSHostingView(rootView: row.frame(width: width)).fittingSize.height
    }
}
