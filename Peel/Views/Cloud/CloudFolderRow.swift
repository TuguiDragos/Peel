import PeelCore
import SwiftUI

struct CloudFolderRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let folder: CloudFolder
    let rows: SelectableRows<URL>
    let isOpen: Bool
    /// True while the files' rows have a note column, whose place the folder's row keeps, so the sizes line up.
    var hasNoteColumn = false
    let isFirst: Bool
    let selection: any RowSelection
    /// Asks before a click selects the downloads of a folder Peel recommends none of.
    let ask: () -> Void
    let toggleOpen: () -> Void

    static let chevronWidth: CGFloat = 12
    static let spacing: CGFloat = 10
    /// How far a file sits in from its folder, so its icon lines up under the folder's.
    static let indent = chevronWidth + spacing

    var body: some View {
        let selected = selection.selectedURLs
        let group = rows.groupSelection(in: selected)
        HStack(alignment: .checkboxTitleLine, spacing: 5) {
            NativeCheckbox(
                // A click follows the folder's rule, whatever state AppKit moved the box to.
                isOn: Binding(
                    get: { group == .all },
                    set: { _ in
                        let selected = selection.selectedURLs
                        if rows.asksBeforeClickingGroup(in: selected) {
                            ask()
                        } else {
                            selection.select(rows.clickingGroup(in: selected))
                        }
                    }
                ),
                label: spoken,
                isMixed: group == .some
            )
            .centeredOnALine()
            // Only the chevron is animated: rows a list inserts in an animation that shows or hides the scroll bar
            // leave AppKit's table wider than the list, and the section header with it.
            Button(action: toggleOpen) {
                CloudFolderLine(hasNoteColumn: hasNoteColumn) {
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .animation(reduceMotion ? nil : Motion.step.animation, value: isOpen)
                } icon: {
                    AppIcon(url: folder.url)
                } name: {
                    // Finder's path separator, the same in every language Peel speaks.
                    Text(verbatim: folder.names.joined(separator: " ▸ "))
                } count: {
                    Text("^[\(folder.files.count) file](inflect: true)")
                } size: {
                    Text(folder.size.byteCount)
                }
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityLabel(Text(verbatim: spoken))
            .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
        }
        .tableRow(isFirst: isFirst)
        .contextMenu { ItemMenu(url: folder.url) }
    }

    private var spoken: String {
        let count = String(inflecting: "^[\(folder.files.count) file](inflect: true)")
        return (folder.names + [count, folder.size.byteCount]).joined(separator: ", ")
    }
}

/// The line of a folder's row after its checkbox, for a folder and for its skeleton alike.
struct CloudFolderLine<Chevron: View, Icon: View, Name: View, Count: View, Size: View>: View {
    /// True while the files' rows have a note column, whose place the folder's row keeps, so the sizes line up.
    let hasNoteColumn: Bool
    @ViewBuilder let chevron: Chevron
    @ViewBuilder let icon: Icon
    @ViewBuilder let name: Name
    @ViewBuilder let count: Count
    @ViewBuilder let size: Size

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: CloudFolderRow.spacing) {
            chevron
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: CloudFolderRow.chevronWidth)
                .besideWords(in: .body)
                .accessibilityHidden(true)
            icon
                .frame(width: AppIcon.inATable, height: AppIcon.inATable)
                .besideWords(in: .body)
                .frame(width: 20)
            name
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .checkboxTitleLine()
            count
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            size
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: RowColumns.size, alignment: .trailing)
        }
        .padding(.trailing, hasNoteColumn ? RemovalRow.controlWidth + 6 : 0)
        .contentShape(.rect)
    }
}
