import SwiftUI

struct MenuBarCard<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityShowBorders) private var showsBorders
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MenuBarPanel.cardRadius, style: .continuous)
        VStack(spacing: 0) { content }
            .padding(.vertical, MenuBarPanel.cardPadding)
            .frame(maxWidth: .infinity)
            .clipShape(shape)
            .background {
                shape.fill(Album.stickerBody)
                    .shadow(color: Album.shadow.opacity(0.18), radius: 1, y: 0.5)
                    .shadow(color: Album.shadow.opacity(0.4), radius: 10, y: 4)
            }
            .overlay {
                if showsBorders {
                    shape.strokeBorder(.primary, lineWidth: 1)
                } else if contrast == .increased {
                    shape.strokeBorder(Album.stickerEdge, lineWidth: 1)
                }
            }
            .padding(.horizontal, MenuBarPanel.cardInset)
    }
}

extension View {
    func pointedAt(_ isPointedAt: Bool) -> some View {
        background {
            RoundedRectangle(cornerRadius: MenuBarPanel.cardRadius - MenuBarPanel.cardPadding, style: .continuous)
                .fill(isPointedAt ? Album.slot : .clear)
                .padding(.horizontal, MenuBarPanel.cardPadding)
        }
    }
}
