import SwiftUI

/// A small capsule that shows a state, such as On or Not installed, with a tinted symbol, in the system's plain look
/// rather than Peel's sticker badges.
struct StatePill: View {
    @Environment(\.font) private var font
    @Environment(\.fontResolutionContext) private var fontContext
    let title: LocalizedStringResource
    let symbol: String
    let tint: Color

    var body: some View {
        let lowercaseMiddle = CTFontGetXHeight((font ?? .body).resolve(in: fontContext).ctFont) / 2
        HStack(spacing: 4) {
            Text(title)
            Image(systemName: symbol)
                .foregroundStyle(tint)
                // The words are the whole state.
                .accessibilityHidden(true)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.quaternary, in: .capsule)
        // On the middle of the lowercase letters of the words beside it, where the eye puts the middle of a word: the
        // middle of their capitals reads high beside words of mostly lowercase letters.
        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + lowercaseMiddle }
        .alignmentGuide(.lastTextBaseline) { $0[VerticalAlignment.center] + lowercaseMiddle }
    }
}
