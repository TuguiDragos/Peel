import SwiftUI

/// A small tag beside a row, saying what something is or what state it is in.
///
/// It has the system's look: caption type, a quiet filled capsule, and secondary words. Home keeps the album's own
/// marks; everything outside it reads as macOS.
struct Badge: View {
    let title: Text
    let systemImage: String
    /// The symbol's color, when there is one. The words never take it: a colored word reads under 4.5:1 on a light
    /// background.
    var tint: Color?
    /// Takes more lines rather than be cut, for a badge that says a whole sentence.
    var wraps = false
    var symbolOnly = false

    var body: some View {
        LeavesRowSeparatorAlone {
            if wraps {
                label
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: .rect(cornerRadius: 9))
            } else {
                label
                    // One line: a badge that doesn't fit goes to the next line of its row whole, and is cut only when
                    // it is wider than the row itself.
                    .lineLimit(1)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: .capsule)
            }
        }
    }

    @ViewBuilder
    private var label: some View {
        let label = Label {
            title
        } icon: {
            Image(systemName: systemImage).rowTint(tint)
        }
        if symbolOnly {
            label.labelStyle(.iconOnly)
        } else {
            label.labelStyle(.inline)
        }
    }
}

/// A badge that raises a question, so it opens a note with the answer, like the circled i beside a title.
struct NoteBadge: View {
    let title: Text
    let systemImage: String
    var tint: Color?
    /// Already localized: the heading of the note.
    let name: String
    let detail: Text
    /// What VoiceOver reads for it, the title when there is nothing more to say.
    var label: Text?

    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            Badge(title: title, systemImage: systemImage, tint: isOpen ? .accentColor : tint)
                .minimumTarget()
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .accessibilityLabel(label ?? title)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            NoteCard(heading: Text(verbatim: name), detail: detail, symbol: systemImage)
        }
    }
}
