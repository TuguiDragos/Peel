import PeelCore
import SwiftUI

/// A page's Select commands, offered in the Edit menu as well as in its lists' Select menus, so the keyboard reaches
/// them too: the one that selects a part of the rows, where the page has one (Select Recommended, or in History
/// Select What Left the Trash), then Select All and Deselect All.
struct SelectCommands {
    let part: MenuCommand?
    let all: MenuCommand
    let none: MenuCommand

    /// The items of Edit > Select. Select All and Deselect All are always there, and every item is off while the page
    /// offers no commands or `isOff`: macOS 27 draws a menu of the menu bar as SwiftUI lists it, whatever it says of
    /// the menu itself.
    static func items(_ commands: SelectCommands?, isOff: Bool) -> [MenuCommand] {
        guard let commands else {
            return [MenuCommand(title: "Select All", isEnabled: false) {}, MenuCommand(title: "Deselect All", isEnabled: false) {}]
        }
        return MenuCommand.shown([commands.part, commands.all, commands.none], isOff: isOff)
    }
}

extension SelectCommands {
    /// The commands for the rows of `list`. Select All calls `ask` first with how many rows Peel does not recommend it
    /// would add, unless `asksFirst` is false.
    init(for list: SelectableRows<URL>, in selection: any RowSelection, asksFirst: Bool, ask: @escaping (Int) -> Void) {
        let selected = selection.selectedURLs
        // Where Peel recommends every row a click can select, Select Recommended would only repeat Select All.
        part = list.recommended.count < list.selectable.count ? MenuCommand(
            title: "Select Recommended",
            isEnabled: !list.recommended.isEmpty && !list.isRecommendedSelected(in: selected)
        ) { selection.select(list.selectingRecommended(in: selection.selectedURLs)) } : nil
        let added = { asksFirst ? list.notRecommendedAdded(by: selection.selectedURLs).count : 0 }
        all = MenuCommand(
            title: added() > 0 ? "Select All…" : "Select All", isEnabled: !list.isAllSelected(in: selected)
        ) {
            let added = added()
            if added > 0 { ask(added) } else { selection.select(list.selectingAll(in: selection.selectedURLs)) }
        }
        none = MenuCommand(title: "Deselect All", isEnabled: !list.isNoneSelected(in: selected)) {
            selection.select(list.deselectingAll(in: selection.selectedURLs))
        }
    }
}

extension View {
    /// Offers the Select commands for every row of the page's lists, `list`, in the Edit menu, with the question
    /// Select All asks first unless `asksFirst` is false. `place` names the page in that question.
    func selectCommands(
        list: SelectableRows<URL>, place: Text, selection: any RowSelection, removesDownloads: Bool = false,
        asksFirst: Bool = true
    ) -> some View {
        modifier(SelectCommandsHost(
            list: list, place: place, selection: selection, removesDownloads: removesDownloads, asksFirst: asksFirst
        ))
    }
}

private struct SelectCommandsHost: ViewModifier {
    let list: SelectableRows<URL>
    let place: Text
    let selection: any RowSelection
    let removesDownloads: Bool
    let asksFirst: Bool
    @State private var notRecommended: Int?
    @Environment(\.pageStanding) private var standing

    func body(content: Content) -> some View {
        content
            .focusedSceneValue(\.selectRows, list.selectable.isEmpty ? nil : commands.from(standing))
            .selectAllQuestion(
                Text("Select everything in “\(place)”?"), notRecommended: $notRecommended, list: list,
                selection: selection, removesDownloads: removesDownloads
            )
    }

    private var commands: SelectCommands {
        SelectCommands(for: list, in: selection, asksFirst: asksFirst) { notRecommended = $0 }
    }
}
