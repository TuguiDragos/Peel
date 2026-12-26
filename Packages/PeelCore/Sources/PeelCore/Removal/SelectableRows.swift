/// The rows of one list, for its Select All, Select Recommended and Deselect All: every row, those a click can
/// select, and those Peel recommends. Select All selects every row a click can select, and asks first about those
/// Peel doesn't recommend.
public struct SelectableRows<ID: Hashable> {
    public let rows: [ID]
    public let selectable: [ID]
    /// Never a row a click cannot select.
    public let recommended: [ID]

    public init(rows: [ID], selectable: [ID], recommended: [ID]) {
        self.rows = rows
        self.selectable = selectable
        self.recommended = recommended.filter(Set(selectable).contains)
    }

    /// Several lists as one, a row that two of them share counted once.
    public init(joining lists: [SelectableRows<ID>]) {
        func once(_ ids: [ID]) -> [ID] {
            var seen = Set<ID>()
            return ids.filter { seen.insert($0).inserted }
        }
        self.init(
            rows: once(lists.flatMap(\.rows)), selectable: once(lists.flatMap(\.selectable)),
            recommended: once(lists.flatMap(\.recommended))
        )
    }

    /// What stays of `selection` once a scan lists these rows in place of `earlier`, on a page that selects nothing by
    /// itself: what a click can still select, but for a row Peel recommended there and no longer does.
    public func keeping(_ selection: Set<ID>, after earlier: SelectableRows<ID>) -> Set<ID> {
        let noLongerRecommended = selection.intersection(earlier.recommended).subtracting(recommended)
        return selection.intersection(selectable).subtracting(noLongerRecommended)
    }

    public func isAllSelected(in selection: Set<ID>) -> Bool {
        selectable.allSatisfy(selection.contains)
    }

    public func isRecommendedSelected(in selection: Set<ID>) -> Bool {
        selection.intersection(rows) == Set(recommended)
    }

    public func isNoneSelected(in selection: Set<ID>) -> Bool {
        !rows.contains(where: selection.contains)
    }

    public func selectingAll(in selection: Set<ID>) -> Set<ID> {
        selection.union(selectable)
    }

    public func selectingRecommended(in selection: Set<ID>) -> Set<ID> {
        selection.subtracting(rows).union(recommended)
    }

    /// Takes out every row of the list, one a click can no longer select included.
    public func deselectingAll(in selection: Set<ID>) -> Set<ID> {
        selection.subtracting(rows)
    }

    /// What Select All would add that Peel does not recommend, which it asks about first.
    public func notRecommendedAdded(by selection: Set<ID>) -> [ID] {
        let recommended = Set(recommended)
        return selectable.filter { !recommended.contains($0) && !selection.contains($0) }
    }

    public func groupSelection(in selection: Set<ID>) -> GroupSelection {
        if isNoneSelected(in: selection) { return .none }
        return isAllSelected(in: selection) ? .all : .some
    }

    /// A click on a group's box: what Peel recommends goes in, or, once all of it is selected, every row comes out.
    public func clickingGroup(in selection: Set<ID>) -> Set<ID> {
        recommended.allSatisfy(selection.contains) ? deselectingAll(in: selection) : selection.union(recommended)
    }

    /// Whether a click on a group's box asks Select All's question first: Peel recommends none of what a click can
    /// select and none of it is selected, so the click would otherwise change nothing.
    public func asksBeforeClickingGroup(in selection: Set<ID>) -> Bool {
        !selectable.isEmpty && clickingGroup(in: selection) == selection
    }
}

public enum GroupSelection: Sendable {
    case none
    case some
    case all
}

/// The rows of every page a tool lists, for one Select menu over all of them.
public struct SelectablePages<Page: Hashable, ID: Hashable> {
    private let pages: [(page: Page, rows: SelectableRows<ID>)]
    /// Every page's rows as one list, a row that two pages share counted once.
    public let rows: SelectableRows<ID>

    public init(_ pages: [(page: Page, rows: SelectableRows<ID>)]) {
        self.pages = pages
        rows = SelectableRows(joining: pages.map(\.rows))
    }

    /// The pages Select All reaches: those with a row a click can select.
    public var selectablePageCount: Int {
        pages.count { !$0.rows.selectable.isEmpty }
    }

    public func pages(selectedIn selection: Set<ID>) -> [Page] {
        pages.filter { $0.rows.rows.contains(where: selection.contains) }.map(\.page)
    }

    /// What of `selection` would move: a row only on pages not seen yet stays where it is (`CarriedSelection`).
    public func counted(_ selection: Set<ID>, seen: (Page) -> Bool) -> Set<ID> {
        let onSeenPages = Set(pages.filter { seen($0.page) }.flatMap { $0.rows.rows })
        return selection.subtracting(rows.rows.filter { !onSeenPages.contains($0) })
    }
}
