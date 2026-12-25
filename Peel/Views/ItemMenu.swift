import AppKit
import PeelCore
import SwiftUI

/// The Control-click menu of a row for one file, folder, or app Peel can move, the same on every page.
///
/// Excluding adds the item to the list Settings keeps, and every tool stops offering it; an excluded item's menu
/// takes it off again. An app is added by its identifier, as Settings does, so it stays excluded wherever it moves.
/// Excluding is off while the list can't be read, since adding to it then would start it over and drop what
/// it held, and for anything Settings refuses as too broad. The menu goes by the name of the item, since it is drawn on
/// the main thread, and where a link leads is asked once a command is chosen.
struct ItemMenu: View {
    @Environment(\.openSettings) private var openSettings
    let url: URL
    /// The identifier of the app itself, when the row is one.
    var appIdentifier: String?
    var isExcluded = false
    /// Opens the row's note, which a keyboard or VoiceOver reaches here, since its button in the row takes no
    /// keyboard focus.
    var showNote: (() -> Void)?

    var body: some View {
        if let showNote {
            Button("Show Note", systemImage: "info.circle", action: showNote)
            Divider()
        }
        Button("Show in Finder", systemImage: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        Button("Copy Path", systemImage: "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.fullPath, forType: .string)
        }
        Divider()
        if isExcluded {
            wayBack
        } else {
            exclude
        }
    }

    /// Takes off the list exactly what excludes the item. An excluded folder or app around it holds other things too,
    /// so that one is named and left to Settings.
    @ViewBuilder private var wayBack: some View {
        let reasons = ExclusionsStore.shared.exclusions.reasons(excludingByName: url, app: appIdentifier)
        if let around = reasons.folders.first?.lastPathComponent ?? reasons.apps.first {
            Text("Excluded with “\(around)”")
            Button("Open Exclusions in Settings…", systemImage: "gearshape") {
                SettingsPane.exclusions.open(with: openSettings)
            }
        } else {
            Button("Include in Peel", systemImage: "hand.raised.slash") {
                Task {
                    guard await !ExclusionsStore.shared.include(url, app: appIdentifier) else { return }
                    SettingsPane.exclusions.open(with: openSettings)
                }
            }
            .disabled(ExclusionsStore.shared.exclusions.isUnreadable)
        }
    }

    private var exclude: some View {
        Button("Exclude from Peel", systemImage: "hand.raised") {
            Task {
                if let appIdentifier {
                    await ExclusionsStore.shared.add(bundleIdentifier: appIdentifier)
                } else if await !ExclusionsStore.shared.add(paths: [url]).isEmpty {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "That folder can’t be excluded.")
                    alert.informativeText = String(localized: "That would hide too much from Peel. Choose the folders inside it that matter to you.\n\n\(url.abbreviatedPath)")
                    alert.runModal()
                }
            }
        }
        .disabled(
            ExclusionsStore.shared.exclusions.isUnreadable
                || appIdentifier == nil && Exclusions.isTooBroad(byName: url)
        )
    }
}
