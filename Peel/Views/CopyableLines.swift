import SwiftUI

/// Lines to copy, with Copy on their middle, under the sentence about them, which takes the whole width.
struct CopyableLines: View {
    let caption: Text?
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let caption {
                caption
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            MarksAfterLines(spacing: 10) {
                HStack(spacing: 10) {
                    Text(verbatim: lines.joined(separator: "\n"))
                        .barInSkeleton()
                        .font(.subheadline.monospaced())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                }
            } marks: {
                CopyButton(text: lines.joined(separator: "\n"))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .drawnInSkeleton(cornerRadius: .infinity)
            }
        }
    }
}
