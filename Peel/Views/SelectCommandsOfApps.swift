import PeelCore
import SwiftUI

extension View {
    /// `selectCommands` for a page of Applications, whose question the person can turn off in Settings.
    func selectCommandsOfApps(list: SelectableRows<URL>, place: Text, selection: any RowSelection) -> some View {
        modifier(SelectCommandsOfApps(list: list, place: place, selection: selection))
    }
}

/// SwiftUI works out a view that reads a setting again whenever any setting is written, so a page of many rows leaves
/// the question of Select All to these two small views.
private struct SelectCommandsOfApps: ViewModifier {
    @AppStorage(ApplicationsSetting.asksBeforeSelectingAll.key, store: PeelPreferences.store)
    private var asksFirst = ApplicationsSetting.asksBeforeSelectingAll.isOnByDefault
    let list: SelectableRows<URL>
    let place: Text
    let selection: any RowSelection

    func body(content: Content) -> some View {
        content.selectCommands(list: list, place: place, selection: selection, asksFirst: asksFirst)
    }
}

/// The Select menu of a list on a page of Applications.
struct SelectMenuOfApps: View {
    @AppStorage(ApplicationsSetting.asksBeforeSelectingAll.key, store: PeelPreferences.store)
    private var asksFirst = ApplicationsSetting.asksBeforeSelectingAll.isOnByDefault
    let list: SelectableRows<URL>
    let place: Text
    let selection: any RowSelection

    var body: some View {
        SelectMenu(list: list, place: place, selection: selection, offersItsCommands: false, asksFirst: asksFirst)
    }
}
