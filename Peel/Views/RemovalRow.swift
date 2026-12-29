import PeelCore
import SwiftUI

struct RemovalRow: View {
    enum Icon {
        case symbol(String)
        case file(URL)
        /// The room of the icon of a file, in a skeleton.
        case anyFile
    }

    let url: URL
    /// Shown in place of the path, for a row under its folder.
    var name: String?
    /// The folder shown under `name`, when the name is the file's own and a cut path would hide it.
    var folder: String?
    /// Said under the path: what the item holds, when its path doesn't tell it.
    var contents: String?
    /// The listed folder this item sits inside, which its note names.
    var insideListed: String?
    let icon: Icon
    let detail: LocalizedStringResource?
    /// The kind of item, shown in a column of its own, or on macOS 27 the day a File Search file was modified.
    /// Tools with nothing to show there pass nil, and the column is left out.
    var kind: LocalizedStringResource?
    var warning: String?
    /// The newest write inside the item, which its note tells when the page knows it.
    var lastWritten: Date?
    /// On a page that lists several apps' files, the apps the item was found for, named first in its note.
    var foundFor: String?
    let size: Int64
    /// False when the size is not known, such as for a folder that did not answer in time. The row then
    /// reads "Unknown", never zero.
    var isMeasured = true
    var isLocked = false
    var isExcluded = false
    /// True for an item that is shown but can never be moved. The note beside the row says why.
    var isLeftAlone = false
    /// The app's bundle identifier, when the row is an app. The row's menu excludes an app by its
    /// identifier, as Settings does.
    var appIdentifier: String?
    var isFirst = false
    /// False when no row of the table has a note. The note column is then left out, so the sizes end at the
    /// same edge as the page's totals and Select All.
    var hasNoteColumn = true
    /// A click on the row chooses it for the detail column, and only the checkbox selects the item.
    var isChoosable = false
    /// A row of a list where nothing can be selected: no checkbox and no badge, since the page's notice says why once.
    var isReadOnly = false
    /// The object the checkbox writes to. A `Binding` here would rebuild every row in the list: see `RowSelection`.
    let selection: any RowSelection
    let isSelected: Bool

    static let controlWidth: CGFloat = 20
    /// The least width a path keeps. With less, the kind and size move under the path.
    private static let pathFloor: CGFloat = 160
    /// The width of a row's fixed parts: the checkbox, the icon, the note, and the gaps between them.
    private static let fixedParts: CGFloat = 86

    /// The width below which a table moves each row's kind and size to a second line. Every row and the
    /// column headers compare it with their own width, which is the list's, so the whole table switches at once.
    /// The path's column also holds the widest badge, which goes under the path: with less, a row with a badge is
    /// wider than the list and never switches.
    static func compactBelow(hasKind: Bool) -> CGFloat {
        fixedParts + max(pathFloor, RowColumns.badge) + RowColumns.size + (hasKind ? RowColumns.kind + 10 : 0)
    }

    @State private var isCompact = false
    @State private var isNoteOpen = false
    @Environment(\.font) private var font
    @Environment(\.displayScale) private var displayScale

    private var hasNote: Bool {
        hasNoteColumn && hasExplanation
    }

    private var hasExplanation: Bool {
        detail != nil || warning != nil || lastWritten != nil || insideListed != nil
    }

    var body: some View {
        MarksBesideLines(
            side: .after, spacing: 6, scale: displayScale, baseline: .figuresBaseline, middle: .middleOfTheFigures
        ) {
            if isReadOnly {
                readOnlyItem
            } else {
                checkboxAndItem
            }
            if hasNoteColumn {
                note
            }
        }
        .tableRow(isFirst: isFirst)
        .onGeometryChange(for: Bool.self) { [limit = Self.compactBelow(hasKind: kind != nil)] proxy in
            proxy.size.width < limit
        } action: { isCompact = $0 }
        .contextMenu {
            ItemMenu(
                url: url,
                appIdentifier: appIdentifier,
                isExcluded: isExcluded,
                showNote: hasNote ? { isNoteOpen = true } : nil
            )
        }
    }

    private var checkboxAndItem: some View {
        MarkBeforeLines(spacing: 5) {
            ExplainingCheckbox(
                isOn: Binding(get: { isSelected }, set: { selection.setSelected($0, for: url) }),
                label: spokenItem,
                // What the note says, since its button takes no keyboard focus.
                hint: hasExplanation ? spokenNote : nil,
                whyNot: whyNot
            )
        } lines: {
            clickableItem
                .checkboxTitle()
                // The checkbox's label already reads the item.
                .accessibilityHidden(true)
        }
    }

    /// A reason stands under the name of the item, since most begin with the words of the badge.
    var whyNot: ExplainingCheckbox.WhyNot? {
        guard let badgeKind else { return nil }
        let badge = String(localized: badgeKind.title)
        let reason = caution.map { String(Self.commandsMarked($0).characters) }
        let (heading, detail) = switch badgeKind {
        case .needsAnAdministrator:
            (badge, String(localized: "It needs administrator access, which the Peel helper provides. Settings > Helper says what the helper needs."))
        case .excluded: (badge, reason ?? "")
        case .leftAlone: reason.map { (name ?? url.lastPathComponent, $0) } ?? (badge, String(explanation.characters))
        }
        return ExplainingCheckbox.WhyNot(
            heading: heading, detail: detail, symbol: badgeKind.symbol,
            headingIsAName: badgeKind == .leftAlone && reason != nil
        )
    }

    /// The item alone, which VoiceOver reads as it reads a checkbox's label, with the note as its hint.
    @ViewBuilder
    private var readOnlyItem: some View {
        let element = item
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: spokenItem))
        if hasExplanation {
            element.accessibilityHint(Text(verbatim: spokenNote))
        } else {
            element
        }
    }

    @ViewBuilder
    private var clickableItem: some View {
        if isChoosable {
            item
        } else {
            item
                .contentShape(.rect)
                .onTapGesture {
                    if whyNot == nil { selection.setSelected(!isSelected, for: url) }
                }
        }
    }

    private var spokenItem: String {
        let badge = badgeKind.map { String(localized: $0.title) }
        let size = isMeasured ? size.byteCount : String(localized: "Unknown")
        return [title, folder ?? contents, badge, kind.map { String(localized: $0) }, size]
            .compactMap(\.self)
            .joined(separator: ", ")
    }

    /// The row's item, with its kind and size beside the path or under it. A list can measure a row before `isCompact`
    /// is set and not again once it changes, which cuts off the second line, so on macOS 27 the row chooses as it is
    /// laid out.
    @ViewBuilder
    private var item: some View {
        if #available(macOS 27, *) {
            ViewThatFits(in: .horizontal) {
                itemOnOneLine
                    .frame(idealWidth: Self.compactBelow(hasKind: kind != nil) - besideTheItem)
                itemUnderThePath
            }
        } else if isCompact {
            itemUnderThePath
        } else {
            itemOnOneLine
        }
    }

    /// What the row keeps beside its item: the checkbox, the note, and their gaps.
    private var besideTheItem: CGFloat {
        (isReadOnly ? 0 : 21) + (hasNoteColumn ? Self.controlWidth + 6 : 0)
    }

    private var itemUnderThePath: some View {
        MarkBeforeLines {
            iconView
                .frame(width: 20)
        } lines: {
            VStack(alignment: .leading, spacing: 2) {
                pathAndBadge
                HStack(spacing: 8) {
                    if let kind {
                        Text(kind)
                            .barInSkeleton()
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    sizeText
                        .barInSkeleton()
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .figuresOfTheRow(in: .caption)
                }
            }
        }
    }

    private var itemOnOneLine: some View {
        MarksAfterLines(spacing: 10) {
            MarkBeforeLines {
                iconView
                    .frame(width: 20)
            } lines: {
                if let kind {
                    PathAndKind {
                        pathAndBadge
                        Text(kind)
                            .barInSkeleton()
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(width: RowColumns.kind, alignment: .leading)
                    }
                } else {
                    pathAndBadge
                }
            }
        } marks: {
            sizeText
                .barInSkeleton()
                .foregroundStyle(.secondary)
                .frame(width: RowColumns.size, alignment: .trailing)
                .figuresOfTheRow(in: font ?? .body)
        }
    }

    private var title: String {
        name ?? (folder == nil ? url.abbreviatedPath : url.lastPathComponent)
    }

    @ViewBuilder
    private var path: some View {
        if let under = folder ?? contents {
            VStack(alignment: .leading, spacing: 1) {
                line(title)
                Text(verbatim: under)
                    .barInSkeleton()
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .helpWhereCut(Text(verbatim: url.fullPath))
        } else if let name {
            line(name)
                .help(Text(verbatim: url.fullPath))
        } else {
            line(title)
                .helpWhereCut(Text(verbatim: url.fullPath))
        }
    }

    private func line(_ words: String) -> some View {
        Text(verbatim: words)
            .barInSkeleton()
            .lineLimit(1)
            .truncationMode(.middle)
    }

    /// The path with its badge beside it, the path cut in its middle while it keeps the room to be read, and the badge
    /// under it otherwise.
    @ViewBuilder
    private var pathAndBadge: some View {
        if badgeKind != nil {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    path
                        .frame(
                            minWidth: Self.pathFloor, idealWidth: Self.pathFloor, maxWidth: .infinity,
                            alignment: .leading
                        )
                    // A point taller than the path, the badge reaches past its line rather than make the row taller,
                    // so the row's checkbox and marks stand where they do on a row without one.
                    badge
                        .besideWords(in: font ?? .body)
                        .frame(height: 0, alignment: .top)
                }
                VStack(alignment: .leading, spacing: 2) {
                    path
                        .frame(maxWidth: .infinity, alignment: .leading)
                    badge
                }
            }
        } else {
            path
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Why a row can't be selected, which would otherwise look like a fault, as its badge says it, with the symbol that
    /// stands in place of its checkbox.
    enum BadgeKind: Int, CaseIterable {
        case excluded = 1, leftAlone, needsAnAdministrator

        var title: LocalizedStringResource {
            switch self {
            case .excluded: "Excluded in Settings"
            case .leftAlone: "Left alone"
            case .needsAnAdministrator: "Needs administrator access"
            }
        }

        var symbol: String {
            switch self {
            case .excluded: "hand.raised.fill"
            case .leftAlone: "hand.raised"
            case .needsAnAdministrator: "lock.fill"
            }
        }
    }

    private var badgeKind: BadgeKind? {
        if isReadOnly { return nil }
        if isExcluded { return .excluded }
        if isLeftAlone { return .leftAlone }
        if isLocked { return .needsAnAdministrator }
        return nil
    }

    /// Never cut, so the path is what gets shortened instead.
    private var badge: some View {
        Group {
            if let badgeKind {
                Badge(title: Text(badgeKind.title), systemImage: nil)
                    .drawnInSkeleton(cornerRadius: .infinity)
            }
        }
        .fixedSize()
    }

    /// A `Text`, so `.secondary` applies to the text itself. Applied to a view in a disabled row, it would dim
    /// the row's already dimmed color, and the size would be hard to see.
    private var sizeText: Text {
        (isMeasured ? Text(size.byteCount) : Text("Unknown"))
            .monospacedDigit()
    }

    /// The info button at the end of the row. Its note holds the detail, the warning, and the full path,
    /// which the row cuts short. It sits outside the toggle on purpose: a checkbox makes its whole label
    /// one button, and this would be a button inside a button.
    private var note: some View {
        noteButton.frame(width: Self.controlWidth)
    }

    @ViewBuilder
    private var noteButton: some View {
        if hasExplanation {
            InfoNote(
                name: name ?? url.lastPathComponent,
                detail: explanation.characters.isEmpty ? nil : Text(explanation),
                footnote: Text(verbatim: url.fullPath),
                caution: caution.map { Text(Self.commandsMarked($0)) },
                isAName: true,
                isInRow: true,
                opening: $isNoteOpen
            )
            .placedByItsRow()
        } else {
            blank
        }
    }

    private var explanation: AttributedString {
        var text = AttributedString()
        if let foundFor {
            text += AttributedString(String(localized: "Found for \(foundFor)"))
            if detail != nil {
                text += AttributedString("\n\n")
            }
        }
        if let detail {
            text += AttributedString(String(localized: detail))
        }
        if let insideListed {
            let goesWith = String(localized: "Moving \(insideListed) moves this too, so the total counts it once.")
            text += AttributedString(text.characters.isEmpty ? goesWith : "\n\n\(goesWith)")
        }
        if let lastWritten {
            let written = String(localized: "Last changed \(lastWritten, format: .sinceNow)")
            text += AttributedString(text.characters.isEmpty ? written : "\n\n\(written)")
        }
        return text
    }

    /// The warning, whose reason for leaving the row unselected begins with other words once the person selects it.
    var caution: String? {
        guard isSelected, let warning else { return warning }
        let unselected = String(localized: "Not selected:", comment: "The words every note of an unselected row begins with, exactly as those notes begin. Once the person selects the row, “Not recommended:” stands in their place, before the same reason.")
        let selected = String(localized: "Not recommended:", comment: "Stands in place of “Not selected:” before a reason, on a row the person selected though Peel does not recommend it.")
        return warning.components(separatedBy: "\n\n")
            .map { $0.hasPrefix(unselected) ? selected + $0.dropFirst(unselected.count) : $0 }
            .joined(separator: "\n\n")
    }

    private var spokenNote: String {
        let caution = caution.map { String(Self.commandsMarked($0).characters) } ?? ""
        return [String(explanation.characters), caution].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Marks the text between backticks as code, as `Text` does, and keeps the rest as written. It doesn't
    /// parse Markdown, because a path in a warning can hold characters Markdown would read as emphasis.
    private static func commandsMarked(_ string: String) -> AttributedString {
        var text = AttributedString()
        for (index, part) in string.split(separator: "`", omittingEmptySubsequences: false).enumerated() {
            var run = AttributedString(part)
            if !index.isMultiple(of: 2) {
                run.inlinePresentationIntent = .code
            }
            text += run
        }
        return text
    }

    /// Fills the note's slot in a row without a note, so the sizes still line up in a column. A frame on an
    /// empty branch takes no space, and the row's size would sit further right.
    private var blank: some View {
        Color.clear.frame(width: Self.controlWidth, height: 1)
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
                .foregroundStyle(.secondary)
                .drawnInSkeleton(as: .circle)
        case .file(let url):
            AppIcon(url: url)
                .frame(width: AppIcon.inATable, height: AppIcon.inATable)
        case .anyFile:
            SkeletonIcon(size: AppIcon.inATable)
        }
    }
}

extension RemovalRow {
    /// What a skeleton keeps of the row: its icon, since not all are as tall, whether it has a note, and its badge.
    var skeletonKind: Int {
        guard case .symbol(let name) = icon else {
            return SkeletonRemovalRow.kind(fileIcon: true, note: hasExplanation, badge: badgeKind)
        }
        let place = SearchLocation.Kind.allCases.first {
            $0.symbolName == name && (kind == nil || kind?.key == $0.title.key)
        }
        return SkeletonRemovalRow.kind(note: hasExplanation, badge: badgeKind, place: place)
    }
}

/// The kind on the path's baseline while the path is one line, else on its middle.
struct PathAndKind: Layout {
    private static let spacing: CGFloat = 10

    private struct Parts {
        var pathProposal: ProposedViewSize
        var path: ViewDimensions
        var kind: ViewDimensions
        var height: CGFloat
        var pathTop: CGFloat
        var kindTop: CGFloat
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let parts = parts(subviews, in: proposal.width)
        return CGSize(width: parts.path.width + Self.spacing + parts.kind.width, height: parts.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let parts = parts(subviews, in: bounds.width)
        let top = bounds.midY - parts.height / 2
        subviews[0].place(at: CGPoint(x: bounds.minX, y: top + parts.pathTop), proposal: parts.pathProposal)
        subviews[1].place(
            at: CGPoint(x: bounds.minX + parts.path.width + Self.spacing, y: top + parts.kindTop),
            proposal: .unspecified
        )
    }

    private func parts(_ subviews: Subviews, in width: CGFloat?) -> Parts {
        let kind = subviews[1].dimensions(in: .unspecified)
        let pathProposal = ProposedViewSize(width: width.map { max($0 - Self.spacing - kind.width, 0) }, height: nil)
        let path = subviews[0].dimensions(in: pathProposal)
        guard abs(path[.lastTextBaseline] - path[.firstTextBaseline]) < 1 else {
            let height = max(path.height, kind.height)
            return Parts(
                pathProposal: pathProposal, path: path, kind: kind, height: height,
                pathTop: (height - path.height) / 2, kindTop: (height - kind.height) / 2
            )
        }
        let above = max(path[.firstTextBaseline], kind[.firstTextBaseline])
        let below = max(path.height - path[.firstTextBaseline], kind.height - kind[.firstTextBaseline])
        return Parts(
            pathProposal: pathProposal, path: path, kind: kind, height: above + below,
            pathTop: above - path[.firstTextBaseline], kindTop: above - kind[.firstTextBaseline]
        )
    }
}

private extension VerticalAlignment {
    nonisolated static let figuresBaseline = VerticalAlignment(FiguresBaseline.self)
    nonisolated static let middleOfTheFigures = VerticalAlignment(MiddleOfTheFigures.self)

    nonisolated enum FiguresBaseline: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions[.firstTextBaseline]
        }
    }

    nonisolated enum MiddleOfTheFigures: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions.height / 2
        }
    }
}

private extension View {
    func figuresOfTheRow(in font: Font) -> some View {
        modifier(FiguresOfTheRow(font: font))
    }
}

private struct FiguresOfTheRow: ViewModifier {
    @Environment(\.fontResolutionContext) private var fontContext
    @Environment(\.displayScale) private var displayScale
    let font: Font

    func body(content: Content) -> some View {
        let figures = WordsMiddle(of: font, in: fontContext, onPixelsOf: displayScale)
        content
            .alignmentGuide(.figuresBaseline) { $0[.firstTextBaseline] }
            // Figures are as tall as capitals.
            .alignmentGuide(.middleOfTheFigures) { $0[.firstTextBaseline] - figures.capitals / 2 }
    }
}

extension View {
    /// Lays out a row of a removal table, with a divider above every row but the first in place of the list's
    /// own separators. The `ForEach` that lists the rows hides those separators, never the row itself: a repeated
    /// row that hides its own separator, or that is itself a `Toggle`, makes `List` build far more rows than are
    /// on screen as soon as it appears. A row that stands alone, such as the column headers, costs nothing.
    func tableRow(isFirst: Bool) -> some View {
        padding(.vertical, 4)
            .overlay(alignment: .top) {
                if !isFirst {
                    RowLine.divider.padding(.top, -4)
                }
            }
    }
}

/// The column headers of a removal table: Item, Kind, and Size. "Item" sits at the leading edge, as Finder's
/// Name header does, and the other two use the rows' own column widths so they line up.
struct RemovalColumnHeaders: View {
    /// Matches the rows below. Without the note column, the headers end where the sizes do.
    var hasNoteColumn = true
    /// True when the rows below show their kind and size under the path, so those headers are hidden.
    @State private var isCompact = false

    var body: some View {
        HStack(spacing: 0) {
            Text("Item")
                .barInSkeleton()
            Spacer(minLength: 12)
            if !isCompact {
                // The same gaps as the row (10 points between kind and size, 6 before the note), so each header
                // lines up with its column.
                HStack(spacing: 10) {
                    Text("Kind")
                        .barInSkeleton()
                        .frame(width: RowColumns.kind, alignment: .leading)
                    Text("Size")
                        .barInSkeleton()
                        .frame(width: RowColumns.size, alignment: .trailing)
                }
                if hasNoteColumn {
                    Color.clear
                        .frame(width: RemovalRow.controlWidth + 6, height: 1)
                }
            }
        }
        .onGeometryChange(for: Bool.self) { [limit = RemovalRow.compactBelow(hasKind: true)] proxy in
            proxy.size.width < limit
        } action: { isCompact = $0 }
        .font(.caption.weight(.semibold))
        .textCase(.uppercase)
        .tracking(0.4)
        .foregroundStyle(.secondary)
        .padding(.bottom, 3)
        .listRowSeparator(.hidden)
        .accessibilityHidden(true)
    }
}

