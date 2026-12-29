import PeelCore
import SwiftUI

/// The app the page is about, and what can be done to it short of removing it.
///
/// The actions sit under the name, where they read as belonging to the app. Each is a single control, so a
/// section for each would make a column of headings with one row under each.
struct AppHeader<Actions: View>: View {
    let app: InstalledApp
    let updateStatus: UpdateStatus?
    let isCheckingForUpdates: Bool
    /// Whether the head says anything about updates, the App Store badge included (`AppLibrary.showsUpdates`).
    var showsUpdates = true
    /// True when `AppLibrary.hasUpdate` is, since the page then shows the update in a panel of its own.
    var hasWaitingUpdate = false
    var lastCheck: Date?
    var updateFailure: UpdateFailure?
    let cannotCheck: CannotCheck
    /// The word that runs the person's Homebrew in Terminal (`Homebrew.wordForTerminal`).
    let brew: String
    var total: SizeTotal?
    /// True until the scan says the total, whose room the head keeps meanwhile.
    var awaitsTotal = false
    var isTotalWhole = true
    /// True when the app frees much less than its size, because most of it is shared with another copy.
    var sharesStorage = false
    /// True when that copy is the one a browser built on Chromium keeps of itself in `X/`, listed with its files.
    var keepsARunningCopy = false
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            AppIcon(url: app.url)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.name)
                        .pageTitle()
                        .helpWhereCut(Text(verbatim: app.name))
                    identity
                }
                actions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // What the scan found: it comes in with what the page lists.
            if awaitsTotal || total?.isNothing == false {
                ScanResults {
                    if let total, !total.isNothing {
                        TotalLabel(total: total, caption: Text("to remove"))
                            .accessibilityLabel(Text("\(total.text) can be moved to the Trash"))
                    }
                }
                .inTheRoomOfATotal(isComplete: isTotalWhole, Text("to remove"))
            }
        }
    }

    /// The line under the name: the bundle identifier and the installed version, then badges for anything unusual
    /// about the app and for the update status. It wraps when it doesn't fit.
    private var identity: some View {
        // Each line has the room of a badge, so one that comes later moves nothing under it.
        FlowLayout(spacing: 6, leastLineHeight: MinimumTarget.side) {
            HStack(spacing: 5) {
                if let identifier = app.bundleIdentifier {
                    Text(identifier)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                if let version = app.versionItRuns {
                    if app.bundleIdentifier != nil {
                        Text(verbatim: "·")
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: version)
                }
            }
            .font(.subheadline.monospaced())
            .foregroundStyle(.secondary)
            .middleOfCapitals(in: .subheadline.monospaced())

            Group {
                if app.isFromAppStore, showsUpdates {
                    Badge(title: Text("App Store"), systemImage: "bag")
                }
                if let loader = app.loader, let running = app.runningVersion, let installed = app.version {
                    NoteBadge(
                        title: Text("Updated itself"), systemImage: "arrow.down.circle",
                        name: String(localized: "Updated itself"),
                        detail: Text(loader.note(running: running, installed: installed))
                    )
                }
                if app.isIntelOnly {
                    NoteBadge(
                        title: Text("Intel only"), systemImage: "cpu",
                        name: String(localized: "Intel only"),
                        detail: Text("Built for Intel processors only. On Apple silicon it needs Rosetta.")
                    )
                }
                if sharesStorage {
                    NoteBadge(
                        title: Text("Shares storage"), systemImage: "link",
                        name: String(localized: "Shares storage"),
                        detail: keepsARunningCopy
                            ? Text("Most of its files share their space on disk with the copy the app keeps of itself while it runs, listed below as Copy of the App. That space is free once both have gone, so the total counts it and the rows do not.")
                            : Text("Most of this app’s files share their space on disk with another copy of it, such as one in the Trash, so moving it frees much less than its size.")
                    )
                }
                if app.isSystemProtected {
                    NoteBadge(
                        title: Text("Protected by macOS"), systemImage: "lock",
                        name: String(localized: "Protected by macOS"),
                        detail: Text("macOS keeps this app, so it stays where it is.")
                    )
                }
                if !hasWaitingUpdate {
                    UpdateStatusBadge(
                        app: app,
                        status: updateStatus,
                        isChecking: isCheckingForUpdates,
                        lastCheck: lastCheck,
                        failure: updateFailure,
                        cannotCheck: cannotCheck,
                        brew: brew
                    )
                }
            }
        }
        .motion(.step, .movement, value: hasWaitingUpdate)
    }
}

extension AppLoader {
    func note(running: String, installed: String) -> LocalizedStringResource {
        switch self {
        case .obsidian: "It runs version \(running), which it downloaded itself. The copy you installed is version \(installed), and the app says when it needs a newer one."
        case .discord: "It runs version \(running), which it downloaded itself. The copy you installed, version \(installed), only opens that one."
        }
    }
}
