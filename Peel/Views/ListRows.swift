import SwiftUI

/// The line between two rows wherever Peel lists things, in a list or in a table: macOS's separator, fainter.
enum RowLine {
    /// macOS's separator color at a bit under half. Increase Contrast makes that color itself stronger.
    static let color = Color(nsColor: .separatorColor).opacity(0.45)

    /// The line a table draws between its rows itself, as thick as a list's.
    static var divider: some View {
        Rectangle()
            .fill(color)
            .frame(height: 1)
    }
}

extension View {
    /// The rows a `ForEach` lists in a tool's list: the room History's rows have, two points above and below, and the
    /// faint line between them, which History leaves out. Set on the `ForEach`, never inside a row: a row that sets its
    /// own separator makes `List` build every row as soon as it appears.
    func listRows(lined: Bool = true) -> some View {
        padding(.vertical, 2)
            .listRowSeparator(lined ? .automatic : .hidden)
            .listRowSeparatorTint(RowLine.color)
    }
}
