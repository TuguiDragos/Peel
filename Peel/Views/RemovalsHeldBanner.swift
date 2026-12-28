import PeelCore
import SwiftUI

/// What keeps Peel from moving anything at all: the exclusions or History can't be read, or History can't be written.
/// Exclusions not read yet are none of these, since they are read as Peel starts.
enum MovesHeld: Equatable {
    case exclusionsUnreadable
    case historyUnreadable(FileProblem)
    case historyUnwritable(HistoryWriteProblem)

    static func reason(
        exclusionsUnreadable: Bool, historyUnreadable: FileProblem?, historyUnwritable: HistoryWriteProblem?,
        recordsInHistory: Bool = true
    ) -> MovesHeld? {
        if exclusionsUnreadable { return .exclusionsUnreadable }
        guard recordsInHistory else { return nil }
        if let historyUnreadable { return .historyUnreadable(historyUnreadable) }
        return historyUnwritable.map(MovesHeld.historyUnwritable)
    }

    var title: Text {
        switch self {
        case .exclusionsUnreadable: Text("Peel couldn’t read your exclusions")
        case .historyUnreadable: Text("Peel couldn’t read History")
        case .historyUnwritable: Text("Peel can’t write History")
        }
    }

    @MainActor
    static func reason(
        exclusions: ExclusionsStore, history: RemovalHistoryStore, recordsInHistory: Bool = true
    ) -> MovesHeld? {
        reason(
            exclusionsUnreadable: exclusions.exclusions.isUnreadable, historyUnreadable: history.readProblem,
            historyUnwritable: history.writeProblem, recordsInHistory: recordsInHistory
        )
    }
}

/// Over a page that can move something to the Trash or put it back, while `MovesHeld` names a reason: nothing moves
/// until it is gone, so the page's own button is off, and this says why. It shows only then.
struct RemovalsHeldBanner: View {
    @Environment(ExclusionsStore.self) private var exclusions
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(\.openSettings) private var openSettings
    /// On History's own page, whose list says it with Start Over beside it, History is left unsaid here.
    var isOnHistoryPage = false
    /// False on a page whose action History doesn't record, which only the exclusions hold back.
    var recordsInHistory = true

    var body: some View {
        if let held = MovesHeld.reason(
            exclusions: exclusions, history: history, recordsInHistory: recordsInHistory
        ) {
            switch held {
            case .exclusionsUnreadable:
                Notice(title: held.title, detail: Text(verbatim: exclusions.nothingMovesUntilRead)) {
                    Button("Open Peel Settings") { SettingsPane.exclusions.open(with: openSettings) }
                }
                .noticeRoom()
                .listRowSeparator(.hidden)
            case .historyUnreadable(let why):
                if !isOnHistoryPage {
                    Notice(title: held.title, detail: Text(verbatim: history.nothingMovesUntilRead(why))) {
                        Button("Open History") { Navigator.shared.requestedTool = .history }
                    }
                    .noticeRoom()
                    .listRowSeparator(.hidden)
                }
            case .historyUnwritable(let problem):
                Notice(title: held.title, detail: Text(problem.explanation())) {}
                    .noticeRoom()
                    .listRowSeparator(.hidden)
            }
        }
    }
}
