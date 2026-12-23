import SwiftUI

/// What went to the Trash without a question, where its page was, with the way back.
struct MovedUnaskedBar: View {
    @Environment(RemovalHistoryStore.self) private var history

    static func words(apps: [String], files: Int) -> Text {
        switch (apps.count, files) {
        case (1, 0): Text("\(apps[0]) is in the Trash")
        case (1, _): Text("\(apps[0]) and its ^[\(files) file](inflect: true) are in the Trash")
        case (_, 0): Text("^[\(apps.count) app](inflect: true) are in the Trash")
        default: Text("^[\(apps.count) app](inflect: true) and their ^[\(files) file](inflect: true) are in the Trash")
        }
    }

    var body: some View {
        if let moved = history.movedUnasked {
            FloatingBar(actionHelp: Text("Undo")) {
                Self.words(apps: moved.apps, files: moved.files)
            } action: {
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    Task { await history.undoLastRemoval() }
                }
                .disabled(history.isRestoring || !history.mayMove)
            }
        }
    }
}
