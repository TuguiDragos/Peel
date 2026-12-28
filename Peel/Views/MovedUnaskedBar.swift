import PeelCore
import SwiftUI

/// What went to the Trash without a question, with the way back, on the page of Applications that takes the place of
/// its page. A row chosen after that has its page without it.
struct MovedUnaskedBar: View {
    @Environment(AppLibrary.self) private var library
    @Environment(ExclusionsStore.self) private var exclusions
    @Environment(RemovalHistoryStore.self) private var history
    /// Such a page has a bar of its own, and says at its head why nothing can move.
    var isOnAPageOfApps = false

    static func words(apps: [String], files: Int) -> Text {
        switch (apps.count, files) {
        case (1, 0): Text("\(apps[0]) is in the Trash")
        case (1, _): Text("\(apps[0]) and its ^[\(files) file](inflect: true) are in the Trash")
        case (_, 0): Text("^[\(apps.count) app](inflect: true) are in the Trash")
        default: Text("^[\(apps.count) app](inflect: true) and their ^[\(files) file](inflect: true) are in the Trash")
        }
    }

    /// Whether the page that shows is the one that came once `moved` had left the list.
    static func shows(_ moved: [InstalledApp], in library: AppLibrary) -> Bool {
        library.selection == nil && library.apps(Set(moved.map(\.id))).isEmpty
    }

    var body: some View {
        if let moved = history.movedUnasked, Self.shows(moved.unasked.apps, in: library) {
            FloatingBar(actionHelp: Text("Undo"), isProminent: !isOnAPageOfApps) {
                VStack(alignment: .leading, spacing: 0) {
                    Self.words(apps: moved.unasked.apps.map(\.name), files: moved.files)
                    note(on: moved.unasked)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } action: {
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    Task { await history.undoLastRemoval() }
                }
                .disabled(history.isRestoring || !history.mayMove)
            }
        }
    }

    @ViewBuilder private func note(on moved: RemovalHistoryStore.Unasked) -> some View {
        if !isOnAPageOfApps, let held = MovesHeld.reason(exclusions: exclusions, history: history) {
            held.title
        } else if moved.resetsPermissions {
            moved.apps.count == 1
                ? Text("Undo cannot bring back its privacy permissions")
                : Text("Undo cannot bring back their privacy permissions")
        }
    }
}
