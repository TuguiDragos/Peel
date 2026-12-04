import SwiftUI

/// The bar across the middle of a page while it reads or works, with what it is doing under it. It says how much is
/// done only where Peel knows how much is left. A spinner stays for what is small, beside a row or in a bar.
struct PageProgress<Words: View>: View {
    /// How much is done, from 0 to 1, or nil while Peel can't know how much is left.
    var value: Double?
    @ViewBuilder var words: Words

    var body: some View {
        VStack(spacing: 12) {
            // The words also name the bar for VoiceOver, which then reads them once, with the bar.
            ProgressView(value: value) { words }
                .progressViewStyle(.linear)
                .labelsHidden()
            words
                .multilineTextAlignment(.center)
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
