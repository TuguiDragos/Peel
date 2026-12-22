import PeelCore
import SwiftUI

/// Select Recommended, Select All and Deselect All for one list, or from a tool's toolbar for every page it lists.
/// Select All asks first when it would also select what Peel does not recommend.
struct SelectMenu: View {
    let list: SelectableRows<URL>
    let selection: any RowSelection
    private let scope: Scope
    /// Reads what the list does not know yet, such as Space's areas never opened, before a command runs. Nil once
    /// the list is whole. False when the reading was stopped, and the command is then dropped.
    private let reading: (() async -> Bool)?
    private let isDisabled: Bool
    /// True where selecting means removing a download rather than moving to the Trash, as on iCloud Drive.
    private var removesDownloads = false
    /// Whether this list's commands are the page's in the Edit menu: false on a page of several lists, which offers
    /// them for all of its rows (`selectCommands`).
    private var offersItsCommands = true
    @State private var notRecommended: Int?
    /// A command chosen before the list was whole, which runs once it is.
    @State private var waiting: Command?
    @Environment(\.pageStanding) private var standing

    private enum Command {
        case recommended, all, none
    }

    private enum Scope {
        /// The list's name, as the page shows it, which the question names. With nothing a click can select, the
        /// menu draws nothing.
        case list(Text)
        /// How many pages Select All reaches, which the question counts.
        case pages(Int)
    }

    init(
        list: SelectableRows<URL>, place: Text, selection: any RowSelection, removesDownloads: Bool = false,
        offersItsCommands: Bool = true
    ) {
        self.list = list
        self.selection = selection
        scope = .list(place)
        reading = nil
        isDisabled = false
        self.removesDownloads = removesDownloads
        self.offersItsCommands = offersItsCommands
    }

    init(
        pages: Int,
        list: SelectableRows<URL>,
        selection: any RowSelection,
        reading: (() async -> Bool)?,
        isDisabled: Bool
    ) {
        self.list = list
        self.selection = selection
        scope = .pages(pages)
        self.reading = reading
        self.isDisabled = isDisabled
    }

    var body: some View {
        Group {
            switch scope {
            case .list:
                if !list.selectable.isEmpty {
                    Menu("Select") { commands }
                        .menuStyle(.button)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                        .focusedSceneValue(\.selectRows, offersItsCommands ? menuBarCommands.from(standing) : nil)
                }
            case .pages:
                Menu {
                    commands
                } label: {
                    ToolbarMenuLabel(title: "Select", systemImage: "checklist")
                }
                .disabled(isDisabled || (list.selectable.isEmpty && reading == nil))
                .help(Text("Select on every page in the list"))
            }
        }
        .selectAllQuestion(
            question, notRecommended: $notRecommended, list: list, selection: selection,
            removesDownloads: removesDownloads
        )
        .onChange(of: waiting) { _, command in
            guard let command else { return }
            waiting = nil
            run(command)
        }
    }

    /// Until the list is whole, what the commands would do is not known, so they stay offered.
    @ViewBuilder
    private var commands: some View {
        let selected = selection.selectedURLs
        let isWhole = reading == nil
        // Where Peel recommends every row a click can select, it would only repeat Select All.
        if !isWhole || list.recommended.count < list.selectable.count {
            Button("Select Recommended") { choose(.recommended) }
                .disabled(isWhole && (list.recommended.isEmpty || list.isRecommendedSelected(in: selected)))
        }
        Button(!isWhole || !list.notRecommendedAdded(by: selected).isEmpty ? "Select All…" : "Select All") {
            choose(.all)
        }
        .disabled(isWhole && list.isAllSelected(in: selected))
        Button("Deselect All") { run(.none) }
            .disabled(list.isNoneSelected(in: selected))
    }

    /// The same commands for the Edit menu, so the keyboard reaches them.
    private var menuBarCommands: SelectCommands {
        let selected = selection.selectedURLs
        let recommended = list.recommended.count < list.selectable.count ? MenuCommand(
            title: "Select Recommended",
            isEnabled: !list.recommended.isEmpty && !list.isRecommendedSelected(in: selected)
        ) { run(.recommended) } : nil
        let asks = !list.notRecommendedAdded(by: selected).isEmpty
        return SelectCommands(
            part: recommended,
            all: MenuCommand(title: asks ? "Select All…" : "Select All", isEnabled: !list.isAllSelected(in: selected)) {
                run(.all)
            },
            none: MenuCommand(title: "Deselect All", isEnabled: !list.isNoneSelected(in: selected)) { run(.none) }
        )
    }

    private func choose(_ command: Command) {
        guard let reading else { return run(command) }
        Task {
            guard await reading() else { return }
            waiting = command
        }
    }

    private func run(_ command: Command) {
        let selected = selection.selectedURLs
        switch command {
        case .recommended:
            selection.select(list.selectingRecommended(in: selected))
        case .all:
            let added = list.notRecommendedAdded(by: selected).count
            if added == 0 {
                selection.select(list.selectingAll(in: selected))
            } else {
                notRecommended = added
            }
        case .none:
            selection.select(list.deselectingAll(in: selected))
        }
    }

    private var question: Text {
        switch scope {
        case .list(let place): Text("Select everything in “\(place)”?")
        case .pages(let count):
            // An alert's title is drawn as plain text, which leaves inflection markup as written.
            Text(verbatim: String(inflecting: "Select everything on ^[\(count) page](inflect: true)?"))
        }
    }
}

extension View {
    /// The question Select All asks before it also selects `notRecommended` rows Peel doesn't recommend.
    func selectAllQuestion(
        _ title: Text,
        notRecommended: Binding<Int?>,
        list: SelectableRows<URL>,
        selection: any RowSelection,
        removesDownloads: Bool
    ) -> some View {
        alert(
            title,
            isPresented: Binding(
                get: { notRecommended.wrappedValue != nil }, set: { if !$0 { notRecommended.wrappedValue = nil } }
            )
        ) {
            // Return chooses the safe answer, so the question is read rather than passed with a key.
            if !list.recommended.isEmpty {
                Button("Select Recommended") {
                    selection.select(list.selectingRecommended(in: selection.selectedURLs))
                }
                .keyboardShortcut(.defaultAction)
            }
            Button("Select All") { selection.select(list.selectingAll(in: selection.selectedURLs)) }
            if list.recommended.isEmpty {
                Button("Cancel", role: .cancel) {}
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            let count = notRecommended.wrappedValue ?? 0
            switch (list.recommended.isEmpty, removesDownloads) {
            case (true, false):
                Text("This selects ^[\(count) item](inflect: true) Peel doesn’t recommend removing. Check each one before you move it.")
            case (false, false):
                Text("This also selects ^[\(count) item](inflect: true) Peel doesn’t recommend removing. Check each one before you move it, or select only what Peel recommends.")
            case (true, true):
                Text("This selects ^[\(count) item](inflect: true) Peel doesn’t recommend removing. Check each one before you remove its download.")
            case (false, true):
                Text("This also selects ^[\(count) item](inflect: true) Peel doesn’t recommend removing. Check each one before you remove its download, or select only what Peel recommends.")
            }
        }
    }
}
