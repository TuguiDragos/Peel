import SwiftUI

struct CopyableLines: View {
    let caption: Text?
    let lines: [String]

    var body: some View {
        MarksAfterLines(spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    if let caption {
                        caption
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(verbatim: lines.joined(separator: "\n"))
                        .barInSkeleton()
                        .font(.subheadline.monospaced())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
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
