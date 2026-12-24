import AppKit
import Observation

/// Tracks the bundle identifier of the app in front, from the workspace's notifications. Read from the
/// workspace on demand, it would give Observation nothing to track, and a page would not notice macOS
/// bringing its own dialog to the front.
@Observable
final class FrontmostApp {
    static let shared = FrontmostApp()

    private(set) var bundleIdentifier: String?
    /// How many times System Settings has come to the front since Peel started, however the person got there.
    private(set) var systemSettingsShows = 0
    private(set) var systemSettingsLastShown: Date?
    /// Whether System Settings has come to the front since Peel started for anything but what Peel opened it for, so the
    /// person may have turned on Full Disk Access there.
    private(set) var mayHaveTurnedOnFullDiskAccess = false
    /// What Peel just opened System Settings for, until the next app comes to the front.
    private var opened: SystemSettings?

    init(observing: Bool = true, frontmost: String? = NSWorkspace.shared.frontmostApplication?.bundleIdentifier) {
        // The app in front as Peel starts has not come to the front since.
        bundleIdentifier = frontmost
        guard observing else { return }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let identifier = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier
            MainActor.assumeIsolated { self?.note(identifier) }
        }
    }

    func peelOpens(_ place: SystemSettings) {
        opened = place
    }

    func note(_ identifier: String?, at date: Date = .now) {
        bundleIdentifier = identifier
        defer { opened = nil }
        guard identifier == "com.apple.systempreferences" else { return }
        systemSettingsShows += 1
        systemSettingsLastShown = date
        if opened == nil || opened == .fullDiskAccess { mayHaveTurnedOnFullDiskAccess = true }
    }
}
