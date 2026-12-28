import SwiftUI

/// The bar that floats at the foot of a page: a reading of what is selected in a glass capsule, and the button
/// that acts on it, a button with a symbol.
struct FloatingBar<Reading: View, Action: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    /// What the pointer shows over the button while it shows its symbol alone.
    var actionHelp: Text?
    /// False for a bar under the bar of the page, whose button is the one that stands out.
    var isProminent = true
    @ViewBuilder let reading: Reading
    @ViewBuilder let action: Action

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            // Where the words leave no room for the button's title, as a longer language's can in the narrowest
            // column, the button shows its symbol alone, as in a toolbar, and VoiceOver still reads its title.
            ViewThatFits(in: .horizontal) {
                row(symbolOnly: false)
                row(symbolOnly: true)
            }
        }
        // Apple: "Instead of fading, Liquid Glass objects materialize in and out". A transition is not an
        // animation, so `.motion` cannot gate it and Reduce Motion is asked here by hand, as `.symbolEffect`
        // is in `RescanButton`.
        .glassEffectTransition(reduceMotion ? .identity : .matchedGeometry)
        .padding(.bottom, 16)
    }

    private func row(symbolOnly: Bool) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: readingSpacing) {
                reading
            }
            // The capsule is one line tall. Without this a narrow column wraps the words inside it,
            // which breaks them mid-word and pushes the second line out of the fixed height.
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 18)
            .frame(height: 40)
            .glassEffect()
            .glassEffectID("reading", in: glass)
            // The figure and its word are one reading, "303 kB Selected", as `TotalLabel` reads its total.
            .accessibilityElement(children: .combine)

            Group {
                if isProminent {
                    button(symbolOnly: symbolOnly).buttonStyle(.glassProminent)
                } else {
                    button(symbolOnly: symbolOnly).buttonStyle(.glass)
                }
            }
            .controlSize(.extraLarge)
            .glassEffectID("action", in: glass)
        }
    }

    @ViewBuilder private func button(symbolOnly: Bool) -> some View {
        if symbolOnly, let actionHelp {
            action.labelStyle(.iconOnly).help(actionHelp)
        } else if symbolOnly {
            action.labelStyle(.iconOnly)
        } else {
            action
        }
    }
}

/// The room of a `FloatingBar`, unseen, on a page that waits for what its bar acts on, so nothing moves when the bar
/// comes.
struct FloatingBarRoom: View {
    var body: some View {
        FloatingBar {
            Text(verbatim: "0")
        } action: {
            Button("Move to Trash", systemImage: "trash") {}
        }
        .hidden()
    }
}

private let readingSpacing: CGFloat = 8

struct FigureAndWords<Figure: View, Words: View>: View {
    @ViewBuilder let figure: Figure
    @ViewBuilder let words: Words

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: readingSpacing) {
            figure
            words
        }
    }
}
