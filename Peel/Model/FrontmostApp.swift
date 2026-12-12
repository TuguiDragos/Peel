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
    var hasShownSystemSettings: Bool { systemSettingsShows > 0 }
    private(set) var systemSettingsLastShown: Date?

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

    func note(_ identifier: String?, at date: Date = .now) {
        bundleIdentifier = identifier
        if identifier == "com.apple.systempreferences" {
            systemSettingsShows += 1
            systemSettingsLastShown = date
        }
    }
}
