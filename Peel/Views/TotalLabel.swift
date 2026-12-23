import PeelCore
import SwiftUI

/// A detail pane's total, with a caption under it that says what it counts.
struct TotalLabel: View {
    @Environment(\.scanAnswer) private var answer
    let total: SizeTotal
    let caption: Text

    init(total: SizeTotal, caption: Text) {
        self.total = total
        self.caption = caption
    }

    init(bytes: Int64, caption: Text) {
        self.init(total: SizeTotal(known: bytes, isComplete: true), caption: caption)
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(total.text)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .numberTransition(value: Double(total.known))
                .id(total.textKind)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            caption
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .showsAtOnce(answer)
        .motion(value: total)
    }
}

extension View {
    /// Keeps the room of the widest usual total under each of `captions`, so the title beside it does not wrap again
    /// when the total comes or changes. One that is not complete is wider, since it reads Over.
    func inTheRoomOfATotal(isComplete: Bool, _ captions: Text...) -> some View {
        ZStack(alignment: .trailing) {
            ForEach(captions.indices, id: \.self) { index in
                TotalLabel(total: SizeTotal(known: 888_800_000, isComplete: isComplete), caption: captions[index])
                    .hidden()
            }
            self
        }
    }
}
