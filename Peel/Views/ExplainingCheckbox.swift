import SwiftUI

/// A row's checkbox drawn like every other one. Where a click cannot change it, the click says why, in a note under
/// the box, instead of the box being dimmed.
struct ExplainingCheckbox: View {
    @Binding var isOn: Bool
    let label: String
    var help: String?
    var hint: String?
    var isMixed = false
    /// Why a click cannot change the box, or nil where it can.
    var whyNot: WhyNot?
    @State private var isExplaining = false

    struct WhyNot: Equatable {
        let heading: String
        let detail: String

        /// What VoiceOver hears, the note's words.
        var spoken: String {
            detail.isEmpty ? heading : "\(heading). \(detail)"
        }
    }

    var body: some View {
        NativeCheckbox(
            isOn: Self.clicked($isOn, whyNot: whyNot) { isExplaining = true },
            label: label,
            help: help,
            hint: whyNot?.spoken ?? hint,
            isMixed: isMixed
        )
        .drawnInSkeleton(cornerRadius: 3.5)
        .popover(isPresented: $isExplaining, arrowEdge: .bottom) {
            if let whyNot {
                NoteCard(
                    heading: Text(verbatim: whyNot.heading),
                    detail: whyNot.detail.isEmpty ? nil : Text(verbatim: whyNot.detail)
                )
            }
        }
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
