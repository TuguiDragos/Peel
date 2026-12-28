import SwiftUI

/// The line between two rows wherever Peel lists things, in a list or in a table: macOS's separator, fainter.
enum RowLine {
    /// macOS's separator color at a bit under half. Increase Contrast makes that color itself stronger.
    static let color = Color(nsColor: .separatorColor).opacity(0.45)

    /// The line a table draws between its rows itself, as thick as a list's.
    static var divider: some View {
        Rectangle()
            .fill(KeptInSkeleton(style: color))
            .frame(height: 1)
    }
}

extension View {
    /// Says how tall the shortest row of a list, and of its skeleton, is. A list takes every row for that tall until it
    /// measures it, so with the 24 points of macOS it builds twice the rows it shows.
    func rowsAtLeast(_ height: CGFloat) -> some View {
        environment(\.defaultMinListRowHeight, height)
    }

    /// The rows a `ForEach` lists in a tool's list: the room History's rows have, two points above and below, and the
    /// faint line between them, which History leaves out. Set on the `ForEach`, never inside a row: a row that sets its
    /// own separator makes `List` build every row as soon as it appears.
    func listRows(lined: Bool = true, lineAbove: Bool = true) -> some View {
        padding(.vertical, 2)
            .listRowSeparator(lined && lineAbove ? .automatic : .hidden, edges: .top)
            .listRowSeparator(lined ? .automatic : .hidden, edges: .bottom)
            .modifier(RowLineTint())
    }
}

private struct RowLineTint: ViewModifier {
    @Environment(\.strengthOfWhatASkeletonKeeps) private var strength

    func body(content: Content) -> some View {
        content.listRowSeparatorTint(RowLine.color.opacity(strength))
    }
}

/// The rows of a section in a tool's list. Under the heading a list opens with, macOS draws a line the whole width of
/// the column, so the first row leaves out its own line above, which would lie on that one.
struct SectionRows<Data: RandomAccessCollection, Row: View>: View
where Data.Element: Identifiable, Data.SubSequence: RandomAccessCollection {
    let data: Data
    /// True when nothing is listed above this section's heading.
    let opensTheList: Bool
    @ViewBuilder let row: (Data.Element) -> Row

    var body: some View {
        if opensTheList, let first = data.first {
            ForEach(CollectionOfOne(first), content: row)
                .listRows(lineAbove: false)
            ForEach(data.dropFirst(), content: row)
                .listRows()
        } else {
            ForEach(data, content: row)
                .listRows()
        }
    }
}
