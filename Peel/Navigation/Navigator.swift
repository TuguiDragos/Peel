import AppKit
import Observation
import PeelLink
import SwiftUI

/// Requests to show a tool, or an app, that come from outside the sidebar: Shortcuts and Spotlight, the
/// menu bar panel, or a button on another page. `ContentView` carries out each one and clears it. A request only
/// opens a page, where the user can look and decide; it never removes anything.
@Observable
final class Navigator {
    @MainActor static let shared = Navigator()

    var requestedTool: Tool?
    /// An app to open in Applications, as a Shortcut found it on disk, so an app of the same name is never the one
    /// opened, and one installed a moment ago opens before the list has it.
    var requestedApp: URL?
    /// Apps a `peel://open` link or Peel's Dock icon named, opened together in Applications once Peel could read them,
    /// as several apps dropped on the list are.
    private(set) var openedApps: [URL] = []
    /// The app `onOpenURL` was handed, until the app delegate has the rest of the URLs Peel was given with it.
    private var arrivingApps: [URL] = []
    private var asksForNoChosenApp = false

    /// Keeps the app each URL names, an app's bundle or a `peel://open` link, and passes over anything else, until
    /// `endOpening` has the rest.
    func open(_ urls: [URL]) {
        arrivingApps += urls.compactMap(OpenRequest.applicationURL(from:))
    }

    /// Opens what `open` kept together with the apps `urls` name: SwiftUI hands the app delegate the URLs after the
    /// first one, in the same call while the window is open, and a moment later while the window comes forward.
    func endOpening(_ urls: [URL]) {
        openedApps += arrivingApps + urls.compactMap(OpenRequest.applicationURL(from:))
        arrivingApps = []
    }

    func takeOpenedApps() -> [URL] {
        defer { openedApps = [] }
        return openedApps
    }

    /// Asks for the Applications list with no app chosen, as several waiting updates do, since the list leads with
    /// them. It takes the place of a request for one app, and waits as every request does.
    func requestNoChosenApp() {
        requestedApp = nil
        asksForNoChosenApp = true
    }

    func takeNoChosenApp() -> Bool {
        defer { asksForNoChosenApp = false }
        return asksForNoChosenApp
    }

    /// What every request from outside Peel waits for: a removal on its way, which the page it would replace gives up
    /// as it goes.
    private var holds: Set<UUID> = []

    var holdsRequests: Bool { !holds.isEmpty }

    /// Has every request wait until what this returns is called. A second call does nothing.
    func holdRequests() -> () -> Void {
        let hold = UUID()
        holds.insert(hold)
        return { if self.holds.contains(hold) { self.holds.remove(hold) } }
    }

    func holdingRequests<Answer>(_ work: () async -> Answer) async -> Answer {
        let letGo = holdRequests()
        defer { letGo() }
        return await work()
    }

    /// Whether a request from outside Peel may change the page now. Under a sheet or a question the menus can't either.
    func mayApplyRequests(windowHasASheet: Bool) -> Bool {
        !windowHasASheet && !holdsRequests
    }

    /// The main window and the page it shows, as `ContentView` gives them, for what asks while another window is in
    /// front, where the focused values of the menus say nothing.
    @ObservationIgnored weak var mainWindow: NSWindow?
    @ObservationIgnored var mainPage = SidebarDestination.tool(.home)

    /// The page open in the main window, nil while that window is closed.
    var openPage: SidebarDestination? { mainWindow?.countsAsOpen == true ? mainPage : nil }

    /// The app's own action for opening a window, given at launch, which works whatever window is open or closed.
    @ObservationIgnored var openWindow: OpenWindowAction?

    private init() {}

    /// Shows `tool` in the main window and brings Peel forward. Bringing Peel forward alone does not open the
    /// window while another of its windows is open, such as Settings.
    func show(_ tool: Tool) {
        requestedTool = tool
        openWindow?(id: PeelApp.mainWindowID)
        NSApp.activate()
    }
}
