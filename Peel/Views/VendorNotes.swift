import AppKit
import PeelCore
import ServiceManagement
import SwiftUI

/// The note on the page of an app carrying system extensions macOS installed, which Peel leaves to Finder.
struct SystemExtensionNotice: View {
    let app: InstalledApp
    let extensions: CarriedSystemExtensions

    static let title: LocalizedStringResource = "Move It to the Trash in Finder"

    var body: some View {
        Notice(
            title: Text(Self.title),
            detail: detail,
            kind: .note
        ) {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([app.url])
            }
        }
    }

    /// What the note says: how macOS removes the extensions, and, where macOS 27 deletes a network extension in System
    /// Settings (`systemSettingsDeletesThem`), the step for one it keeps. Each sentence is a literal of its own, so the
    /// string catalog finds every one.
    static func said(
        names: String, app: String, isOne: Bool, systemSettingsDeletesThem: Bool
    ) -> [LocalizedStringResource] {
        let removal: LocalizedStringResource = if isOne, names.localizedCaseInsensitiveCompare(app) == .orderedSame {
            "macOS installed the system extension of \(app), and removes it only when the app goes to the Trash in Finder, sometimes at the next restart. Orphaned Files then lists what the app left."
        } else if isOne {
            "macOS installed \(names), which came with \(app), and removes it only when the app goes to the Trash in Finder, sometimes at the next restart. Orphaned Files then lists what the app left."
        } else {
            "macOS installed \(names), which came with \(app), and removes them only when the app goes to the Trash in Finder, sometimes at the next restart. Orphaned Files then lists what the app left."
        }
        guard systemSettingsDeletesThem else { return [removal] }
        let step: LocalizedStringResource = isOne
            ? "If it is still listed afterward, delete it in System Settings > General > Login Items & Extensions > By Category > Network Extensions."
            : "If they are still listed afterward, delete them in System Settings > General > Login Items & Extensions > By Category > Network Extensions."
        return [removal, step]
    }

    private var detail: Text {
        guard extensions.isKnown else {
            return Text("Peel cannot see which system extensions \(app.name) carries, and macOS removes those only when the app goes to the Trash in Finder. Move it there in Finder, and Orphaned Files then lists what it left.")
        }
        let said = Self.said(
            names: extensions.names.formatted(.list(type: .and)), app: app.name, isOne: extensions.names.count == 1,
            systemSettingsDeletesThem: extensions.systemSettingsDeletesThem
        )
        return Text(verbatim: said.map { String(localized: $0) }.joined(separator: "\n\n"))
    }
}

/// The note on the page of an app carrying system extensions macOS runs for an app inside it, which stay installed
/// whoever moves the app, so Peel moves it once they are turned off.
struct SystemExtensionInsideNotice: View {
    let app: InstalledApp
    let extensions: CarriedSystemExtensions

    static func title(of extensions: CarriedSystemExtensions) -> LocalizedStringResource {
        extensions.inAnAppInside.count == 1 ? "Turn Its System Extension Off First" : "Turn Its System Extensions Off First"
    }

    var body: some View {
        Notice(title: Text(Self.title(of: extensions)), detail: detail, kind: .note) {
            Button("Open Login Items & Extensions") { SMAppService.openSystemSettingsLoginItems() }
        }
    }

    private var detail: Text {
        let names = extensions.inAnAppInside.formatted(.list(type: .and))
        return if extensions.inAnAppInside.count > 1 {
            Text("macOS runs \(names) for an app inside \(app.name), and moving the app does not remove them. Turn them off in System Settings > General > Login Items & Extensions, and Peel then moves the app and its files.")
        } else if extensions.keepsTheAppInPlace {
            Text("While \(names) runs, it keeps \(app.name) from being moved, even by Finder. Turn it off in System Settings > General > Login Items & Extensions, and Peel then moves the app and its files.")
        } else {
            Text("macOS runs \(names) for an app inside \(app.name), and moving the app does not remove it. Turn it off in System Settings > General > Login Items & Extensions, and Peel then moves the app and its files.")
        }
    }
}
