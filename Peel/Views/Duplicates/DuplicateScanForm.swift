import PeelCore
import SwiftUI
import UniformTypeIdentifiers

/// A change applies to the next scan and costs no results, but the list follows the folders kept at once.
struct DuplicateScanForm: View {
    static let foldersNote: LocalizedStringResource = "Peel compares files by their full contents, and a folder is a copy only when every file in it matches. Repositories, projects, node_modules, and libraries such as Photos are left alone. A copy with its own tags or comment, or one that syncs, is never moved."

    private static let sizes: [Int64] = [100_000, 1_000_000, 10_000_000, 100_000_000]

    /// What VoiceOver and Voice Control call the checkbox of a folder, since each row shows the same words.
    static func keepName(of folder: String) -> LocalizedStringResource {
        "Keep the copies in \(folder)"
    }

    @Environment(DuplicateLibrary.self) private var duplicates
    @State private var isChoosingFolders = false
    @State private var rejectedFolders: [DuplicateScan.FolderSetAside] = []
    let onScan: () -> Void

    var body: some View {
        @Bindable var duplicates = duplicates

        VStack(spacing: 0) {
            Form {
                Section {
                    // Only the rows are disabled, so the note beside the Folders heading still opens during a scan.
                    Group {
                        ForEach(duplicates.folders, id: \.self) { folder in
                            FolderRow(folder: folder)
                        }
                        Button {
                            isChoosingFolders = true
                        } label: {
                            Label("Add Folder…", systemImage: "plus")
                                .minimumTarget()
                        }
                        .buttonStyle(.borderless)
                    }
                    .disabled(duplicates.isScanning)
                } header: {
                    heading("Folders", Self.foldersNote)
                }

                Section {
                    Picker("Kind", selection: $duplicates.kind) {
                        ForEach(FileKind.allCases, id: \.self) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    Picker("Size", selection: $duplicates.minimumSize) {
                        Text("Any size").tag(Int64(1))
                        ForEach(Self.sizes, id: \.self) { size in
                            Text("At least \(size.byteCount)").tag(size)
                        }
                    }
                }
                .disabled(duplicates.isScanning)
            }
            .groupedForm()
            HStack {
                Spacer()
                Button("Scan", action: onScan)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!duplicates.canScan || duplicates.isScanning)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 420)
        // The popover grows with the folders listed up to this height, and the list scrolls past it. `fixedSize`
        // makes it shrink when a folder is removed: a frame with only a maximum keeps any larger height it is offered.
        .frame(maxHeight: 460)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(
            isPresented: $isChoosingFolders,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: true
        ) { result in
            guard case .success(let urls) = result else { return }
            Task { rejectedFolders = await duplicates.add(urls) }
        }
        .alert(
            rejectedFolders.count == 1 ? "Peel can’t look for duplicates in this folder." : "Peel can’t look for duplicates in these folders.",
            isPresented: isShowingRejectedFolders
        ) {
            Button("OK") {}
        } message: {
            Text(verbatim: DuplicateList.reasons(rejectedFolders))
        }
    }

    private var isShowingRejectedFolders: Binding<Bool> {
        Binding(
            get: { !rejectedFolders.isEmpty },
            set: { if !$0 { rejectedFolders = [] } }
        )
    }
}

/// A folder a scan would set aside, such as a suggested one that syncs to other devices now, says why under its name.
private struct FolderRow: View {
    @Environment(DuplicateLibrary.self) private var duplicates
    let folder: URL

    var body: some View {
        let name = duplicates.names[folder] ?? folder.lastPathComponent
        HStack(spacing: 8) {
            AppIcon(url: folder)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Toggle("Keep its copies", isOn: isKept)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .accessibilityLabel(Text(DuplicateScanForm.keepName(of: name)))
                    .accessibilityInputLabels([Text("Keep its copies"), Text(DuplicateScanForm.keepName(of: name))])
                    .help(Text("A copy in this folder is never moved, and Peel suggests moving the copies of it that are elsewhere."))
                if let reason = duplicates.reasons[folder] {
                    StatusLabel(title: Text(verbatim: reason.explanation))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button {
                duplicates.folders.removeAll { $0 == folder }
            } label: {
                Label("Remove", systemImage: "minus.circle")
                    .labelStyle(.iconOnly)
                    .minimumTarget()
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(Text("Remove \(name)"))
            .help(Text("Don’t scan this folder"))
        }
        .help(folder.abbreviatedPath)
        .task(id: folder) { await duplicates.look(at: folder) }
    }

    private var isKept: Binding<Bool> {
        Binding(
            get: { duplicates.keptFolders.contains(folder) },
            set: { duplicates.keepCopies($0, in: folder) }
        )
    }
}
