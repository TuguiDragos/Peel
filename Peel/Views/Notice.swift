import PeelCore
import SwiftUI

/// A short notice on a page (a problem, a caution, or a note): its title, a circled i with what more there is to know,
/// and the actions that go with it.
///
/// On Home it is drawn as an album sticker. Everywhere else it looks like a system notice: a colored symbol,
/// system type, and a quiet rounded panel.
struct Notice<Actions: View>: View {
    /// The kind of notice, which sets its color and its symbol.
    enum Kind {
        /// What Peel cannot do until something is fixed.
        case problem
        /// What is worth a second look before going on.
        case caution
        /// What is simply true and nobody has to act on, like an extension macOS owns.
        case note
    }

    let title: Text
    /// The other titles it takes as what it says becomes known. It keeps the room for the longest, so nothing around it
    /// moves then.
    var otherTitles: [Text] = []
    /// What more there is to know, in the circled i. Nil when there is nothing to add.
    let detail: Text?
    var kind = Kind.problem
    /// A symbol to use instead of the default, such as the one a list row shows for the same fact.
    var systemImage: String?
    /// True on Home, which draws the notice in the album's look.
    var isAlbum = false
    /// What has to be read to act, kept under the title: the sentence before a command to copy, or steps in Finder.
    var step: LocalizedStringResource?
    /// The lines the step asks the person to copy into Terminal, in a frame of their own under the notice, with Copy.
    var commandLines: [String] = []
    /// A page the circled i leads to, with the words it goes by, already localized.
    var link: (url: URL, title: String)?
    @ViewBuilder let actions: Actions
    @Environment(\.fontResolutionContext) private var fontContext
    @Environment(\.displayScale) private var displayScale
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.isInAGroupedForm) private var isInAGroupedForm

    var body: some View {
        if commandLines.isEmpty {
            note
        } else if standsInItsSection {
            // A grouped form draws a section inside another as a box of its own.
            Section { note }
            Section { command }
        } else {
            VStack(spacing: isAlbum ? 10 : 8) {
                note
                command
            }
        }
    }

    private var note: some View {
        NoticeLayout(
            markGap: markGap,
            wordsMiddle: WordsMiddle(of: titleFont, in: fontContext, onPixelsOf: displayScale)
        ) {
            mark
                .noticePart(.mark)
            words(title)
                .noticePart(.words)
            ForEach(otherTitles.indices, id: \.self) { index in
                words(otherTitles[index])
                    .hidden()
                    .noticePart(.otherWords)
            }
            if let step {
                StepText(words: AttributedString(localized: step))
                    .font(isAlbum ? .system(size: 11) : .caption)
                    .foregroundStyle(.secondary)
                    .noticePart(.detail)
            }
            ActionRow(alignment: .center) { buttons }
                .noticePart(.actions)
        }
        .modifier(panel)
    }

    private var command: some View {
        MarkBeforeLines(spacing: markGap) {
            Group {
                if isAlbum {
                    albumMark("terminal", weight: .semibold, ink: .secondary, on: Album.slot)
                } else {
                    pageMark("terminal", size: 14, tint: .secondary)
                }
            }
            .accessibilityHidden(true)
        } lines: {
            CopyableLines(caption: nil, lines: commandLines, isAlbum: isAlbum)
        }
        .modifier(panel)
    }

    private var markGap: CGFloat { isAlbum ? 10 : 6 }

    private var panel: NoticePanel {
        NoticePanel(isAlbum: isAlbum, isDrawn: !standsInItsSection)
    }

    private func words(_ title: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            title
                .font(titleFont)
                .foregroundStyle(titleColor)
                .barInSkeleton(titleFont)
            if let detail, !opensFromItsMark {
                more(detail).beside(titleFont)
            }
        }
        // VoiceOver reads the title before the button that opens the rest of it.
        .accessibilitySortPriority(opensFromItsMark ? 1 : 0)
    }

    private func more(_ detail: Text) -> InfoNote {
        InfoNote(about: title, detail: detail, link: link?.url, linkTitle: link?.title, isAlbum: isAlbum)
    }

    /// A plain note's own mark is an i, so what more it has to say opens from there and not from a second one.
    private var opensFromItsMark: Bool {
        kind == .note && detail != nil && systemImage == nil && !isAlbum
    }

    /// In a grouped form the section draws the notice's box, so the notice draws none of its own.
    private var standsInItsSection: Bool {
        isInAGroupedForm && !isAlbum
    }

    /// Bordered buttons outside the album, so a page's one prominent button stays its main action. In a skeleton each
    /// is a shape of its own frame.
    @ViewBuilder
    private var buttons: some View {
        let bordered = actions.buttonStyle(keptAtRest: .bordered)
        if isAlbum {
            actions
        } else if redaction.contains(.placeholder) {
            Group(subviews: bordered) { buttons in
                ForEach(buttons) { $0.drawnInSkeleton(cornerRadius: .infinity) }
            }
        } else {
            bordered
        }
    }

    private var titleFont: Font {
        isAlbum ? .system(size: 12.5, weight: .bold, design: .rounded) : .callout.weight(.semibold)
    }

    /// Only a problem's title takes a color, and only on Home, in the album's red. Elsewhere the red is the
    /// symbol's: red words read under the 4.5:1 text needs on a light background.
    private var titleColor: Color {
        guard isAlbum else { return .primary }
        return kind == .problem ? Album.red : Album.ink
    }

    private var tint: Color {
        switch kind {
        case .problem: .red
        case .caution: .orange
        case .note: .secondary
        }
    }

    /// The symbol VoiceOver hears for the notice's kind, Info or Warning, whichever symbol is drawn.
    private var kindSymbol: String {
        kind == .note ? "info.circle.fill" : "exclamationmark.triangle.fill"
    }

    @ViewBuilder
    private var mark: some View {
        if isAlbum {
            // A caution or a note uses `Album.slot`, the quiet color of an empty permission slot. Red is kept
            // for problems.
            let isQuiet = kind != .problem
            albumMark(
                isQuiet ? "info" : "exclamationmark", weight: .black, ink: isQuiet ? .secondary : .white,
                on: isQuiet ? Album.slot : Album.redFill
            )
            .accessibilityRepresentation { Image(systemName: kindSymbol) }
        } else if opensFromItsMark, let detail {
            more(detail).drawn(in: .system(size: 16)).placedByItsRow()
                .frame(width: 18)
        } else {
            pageMark(systemImage ?? kindSymbol, size: 16, tint: tint)
                .accessibilityRepresentation { Image(systemName: kindSymbol) }
        }
    }

    private func albumMark(_ symbol: String, weight: Font.Weight, ink: Color, on fill: Color) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(fill)
            .frame(width: 26, height: 26)
            .overlay(Image(systemName: symbol).font(.system(size: 13, weight: weight)).foregroundStyle(ink))
    }

    private func pageMark(_ symbol: String, size: CGFloat, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size))
            .foregroundStyle(tint)
            .frame(width: 18)
            .drawnInSkeleton(as: .circle)
    }
}

/// A notice's step line, broken where `StepLines` breaks it for the room it is given, and read aloud as macOS writes
/// the names it keeps whole.
struct StepText: View {
    let words: AttributedString
    @Environment(\.font) private var font
    @Environment(\.fontResolutionContext) private var fontContext

    var body: some View {
        let text = String(words.characters)
        let pieces = StepLines.pieces(of: text, language: Bundle.main.preferredLocalizations.first)
        let drawn = (font ?? .body).resolve(in: fontContext).ctFont
        let widths = pieces.map { Self.width(of: String(text[$0.range]), in: drawn) }
        let layouts = StepLines.layouts(of: pieces, widths: widths, space: Self.width(of: " ", in: drawn))
        let spoken = MacOSName.spoken(text)
        // Each is tried at its whole height, so lines that fit only once cut short are never the ones shown.
        ViewThatFits(in: .horizontal) {
            ForEach(layouts.indices, id: \.self) { index in
                Text(broken(layouts[index].lines, of: pieces, in: text)).accessibilityLabel(spoken).barInSkeleton()
                    .fixedSize(horizontal: false, vertical: true)
            }
            NoRoomForTheRules { Text(words).accessibilityLabel(spoken).barInSkeleton() }
        }
    }

    /// The words, with a line break at the end of each of `lines` but the last, in place of the space there. Where the
    /// text breaks its own line, its own breaks stay.
    private func broken(_ lines: [Range<Int>], of pieces: [StepLines.Piece], in text: String) -> AttributedString {
        var broken = AttributedString()
        var end = text.startIndex
        for line in lines {
            let from = pieces[line.lowerBound].range.lowerBound
            if !broken.characters.isEmpty {
                let between = text[end..<from]
                broken.append(AttributedString(between.contains(where: \.isNewline) ? String(between) : "\n"))
            }
            end = pieces[line.upperBound - 1].range.upperBound
            let offset = text.distance(from: text.startIndex, to: from)
            let start = words.index(words.startIndex, offsetByCharacters: offset)
            broken.append(words[start..<words.index(start, offsetByCharacters: text.distance(from: from, to: end))])
        }
        return broken
    }

    private static func width(of text: String, in font: CTFont) -> CGFloat {
        let line = NSAttributedString(string: text, attributes: [.font: font]) as CFAttributedString
        return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(line), nil, nil, nil)
    }
}

/// A step line in a room narrower than any lines of the rules, broken where the system breaks it. It says it is wider
/// than the room, so the notice puts its buttons under it.
private struct NoRoomForTheRules: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let size = text.sizeThatFits(proposal)
        guard let room = proposal.width, room.isFinite else { return size }
        return CGSize(width: room + 1, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// The notice's panel: a sticker on Home, none in a grouped form's section, a rounded quaternary fill elsewhere. It is
/// a modifier so it can choose between `sticker()` and `background`, which return different view types.
private struct NoticePanel: ViewModifier {
    let isAlbum: Bool
    let isDrawn: Bool

    func body(content: Content) -> some View {
        let content = content
            .padding(.horizontal, isDrawn ? 12 : 0)
            .padding(.vertical, isDrawn ? 8 : 2)
        if isAlbum {
            content.sticker()
        } else if isDrawn {
            content.background(KeptInSkeleton(style: .quaternary), in: .rect(cornerRadius: 8))
        } else {
            content
        }
    }
}

extension EnvironmentValues {
    @Entry var isInAGroupedForm = false
}

extension View {
    /// A form of grouped sections, whose notices stand in their sections' boxes.
    func groupedForm() -> some View {
        formStyle(.grouped).environment(\.isInAGroupedForm, true)
    }

    /// The room a notice keeps above and below it in a list. A grouped form's section gives it that room.
    func noticeRoom() -> some View {
        modifier(NoticeRoom())
    }
}

private struct NoticeRoom: ViewModifier {
    @Environment(\.isInAGroupedForm) private var isInAGroupedForm

    func body(content: Content) -> some View {
        content.padding(.vertical, isInAGroupedForm ? 0 : 6)
    }
}
