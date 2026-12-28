import PeelCore
import SwiftUI

struct ExtensionList: View {
    @Environment(ExtensionLibrary.self) private var extensions
    @State private var searchText = ""

    private var listed: [AppExtension] {
        let all = extensions.extensions ?? []
        guard !searchText.isEmpty else { return all }
        return all.filter { $0.matches(searchText) }
    }

    static let noAnswer: LocalizedStringResource = "Peel asked macOS which extensions apps have added and got no answer, so it cannot list them. Rescan to try again."

    var body: some View {
        @Bindable var extensions = extensions
        let filtered = listed

        List(selection: $extensions.selection) {
            // A list to show means macOS answered about at least one kind, so at most one is missing.
            if let missing = extensions.unanswered.first, !filtered.isEmpty {
                Self.missingNotice(missing.unansweredNote)
            }
            let versioned = Self.versioned(extensions.extensions ?? [])
            ForEach(filtered) { item in
                ExtensionRow(item: item, showsVersion: versioned.contains(item.identifier))
            }
            .listRows()
        }
        .accessibilityLabel(Text(Tool.extensions.title))
        .scanState(
            phase(filtered), scan: extensions.scanRun,
            rows: extensions.extensions?.map { AnyHashable($0.id) }
        ) {
            if !extensions.unanswered.isEmpty, extensions.extensions?.isEmpty == true {
                ContentUnavailableView(
                    "macOS Didn’t Answer",
                    systemImage: "exclamationmark.triangle",
                    description: unansweredDescription
                )
            } else if extensions.extensions?.isEmpty == true {
                ContentUnavailableView(
                    "No Extensions",
                    systemImage: "puzzlepiece.extension",
                    description: Text("No app on this Mac has added an app extension or a system extension.")
                )
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        } skeleton: {
            SkeletonList {
                if !SkeletonShapes.part(1, of: .extensions, fresh: []).isEmpty {
                    Self.missingNotice(AppExtension.Kind.appExtension.unansweredNote)
                }
                ForEach(SkeletonShapes.part(0, of: .extensions, fresh: Array(repeating: 1, count: 12))) { row in
                    ToolRow(systemImage: "circle") {
                        SkeletonText(SkeletonWords.name(row.index))
                            .lineLimit(1)
                    } details: {
                        if row.kind & 1 != 0 { SkeletonText(SkeletonWords.detail(row.index)) }
                    } trailing: {
                        let states = AppExtension.Election.allCases, state = (row.kind >> 1) - 1
                        if states.indices.contains(state) { ExtensionState(election: states[state]) }
                    }
                }
                .listRows()
            }
        }
        .rowsAtLeast(44)
        .remembersSkeletonShape(of: .extensions) {
            extensions.extensions.map { items in
                Self.shape(of: items) + [extensions.unanswered.isEmpty || items.isEmpty ? [] : [0]]
            }
        }
        .columnSearch(
            text: $searchText, prompt: "Search Extensions",
            when: extensions.extensions?.isEmpty == false
                || isFirstScan && SkeletonShapes.listed(0..<1, of: .extensions)
        )
        .navigationTitle(Text(Tool.extensions.title))
        .announcesScan(
            extensions.isScanning,
            found: announcement,
            couldNotLook: extensions.unanswered.isEmpty ? nil : "macOS Didn’t Answer",
            wasStopped: extensions.scanRun.wasStopped
        )
        .toolbar {
            ToolbarItem {
                RescanButton(scan: extensions.scanRun) {
                    await extensions.refresh()
                }
            }
        }
        // What macOS runs changes in System Settings and with every app installed or removed, so once read the page
        // looks again, quietly, each time it is shown and each time Peel comes forward.
        .task {
            guard extensions.extensions == nil else {
                await extensions.readAgain()
                return
            }
            guard !extensions.scanRun.isWaitedFor, !extensions.scanRun.wasStopped else { return }
            await extensions.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await extensions.readAgain() }
        }
        .rescanOnExclusionChange("ExtensionList") { await extensions.refresh() }
    }

    /// What VoiceOver hears when a scan ends: what it found, and that part of the list is missing when it is.
    private var announcement: AttributedString? {
        guard let found = extensions.summary else { return nil }
        guard !extensions.unanswered.isEmpty else { return found }
        return [found, AttributedString(localized: "Part of this list is missing.")].joinedAsSentences()
    }

    /// Why an empty list says nothing: the one kind macOS gave no answer about, or both.
    private var unansweredDescription: Text {
        if extensions.unanswered.count == 1, let missing = extensions.unanswered.first {
            return Text(missing.unansweredNote)
        }
        return Text(Self.noAnswer)
    }

    /// While the page's first scan runs and hasn't been stopped.
    private var isFirstScan: Bool {
        extensions.extensions == nil && !extensions.scanRun.wasStopped
    }

    /// The identifiers two rows share, as the old and the new version of an extension during an update.
    private static func versioned(_ items: [AppExtension]) -> Set<String> {
        Set(Dictionary(grouping: items, by: \.identifier).filter { $0.value.count > 1 }.keys)
    }

    private static func missingNotice(_ why: LocalizedStringResource) -> some View {
        Notice(title: Text("Part of this list is missing"), detail: Text(why), kind: .note) {}
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)
    }

    /// The shape of the page: for each extension, whether its row has a line of details, and the state at its end.
    static func shape(of items: [AppExtension]) -> [[Int]] {
        let versioned = versioned(items)
        return [items.map { item in
            let state = ExtensionRow.state(of: item).flatMap(AppExtension.Election.allCases.firstIndex(of:))
            return (item.rowDetail(showingVersion: versioned.contains(item.identifier)) == nil ? 0 : 1)
                | (state.map { $0 + 1 } ?? 0) << 1
        }]
    }

    private func phase(_ filtered: [AppExtension]) -> ScanPhase {
        if extensions.extensions == nil { return extensions.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        return filtered.isEmpty ? .message : .content
    }
}

private struct ExtensionRow: View {
    let item: AppExtension
    /// True when another row has the same identifier, as the old and the new version during an update.
    let showsVersion: Bool

    static func state(of item: AppExtension) -> AppExtension.Election? {
        item.shownElection.flatMap { $0 == .asItCame ? nil : $0 }
    }

    var body: some View {
        ToolRow(systemImage: item.kind.systemImage, symbolName: item.kind.title) {
            Text(verbatim: item.name)
                .lineLimit(1)
        } details: {
            if let detail = item.rowDetail(showingVersion: showsVersion) {
                Text(verbatim: detail)
                    .lineLimit(1)
            }
        } trailing: {
            if let state = Self.state(of: item) {
                ExtensionState(election: state)
            }
        }
    }
}

private struct ExtensionState: View {
    let election: AppExtension.Election

    var body: some View {
        Group {
            if let mark = election.mark {
                StatusLabel(title: Text(election.title), systemImage: mark, tint: .accentColor)
            } else {
                Text(election.title)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
