import AppKit
import Observation
import PeelCore

/// The processes a removal, or a Homebrew command that replaces or deletes an app, waits for, since nothing leaves
/// from under a running app. It asks them to quit, follows them until none runs, and then goes on. One still open
/// after a while may be waiting for the person, to save their work for example, so forcing it is offered, never done
/// unasked.
@Observable
final class QuitBeforeRemoving {
    /// The processes the alerts name.
    private(set) var running: [NSRunningApplication] = []
    /// The ones among them the kernel has seen end.
    private var ended: Set<pid_t> = []
    /// What the alerts call each of them, worked out once, since naming an app reads its bundle.
    @ObservationIgnored private var nameOfProcess: [pid_t: String] = [:]
    /// Whether the alert that asks to quit them is up.
    var isAsking = false
    /// Whether the alert that offers to force what did not quit is up.
    var isOfferingToForce = false
    /// True from the moment they are asked to quit until none runs or the person gives up.
    private(set) var isWaiting = false {
        didSet {
            guard isWaiting != oldValue else { return }
            letRequestsGo?()
            letRequestsGo = isWaiting ? Navigator.shared.holdRequests() : nil
        }
    }
    @ObservationIgnored private var letRequestsGo: (() -> Void)?
    /// Whoever waits in `haveQuit`.
    @ObservationIgnored private var asker: CheckedContinuation<Bool, Never>?
    /// The window in front when the person asked, where the page goes on to ask its question.
    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var following: Task<Void, Never>?
    /// Whether apps were asked to quit without the alert since the press.
    @ObservationIgnored private var hasQuitUnasked = false

    /// How long a quitting app is given before forcing it is offered. An app takes a moment to quit, and one still
    /// open after this is most likely waiting for the person.
    private static let patience: Duration = .seconds(10)

    /// The names of what still runs, for the alerts.
    var names: String {
        Self.named(openNames)
    }

    /// Whether the alerts name more than one app, which is what the button that quits them goes by: "Quit %@" is
    /// written for one in the languages that say "the app".
    var namesSeveral: Bool {
        Set(openNames).count > 1
    }

    private var openNames: [String] {
        let open = running.filter { !ended.contains($0.processIdentifier) }
        let places = open.compactMap(\.bundleURL)
        return open
            .filter { app in app.bundleURL.map { !RunningCopies.quitsWithAnother($0, among: places) } ?? true }
            .map { nameOfProcess[$0.processIdentifier] ?? Self.name(of: $0) }
    }

    /// The name Finder and the Dock show for a running app, as Peel names every app.
    static func name(bundleURL: URL?, localizedName: String?, bundleIdentifier: String?) -> String {
        AppInspector.name(ofRunningAppAt: bundleURL, calledByItself: localizedName) ?? bundleIdentifier ?? ""
    }

    private static func name(of app: NSRunningApplication) -> String {
        name(bundleURL: app.bundleURL, localizedName: app.localizedName, bundleIdentifier: app.bundleIdentifier)
    }

    /// Each name once, and the first few of many, as an alert lists them.
    static func named(_ names: [String]) -> String {
        var seen: Set<String> = []
        return RemovalFailureAlert.listed(names.filter { seen.insert($0).inserted })
    }

    /// Answers whether none of `processes` runs, once the person has had them quit or has given up. Without `asking`
    /// they quit right away, once: an app found open `again` after that may be one that always opens itself.
    func haveQuit(_ processes: [NSRunningApplication], asking: Bool = true, again: Bool = false) async -> Bool {
        if !again { hasQuitUnasked = false }
        let open = processes.filter { !$0.isTerminated }
        guard !open.isEmpty else { return true }
        answer(false)
        running = open
        nameOfProcess = Dictionary(open.map { ($0.processIdentifier, Self.name(of: $0)) }) { first, _ in first }
        ended = []
        window = NSApp.keyWindow
        return await withCheckedContinuation { asker in
            self.asker = asker
            if asking || hasQuitUnasked {
                isAsking = true
            } else {
                hasQuitUnasked = true
                quit()
            }
        }
    }

    private func answer(_ haveQuit: Bool) {
        let asker = asker
        self.asker = nil
        asker?.resume(returning: haveQuit)
    }

    /// Asks each process to quit, as Quit in its menu would, and answers once none runs.
    func quit() {
        follow { _ = $0.terminate() }
    }

    /// Ends what did not quit, as Force Quit does: whatever it had not saved is lost.
    func forceQuit() {
        follow { _ = $0.forceTerminate() }
    }

    func giveUp() {
        following?.cancel()
        following = nil
        isWaiting = false
        isOfferingToForce = false
        answer(false)
    }

    /// Does `act` to each process still running and answers once the kernel has seen every one end, watching from
    /// before `act` so that no end is missed.
    private func follow(doing act: (NSRunningApplication) -> Void) {
        following?.cancel()
        isWaiting = true
        let processes = running.filter { !ended.contains($0.processIdentifier) }
        let ends = ProcessEnds.of(processes.map(\.processIdentifier))
        processes.forEach(act)
        following = Task {
            let offer = Task {
                try? await Task.sleep(for: Self.patience)
                guard !Task.isCancelled else { return }
                isOfferingToForce = true
            }
            for await identifier in ends {
                ended.insert(identifier)
            }
            offer.cancel()
            guard !Task.isCancelled else { return }
            isWaiting = false
            isOfferingToForce = false
            await Self.untilNoSheet(on: window)
            answer(true)
        }
    }

    /// Returns once the sheet on `window`, where the page asks next, has ended, such as the offer that has just closed.
    /// A window shows one sheet at a time, and one presented while another is still closing can fail to show; a sheet
    /// on another window, as in Settings, holds nothing. With no window known, every window's.
    private static func untilNoSheet(on window: NSWindow?) async {
        let ends = NotificationCenter.default.notifications(named: NSWindow.didEndSheetNotification)
        let windows = waitingFor(window, among: NSApp.windows) { $0.attachedSheet != nil }
        guard !windows.isEmpty else { return }
        for await _ in ends where windows.allSatisfy({ $0.attachedSheet == nil }) {
            return
        }
    }

    /// Which of `windows` the question waits for: `window` alone, or every one when it is not known, each only while
    /// it has a sheet.
    static func waitingFor<Window: AnyObject>(
        _ window: Window?, among windows: [Window], hasSheet: (Window) -> Bool
    ) -> [Window] {
        (window.map { [$0] } ?? windows).filter(hasSheet)
    }
}
