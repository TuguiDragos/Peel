import PeelCore
import SwiftUI

struct ContentView: View {
    @Environment(AppLibrary.self) private var library
    @Environment(HomebrewLibrary.self) private var homebrew
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(HelperModel.self) private var helper
    @State private var tool: Tool = .home
    /// Nil while a tool is showing. Settings and About take the whole pane instead of the split, so they are
    /// held apart from the tool rather than folded into it, and `tool` keeps the place to come back to.
    @State private var page: SidebarDestination?
    /// What the columns draw, a moment behind `tool` and `page`, so the sidebar answers a click at once and the
    /// page is built after: building a page can hold the main thread for a noticeable time.
    @State private var drawn = Destination(tool: .home, page: nil)
    @State private var columns: NavigationSplitViewVisibility = .all
    /// 220, or what the sidebar's widest label needs in the running language (`ToolSidebar`).
    @State private var sidebarWidth = ToolSidebar.minimumWidth
    /// Too narrow for the sidebar beside what the page needs (`besideSidebar`).
    @State private var isNarrow = false
    /// The sidebar was hidden for the width, not by the user, so it comes back when there is room again.
    @State private var hidSidebarForWidth = false
    /// Held where writing it redraws nothing, since it changes at every step of a resize.
    @State private var windowWidth = WindowWidth()
    @State private var listColumn = ListColumn()
    @State private var hostWindow = HostWindow()
    /// Known before a page is built, so Home places its halves under it from its first frame.
    @State private var titleBar = TitleBar()
    /// The content's share of `WindowFloor` on the window's screen, once the window is known (`fitFloor`). On macOS
    /// 27 the window's content view holds the floor instead (`FloorConstraints`).
    @State private var floor: CGSize?
    @State private var floorConstraints = FloorConstraints()
    @State private var searchText = ""
    private var navigator: Navigator { .shared }

    /// Every way of asking for a tool goes through here: setting `tool` alone would leave Settings or About on
    /// screen and change the tool out of sight behind them.
    private func show(_ tool: Tool) {
        self.tool = tool
        page = nil
    }

    /// What the View menu writes to, which is a request like any other.
    private var shownTool: Binding<Tool> {
        Binding(get: { tool }, set: show)
    }

    private var sidebar: some View {
        ToolSidebar(tool: $tool, page: $page, width: $sidebarWidth)
            .fixedSplitViewColumn(width: sidebarWidth)
    }

    /// Home, Tweaks, Terminal, iCloud Drive, Settings, and About are each one page rather than a list beside a
    /// detail, so they are shown in a split view with no content column: `NavigationSplitViewVisibility` cannot hide
    /// one of three. iCloud Drive's list is all it has, and its rows are the widest in the app.
    private var isWholePage: Bool {
        drawn.page != nil || [Tool.home, .tweaks, .terminal, .cloud].contains(drawn.tool)
    }

    @ViewBuilder
    private var wholePage: some View {
        switch drawn.page {
        case .settings:
            SettingsTabs()
                .navigationTitle(Text("Settings"))
        case .about:
            // No title over it: the page says what it is, in larger type than a title bar could.
            AboutContent()
                .frame(width: AboutContent.width)
                .centeredOnColumn()
                .toolbar(removing: .title)
        case .tool, nil:
            if drawn.tool == .tweaks {
                TweakPage()
            } else if drawn.tool == .terminal {
                TerminalPage()
            } else if drawn.tool == .cloud {
                CloudView()
            } else {
                HomeView()
            }
        }
    }

    var body: some View {
        Group {
            if isWholePage {
                NavigationSplitView(columnVisibility: $columns) {
                    sidebar
                } detail: {
                    wholePage
                }
            } else {
                tools
            }
        }
        // The floor is `WindowFloor`, as far as the window's screen has room for it. On a screen too narrow for the
        // sidebar beside what the page needs, the sidebar steps aside (`fitSidebar`), and Home puts its halves one
        // above the other. Growing is unrestricted.
        .floorFrame(floor)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            windowWidth.value = width
            fitWidth()
            fitFloor()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeScreenNotification)) { notice in
            if notice.object as? NSWindow === hostWindow.value { fitScreen() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
        ) { _ in
            fitScreen()
        }
        .onChange(of: sidebarWidth) { fitWidth() }
        .onChange(of: drawn) { fitWidth(pageChanged: true) }
        // The columns change with the sidebar button as well as with the width.
        .onChange(of: columns) { old, shown in
            if shown == .all, isNarrow { makeRoomForSidebar() }
            fitList(sliding: (old == .all) != (shown == .all))
        }
        .background(HostWindowReader(host: hostWindow, found: windowFound))
        .environment(listColumn)
        .environment(\.titleBarHeight, titleBar.height)
        // A later turn of the run loop, after the sidebar's highlight has been committed. A choice made before
        // this one ends replaces it, so arrowing down the sidebar builds only the page it stops on.
        .task(id: Destination(tool: tool, page: page)) {
            try? await Task.sleep(for: .milliseconds(10))
            guard !Task.isCancelled else { return }
            drawn = Destination(tool: tool, page: page)
        }
        .quietTitlebarSeparators()
        .clearTitleBar()
        .measuresFrames()
        .focusedSceneValue(\.selectedTool, shownTool)
        .onChange(of: Destination(tool: tool, page: page), initial: true) { _, shown in
            navigator.mainPage = shown.page ?? .tool(shown.tool)
        }
        .focusedSceneValue(\.isSidebarShown, columns == .all)
        .quitBeforeHomebrew(homebrew.quittingToUpgrade, upgrading: true)
        .quitBeforeHomebrew(homebrew.quittingToUninstall, upgrading: false)
        // SwiftUI hands this view the first URL Peel is given at once and `PeelAppDelegate` the rest after it, so apps
        // dropped together on the Dock icon open together once the delegate has them. Only a bundle that is an app
        // changes the page, since any app or web page can send the link.
        .onOpenURL { url in
            navigator.open([url])
        }
        .onChange(of: navigator.openedApps) { _, opened in
            if !opened.isEmpty { applyPendingRequest() }
        }
        // A request that waited under a sheet, or for an app to quit, is applied once that is over.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) { notice in
            guard notice.object as? NSWindow === hostWindow.value else { return }
            Task { applyPendingRequest() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notice in
            guard notice.object as? NSWindow === hostWindow.value else { return }
            applyPendingRequest()
        }
        .onChange(of: navigator.waitingForAQuit.isEmpty) { _, isEmpty in
            if isEmpty { applyPendingRequest() }
        }
        // A request made while the window was closed (from a Shortcut, the Finder extension, or the menu bar
        // panel) is already set when this view appears, and `onChange` only fires on a change, so anything
        // waiting is applied here too. Keyed to `hasLoaded`, so an app named by a Shortcut is looked up once
        // the list has loaded, not in an empty list.
        .task(id: library.hasLoaded) {
            applyPendingRequest()
        }
        .alert(
            Text("Peel couldn’t open this app"),
            isPresented: Binding(get: { library.couldNotShow != nil }, set: { if !$0 { library.couldNotShow = nil } }),
            presenting: library.couldNotShow
        ) { shown in
            if shown.reason != .gone {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([shown.url]) }
            }
            Button("OK") {}
                .keyboardShortcut(.defaultAction)
        } message: { shown in
            Text(shown.explanation)
        }
        // The window's Undo, so Command-Z after a removal means what it means everywhere else on a Mac.
        .focusedSceneValue(\.removalHistory, history)
        .onAppear { history.canUseHelper = helper.canAct }
        .onChange(of: helper.canAct) { _, canAct in
            history.canUseHelper = canAct
        }
        .onChange(of: navigator.requestedTool) {
            applyPendingRequest()
        }
        .onChange(of: navigator.requestedApp) {
            applyPendingRequest()
        }
    }

    /// The width a page needs beside the sidebar. A tool needs its list, the divider, the 480 of the page, and the 8
    /// points the sidebar floats in on macOS 26. A page of tabs can need more than the narrowest window has.
    private var besideSidebar: CGFloat {
        if !isWholePage { return ListColumn.width + ListColumn.besideList + 8 }
        return switch (drawn.page, drawn.tool) {
        case (.settings, _): SettingsTabs.tabBarWidth
        case (nil, .tweaks): TweakPage.tabBarWidth
        case (nil, .terminal): TerminalPage.tabBarWidth
        default: 0
        }
    }

    private func windowFound() {
        navigator.mainWindow = hostWindow.value
        fitFloor()
        if let window = hostWindow.value { titleBar.follow(window) }
    }

    /// `WindowFloor` is the window's whole frame, while a minimum height set here sizes the content under the
    /// title bar, so the title bar's height comes off it. On macOS 27 the window's content view, which spans the
    /// whole frame, takes it as it is.
    private func fitFloor() {
        guard let window = hostWindow.value, let screen = window.screen else { return }
        let frame = WindowFloor.size(within: screen.visibleFrame.size)
        if #available(macOS 27, *) {
            floorConstraints.hold(frame, in: window)
            return
        }
        let titleBar = window.frame.height - window.contentLayoutRect.height
        let fitting = CGSize(width: frame.width, height: frame.height - titleBar)
        if fitting != floor { floor = fitting }
    }

    /// Follows a screen that changed under the window: the floor first, then the window itself, brought inside the
    /// screen when it no longer fits there, since macOS keeps only its height on the screen. The floor reaches the
    /// window only once SwiftUI lays it out again on macOS 26, so the window waits for the next turn of the main loop.
    private func fitScreen() {
        fitFloor()
        DispatchQueue.main.async {
            guard let window = hostWindow.value, let visible = window.screen?.visibleFrame,
                  let fitted = WindowFit.fitted(window.frame, within: visible) else { return }
            window.setFrame(fitted, display: true)
        }
    }

    private func fitWidth(pageChanged: Bool = false) {
        let narrow = windowWidth.value < sidebarWidth + besideSidebar
        guard pageChanged || narrow != isNarrow else { return }
        if narrow != isNarrow { isNarrow = narrow }
        fitSidebar()
    }

    /// `doubleColumn` hides the sidebar of a tool's three columns, and is the same as `all` for a whole page's
    /// two, so a sidebar hidden for one kind of page is hidden again the other way when the page changes.
    private func fitSidebar() {
        let hidden: NavigationSplitViewVisibility = isWholePage ? .detailOnly : .doubleColumn
        if isNarrow, columns == .all || (hidSidebarForWidth && columns != hidden) {
            columns = hidden
            hidSidebarForWidth = true
        } else if !isNarrow, hidSidebarForWidth {
            // Inside an animation, even one of no length, SwiftUI brings the column back through AppKit's animated
            // collapse, which takes the room from the page. Without one it calls `NSSplitViewItem.setCollapsed:`,
            // and the window grows by the sidebar's width whenever the page would otherwise get too narrow.
            withAnimation(.linear(duration: 0)) { columns = .all }
            hidSidebarForWidth = false
        } else if columns != .all, columns != hidden {
            columns = hidden
        }
        fitList()
    }

    /// Widens the window, within its screen, when the user shows the sidebar in a window too narrow for it.
    /// Otherwise the sidebar pushes the columns past the window's left edge. `NSSplitViewItem.h` describes this
    /// for an item that keeps its siblings as they are. On a screen too narrow for that, the sidebar stays aside.
    private func makeRoomForSidebar() {
        guard let window = hostWindow.value, let screen = window.screen?.visibleFrame else { return }
        let extra = sidebarWidth + besideSidebar - windowWidth.value
        guard extra > 0 else { return }
        var frame = window.frame
        guard frame.width + extra <= screen.width else {
            columns = isWholePage ? .detailOnly : .doubleColumn
            return
        }
        frame.size.width += extra
        frame.origin.x = min(frame.minX, screen.maxX - frame.width)
        window.setFrame(frame, display: true)
    }

    /// Without the sidebar, the list also takes the sidebar's place, as far as the page's 480 points allow, so the
    /// divider stays where it was (`ListColumn`).
    private func fitList(sliding: Bool = false) {
        if sliding {
            listColumn.sidebarSlides(aside: columns != .all, windowWidth: windowWidth.value)
        } else {
            listColumn.rest(aside: columns != .all, windowWidth: windowWidth.value)
        }
    }

    private var tools: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
        } content: {
            ToolList(tool: drawn.tool, searchText: $searchText)
                .builtWithItsTitleBar()
                // A scroll view that keeps its own background paints a panel of its own inside the column:
                // `ContentUnavailableView` is the visible case, drawing a lighter slab whose top edge reads as a
                // line under the title bar. Hidden, the window's own material shows through instead.
                .scrollContentBackground(.hidden)
        } detail: {
            ToolPage(tool: drawn.tool)
                .pageFloor()
                .scrollContentBackground(.hidden)
                // Claims a title bar section for this column. SwiftUI only inserts its
                // `NSTrackingSeparatorToolbarItem` once both columns carry a toolbar item, and that separator is
                // what lets the divider run up through the title bar the way Notes and Mail do. An `EmptyView`
                // is dropped before it counts, so the item has to hold something; a spacer holds nothing visible.
                .toolbar {
                    ToolbarItem(placement: .primaryAction) { Spacer() }
                }
        }
    }

    private func applyPendingRequest() {
        guard navigator.mayApplyRequests(windowHasASheet: hostWindow.value?.attachedSheet != nil) else { return }
        if navigator.takeNoChosenApp() {
            library.selection = nil
        }
        if let requested = navigator.requestedTool {
            show(requested)
            navigator.requestedTool = nil
        }
        if let app = navigator.requestedApp, library.hasLoaded {
            navigator.requestedApp = nil
            Task { await library.reveal([app]) }
        }
        let opened = navigator.takeOpenedApps()
        if !opened.isEmpty {
            Task {
                if await library.revealRequested(opened) {
                    show(.applications)
                }
            }
        }
    }
}

/// A page of the window: a tool, or one of the pages that take the whole pane.
private struct Destination: Equatable {
    var tool: Tool
    var page: SidebarDestination?
}

/// The window's width, outside SwiftUI's state: see `ContentView.windowWidth`.
private final class WindowWidth {
    var value: CGFloat = 0
}

private extension View {
    /// A tool's page is never narrower than 480 points. On macOS 27 the columns' widths keep it so (`ListColumn`,
    /// `besideSidebar`), since a SwiftUI minimum there widens the window as the sidebar returns whenever the page
    /// alone couldn't make room for it.
    @ViewBuilder
    func pageFloor() -> some View {
        if #available(macOS 27, *) {
            self
        } else {
            frame(minWidth: 480)
        }
    }

    /// The floor as a minimum on the content. On macOS 27 the window's content view holds it (`FloorConstraints`).
    @ViewBuilder
    func floorFrame(_ floor: CGSize?) -> some View {
        if #available(macOS 27, *) {
            self
        } else {
            frame(minWidth: floor?.width, minHeight: floor?.height)
        }
    }
}
