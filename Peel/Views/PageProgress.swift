import SwiftUI

/// The bar across the middle of a page while it reads or works, with what it is doing under it. It says how much is
/// done only where Peel knows how much is left. A spinner stays for what is small, beside a row or in a bar.
struct PageProgress<Words: View>: View {
    /// How much is done, from 0 to 1, or nil while Peel can't know how much is left.
    var value: Double?
    @ViewBuilder var words: Words

    var body: some View {
        // The words also name the bar for VoiceOver, which then reads them once, with the bar.
        ProgressView(value: value) { words }
            .progressViewStyle(.linear)
            .labelsHidden()
            // The words hang under the bar, so the bar keeps its place whatever they say.
            .overlay(alignment: .bottom) {
                VStack(spacing: 12) { words }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .alignmentGuide(.bottom) { $0[.top] - 12 }
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: 320)
            .padding()
    }
}

extension PageProgress where Words == EmptyView {
    init(value: Double? = nil) {
        self.init(value: value) { EmptyView() }
    }
}
