import PeelCore
import SwiftUI

struct DuplicateFolderGroupView: View {
    @Environment(DuplicateLibrary.self) private var duplicates
    let group: DuplicateFolderGroup

    var body: some View {
        CheckboxList(rows: group.folders.map(\.url), press: { duplicates.toggle($0, in: group) }) {
            header
                .listRowSeparator(.hidden)
            RemovalsHeldBanner()

            Section {
                let staying = duplicates.staying(in: group)
                ForEach(Array(group.folders.enumerated()), id: \.element.id) { index, folder in
                    DuplicateFolderRow(
                        duplicates: duplicates,
                        folder: folder,
                        group: group,
                        isSelected: duplicates.isSelected(folder),
                        canChangeSelection: duplicates.canChange(folder, staying: staying),
                        isFirst: index == 0
                    )
                }
                .listRowSeparator(.hidden)
            } header: {
                heading(
                    "Copies",
                    "A selected folder goes to the Trash with everything in it. Peel always keeps at least one, and it moves a folder only if nothing inside it has changed since the scan.",
                    DuplicateGroupView.staysNote(for: group.folders.map(\.heldBack))
                )
            }
            .disabled(duplicates.isRemoving)
        }
        .accessibilityLabel(Text(verbatim: group.folders[0].url.lastPathComponent))
        .scrollBarBelowSectionHeaders()
        .edgeBar(.bottom) {
            DuplicateRemovalBar()
        }
        .fadesInColumn(whenRowsChange: group.folders.map(\.id))
        .navigationTitle(Text(verbatim: group.folders[0].url.lastPathComponent))
        .toolbar(removing: .title)
    }

    private var header: some View {
        HStack(spacing: 20) {
            copies
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: group.folders[0].url.lastPathComponent)
                    .pageTitle()
                    .helpWhereCut(Text(verbatim: group.folders[0].url.lastPathComponent))
                DuplicateFolderGroupBadges(group: group)
            }
            Spacer(minLength: 8)
            DuplicateSelectedTotal(bytes: duplicates.selectedSize(in: group))
        }
        .padding(.vertical, 8)
    }

    private var copies: some View {
        ZStack {
            ForEach(Array(group.folders.prefix(3).enumerated()).reversed(), id: \.offset) { index, folder in
                FileThumbnail(url: folder.url)
                    .frame(width: 62, height: 62)
                    .offset(x: [0, 8, -9][index], y: [0, -4, 5][index])
                    .zIndex(Double(3 - index))
            }
        }
        .frame(width: 92, height: 80)
        .accessibilityHidden(true)
    }
}

struct DuplicateFolderGroupBadges: View {
    let group: DuplicateFolderGroup

    var body: some View {
        FlowLayout(spacing: 6) {
            Badge(title: Text(verbatim: group.size.byteCount), systemImage: "folder")
            Badge(title: Text("^[\(group.fileCount) file](inflect: true)"), systemImage: "doc")
            Badge(title: Text(group.folders.count, format: .number), systemImage: "folder.badge.plus")
                .accessibilityLabel(Text("^[\(group.folders.count) copy](inflect: true)"))
        }
    }
}

struct DuplicateFolderRow: View {
    @Environment(\.font) private var font
    let duplicates: DuplicateLibrary
    let folder: DuplicateFolder
    let group: DuplicateFolderGroup
    let isSelected: Bool
    let canChangeSelection: Bool
    var isFirst = false

    var body: some View {
        HStack(alignment: .checkboxTitleLine, spacing: 5) {
            ExplainingCheckbox(
                isOn: Binding(get: { isSelected }, set: { duplicates.setSelected($0, folder, in: group) }),
                label: spoken,
                help: whyNot?.detail,
                whyNot: whyNot
            )
            .centeredOnALine()
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(Color.accentColor)
                    .besideWords(in: font ?? .body)
                    .accessibilityHidden(true)
                Text(folder.url.abbreviatedPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .helpWhereCut(Text(verbatim: folder.url.fullPath))
                    .checkboxTitleLine()
                Spacer(minLength: 12)
                if folder.heldBack != nil {
                    Badge(title: Text("Stays"), systemImage: "hand.raised")
                        .besideWords(in: font ?? .body)
                } else if !isSelected {
                    Badge(title: Text("Keep"), systemImage: "checkmark", tint: .green)
                        .besideWords(in: font ?? .body)
                }
                Text(folder.size.byteCount)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .contentShape(.rect)
            .onTapGesture { duplicates.setSelected(!isSelected, folder, in: group) }
            // The checkbox's label already reads the folder.
            .accessibilityHidden(true)
        }
        .tableRow(isFirst: isFirst)
        .contextMenu {
            ItemMenu(url: folder.url)
        }
    }

    var whyNot: ExplainingCheckbox.WhyNot? {
        if let heldBack = folder.heldBack {
            return ExplainingCheckbox.WhyNot(
                heading: folder.url.lastPathComponent, detail: String(localized: heldBack.explanation),
                symbol: heldBack.symbolOfACopy
            )
        }
        return canChangeSelection ? nil : ExplainingCheckbox.WhyNot(
            heading: folder.url.lastPathComponent, detail: String(localized: "Peel always keeps at least one copy.")
        )
    }

    /// What VoiceOver hears for the checkbox: the words of the row beside it.
    private var spoken: String {
        let mark = folder.heldBack != nil ? String(localized: "Stays") : isSelected ? nil : String(localized: "Keep")
        return [folder.url.abbreviatedPath, mark, folder.size.byteCount].compactMap(\.self).joined(separator: ", ")
    }
}
