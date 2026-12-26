import AppKit
import SwiftUI

/// A row's checkbox drawn like every other one. Where a click cannot change it, the click says why, in a note under
/// the box, instead of the box being dimmed. Where the row can never be selected, the symbol of why stands in the
/// box's place, at its size, and a click on it says why.
struct ExplainingCheckbox: View {
    @Binding var isOn: Bool
    let label: String
    var help: String?
    var hint: String?
    var isMixed = false
    /// Why a click cannot change the box, or nil where it can.
    var whyNot: WhyNot?
    @State private var isExplaining = false
    @Environment(\.controlSize) private var controlSize

    struct WhyNot: Equatable {
        let heading: String
        let detail: String
        /// Drawn in place of the box, for a row that can never be selected, such as one only an administrator can move.
        var symbol: String?
        /// The color of a symbol that has one of its own, as the cloud of a copy that syncs.
        var tint: Color?
        /// True when the heading names an item (`NoteCard.headingIsAName`).
        var headingIsAName = false

        /// What VoiceOver hears, the note's words.
        var spoken: String {
            detail.isEmpty ? heading : "\(heading). \(detail)"
        }
    }

    @ViewBuilder
    var body: some View {
        if let whyNot, let symbol = whyNot.symbol {
            let size = NativeCheckbox.size(at: NSControl.ControlSize(controlSize) ?? .regular)
            let missing = MinimumTarget.missing(from: size)
            Button { isExplaining = true } label: {
                Image(systemName: symbol)
                    .foregroundStyle(whyNot.tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
                    .drawnInSkeleton(as: .circle)
                    .centeredOnPixels(minHeight: size.height)
                    .frame(width: size.width, height: size.height)
                    .padding(.trailing, missing.width)
                    .padding(.vertical, missing.height / 2)
                    .contentShape(.rect)
            }
            .buttonStyle(RowButtonStyle())
            // The target reaches past the box's size, which the layout keeps: above, below, and toward the row's
            // words, since a row takes no click before its own edge.
            .padding(.trailing, -missing.width)
            .padding(.vertical, -missing.height / 2)
            .help(Text(verbatim: whyNot.detail.isEmpty ? whyNot.heading : whyNot.detail))
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityHint(Text(verbatim: whyNot.spoken))
            .popover(isPresented: $isExplaining, arrowEdge: .bottom) { note(whyNot) }
        } else {
            box
        }
    }

    private var box: some View {
        NativeCheckbox(
            isOn: Self.clicked($isOn, whyNot: whyNot) { isExplaining = true },
            label: label,
            help: help,
            hint: whyNot?.spoken ?? hint,
            isMixed: isMixed
        )
        .drawnInSkeleton(cornerRadius: 3.5)
        .popover(isPresented: $isExplaining, arrowEdge: .bottom) {
            if let whyNot { note(whyNot) }
        }
    }

    private func note(_ whyNot: WhyNot) -> some View {
        NoteCard(
            heading: Text(verbatim: whyNot.heading),
            detail: whyNot.detail.isEmpty ? nil : Text(verbatim: whyNot.detail),
            headingIsAName: whyNot.headingIsAName
        )
    }

    /// The box's binding as a click sees it: where the box cannot change, the click explains and changes nothing.
    static func clicked(_ isOn: Binding<Bool>, whyNot: WhyNot?, explain: @escaping () -> Void) -> Binding<Bool> {
        Binding(
            get: { isOn.wrappedValue },
            set: { new in
                if whyNot == nil { isOn.wrappedValue = new } else { explain() }
            }
        )
    }
}
