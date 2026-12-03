import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct MarksBesideWordsTests {
    private final class Picks: RowSelection {
        var selectedURLs: Set<URL> = []
    }

    @Test func theChevronUnderTheBarsFigureSitsOnTheMiddleOfTheLowercaseLetters() throws {
        let pixels = try Rendered(of: SelectedOnPages(pages: 3).foregroundStyle(.black), scale: 4)
        let inked = Self.columns(of: pixels) { pixels.gray($0, $1) < 200 }
        let groups = Self.groups(inked, apart: 2.6, in: pixels)
        let chevron = try #require(groups.last)
        let words = groups.dropLast().flatMap(\.self)
        let baseline = try #require(pixels.baseline(of: words, in: 0..<pixels.lines, isInk: { $0 < 128 }))
        let box = try #require(Self.middle(of: chevron, in: pixels) { pixels.gray($0, $1) < 200 })
            - (try Self.inkOffset(of: Image(systemName: "chevron.up").font(.caption2.weight(.semibold))))

        let lowercase = baseline - Font.subheadline.xHeight / 2
        #expect(abs(box - lowercase) <= 0.25, "chevron at \(box), lowercase letters at \(lowercase)")
    }

    @Test func anExcludedAppsIdentifierSitsOnTheBaselineOfItsName() throws {
        let app = InstalledApp(
            url: URL(filePath: "/org.example/Hxe.app"), bundleIdentifier: "org.example.hxe", name: "Hxe", version: nil
        )
        let pixels = try Rendered(of: ExcludedAppRow(app: app, identifier: "org.example.hxe"), scale: 4)
        let name = Self.columns(of: pixels) { !pixels.isColored($0, $1) && pixels.gray($0, $1) < 60 }
        let end = try #require(name.last)
        let identifier = Self.columns(of: pixels) { x, y in
            x > end && !pixels.isColored(x, y) && (60..<200).contains(pixels.gray(x, y))
        }
        let rows = 0..<pixels.lines
        let nameBaseline = try #require(pixels.baseline(of: name, in: rows, isInk: { $0 < 60 }))
        let identifierBaseline = try #require(
            pixels.baseline(of: identifier, in: rows, isInk: { (60..<200).contains($0) })
        )

        #expect(abs(identifierBaseline - nameBaseline) <= 0.25, "identifier at \(identifierBaseline), name at \(nameBaseline)")
    }

    @Test func aFindingsTriangleSitsOnTheMiddleOfTheCapitalsOfItsSummary() throws {
        let finding = HomebrewFinding(text: "Hxe found something", remedy: nil, commands: [])
        let pixels = try Rendered(of: HomebrewFindingRow(finding: finding), width: 420, scale: 4)
        let triangle = Self.columns(of: pixels) { pixels.isColored($0, $1) }
        let words = Self.columns(of: pixels) { !pixels.isColored($0, $1) && pixels.gray($0, $1) < 60 }
        let baseline = try #require(pixels.baseline(of: words, in: 0..<pixels.lines, isInk: { $0 < 60 }))
        let box = try #require(Self.middle(of: triangle, in: pixels) { pixels.isColored($0, $1) })
            - (try Self.inkOffset(
                of: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange), isColored: true
            ))

        let capitals = baseline - Font.callout.weight(.medium).capHeight / 2
        #expect(abs(box - capitals) <= 0.25, "triangle at \(box), capitals at \(capitals)")
    }

    @Test func anICloudFoldersChevronSitsOnTheMiddleOfTheCapitalsOfItsPath() throws {
        let folder = CloudFolder(url: URL(filePath: "/org.example/Hxe"), names: ["Hxe", "Docs"], files: [])
        let row = CloudFolderRow(
            folder: folder, rows: SelectableRows(rows: [], selectable: [], recommended: []), isOpen: false,
            isFirst: true, selection: Picks(), ask: {}, toggleOpen: {}
        )
        let pixels = try Rendered(of: row, width: 560, scale: 4)
        let path = Self.columns(of: pixels) { !pixels.isColored($0, $1) && pixels.gray($0, $1) < 60 }
        let start = try #require(path.first)
        // The renderer draws the checkbox as a colored placeholder; the chevron is the first gray thing after it.
        let colored = Self.columns(of: pixels) { x, y in x < start && pixels.isColored(x, y) }
        let placeholder = try #require(Self.groups(colored, apart: 1.5, in: pixels).first?.last)
        let gray = Self.columns(of: pixels) { x, y in
            x > placeholder && x < start && !pixels.isColored(x, y) && pixels.gray(x, y) < 200
        }
        let chevron = try #require(Self.groups(gray, apart: 1.5, in: pixels).first)
        let baseline = try #require(pixels.baseline(of: path, in: 0..<pixels.lines, isInk: { $0 < 60 }))
        let box = try #require(Self.middle(of: chevron, in: pixels) { pixels.gray($0, $1) < 200 })
            - (try Self.inkOffset(of: Image(systemName: "chevron.right").font(.caption.weight(.bold))))

        let capitals = baseline - Font.body.capHeight / 2
        #expect(abs(box - capitals) <= 0.25, "chevron at \(box), capitals at \(capitals)")
    }

    @Test func theBirthdayCakeSitsOnTheMiddleOfTheCapitalsOfTheGreeting() throws {
        let pixels = try Rendered(of: BirthdayGreeting(years: 1), scale: 4)
        let cake = Self.columns(of: pixels) { pixels.isColored($0, $1) }
        let words = Self.columns(of: pixels) { !pixels.isColored($0, $1) && pixels.gray($0, $1) < 100 }
            .filter { $0 < (cake.first ?? 0) }
        let baseline = try #require(pixels.baseline(of: words, in: 0..<pixels.lines, isInk: { $0 < 100 }))
        let glyph = Image(systemName: "birthday.cake.fill")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.orange)
            .frame(width: 38, height: 38)
            .rotationEffect(.degrees(8))
        let box = try #require(Self.middle(of: cake, in: pixels) { pixels.isColored($0, $1) })
            - (try Self.inkOffset(of: glyph, isColored: true))

        let capitals = baseline - Text.greetingFont.capHeight / 2
        #expect(abs(box - capitals) <= 0.25, "cake at \(box), capitals at \(capitals)")
    }

    @Test(arguments: [Notice<EmptyView>.Kind.problem, .caution])
    func aNoticesSymbolSitsOnTheMiddleOfTheCapitalsOfItsTitle(kind: Notice<EmptyView>.Kind) throws {
        let notice = Notice(title: Text(verbatim: "Hxe notice"), detail: nil, kind: kind) { EmptyView() }
        let pixels = try Rendered(of: notice.frame(width: 320), scale: 4)
        let symbol = Self.columns(of: pixels) { pixels.isColored($0, $1) }
        let words = Self.columns(of: pixels) { !pixels.isColored($0, $1) && pixels.gray($0, $1) < 60 }
        let baseline = try #require(pixels.baseline(of: words, in: 0..<pixels.lines, isInk: { $0 < 60 }))
        let mark = Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: 16))
            .foregroundStyle(.orange)
            .frame(width: 18)
        let box = try #require(Self.middle(of: symbol, in: pixels) { pixels.isColored($0, $1) })
            - (try Self.inkOffset(of: mark, isColored: true))

        let capitals = baseline - Font.callout.weight(.semibold).capHeight / 2
        #expect(abs(box - capitals) <= 0.25, "symbol at \(box), capitals at \(capitals)")
    }

    /// How far below the middle of its box a view's ink sits, in points: a glyph is not always drawn in its middle.
    private static func inkOffset(of view: some View, isColored: Bool = false) throws -> Double {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 4
        let box = Double(try #require(renderer.cgImage).height) / 4
        let pixels = try Rendered(of: view, scale: 4)
        let ink = columns(of: pixels) { isColored ? pixels.isColored($0, $1) : pixels.gray($0, $1) < 200 }
        let middle = try #require(middle(of: ink, in: pixels) {
            isColored ? pixels.isColored($0, $1) : pixels.gray($0, $1) < 200
        })
        // `Rendered` draws 20 points of white around the view.
        return middle - (20 + box / 2)
    }

    private static func columns(of pixels: Rendered, where isInk: (Int, Int) -> Bool) -> [Int] {
        (0..<pixels.columns).filter { x in (0..<pixels.lines).contains { isInk(x, $0) } }
    }

    private static func middle(of columns: [Int], in pixels: Rendered, isInk: (Int, Int) -> Bool) -> Double? {
        let rows = (0..<pixels.lines).filter { y in columns.contains { isInk($0, y) } }
        guard let top = rows.first, let bottom = rows.last else { return nil }
        return Double(top + bottom + 1) / 2 / pixels.scale
    }

    private static func groups(_ columns: [Int], apart points: CGFloat, in pixels: Rendered) -> [[Int]] {
        var groups: [[Int]] = []
        for x in columns {
            if let last = groups.last?.last, CGFloat(x - last - 1) < points * pixels.scale {
                groups[groups.count - 1].append(x)
            } else {
                groups.append([x])
            }
        }
        return groups
    }
}
