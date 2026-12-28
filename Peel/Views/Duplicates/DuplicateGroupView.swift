import PeelCore
import QuickLook
import SwiftUI

struct DuplicateGroupView: View {
    @Environment(DuplicateLibrary.self) private var duplicates
    @State private var preview = QuickLookTarget()
    let group: DuplicateGroup

    var body: some View {
        CheckboxList(rows: group.files.map(\.url), press: { duplicates.toggle($0, in: group) }) {
            header
                .listRowSeparator(.hidden)
            RemovalsHeldBanner()

            Section {
                let staying = duplicates.staying(in: group)
                ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                    DuplicateFileRow(
                        duplicates: duplicates,
                        preview: preview,
                        file: file,
                        group: group,
                        isSelected: duplicates.isSelected(file),
                        canChangeSelection: duplicates.canChange(file, staying: staying),
                        isFirst: index == 0
                    )
                }
                .listRowSeparator(.hidden)
            } header: {
                heading("Copies", Self.copiesNote(on: group), Self.staysNote(for: group.files.map(\.heldBack)))
            }
            .disabled(duplicates.isRemoving)
        }
        .accessibilityLabel(Text(verbatim: group.files[0].url.lastPathComponent))
        .scrollBarBelowSectionHeaders()
        .edgeBar(.bottom) {
            DuplicateRemovalBar()
        }
        .fadesInColumn(whenRowsChange: group.files.map(\.id))
        .navigationTitle(Text(verbatim: group.files[0].url.lastPathComponent))
        .toolbar(removing: .title)
        .quickLookPreview(Bindable(preview).url, in: group.files.map(\.url))
    }

    static func copiesNote(on group: DuplicateGroup) -> LocalizedStringResource {
        switch group.whyEveryCopyStays {
        case .inTheCloud?:
            "These copies sync to your other devices, so Peel lists them and never moves one: the Trash would take it from every device."
        case .onADiskWithoutATrash?:
            "These copies are on a network disk, where macOS keeps no Trash, so Peel lists them and never moves one. Finder can delete them there, at once and for good."
        default: "Selected copies go to the Trash. Peel always keeps at least one."
        }
    }

    static func staysNote(for reasons: [HoldBack?]) -> LocalizedStringResource? {
        reasons.contains(nil) && reasons.contains { $0 != nil }
            ? "A copy marked Stays is never moved. Click its symbol to see why." : nil
    }

    private var header: some View {
        HStack(spacing: 20) {
            copies
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: group.files[0].url.lastPathComponent)
                    .pageTitle()
                    .helpWhereCut(Text(verbatim: group.files[0].url.lastPathComponent))
                FlowLayout(spacing: 6) {
                    Badge(title: Text(verbatim: group.size.byteCount), systemImage: "doc")
                    Badge(title: Text(group.files.count, format: .number), systemImage: "doc.on.doc")
                        .accessibilityLabel(Text("^[\(group.files.count) copy](inflect: true)"))
                    if sharesStorage {
                        NoteBadge(
                            title: Text("Shares storage"), systemImage: "link",
                            name: String(localized: "Shares storage"),
                            detail: Text("These copies share storage, so removing them frees less than their size.")
                        )
                            .help(Text("These copies share storage, so removing them frees less than their size."))
                    }
                }
            }
            Spacer(minLength: 8)
            // The selection's total, not the group's, so the figure changes as the user selects or deselects copies.
            DuplicateSelectedTotal(bytes: duplicates.selectedSize(in: group))
                .help(group.isOnSeveralDisks ? Text("This counts every disk the copies are on.") : Text(verbatim: ""))
        }
        .padding(.vertical, 8)
    }

    /// Thumbnails of up to three copies, stacked with the first on top.
    private var copies: some View {
        ZStack {
            ForEach(Array(group.files.prefix(3).enumerated()).reversed(), id: \.offset) { index, file in
                FileThumbnail(url: file.url)
                    .frame(width: 62, height: 62)
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(.separator, lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                .offset(x: [0, 8, -9][index], y: [0, -4, 5][index])
                .zIndex(Double(3 - index))
            }
        }
        .frame(width: 92, height: 80)
        .accessibilityHidden(true)
    }

    private var sharesStorage: Bool {
        group.sharesStorage
    }
}

struct DuplicateFileRow: View {
    let duplicates: DuplicateLibrary
    /// An object, as `duplicates` is, so the row compares equal from one change of the page to the next: a closure
    /// made in the page's body never would, and every row would be built again at every check (`RowSelection`).
    let preview: QuickLookTarget
    let file: DuplicateFile
    let group: DuplicateGroup
    let isSelected: Bool
    let canChangeSelection: Bool
    var isFirst = false

    var body: some View {
        MarksAfterLines(spacing: 10) {
            copy
        } marks: {
            button
        }
        .tableRow(isFirst: isFirst)
        .contextMenu {
            Button("Quick Look", systemImage: "eye") { preview.url = file.url }
            ItemMenu(url: file.url)
        }
    }

    private var copy: some View {
        MarkBeforeLines(spacing: 5) {
            ExplainingCheckbox(
                isOn: Binding(get: { isSelected }, set: { duplicates.setSelected($0, file, in: group) }),
                label: spokenCopy,
                help: whyNot?.detail,
                whyNot: whyNot
            )
        } lines: {
            item
                .contentShape(.rect)
                .onTapGesture { duplicates.setSelected(!isSelected, file, in: group) }
                .checkboxTitle()
                // The checkbox's label already reads the copy.
                .accessibilityHidden(true)
        }
    }

    var whyNot: ExplainingCheckbox.WhyNot? {
        if let heldBack = file.heldBack {
            return ExplainingCheckbox.WhyNot(
                heading: file.url.lastPathComponent,
                detail: String(localized: heldBack.explanation(keptInStepBy: file.syncedBy, keptBy: file.keptBy?.name)),
                symbol: file.symbol(for: heldBack), tint: heldBack == .inTheCloud ? .accentColor : nil
            )
        }
        return canChangeSelection ? nil : ExplainingCheckbox.WhyNot(
            heading: file.url.lastPathComponent, detail: String(localized: "Peel always keeps at least one copy.")
        )
    }

    @ViewBuilder
    private var button: some View {
        if file.heldBack != nil {
            // Where the copy is matters more than a look at it: what is done with it is done in Finder or on
            // another device. Finder's symbol is close to the eye's width, so the two buttons read as one column.
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            } label: {
                Label("Show in Finder", systemImage: "finder")
                    .minimumTarget()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(Text("Show in Finder"))
        } else {
            Button {
                preview.url = file.url
            } label: {
                Label("Quick Look", systemImage: "eye")
                    .minimumTarget()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(Text("Quick Look"))
        }
    }

    /// What VoiceOver hears for the checkbox: the words of the row beside it.
    private var spokenCopy: String {
        let modified = String(localized: "Modified \(file.modificationDate, format: .sinceNow)")
        let mark = file.heldBack != nil ? String(localized: "Stays") : isSelected ? nil : String(localized: "Keep")
        return [file.url.abbreviatedPath, modified, mark, file.size.byteCount].compactMap(\.self)
            .joined(separator: ", ")
    }

    /// The thumbnail, the path with its date, the badge and the size, which every copy's row shows.
    private var item: some View {
        MarksAfterLines(spacing: 10) {
            HStack(spacing: 10) {
                MarkBeforeLines {
                    FileThumbnail(url: file.url)
                        .frame(width: 20, height: 20)
                        .clipShape(.rect(cornerRadius: 4, style: .continuous))
                        .accessibilityHidden(true)
                } lines: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.url.abbreviatedPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .helpWhereCut(Text(verbatim: file.url.fullPath))
                        Text("Modified \(file.modificationDate, format: .sinceNow)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 12)
            }
        } marks: {
            Group {
                if file.heldBack != nil {
                    Badge(title: Text("Stays"), systemImage: "hand.raised")
                } else if !isSelected {
                    Badge(title: Text("Keep"), systemImage: "checkmark", tint: .green)
                }
            }
            .help(Text(verbatim: whyNot?.detail ?? ""))
            Text(file.size.byteCount)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

/// The copy Quick Look shows, held by the page.
@Observable
final class QuickLookTarget {
    var url: URL?
}

/// A group's total to free, which follows the copies selected in it.
struct DuplicateSelectedTotal: View {
    let bytes: Int64

    var body: some View {
        TotalLabel(bytes: bytes, caption: Text("to free"))
            .accessibilityLabel(Text("\(bytes.byteCount) can be freed"))
    }
}

extension HoldBack {
    var symbolOfACopy: String {
        switch self {
        case .inAFolderYouKeep: "pin"
        case .keepsWhatTheOthersLack: "tag"
        case .onADiskWithoutATrash: "externaldrive.connected.to.line.below"
        default: "lock"
        }
    }
}

extension DuplicateFile {
    func symbol(for reason: HoldBack) -> String {
        switch reason {
        case .inTheCloud: Self.syncSymbol(throughACloud: syncsThroughACloud)
        case .holdsWhatAToolKeeps: if case .app? = keptBy { Tool.applications.systemImage } else { "hammer" }
        default: reason.symbolOfACopy
        }
    }

    /// The cloud for copies that sync through iCloud Drive or a cloud's File Provider, and arrows for those an app
    /// keeps in step, such as Syncthing, which go through no cloud.
    static func syncSymbol(throughACloud: Bool) -> String {
        throughACloud ? "icloud" : "arrow.triangle.2.circlepath"
    }
}
