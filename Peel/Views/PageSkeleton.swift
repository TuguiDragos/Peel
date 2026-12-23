import AppKit
import CryptoKit
import PeelCore
import SwiftUI

/// A page's list drawn as a placeholder of itself while the page's first scan runs: every word a bar and every symbol
/// and box a shape, in `SkeletonInk`. It is not clicked, read or scrolled.
struct SkeletonList<Rows: View>: View {
    @Environment(\.skeletonBeginning) private var beginning
    /// Whether the list of the page opens with these rows, with nothing of the page over them.
    var opensThePage = false
    @ViewBuilder let rows: Rows

    var body: some View {
        List {
            // Under the heading a list opens with, macOS leaves more room than under a later one.
            if beginning != nil, !opensThePage {
                Color.clear
                    .frame(height: 1)
                    .listRowSeparator(.hidden)
            }
            rows
        }
        .redacted(reason: .placeholder)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Which skeleton a first row belongs to, under a page's header: the one laid out unseen in the page, or the one shown
/// over it. Equal while it is the same placement, so the page isn't drawn again for it.
struct SkeletonBeginning: Equatable {
    let placement: SkeletonPlacement
    let isShown: Bool

    static func == (one: Self, other: Self) -> Bool {
        one.placement === other.placement && one.isShown == other.isShown
    }

    /// `pixel` is the size of the screen's pixel, in points.
    func report(_ frame: CGRect, pixel: Double) {
        if isShown {
            placement.place(shown: frame, pixel: pixel)
        } else {
            placement.place(inThePage: frame, pixel: pixel)
        }
    }
}

extension EnvironmentValues {
    @Entry var skeletonBeginning: SkeletonBeginning?
}

extension View {
    /// Marks, with `begins`, the first row of a skeleton that stands under a page's header, which places it there.
    func beginsSkeleton(_ begins: Bool = true) -> some View {
        modifier(BeginsSkeleton(begins: begins))
    }
}

private struct BeginsSkeleton: ViewModifier {
    @Environment(\.skeletonBeginning) private var beginning
    @Environment(\.displayScale) private var displayScale
    let begins: Bool

    func body(content: Content) -> some View {
        if begins, let beginning {
            // In the window: a coordinate space named outside a list does not reach the rows macOS hosts for it. Behind
            // the row, since asked of the row itself it brings back the line the row hides.
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        beginning.report(frame, pixel: 1 / displayScale)
                    }
                }
        } else {
            content
        }
    }
}

/// One row of a skeleton, of the kind its page gave it, such as whether the row had a second line.
struct SkeletonRow: Identifiable {
    /// Of its own in the whole skeleton: a list draws two rows with one id alike, whatever sections they are in.
    let id: Int
    let index: Int
    let kind: Int

    static func rows(_ kinds: [Int], part: Int = 0) -> [SkeletonRow] {
        kinds.enumerated().map { SkeletonRow(id: part * 1_000 + $0.offset, index: $0.offset, kind: $0.element) }
    }
}

/// Words drawn as bars: each line as wide as the words it stands for and as tall as their capitals, on their baseline,
/// so the words that take its place appear where it was.
struct SkeletonText: View {
    let words: String

    init(_ words: String) {
        self.words = words
    }

    var body: some View {
        Text(verbatim: words)
            .modifier(SkeletonBar(always: true))
    }
}

/// A figure as a number of its page's shape, 0 where there was none: how many digits it had and in what unit, each
/// digit an 8, never the figure itself.
enum SkeletonFigure {
    /// The one a page that was never read draws.
    static let fresh = kept(SizeTotal(known: 888_800_000, isComplete: true))

    static func kept(_ figure: SizeTotal?) -> Int {
        figure.map { Int(eights(for: $0.known)) << 2 | ($0.isComplete ? 3 : 1) } ?? 0
    }

    static func of(_ kept: Int) -> SizeTotal? {
        kept == 0 ? nil : SizeTotal(known: Int64(kept >> 2), isComplete: kept & 2 != 0)
    }

    /// macOS writes a size in kB with no decimals, one in MB with one at most, and a larger one with two.
    private static func eights(for size: Int64) -> Int64 {
        let size = min(size, 99_000_000_000_000)
        let unit = (String(size).count - 1) / 3
        let step = Int64(pow(10, Double(3 * unit - min(max(unit - 1, 0), 2))))
        let shown = String((size + step / 2) / step)
        let zeros = shown.reversed().prefix { $0 == "0" }.count
        let eights = String(repeating: "8", count: shown.count - zeros) + String(repeating: "0", count: zeros)
        return (Int64(eights) ?? 0) * step
    }
}

/// A `ToolRow` of a skeleton: its symbol, a name, a line of details where it had one, and a figure where it had one.
struct SkeletonToolRow: View {
    let row: SkeletonRow
    /// The title its page gives the row, and a figure as wide as the one it had, so the title wraps as it does there.
    var title: LocalizedStringResource?
    var figure: SizeTotal?
    var hasDetails = true
    var hasFigure = true

    var body: some View {
        ToolRow(systemImage: "circle") {
            SkeletonTitle(title: title, index: row.index)
        } details: {
            if hasDetails {
                SkeletonText(SkeletonWords.detail(row.index))
            }
        } trailing: {
            if hasFigure {
                SkeletonText(figure?.text ?? SkeletonWords.size(row.index))
                    .rowFigure()
            }
        }
    }
}

/// Names in a sentence, kept as a number: how many, and how wide together, so the sentence wraps where it did.
enum SkeletonNames {
    private static let letter = "s"

    static func kept(_ names: [String]) -> Int { names.count | names.reduce(0) { $0 + letters(asWideAs: $1) } << 8 }

    static func of(_ kept: Int) -> [String] {
        let count = kept & 255, letters = kept >> 8
        return (0..<count).map { name(of: letters / count + ($0 < letters % count ? 1 : 0)) }
    }

    static func letters(asWideAs name: String) -> Int { Int((width(of: name) / width(of: letter)).rounded()) }

    static func name(of letters: Int) -> String { String(repeating: letter, count: letters) }

    private static func width(of text: String) -> Double {
        (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]).width
    }
}

/// The title of a row of a skeleton: the one its page gives, on up to two lines, or a made-up name.
struct SkeletonTitle: View {
    let title: LocalizedStringResource?
    let index: Int

    var body: some View {
        if let title {
            SkeletonText(String(localized: title))
                .lineLimit(2)
        } else {
            SkeletonText(SkeletonWords.name(index))
                .lineLimit(1)
        }
    }
}

/// A `RemovalRow` of a skeleton: a made-up item, its words drawn as bars and its symbol and checkbox as shapes.
struct SkeletonRemovalRow: View {
    let row: SkeletonRow
    let isFirst: Bool
    var hasKind = true
    var hasNoteColumn = false
    var isReadOnly = false

    /// `place` is where the item of the row sits, whose symbol and words the row takes.
    static func kind(
        fileIcon: Bool = false, note: Bool = false, badge: RemovalRow.BadgeKind? = nil,
        place: SearchLocation.Kind? = nil
    ) -> Int {
        let place = place.flatMap(SearchLocation.Kind.allCases.firstIndex).map { $0 + 1 } ?? 0
        return (fileIcon ? 1 : 0) | (note ? 2 : 0) | (badge?.rawValue ?? 0) << 2 | place << 4
    }

    private static let places: [SearchLocation.Kind] = [
        .applicationSupport, .caches, .preferences, .containers, .logs, .savedApplicationState, .httpStorages,
    ]

    private var place: SearchLocation.Kind {
        let kept = (row.kind >> 4) - 1
        return SearchLocation.Kind.allCases.indices.contains(kept)
            ? SearchLocation.Kind.allCases[kept] : Self.places[row.index % Self.places.count]
    }

    var body: some View {
        let hasFileIcon = row.kind & 1 == 1
        let kind = hasFileIcon ? "Application" : place.title
        let badge = RemovalRow.BadgeKind(rawValue: row.kind >> 2 & 3)
        RemovalRow(
            url: URL(filePath: "/Users/you/Library/Caches").appending(path: SkeletonWords.identifier(row.index)),
            icon: hasFileIcon ? .anyFile : .symbol(place.symbolName),
            detail: row.kind & 2 == 2 ? kind : nil,
            kind: hasKind ? kind : nil,
            size: Int64(row.index % 7 + 1) * 4_096_000,
            isLocked: badge == .needsAnAdministrator,
            isExcluded: badge == .excluded,
            isLeftAlone: badge == .leftAlone,
            isFirst: isFirst,
            hasNoteColumn: hasNoteColumn,
            isReadOnly: isReadOnly,
            selection: SkeletonSelection(),
            isSelected: false
        )
    }
}

/// A table of a skeleton: its heading with a count and, where its rows can be chosen, a Select menu at its other end,
/// the headings of its columns, its rows, and the notes under them.
struct SkeletonTable<Title: View, Notes: View>: View {
    let rows: [SkeletonRow]
    /// Whether its heading counts its rows and their size.
    var counts = true
    /// Whether its rows can be selected, which gives them checkboxes and its heading a Select menu.
    var selects = true
    /// Whether its columns have headings and its rows a kind, and whether its rows keep room for a note.
    var hasColumns = true
    var hasNotes = true
    /// Whether a line stands between those headings and its first row.
    var linesItsHeadings = false
    /// True for the table a skeleton under a page's header begins with.
    var begins = false
    @ViewBuilder let notes: Notes
    @ViewBuilder let title: Title

    var body: some View {
        Section {
            if hasColumns {
                RemovalColumnHeaders()
            }
            ForEach(rows) { row in
                SkeletonRemovalRow(
                    row: row, isFirst: row.index == 0 && !linesItsHeadings, hasKind: hasColumns,
                    hasNoteColumn: hasNotes, isReadOnly: !selects
                )
            }
            .listRowSeparator(.hidden)
            notes
        } header: {
            SectionHeaderLine {
                title
            } count: {
                if counts {
                    SkeletonText("12 items · 1.2 GB")
                        .font(.caption)
                }
            } actions: {
                if selects {
                    SkeletonSelectMenu()
                }
            }
            .beginsSkeleton(begins)
        }
    }
}

extension SkeletonTable where Notes == EmptyView {
    init(
        rows: [SkeletonRow], counts: Bool = true, selects: Bool = true, hasColumns: Bool = true, hasNotes: Bool = true,
        linesItsHeadings: Bool = false, begins: Bool = false, @ViewBuilder title: () -> Title
    ) {
        self.init(
            rows: rows, counts: counts, selects: selects, hasColumns: hasColumns, hasNotes: hasNotes,
            linesItsHeadings: linesItsHeadings, begins: begins, notes: { EmptyView() }, title: title
        )
    }
}

/// The Select menu at the end of a table's heading, as a shape of its own frame.
struct SkeletonSelectMenu: View {
    var body: some View {
        Menu("Select") {}
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
            .drawnInSkeleton(cornerRadius: .infinity)
    }
}

/// The notices several pages share, each drawn in a skeleton as on the page, with a made-up folder.
enum SkeletonNotice: Int, CaseIterable {
    case unread = 1
    case unreadWithoutFullDiskAccess
    case notLookedInside
    case lookedInsidePart
    case needsTheHelper

    /// What a page keeps of its notices on the folders not read, or not whole. The first keeps how many it counts,
    /// since its words follow the number.
    static func kinds(unread: [URL], needsFullDiskAccess: Bool, crowded: Int = 0, cutShort: Int = 0) -> [Int] {
        let folders: Self = needsFullDiskAccess ? .unreadWithoutFullDiskAccess : .unread
        let skipped: [Self] = Array(repeating: .notLookedInside, count: crowded)
            + Array(repeating: .lookedInsidePart, count: cutShort)
        return (unread.isEmpty ? [] : [folders.rawValue | unread.count << 3]) + skipped.map(\.rawValue)
    }

    /// The notice of a row of `kinds`, and how many folders it counts.
    static func of(_ kind: Int) -> (notice: Self?, count: Int) { (Self(rawValue: kind & 7), max(1, kind >> 3)) }

    var isAboutUnreadFolders: Bool { self == .unread || self == .unreadWithoutFullDiskAccess }
}

/// The notices a page showed over what it found, in its skeleton, the first marked with `begins`.
struct SkeletonNotices: View {
    let rows: [SkeletonRow]
    var begins = false

    var body: some View {
        ForEach(rows) { row in
            let (kind, count) = SkeletonNotice.of(row.kind)
            notice(kind, folders: Array(repeating: SkeletonWords.folder, count: count))
                .beginsSkeleton(begins && row.index == 0)
        }
    }

    @ViewBuilder
    private func notice(_ kind: SkeletonNotice?, folders: [URL]) -> some View {
        switch kind {
        case .unread: UnreadFolders(folders: folders, needsFullDiskAccess: false)
        case .unreadWithoutFullDiskAccess: UnreadFolders(folders: folders, needsFullDiskAccess: true)
        case .notLookedInside:
            SkippedFolderNotices(
                crowded: [CrowdedFolder(url: SkeletonWords.folder, entries: nil)], cutShort: [], subject: .files
            )
        case .lookedInsidePart:
            SkippedFolderNotices(crowded: [], cutShort: [SkeletonWords.folder], subject: .files)
        case .needsTheHelper: HelperRequiredBanner(need: .moving(1))
        case nil: EmptyView()
        }
    }
}

/// What a skeleton's rows select, which is nothing: they are never clicked.
private final class SkeletonSelection: RowSelection {
    var selectedURLs: Set<URL> = []
}

/// An icon drawn as a shape: the rounded square of the icon of an app, inside the margin macOS leaves around it.
struct SkeletonIcon: View {
    @Environment(\.displayScale) private var displayScale
    let size: CGFloat

    var body: some View {
        // In the template Apple gives for these icons the square is 824 of 1024 points wide, its corners 185.4.
        let margin = (size * 100 / 1024 * displayScale).rounded(.down) / displayScale
        RoundedRectangle(cornerRadius: (size - 2 * margin) * 0.225, style: .continuous)
            .fill(SkeletonInk())
            .padding(margin)
            .frame(width: size, height: size)
    }
}

extension View {
    /// This, or in a skeleton a shape of its very frame in `SkeletonInk`, rounded by `cornerRadius`.
    func drawnInSkeleton(cornerRadius: CGFloat) -> some View {
        drawnInSkeleton(as: .rect(cornerRadius: cornerRadius, style: .continuous))
    }

    /// The same as `shape`, such as a circle for a symbol, which is rarely as wide as it is tall.
    func drawnInSkeleton(as shape: some Shape) -> some View {
        modifier(SkeletonShape(shape: shape))
    }
}

extension Text {
    /// This text, or in a skeleton a bar for each of its lines, as wide as the line and as tall as its capitals.
    /// `font` is the one the text sets on itself, when it does: a bar reads the font around it otherwise.
    func barInSkeleton(_ font: Font? = nil) -> some View {
        modifier(SkeletonBar(always: false, font: font, isEmpty: self == Text(verbatim: "")))
    }
}

private struct SkeletonShape<Drawn: Shape>: ViewModifier {
    @Environment(\.redactionReasons) private var redaction
    let shape: Drawn

    func body(content: Content) -> some View {
        if redaction.contains(.placeholder) {
            // A control AppKit draws measures other words once redacted, so its frame is the one it has unredacted.
            content
                .unredacted()
                .hidden()
                .overlay { shape.fill(SkeletonInk()) }
        } else {
            content
        }
    }
}

private struct SkeletonBar: ViewModifier {
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.font) private var around
    @Environment(\.fontResolutionContext) private var context
    let always: Bool
    var font: Font?
    /// An empty text has no bar, and with a renderer it would lose its baseline, which places what is beside it.
    var isEmpty = false

    func body(content: Content) -> some View {
        if always || (redaction.contains(.placeholder) && !isEmpty) {
            let capitals = CTFontGetCapHeight((font ?? around ?? .body).resolve(in: context).ctFont)
            // SwiftUI draws selectable text without its renderer, so a bar is never selectable.
            content
                .unredacted()
                .textSelection(.disabled)
                .textRenderer(SkeletonLines(capitals: capitals))
        } else {
            content
        }
    }
}

/// Text laid out as it is, each of its lines drawn as a bar as wide as the line and as tall as its capitals, on its
/// baseline.
private struct SkeletonLines: TextRenderer {
    let capitals: CGFloat

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            let bounds = line.typographicBounds
            let bar = CGRect(x: bounds.rect.minX, y: bounds.origin.y - capitals, width: bounds.width, height: capitals)
            let corners = min(3, capitals / 2)
            context.fill(Path(roundedRect: bar, cornerRadius: corners, style: .continuous), with: .style(SkeletonInk()))
        }
    }
}

/// The gray a skeleton draws its words and shapes in. It is stronger in the dark, where the light that passes dims
/// what it hasn't reached, and stronger again under Increase Contrast.
struct SkeletonInk: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        let isDark = environment.colorScheme == .dark
        let isStrong = environment.colorSchemeContrast == .increased
        return Color.primary.opacity((isDark ? 0.45 : 0.14) * (isStrong ? 1.6 : 1)).resolve(in: environment)
    }
}

/// What a skeleton draws as its page does, such as the line between two rows or the box of a notice. In the dark the
/// light dims it with the rest, so there it is drawn as much stronger, and it stays the same when the page comes.
struct KeptInSkeleton<Style: ShapeStyle>: ShapeStyle {
    let style: Style

    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        style.opacity(environment.strengthOfWhatASkeletonKeeps)
    }
}

extension EnvironmentValues {
    /// By how much `KeptInSkeleton` draws stronger here.
    nonisolated var strengthOfWhatASkeletonKeeps: Double {
        redactionReasons.contains(.placeholder) && colorScheme == .dark ? 1 / SkeletonLightView.restInTheDark : 1
    }
}

/// Words of the lengths a page's own words have, for the width of a skeleton's bars. Never shown.
enum SkeletonWords {
    private static let names = [
        "Homebrew", "Visual Studio Code", "Clang", "node-gyp", "Swift Package Manager", "Obsidian", "npm",
        "JetBrains IDEs", "RubyGems & Bundler", "zsh", "Zed", "pip", "Google Chrome", "Xcode", "Docker", "Gradle",
        "Ollama", "Cargo",
    ]
    private static let identifiers = [
        "com.example.endpoint.analysis", "com.example.devicetrust.client", "com.example.devicetrust.client.ica",
        "com.example.receiver", "com.example.package.autoupdate.app", "com.example.authorization.resources",
        "com.example.privileged.helper", "com.example.uninstaller.app", "com.example.uninstaller.helper",
        "com.example.mac.pkg", "com.example.authorization.plugin", "com.example.privileges.pkg",
        "org.example.synth.team.fx.clap.pkg", "com.example.raycast", "com.example.launch.agent",
        "com.example.obs.studio", "com.example.squirrel", "com.example.receiver.bcr",
    ]
    private static let details = [
        "4 items", "9 items", "1 item", "1 item", "1 item", "5 items", "2 items", "1 item", "1 item", "1 item",
        "5 items", "3 items", "6 items", "12 items", "2 items", "1 item", "4 items", "2 items",
    ]
    private static let captions = [
        "Endpoint Analysis  Receipt only  Version 26.7.20", "Client Extension  Receipt only  Version 26.09.0",
        "Client Extension  Version 26.09.0", "Receiver  Receipt only  Version 26.11.7",
        "AutoUpdate  Receipt only  Version 4.86.26110224", "Viewer  Version 15.82.6",
        "Viewer  Receipt only  Version 15.82.6", "Uninstaller  Version 15.82.6", "Viewer  Still installed",
        "Privileges  Version 2.6.0",
    ]
    private static let sizes = [
        "448.9 MB", "2.28 GB", "67.6 MB", "20.6 MB", "18.8 MB", "6 MB", "623 kB", "53 kB", "41 kB", "1.6 MB",
        "352 kB", "242 kB", "57 kB", "8 kB",
    ]

    static let folder = URL(filePath: "/Users/you/Library/Application Support", directoryHint: .isDirectory)

    static func name(_ index: Int) -> String { names[index % names.count] }
    static func identifier(_ index: Int) -> String { identifiers[index % identifiers.count] }
    static func detail(_ index: Int) -> String { details[index % details.count] }
    static func caption(_ index: Int) -> String { captions[index % captions.count] }
    static func size(_ index: Int) -> String { sizes[index % sizes.count] }
}

/// What each page looked like the last time it went away with what it found: its parts, and in each part the kind of
/// each row, as the page tells them apart. Its skeleton takes that shape, so the page loads into the place the
/// skeleton held. Only these small numbers are kept, never what a row said.
enum SkeletonShapes {
    /// A part keeps the kinds of its first rows only, more than a screen shows.
    static let most = 100

    /// The shape of a page whose rows are all of one kind: how many rows each part has.
    static func counted(_ counts: [Int]) -> [[Int]] {
        counts.map { Array(repeating: 0, count: min($0, most)) }
    }

    static func remember(_ parts: [[Int]], of page: String, in defaults: UserDefaults = PeelPreferences.store) {
        let parts = parts.map { Array($0.prefix(most)) }
        var all = defaults.dictionary(forKey: SettingsKey.skeletonShapes) ?? [:]
        guard all[page] as? [[Int]] != parts else { return }
        all[page] = parts
        defaults.set(all, forKey: SettingsKey.skeletonShapes)
    }

    /// How many apps keep a shape of their own for each kind of page, the most recently shown.
    static let appsKept = 40

    /// The name under which the page of `kind` of the app `reference` keeps a shape of its own: a fingerprint, never
    /// the app's identifier or place.
    static func page(_ kind: String, ofApp reference: String) -> String {
        kind + "." + SHA256.hash(data: Data(reference.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Keeps `parts` as the shape of `page`, an app's page of `kind`, and as the shape of `kind`, which an app's page
    /// takes before it has one of its own. Past `appsKept` apps, the shape of the one shown longest ago is forgotten.
    static func remember(
        _ parts: [[Int]], of page: String, kind: String, in defaults: UserDefaults = PeelPreferences.store
    ) {
        remember(parts, of: kind, in: defaults)
        remember(parts, of: page, in: defaults)
        var orders = defaults.dictionary(forKey: SettingsKey.skeletonPagesOfApps) as? [String: [String]] ?? [:]
        var order = orders[kind] ?? []
        guard order.last != page else { return }
        order.removeAll { $0 == page }
        order.append(page)
        if order.count > appsKept {
            var all = defaults.dictionary(forKey: SettingsKey.skeletonShapes) ?? [:]
            for gone in order.prefix(order.count - appsKept) { all[gone] = nil }
            defaults.set(all, forKey: SettingsKey.skeletonShapes)
            order.removeFirst(order.count - appsKept)
        }
        orders[kind] = order
        defaults.set(orders, forKey: SettingsKey.skeletonPagesOfApps)
    }

    /// True when `tool`'s page listed something in one of `parts` the last time it went away, or hasn't shown on this
    /// Mac yet: its search field then shows while its first scan runs, and doesn't come only to go again.
    static func listed(_ parts: Range<Int>, of tool: Tool, in defaults: UserDefaults = PeelPreferences.store) -> Bool {
        guard let kept = defaults.dictionary(forKey: SettingsKey.skeletonShapes)?[tool.rawValue] as? [[Int]] else {
            return true
        }
        return kept.indices.contains { parts.contains($0) && !kept[$0].isEmpty }
    }

    /// True when `page` went away the last time with nothing in any of its parts, so its skeleton would draw nothing.
    static func listedNothing(_ page: String, in defaults: UserDefaults = PeelPreferences.store) -> Bool {
        guard let parts = defaults.dictionary(forKey: SettingsKey.skeletonShapes)?[page] as? [[Int]] else {
            return false
        }
        return parts.allSatisfy(\.isEmpty)
    }

    /// The parts of the page of `tool` from `first` on, where it keeps one for each thing it has.
    static func parts(from first: Int, of tool: Tool, fresh: [[Int]]) -> [[Int]] {
        guard let all = PeelPreferences.store.dictionary(forKey: SettingsKey.skeletonShapes)?[tool.rawValue] as? [[Int]]
        else { return fresh }
        return Array(all.dropFirst(first))
    }

    /// The last part of a page with a total in its header: whether that total was only a lower bound.
    static func total(_ total: SizeTotal) -> [Int] { total.isComplete ? [] : [1] }

    /// Whether a page had its whole total the last time, which its shape keeps at `index`.
    static func hadItsWholeTotal(_ index: Int, of pages: [String]) -> Bool { part(index, of: pages, fresh: []).isEmpty }

    /// The rows of the part at `index` of `tool`'s page as it last was, or `fresh` for a page that hasn't shown what it
    /// found on this Mac yet.
    static func part(_ index: Int, of tool: Tool, fresh: [Int]) -> [SkeletonRow] {
        part(index, of: tool.rawValue, fresh: fresh)
    }

    /// The same, for a page that isn't a tool, such as an app's page, named by `page`.
    static func part(
        _ index: Int, of page: String, fresh: [Int], in defaults: UserDefaults = PeelPreferences.store
    ) -> [SkeletonRow] {
        part(index, of: [page], fresh: fresh, in: defaults)
    }

    /// The same, from the first of `pages` that has a shape: an app's own page, then the last app's.
    static func part(
        _ index: Int, of pages: [String], fresh: [Int], in defaults: UserDefaults = PeelPreferences.store
    ) -> [SkeletonRow] {
        let all = defaults.dictionary(forKey: SettingsKey.skeletonShapes)
        guard let parts = pages.lazy.compactMap({ all?[$0] as? [[Int]] }).first else {
            return SkeletonRow.rows(fresh, part: index)
        }
        return SkeletonRow.rows(index < parts.count ? Array(parts[index].prefix(most)) : [], part: index)
    }
}

extension View {
    /// Keeps the shape `shape` gives of the page when the page goes away and when Peel quits, so the page's next
    /// skeleton takes it. `shape` is nil while the page has found nothing.
    func remembersSkeletonShape(of tool: Tool, _ shape: @escaping () -> [[Int]]?) -> some View {
        remembersSkeletonShape(of: tool.rawValue, shape)
    }

    /// The same, for a page that isn't a tool, named by `page`, and for an app's page of `kind`, which keeps its shape
    /// as that kind's too.
    func remembersSkeletonShape(
        of page: String, kind: String? = nil, _ shape: @escaping () -> [[Int]]?
    ) -> some View {
        modifier(RemembersSkeletonShape(page: page, kind: kind, shape: shape))
    }
}

extension EnvironmentValues {
    /// The name under which the page keeps the shape of its skeleton.
    @Entry var skeletonPage: String?
}

/// Worked out only as the page goes, never while it is drawn: a shape reads every row the page found.
private struct RemembersSkeletonShape: ViewModifier {
    let page: String
    let kind: String?
    let shape: () -> [[Int]]?

    func body(content: Content) -> some View {
        content
            .environment(\.skeletonPage, page)
            .onDisappear(perform: remember)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                remember()
            }
    }

    private func remember() {
        guard let parts = shape() else { return }
        if let kind {
            SkeletonShapes.remember(parts, of: page, kind: kind)
        } else {
            SkeletonShapes.remember(parts, of: page)
        }
    }
}
