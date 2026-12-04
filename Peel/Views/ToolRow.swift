import SwiftUI

/// A row in a tool's list: its symbol in a small circle, the title with details under it, and a figure or a
/// mark at the trailing edge.
struct ToolRow<Title: View, Details: View, Trailing: View, IconMark: View>: View {
    let systemImage: String
    /// What VoiceOver says of the symbol when it tells something the row's words don't, such as an item's kind.
    var symbolName: LocalizedStringResource?
    @ViewBuilder let title: Title
    @ViewBuilder let details: Details
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let iconMark: IconMark

    var body: some View {
        MarksAfterLines(spacing: 10) {
            HStack(spacing: 10) {
                MarkBeforeLines {
                    symbol
                } lines: {
                    VStack(alignment: .leading, spacing: 1) {
                        title
                        details
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
            }
        } marks: {
            trailing
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var symbol: some View {
        let symbol = Image(systemName: systemImage)
            .font(.body)
            .foregroundStyle(.secondary)
            .centeredOnPixels(minWidth: 28, minHeight: 28)
            .background(.quaternary, in: .circle)
            .drawnInSkeleton(cornerRadius: 14)
            .accessibilityLabel(symbolName.map { Text($0) } ?? Text(verbatim: ""))
            .accessibilityHidden(symbolName == nil)
        if IconMark.self == EmptyView.self {
            symbol
        } else {
            // The mark's place is cut out of the symbol, so between them the row shows, whatever it stands on.
            symbol
                .overlay(alignment: .bottomTrailing) {
                    iconMark
                        .background { Circle().blendMode(.destinationOut) }
                        .offset(x: 6, y: 5)
                }
                .compositingGroup()
        }
    }
}

extension ToolRow where IconMark == EmptyView {
    init(
        systemImage: String,
        symbolName: LocalizedStringResource? = nil,
        @ViewBuilder title: () -> Title,
        @ViewBuilder details: () -> Details,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(
            systemImage: systemImage, symbolName: symbolName, title: title, details: details, trailing: trailing,
            iconMark: { EmptyView() }
        )
    }
}

extension ToolRow where Trailing == EmptyView {
    init(
        systemImage: String,
        symbolName: LocalizedStringResource? = nil,
        @ViewBuilder title: () -> Title,
        @ViewBuilder details: () -> Details,
        @ViewBuilder iconMark: () -> IconMark
    ) {
        self.init(
            systemImage: systemImage, symbolName: symbolName, title: title, details: details,
            trailing: { EmptyView() }, iconMark: iconMark
        )
    }
}

extension ToolRow where Trailing == EmptyView, IconMark == EmptyView {
    init(
        systemImage: String,
        symbolName: LocalizedStringResource? = nil,
        @ViewBuilder title: () -> Title,
        @ViewBuilder details: () -> Details
    ) {
        self.init(
            systemImage: systemImage, symbolName: symbolName, title: title, details: details,
            trailing: { EmptyView() }, iconMark: { EmptyView() }
        )
    }
}

extension View {
    /// Styles the size or count at a row's trailing edge, with monospaced digits so the figures line up.
    func rowFigure() -> some View {
        font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
    }
}
