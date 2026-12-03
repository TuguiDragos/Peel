import SwiftUI

/// A small capsule that shows a state, such as On or Not installed, with a tinted symbol, in the system's plain look
/// rather than Peel's sticker badges.
struct StatePill: View {
    @Environment(\.font) private var font
    let title: LocalizedStringResource
    let symbol: String
    let tint: Color

    var body: some View {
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
        .besideWords(in: font ?? .body)
    }
}
