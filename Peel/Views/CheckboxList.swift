import PeelCore
import SwiftUI

/// The list of a page whose rows have a checkbox: the arrow keys choose a row, and Space does what a click on its
/// checkbox does. Until an arrow key is pressed no row can be chosen, so a click selects and lights nothing more.
struct CheckboxList<Row: Hashable, Content: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var chosen: Row?
    @State private var usesArrowKeys = false
    private let rows: [Row]
    private let press: (Row) -> Bool
    private let open: (Row, Bool) -> Row?
    private let content: Content

    /// `rows` in the order of the list. `press` answers whether Space did anything, and `open`, for a list with rows
    /// inside rows, opens or closes the row of the right or left arrow key and answers the row to choose then.
    init(
        rows: [Row], press: @escaping (Row) -> Bool, open: @escaping (Row, Bool) -> Row? = { _, _ in nil },
        @ViewBuilder content: () -> Content
    ) {
        self.rows = rows
        self.press = press
        self.open = open
        self.content = content()
    }

    var body: some View {
        ScrollViewReader { scroll in
            List(selection: $chosen) {
                content.selectionDisabled(!usesArrowKeys)
            }
            .onKeyPress(keys: [.upArrow, .downArrow], phases: .down) { key in
                // From the second key on, the table moves the choice and scrolls after it by itself.
                guard !usesArrowKeys, isEnabled, let first = key.key == .downArrow ? rows.first : rows.last else {
                    return .ignored
                }
                usesArrowKeys = true
                chosen = first
                scroll.scrollTo(first)
                return .handled
            }
            .onKeyPress(keys: [.leftArrow, .rightArrow], phases: .down) { key in
                guard isEnabled, let row = chosen.flatMap({ open($0, key.key == .rightArrow) }) else { return .ignored }
                chosen = row
                return .handled
            }
            .onKeyPress(.space) { isEnabled && chosen.map(press) == true ? .handled : .ignored }
        }
    }
}

extension CheckboxList where Row == URL {
    init(_ list: SelectableRows<URL>, selection: any RowSelection, @ViewBuilder content: () -> Content) {
        self.init(rows: list.rows, press: { selection.toggle($0, among: Set(list.selectable)) }, content: content)
    }
}
