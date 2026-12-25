import AppKit
import PeelCore
import SwiftUI

extension FocusedValues {
    @Entry var removalHistory: RemovalHistoryStore?
    @Entry var selectedTool: Binding<Tool>?
    /// Set to true to put the cursor in the column's search field. It is a binding, not a closure, because
    /// `FocusedBinding` carries bindings, the same way `selectedTool` serves the tool shortcuts.
    @Entry var searchField: Binding<Bool>?
    /// The page's Move to Trash, offered as a menu item as well as a button, because the bar at the bottom of the
    /// window can be off screen.
    @Entry var moveToTrash: MenuCommand?
    /// The page's Select commands, which a list's Select menu offers too, for the keyboard.
    @Entry var selectRows: SelectCommands?
    /// Forget Receipt on a receipt's page, Forget All in Package Receipts, Upgrade All and Forget All in Homebrew, and
    /// Open System Settings on the page of device backups, which sit in the headings of lists, where Tab never goes.
    @Entry var forgetReceipt: MenuCommand?
    @Entry var forgetAllReceipts: MenuCommand?
    @Entry var upgradeAllPackages: MenuCommand?
    @Entry var forgetAllCasks: MenuCommand?
    @Entry var openStorageSettings: MenuCommand?
    @Entry var isSidebarShown: Bool?
}

/// The Rescan and Stop commands of the page in front, for the View menu. A focused value set by a toolbar item
/// does not reach the menu bar, so `RescanButton` registers them here instead.
@Observable
final class PageCommands {
    static let shared = PageCommands()
    private(set) var owner: UUID?
    private(set) var rescan: MenuCommand?
    private(set) var stop: MenuCommand?

    func offer(rescan: MenuCommand, stop: MenuCommand?, from owner: UUID) {
        self.owner = owner
        self.rescan = rescan
        self.stop = stop
    }

    /// Clears the commands, unless another page has offered its own since.
    func withdraw(from owner: UUID) {
        guard self.owner == owner else { return }
        self.owner = nil
        rescan = nil
        stop = nil
    }
}

extension EnvironmentValues {
    /// Where a page offers its commands. The menu bar reads the shared ones.
    @Entry var pageCommands = PageCommands.shared
}

/// What a menu item runs on the page in front, as the page's own button would.
struct MenuCommand {
    let title: LocalizedStringResource
    let isEnabled: Bool
    let perform: () -> Void

    /// The commands a page offers, in their order, each off while `isOff`.
    static func shown(_ commands: [MenuCommand?], isOff: Bool) -> [MenuCommand] {
        commands.compactMap(\.self).map { command in
            MenuCommand(title: command.title, isEnabled: command.isEnabled && !isOff, perform: command.perform)
        }
    }
}

extension NSEvent {
    /// Whether the keyboard sent this for a key still held down. Only the event of a key can be asked.
    var isRepeatedKey: Bool { type == .keyDown && isARepeat }
}

struct PeelCommands: Commands {
    /// What the Applications toolbar's two menus act on, so the menu bar can offer them as well.
    let library: AppLibrary
    let home: HomeModel
    let updater: PeelUpdater
    let homebrew: HomebrewLibrary
    let tweaks: TweakLibrary
    let textEditing: TextEditing
    let sheetInFront: SheetInFront
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.removalHistory) private var history
    @FocusedBinding(\.selectedTool) private var selectedTool
    @FocusedBinding(\.searchField) private var searchField
    @FocusedValue(\.moveToTrash) private var moveToTrash
    @FocusedValue(\.selectRows) private var selectRows
    @FocusedValue(\.forgetReceipt) private var forgetReceipt
    @FocusedValue(\.forgetAllReceipts) private var forgetAllReceipts
    @FocusedValue(\.upgradeAllPackages) private var upgradeAllPackages
    @FocusedValue(\.forgetAllCasks) private var forgetAllCasks
    @FocusedValue(\.openStorageSettings) private var openStorageSettings
    @FocusedValue(\.isSidebarShown) private var isSidebarShown

    var body: some Commands {
        // Undo takes back the typing while text is being edited, and otherwise the last removal, as Finder's
        // Undo does after a move to the Trash.
        CommandGroup(replacing: .undoRedo) {
            if let typing = textEditing.typing {
                Button(typing.undo) { textEditing.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!typing.canUndo)
                Button(typing.redo) { textEditing.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!typing.canRedo)
            } else {
                Button {
                    Task { await history?.undoLastRemoval() }
                } label: {
                    if let title = history?.undoTitle {
                        Text(verbatim: title)
                    } else {
                        Text("Undo")
                    }
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(
                    history?.undoTitle == nil || history?.isRestoring == true || history?.mayMove != true
                        || sheetInFront.isShowing
                )
                Button("Redo") {}
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(true)
            }
        }

        CommandGroup(replacing: .appInfo) {
            Button("About Peel") {
                openWindow(id: AboutView.windowID)
            }
        }

        CommandGroup(before: .systemServices) {
            Button("Check for Updates\u{2026}", action: updater.checkForUpdates)
                .disabled(!updater.canCheckForUpdates)
            Button("Sponsor Peel\u{2026}") { NSWorkspace.shared.open(Links.sponsor) }
            Divider()
        }

        CommandGroup(replacing: .singleWindowList) {
            Button {
                openWindow(id: PeelApp.mainWindowID)
            } label: {
                Text(verbatim: "Peel")
            }
            .keyboardShortcut("0", modifiers: .command)
        }

        // Replaces the standard Help item, which in an app with no help book only shows an alert that help is
        // not available. Peel's help is its guide.
        CommandGroup(replacing: .help) {
            Button("\("Peel") Help") { NSWorkspace.shared.open(Links.guide) }
                .keyboardShortcut("?", modifiers: .command)
            Divider()
            Button("Peel on GitHub") { NSWorkspace.shared.open(Links.repository) }
            Button("Report an Issue\u{2026}") {
                let report = IssueReport(
                    page: Navigator.shared.openPage, home: home, library: library, tweaks: tweaks
                )
                NSWorkspace.shared.open(Links.report(whatHappened: report.whatHappened))
            }
            Button("Write a Review\u{2026}") { NSWorkspace.shared.open(Links.review) }
        }

        CommandGroup(after: .newItem) {
            Divider()
            Button(String(localized: moveToTrash?.title ?? "Move to Trash")) {
                // A key held down is one press. The page that comes after the move would take the next as its own.
                if NSApp.currentEvent?.isRepeatedKey != true { moveToTrash?.perform() }
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(moveToTrash?.isEnabled != true || textEditing.isEditing || sheetInFront.isShowing)
            let fromHeadings = MenuCommand.shown(
                [forgetReceipt, forgetAllReceipts, upgradeAllPackages, forgetAllCasks, openStorageSettings],
                isOff: textEditing.isEditing || sheetInFront.isShowing
            )
            ForEach(fromHeadings.indices, id: \.self) { index in
                Button(String(localized: fromHeadings[index].title), action: fromHeadings[index].perform)
                    .disabled(!fromHeadings[index].isEnabled)
            }
            Divider()
            Menu("Export List of Apps") {
                ExportListMenuContent(library: library, homebrew: homebrew)
            }
            .disabled(!InventoryExport.canExport(library: library, homebrew: homebrew) || sheetInFront.isShowing)
        }

        // No shortcut of its own: Command-A stays on macOS's Select All, which `SelectAllKey` turns into this one
        // outside a text field while the page offers these commands.
        CommandGroup(after: .pasteboard) {
            Divider()
            Menu("Select") {
                let items = SelectCommands.items(selectRows, isOff: sheetInFront.isShowing)
                ForEach(items.indices, id: \.self) { index in
                    Button(String(localized: items[index].title), action: items[index].perform)
                        .disabled(!items[index].isEnabled)
                }
            }
            .disabled(selectRows == nil || sheetInFront.isShowing)
        }

        CommandGroup(before: .textEditing) {
            Button("Find") { searchField = true }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(searchField == nil || sheetInFront.isShowing)
            Divider()
        }

        // The tools follow the sidebar's order and groups, so ⌘1 to ⌘9 match the first nine tools there.
        CommandGroup(before: .sidebar) {
            let rescan = PageCommands.shared.rescan
            Button(String(localized: rescan?.title ?? "Rescan")) { rescan?.perform() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(rescan?.isEnabled != true || sheetInFront.isShowing)
            let stop = PageCommands.shared.stop
            Button(String(localized: stop?.title ?? "Stop")) { stop?.perform() }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(stop?.isEnabled != true || sheetInFront.isShowing)
            Menu("Sort and Filter") {
                AppListMenuContent(library: library)
            }
            .disabled(selectedTool != .applications || sheetInFront.isShowing)
            Divider()
            let ordered = Tool.Group.allCases.flatMap(\.tools)
            ForEach(Tool.Group.allCases, id: \.self) { group in
                ForEach(group.tools) { tool in
                    let index = ordered.firstIndex(of: tool) ?? ordered.count
                    Button {
                        selectedTool = tool
                    } label: {
                        Text(tool.title)
                    }
                    .keyboardShortcut(
                        index < 9
                            ? KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                            : nil
                    )
                    .disabled(selectedTool == nil || sheetInFront.isShowing)
                }
                Divider()
            }
            Button(isSidebarShown == false ? "Show Sidebar" : "Hide Sidebar") {
                NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: nil, from: nil)
            }
            .keyboardShortcut("s", modifiers: [.control, .command])
            .disabled(isSidebarShown == nil || sheetInFront.isShowing)
        }
    }
}

