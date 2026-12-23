import SwiftUI

/// Lines to copy, with Copy on their middle, under the sentence about them, which takes the whole width.
struct CopyableLines: View {
    let caption: Text?
    let lines: [String]
    /// True on Home, which draws them in the album's type, with a quiet sticker to copy.
    var isAlbum = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let caption {
                caption
                    .font(isAlbum ? .system(size: 11) : .caption)
                    .foregroundStyle(.secondary)
            }
            MarksAfterLines(spacing: 10) {
                HStack(spacing: 10) {
                    if isAlbum {
                        linesText.foregroundStyle(Album.ink)
                    } else {
                        linesText
                    }
                    Spacer(minLength: 8)
                }
            } marks: {
                if isAlbum {
                    CopyButton(text: lines.joined(separator: "\n"))
                        .buttonStyle(StickerButtonStyle(fill: Album.quietFill, size: 11.5, ink: Album.ink))
                } else {
                    CopyButton(text: lines.joined(separator: "\n"))
                        .buttonStyle(keptAtRest: .bordered)
                        .controlSize(.small)
                        .drawnInSkeleton(cornerRadius: .infinity)
                }
            }
        }
    }

    private var linesText: some View {
        Text(verbatim: lines.joined(separator: "\n"))
            .barInSkeleton()
            .font(isAlbum ? .system(size: 11, design: .monospaced) : .subheadline.monospaced())
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}
