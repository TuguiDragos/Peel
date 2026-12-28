import AppKit
import PeelCore
import SwiftUI

extension HomebrewDeletion {
    static let heading: LocalizedStringResource = "Deleted by Homebrew"

    /// The package an uninstall named, or the command, as the Homebrew page names it.
    var title: String {
        switch Command(rawValue: command) {
        case .uninstall: package ?? command
        case .cleanup: String(localized: "Clean Up")
        case .olderDownloads: String(localized: "Clear Older Downloads")
        case .everyDownload: String(localized: "Clear Every Download")
        case nil: package ?? command
        }
    }

    var searchKey: String {
        [title, package].compactMap(\.self).joined(separator: "\n")
    }
}

/// One command of Homebrew that deleted for good, in History's list.
struct HomebrewDeletionRow: View {
    @Environment(RemovalHistoryStore.self) private var history
    let entry: HomebrewDeletion

    private var isChecked: Binding<Bool> {
        Binding(
            get: { history.checkedHomebrewDeletions.contains(entry.id) },
            set: { isOn in
                if isOn {
                    history.checkedHomebrewDeletions.insert(entry.id)
                } else {
                    history.checkedHomebrewDeletions.remove(entry.id)
                }
            }
        )
    }

    var body: some View {
        HStack(spacing: 10) {
            NativeCheckbox(isOn: isChecked, label: entry.title, help: String(localized: "Select to forget it in History"))
            ToolRow(systemImage: Tool.homebrew.systemImage) {
                Text(verbatim: entry.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } details: {
                HStack(spacing: 6) {
                    // A cleanup is named by its command, so only what its title does not say is said here.
                    if !entry.finished {
                        Text("Homebrew couldn’t finish")
                    } else if HomebrewDeletion.Command(rawValue: entry.command) == .uninstall {
                        Text("Uninstalled")
                    }
                    TimelineView(.everyMinute) { _ in
                        Text(entry.date, format: .sinceNow)
                    }
                        .help(Text(entry.date, format: .dateTime.day().month(.wide).year().hour().minute()))
                }
                .lineLimit(1)
            }
        }
    }
}

/// What one command of Homebrew deleted, as Homebrew said it. Nothing here puts anything back.
struct HomebrewDeletionDetailView: View {
    let entry: HomebrewDeletion

    var body: some View {
        List {
            PageHeader(systemImage: Tool.homebrew.systemImage) {
                Text(verbatim: entry.title)
                    .pageTitle()
                    .textSelection(.enabled)
                    .helpWhereCut(Text(verbatim: entry.title))
            } details: {
                TimelineView(.everyMinute) { context in
                    when(isLater: SinceNow.isLater(entry.date, than: context.date))
                }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                (entry.finished ? Text("They cannot be put back.") : Text("What it deleted before then cannot be put back."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .listRowSeparator(.hidden)

            Section {
                (entry.output.isEmpty ? Text("No output.") : Text(verbatim: FixedSentence.translated(entry.output)))
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowSeparator(.hidden)
            } header: {
                Text("What Homebrew Said")
            }

            PageActions {
                Button { Navigator.shared.requestedTool = .homebrew } label: { Text("Open \(Text(Tool.homebrew.title))") }
            }
        }
        .accessibilityLabel(Text(verbatim: entry.title))
        .scrollBarBelowSectionHeaders()
        .toolbar(removing: .title)
    }

    private func when(isLater: Bool) -> Text {
        let date = entry.date
        return switch (entry.finished, isLater) {
        case (true, false):
            Text("Homebrew deleted these \(date, format: .sinceNow), on \(date, format: .dateTime.day().month(.wide).year().hour().minute()).")
        case (true, true):
            Text("Homebrew deleted these on \(date, format: .dateTime.day().month(.wide).year().hour().minute()).")
        case (false, false):
            Text("Homebrew could not finish \(date, format: .sinceNow), on \(date, format: .dateTime.day().month(.wide).year().hour().minute()).")
        case (false, true):
            Text("Homebrew could not finish on \(date, format: .dateTime.day().month(.wide).year().hour().minute()).")
        }
    }
}

/// What kept the list under Deleted by Homebrew from being read or saved.
struct HomebrewDeletionProblemNotice: View {
    @Environment(RemovalHistoryStore.self) private var history
    let problem: HomebrewDeletionLog.Problem

    var body: some View {
        switch problem {
        case .damaged(let setAside):
            Notice(
                title: Text("The Deleted by Homebrew list was damaged"),
                detail: Text("Peel kept the old file and continued with what it could still read.")
            ) {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([setAside])
                }
            }
        case .unreadable(let why):
            Notice(
                title: Text("The Deleted by Homebrew list cannot be read"),
                detail: Text(verbatim: why.said(after: String(localized: "Peel adds nothing to this list until it can be read or you start it over. Starting over keeps the old file beside a new one."), about: history.homebrewDeletionsFile))
            ) {
                StartOverButton(
                    file: history.homebrewDeletionsFile, startedOver: "Started the Deleted by Homebrew list over."
                ) {
                    await history.startOverHomebrewDeletions()
                }
            }
        case .couldNotRecord(let why):
            Notice(
                title: Text("The Deleted by Homebrew list could not be saved"),
                detail: Text(verbatim: why.said(after: String(localized: "What Homebrew deleted last is not listed here."), about: history.homebrewDeletionsFile))
            ) { EmptyView() }
        }
    }
}
