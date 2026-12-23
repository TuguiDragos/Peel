import PeelCore
import SwiftUI

extension View {
    /// Centers this on a surface that covers its column from top to bottom, and scrolls it when the column is
    /// shorter than it.
    ///
    /// A pane whose root is a plain view paints nothing of its own, so the surface changes at the title bar, and
    /// that edge reads as a line across the pane. A scroll view covers the whole column instead, so no line shows.
    func centeredOnColumn() -> some View {
        ScrollView {
            frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// What a detail pane shows when nothing is selected. Every tool uses this one view, so an empty pane reads
/// the same everywhere.
struct DetailPlaceholder: View {
    let title: LocalizedStringResource
    let systemImage: String
    let description: LocalizedStringResource?
    /// What the tool holds, in numbers, before anything is chosen. The detail column is the widest in the
    /// window, and a pane that only says "choose something" spends it on what the list beside it already says.
    var summary: Text?
    /// Whether the words under the name only keep their room, until the tool finds something.
    var waits = false
    /// Whether they show at once, as the list beside them takes the place of its skeleton.
    var showsAtOnce = false

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage)
            }
        } description: {
            if let summary {
                // They hang from the room of a short summary, so the name stands still however many lines they take.
                words(Text(verbatim: " "))
                    .hidden()
                    .overlay(alignment: .top) {
                        words(summary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .opacity(waits ? 0 : 1)
                    .accessibilityHidden(waits)
                    .animation(waits || showsAtOnce ? nil : Motion.touch.animation, value: waits)
            } else if let description {
                Text(description)
            }
        }
        .centeredOnColumn()
    }

    private func words(_ summary: Text) -> some View {
        VStack(spacing: 10) {
            summary
                .foregroundStyle(.primary)
            if let description {
                Text(description)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

extension DetailPlaceholder {
    /// The pane of a tool: its name and, once there is something to choose, what the tool holds and what to do, which
    /// come in as the list beside them does. `wait` is the wait of that list.
    init(tool: Tool, summary: AttributedString?, wait: LongWait, instruction: LocalizedStringResource) {
        self.init(
            title: tool.title,
            systemImage: tool.systemImage,
            description: instruction,
            summary: summary.map { Text($0) } ?? Text(verbatim: " "),
            waits: summary == nil,
            showsAtOnce: wait.wasSaid
        )
    }
}
