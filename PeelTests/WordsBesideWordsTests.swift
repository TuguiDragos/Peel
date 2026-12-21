import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct WordsBesideWordsTests {
    private final class Rows: RowSelection {
        var selectedURLs: Set<URL> = []
    }

    private final class Baselines {
        var label: CGFloat?
        var value: CGFloat?
        var labeledRow: CGFloat?
        var row: CGFloat?
        /// The middle of the badge, where the others are baselines.
        var badge: CGFloat?

        var areAllRead: Bool {
            [label, value, labeledRow, row, badge].allSatisfy { $0 != nil }
        }
    }

    private struct BadgedRow {
        let path: [Int]
        let badge: Range<Int>
        let badgeRows: Range<Int>
    }

    @Test func aBadgeBesideAPathSitsOnTheMiddleOfItsCapitals() throws {
        let pixels = try Rendered(of: Self.row(kind: nil, isLocked: true), width: 640, scale: 4)
        let row = try #require(Self.badgedRow(in: pixels))
        let path = try #require(pixels.baseline(of: row.path, in: 0..<pixels.lines, isInk: Self.isPathInk))
        let capsule = Self.capsuleRows(
            in: row.badge, around: row.badgeRows.lowerBound, of: pixels, isFill: Self.isBadgeFill
        )

        let capitals = path - Font.body.capHeight / 2
        let middle = Double(capsule.lowerBound + capsule.upperBound) / 2 / pixels.scale
        #expect(abs(middle - capitals) <= 0.25, "badge at \(middle), the path's capitals at \(capitals)")
    }

    @Test func theKindOfARowOnOneLineSitsOnTheBaselineOfItsPath() throws {
        let pixels = try Rendered(of: Self.row(kind: "Caches", isLocked: false), width: 720, scale: 4)

        let isPath = { (gray: Int) in gray < 60 }
        let isGray = { (gray: Int) in (60..<200).contains(gray) }
        let path = try #require(Self.groups(Self.columns(of: pixels, where: isPath), apart: 6, in: pixels).last)
        let afterPath = try #require(path.last) + Int(2 * pixels.scale)
        let after = Self.groups(Self.columns(of: pixels, from: afterPath, where: isGray), apart: 6, in: pixels)
        try #require(after.count == 2, "kind and size expected: \(Self.spans(after, in: pixels))")
        let pathBaseline = try #require(pixels.baseline(of: path, in: 0..<pixels.lines, isInk: isPath))
        let kindBaseline = try #require(pixels.baseline(of: after[0], in: 0..<pixels.lines, isInk: isGray))

        #expect(abs(kindBaseline - pathBaseline) <= 0.25, "kind at \(kindBaseline), path at \(pathBaseline)")
    }

    @Test func theKindOfARowWithABadgeBesideItsPathSitsOnTheBaselineOfThePath() throws {
        let pixels = try Rendered(of: Self.row(kind: "Caches", isLocked: true), width: 900, scale: 4)
        let row = try #require(Self.badgedRow(in: pixels))
        let after = Self.groups(
            Self.columns(of: pixels, from: row.badge.upperBound, where: Self.isGrayInk), apart: 6, in: pixels
        )
        try #require(after.count == 2, "kind and size expected: \(Self.spans(after, in: pixels))")
        let path = try #require(pixels.baseline(of: row.path, in: 0..<pixels.lines, isInk: Self.isPathInk))
        let kind = try #require(pixels.baseline(of: after[0], in: 0..<pixels.lines, isInk: Self.isGrayInk))

        #expect(abs(kind - path) <= 0.25, "kind at \(kind), path at \(path)")
    }

    @Test func theKindOfARowWhoseBadgeGoesUnderItsPathStaysOnTheMiddleOfItsLines() throws {
        let width = RemovalRow.compactBelow(hasKind: true) + 20
        let pixels = try Rendered(of: Self.row(kind: "Caches", isLocked: true), width: width, scale: 4)
        let groups = Self.groups(Self.columns(of: pixels, where: Self.isFaintInk), apart: 6, in: pixels)
        let extents = groups.compactMap { Self.inkRows(of: $0, in: pixels) }
        try #require(extents.count == groups.count)

        let words = try #require(extents.indices.max { extents[$0].count < extents[$1].count })
        try #require(extents[words].count > Int(24 * pixels.scale), "the badge is not under the path: \(extents)")
        try #require(words + 1 < extents.count, "no kind after the path: \(Self.spans(groups, in: pixels))")
        let middle = { (rows: Range<Int>) in CGFloat(rows.lowerBound + rows.upperBound) / 2 / pixels.scale }
        #expect(abs(middle(extents[words + 1]) - middle(extents[words])) <= 2, "\(extents)")
    }

    @Test(arguments: [false, true])
    func aKindBesideItsPathMeasuresThePathAsOftenAsARowWithoutIt(twoLines: Bool) {
        for width in [CGFloat(900), 420, 240] {
            let beside = Counter(), plain = Counter()
            Self.lay(Self.row(counting: beside, besideItsKind: true, twoLines: twoLines), width: width)
            Self.lay(Self.row(counting: plain, besideItsKind: false, twoLines: twoLines), width: width)
            #expect(beside.value <= plain.value, "at \(width): \(beside.value) against \(plain.value)")
        }
    }

    @Test func keepAndTheFolderSitOnTheMiddleOfTheCapitalsOfThePath() throws {
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        let folders = ["Hxe", "Hxf"].map { name in
            DuplicateFolder(
                url: URL(filePath: "/org.example/\(name)"), fileCount: 2, size: 4_000, reclaimableSize: 4_000,
                contents: "", entries: "", neverProjects: []
            )
        }
        let row = DuplicateFolderRow(
            duplicates: DuplicateLibrary(defaults: defaults.defaults), folder: folders[0],
            group: DuplicateFolderGroup(id: "org.example", folders: folders), isSelected: false,
            canChangeSelection: true
        )
        let pixels = try Rendered(of: row, width: 560, scale: 4)

        let isPath = { (gray: Int) in gray < 60 }
        let fill = Self.groups(
            (0..<pixels.columns).filter { x in (0..<pixels.lines).contains { pixels.isFill(x: x, y: $0) } },
            apart: 4, in: pixels
        )
        let keep = try #require(fill.last)
        let keepColumns = try #require(keep.first)..<(try #require(keep.last) + 1)
        let insideKeep = try #require((0..<pixels.lines).first { y in
            keepColumns.contains { pixels.isFill(x: $0, y: y) }
        })
        let keepRows = Self.capsuleRows(
            in: keepColumns, around: insideKeep, of: pixels, isFill: { (200..<250).contains($0) }
        )
        let colored = (0..<keepColumns.lowerBound).filter { x in
            (0..<pixels.lines).contains { pixels.isColored(x, $0) }
        }
        let path = try #require(Self.groups(
            Self.columns(of: pixels, to: keepColumns.lowerBound, where: isPath), apart: 6, in: pixels
        ).last)
        let pathBaseline = try #require(pixels.baseline(of: path, in: 0..<pixels.lines, isInk: isPath))
        let capitals = pathBaseline - Font.body.capHeight / 2

        let keepMiddle = Double(keepRows.lowerBound + keepRows.upperBound) / 2 / pixels.scale
        #expect(abs(keepMiddle - capitals) <= 0.25, "Keep at \(keepMiddle), the path's capitals at \(capitals)")
        // The folder's symbol is the last colored ink before the path, after the checkbox's colored placeholder.
        let folder = try #require(Self.groups(colored.filter { $0 < path[0] }, apart: 2, in: pixels).last)
        let folderRows = (0..<pixels.lines).filter { y in folder.contains { pixels.isColored($0, y) } }
        let folderMiddle = Double(try #require(folderRows.min()) + (try #require(folderRows.max())) + 1) / 2
            / pixels.scale
        #expect(abs(folderMiddle - capitals) <= 0.25, "folder at \(folderMiddle), the path's capitals at \(capitals)")
    }

    // `ImageRenderer` draws no form.
    @Test func theUpdatesBadgeOfIntelSoftwareSitsOnTheMiddleOfTheCapitalsOfItsLabel() async throws {
        let baselines = Baselines()
        let form = Form {
            Self.marked(LabeledContent {
                Self.marked(Text(verbatim: "Up to date").font(.caption)) { baselines.value = $0 }
            } label: {
                Self.marked(Text(verbatim: "Updates")) { baselines.label = $0 }
            }) { baselines.labeledRow = $0 }
            Self.marked(IntelDetailView.updates(
                Badge(title: Text(verbatim: "Up to date"), systemImage: "checkmark.circle", tint: .green)
                    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).midY }) { baselines.badge = $0 }
            )) { baselines.row = $0 }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 240)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 240), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: form)
        try await until("every baseline is read", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return baselines.areAllRead
        }
        let label = try #require(baselines.label), value = try #require(baselines.value)
        let labeledRow = try #require(baselines.labeledRow)
        let row = try #require(baselines.row), badge = try #require(baselines.badge)

        try #require(abs(value - label) <= 0.01, "label at \(label), value at \(value)")
        try #require(abs(labeledRow - label) <= 0.01, "label at \(label), row at \(labeledRow)")
        let capitals = row - Font.body.capHeight / 2
        #expect(abs(badge - capitals) <= 0.25, "badge at \(badge), the label's capitals at \(capitals)")
    }

    private static func row(kind: LocalizedStringResource?, isLocked: Bool) -> RemovalRow {
        RemovalRow(
            url: URL(filePath: "/org.example/Hxe"), name: "Hxe", icon: .symbol("folder"), detail: nil, kind: kind,
            size: 4_000, isLocked: isLocked, selection: Rows(), isSelected: false
        )
    }

    private static func row(counting counter: Counter, besideItsKind: Bool, twoLines: Bool) -> some View {
        let path = Counting(counter: counter) {
            if twoLines {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: "Hxe.db").lineLimit(1)
                    Text(verbatim: "~/Library/Caches/org.example.hxe").font(.caption).lineLimit(1)
                }
            } else {
                Text(verbatim: "~/Library/Caches/org.example.hxe/Hxe.db").lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        let kind = Text(verbatim: "Caches").font(.caption).lineLimit(1)
            .frame(width: RowColumns.kind, alignment: .leading)
        return HStack(spacing: 10) {
            Color.clear.frame(width: 20, height: 20)
            if besideItsKind {
                PathAndKind {
                    path
                    kind
                }
            } else {
                path
                kind
            }
            Text(verbatim: "4 kB").frame(width: RowColumns.size, alignment: .trailing)
        }
    }

    private static func lay(_ row: some View, width: CGFloat) {
        let view = NSHostingView(rootView: row)
        _ = view.fittingSize
        view.frame = CGRect(x: 0, y: 0, width: width, height: 44)
        view.layoutSubtreeIfNeeded()
    }

    private static func marked(_ view: some View, at report: @escaping (CGFloat) -> Void) -> some View {
        view.overlay(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
            Color.clear
                .frame(width: 1, height: 1)
                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).maxY }, action: report)
        }
    }

    /// Any ink on the white the row is drawn on.
    private static func isFaintInk(_ gray: Int) -> Bool {
        gray < 235
    }

    /// The path, in the text's own color.
    private static func isPathInk(_ gray: Int) -> Bool {
        gray < 60
    }

    /// The kind and the size, in the secondary color.
    private static func isGrayInk(_ gray: Int) -> Bool {
        (60..<200).contains(gray)
    }

    private static func isBadgeFill(_ gray: Int) -> Bool {
        (200..<245).contains(gray)
    }

    /// A badge's capsule: a block of its light fill, even within a few levels.
    private static func isBadgeFill(_ pixels: Rendered, x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x + 6 <= pixels.columns, y + 6 <= pixels.lines else { return false }
        var (least, most) = (255, 0)
        for row in y..<y + 6 {
            for column in x..<x + 6 {
                let value = pixels.gray(column, row)
                guard isBadgeFill(value) else { return false }
                (least, most) = (min(least, value), max(most, value))
            }
        }
        return most - least <= 4
    }

    private static func badgedRow(in pixels: Rendered) -> BadgedRow? {
        let fill = groups(
            (0..<pixels.columns).filter { x in (0..<pixels.lines).contains { isBadgeFill(pixels, x: x, y: $0) } },
            apart: 4, in: pixels
        )
        guard let capsule = fill.last, let first = capsule.first, let last = capsule.last else { return nil }
        let badge = first..<(last + 1)
        let fillRows = (0..<pixels.lines).filter { y in badge.contains { isBadgeFill(pixels, x: $0, y: y) } }
        guard let top = fillRows.min(), let bottom = fillRows.max(),
              let path = groups(columns(of: pixels, to: badge.lowerBound, where: isPathInk), apart: 6, in: pixels).last
        else { return nil }
        return BadgedRow(path: path, badge: badge, badgeRows: top..<(bottom + 1))
    }

    /// The fill's rows, edges included, walked out from `inside`, since the line above a row crosses the same columns.
    private static func capsuleRows(
        in columns: Range<Int>, around inside: Int, of pixels: Rendered, isFill: (Int) -> Bool
    ) -> Range<Int> {
        func holdsFill(_ y: Int) -> Bool {
            columns.contains { isFill(pixels.gray($0, y)) }
        }
        var (top, bottom) = (inside, inside)
        while top > 0, holdsFill(top - 1) { top -= 1 }
        while bottom + 1 < pixels.lines, holdsFill(bottom + 1) { bottom += 1 }
        return top..<(bottom + 1)
    }

    private static func columns(
        of pixels: Rendered, from start: Int = 0, to end: Int? = nil, where isInk: (Int) -> Bool
    ) -> [Int] {
        (start..<(end ?? pixels.columns)).filter { x in (0..<pixels.lines).contains { isInk(pixels.gray(x, $0)) } }
    }

    private static func inkRows(of columns: [Int], in pixels: Rendered) -> Range<Int>? {
        let rows = (0..<pixels.lines).filter { y in columns.contains { isFaintInk(pixels.gray($0, y)) } }
        guard let top = rows.first, let bottom = rows.last else { return nil }
        return top..<(bottom + 1)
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

    private static func spans(_ groups: [[Int]], in pixels: Rendered) -> [String] {
        groups.map { "\(CGFloat($0.first ?? 0) / pixels.scale) to \(CGFloat(($0.last ?? 0) + 1) / pixels.scale)" }
    }
}
