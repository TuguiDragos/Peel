import Foundation
import PeelCore
import Sparkle

/// Peel's own updates, through Sparkle: it reads the signed feed, shows the new version to the person, and installs it
/// only when they choose, once the update's signature checks out. What Sparkle may do is set in the Info.plist.
///
/// A new version found while the person works is told gently, by the face, the sidebar, About and the menu bar
/// panel, and Sparkle's window opens when they ask for it; Sparkle shows it at once only when it would have their
/// full attention anyway.
@Observable
final class PeelUpdater: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    /// The version Sparkle last found newer than this copy, nil until it finds one and once it finds none.
    private(set) var newerVersion: String?
    private(set) var canCheckForUpdates = false
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var canCheck: NSKeyValueObservation?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = PeelPreferences.store) {
        self.defaults = defaults
    }

    /// The feed as the Info.plist names it. Sparkle reads its settings from Peel's preferences first, which any
    /// program of the account can write, so the feed is handed to it and it takes no other.
    nonisolated static let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
    /// Whether Sparkle checks on its own, and how often: Peel never writes them, so a value in its preferences is
    /// somebody else's.
    static let settingsLeftToTheInfoPlist = ["SUEnableAutomaticChecks", "SUScheduledCheckInterval"]

    static func forgetSettingsLeftToTheInfoPlist(in defaults: UserDefaults) {
        for key in settingsLeftToTheInfoPlist where defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
        }
    }

    #if DEBUG
    /// The updater as it stands once Sparkle has found `version`, for `HomeSnapshot`.
    convenience init(found version: String) {
        self.init()
        newerVersion = version
        canCheckForUpdates = true
    }
    #endif

    func start() {
        guard controller == nil else { return }
        Self.forgetSettingsLeftToTheInfoPlist(in: .standard)
        let controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: self, userDriverDelegate: self
        )
        self.controller = controller
        Self.configure(controller.updater)
        let options: NSKeyValueObservingOptions = [.initial, .new]
        canCheck = controller.updater.observe(\.canCheckForUpdates, options: options) { [weak self] updater, _ in
            MainActor.assumeIsolated { self?.canCheckForUpdates = updater.canCheckForUpdates }
        }
        controller.startUpdater()
    }

    /// The store the requests of Sparkle keep their cookies in. The host the tests run in carries Peel's identifier, so
    /// its shared store is the one of the Peel on the Mac: it keeps them in memory instead.
    static let cookies: HTTPCookieStorage = {
        #if DEBUG
        if PeelApp.isHostingTests { return TestHost.cookies }
        #endif
        return .shared
    }()

    /// What Peel's own checks tell a server, set before Sparkle starts.
    static func configure(_ updater: SPUUpdater) {
        // Sparkle asks through a session that keeps cookies, and GitHub sets one that would come back with every later
        // check, linking them all to this Mac. Peel takes no cookies and forgets any it was given.
        cookies.cookieAcceptPolicy = .never
        cookies.removeCookies(since: .distantPast)
        // Peel's own update checks tell a server no more than this either.
        updater.userAgentString = "Peel"
        updater.httpHeaders = ["Accept-Language": "*"]
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        let checksForAppUpdates = defaults.isOn(SettingsKey.checksForAppUpdates, whenNeverSet: true)
        guard OwnUpdateCheck.mayAsk(askedByThePerson: updateCheck == .updates, checksForAppUpdates: checksForAppUpdates)
        else { throw UpdateChecksAreOff() }
    }

    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        Self.feed
    }

    /// Nothing about this Mac goes with a check, whatever `SUSendProfileInfo` holds in the preferences.
    nonisolated func allowedSystemProfileKeys(for updater: SPUUpdater) -> [String]? {
        []
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        newerVersion = item.displayVersionString
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        newerVersion = nil
    }

    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    /// Where Sparkle hands Peel an update it leaves to Peel to tell, which Sparkle requires once Peel takes any.
    /// `newerVersion`, set when Sparkle found it, already shows it wherever Peel tells of a new version.
    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {}
}

/// Why Sparkle skips a check it starts on its own, in its log. It shows nothing and schedules the next check.
private struct UpdateChecksAreOff: LocalizedError {
    var errorDescription: String? { "Check for app updates is off." }
}
