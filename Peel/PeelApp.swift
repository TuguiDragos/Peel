import PeelCore
import SwiftUI

/// Decides whether Peel quits when its window closes, and when a quit goes ahead (`QuitGuard`). SwiftUI's
/// documentation for `Window` says an app whose primary scene is a single window quits when that window closes.
/// Peel keeps running without a window only while Show in Menu Bar or Watch the Trash is on, in the Dock for the
/// latter alone, though macOS hides the menu bar item itself when the menu bar has no room for it.
@MainActor
final class PeelAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        DockPresence.shared.start()
        SelectAllKey.install()
    }

    /// The URLs Peel is given at once after the first, which SwiftUI hands to `onOpenURL`: the other apps dropped
    /// together on the Dock icon or opened with Open With. SwiftUI calls it after `onOpenURL`, with none when Peel was
    /// given one URL.
    func application(_ application: NSApplication, open urls: [URL]) {
        Navigator.shared.endOpening(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ application: NSApplication) -> Bool {
        !DockPresence.keepsRunningWithoutAWindow
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // linkd quits an app it started for an intent once the intent has ended, though Peel's intents bring it to the
        // front. Peel stays while it shows a window, its menu bar item, or its Dock icon while it watches the Trash, as
        // when the person opens it, and never runs unseen.
        let showsItself = NSApp.windows.containsAnOpenWindow() || DockPresence.keepsRunningWithoutAWindow
        if showsItself, IntentIdleQuit.isAsked(by: NSAppleEventManager.shared().currentAppleEvent) {
            return .terminateCancel
        }
        return QuitGuard.shared.replyToQuit()
    }
}

struct PeelApp: App {
    #if DEBUG
    /// Set by the PeelTests scheme for the Peel that hosts the tests, which then runs `TestHost` in Peel's place.
    static let isHostingTests = ProcessInfo.processInfo.environment["PEEL_HOSTS_TESTS"] != nil
    #endif

    @NSApplicationDelegateAdaptor(PeelAppDelegate.self) private var delegate
    static let mainWindowID = "main"
    /// How often the update round runs. The shortest wait an app can have is six hours, after a failed check
    /// (`UpdateSchedule.afterFailure`), so an hourly round checks each app soon after it is due.
    private static let updateCheckInterval: TimeInterval = 60 * 60
    private static let freeSpaceCheckInterval: TimeInterval = 5 * 60

    @Environment(\.openWindow) private var openWindow
    @AppStorage(SettingsKey.checksForAppUpdates, store: PeelPreferences.store) private var checksForAppUpdates = true
    @AppStorage(SettingsKey.watchesTrash, store: PeelPreferences.store) private var watchesTrash = false
    @AppStorage(SettingsKey.showsInMenuBar, store: PeelPreferences.store) private var showsInMenuBar = false
    @AppStorage(SettingsKey.hidesFromDock, store: PeelPreferences.store) private var hidesFromDock = false
    @AppStorage(SettingsKey.warnsWhenDiskIsNearlyFull, store: PeelPreferences.store)
    private var warnsWhenDiskIsNearlyFull = false
    @State private var trashMonitor: TrashMonitor
    @State private var notifications: PeelNotifications
    @State private var stats = LifetimeStats()
    @State private var found = FoundLastTimeStore()
    @State private var library: AppLibrary
    @State private var orphans: OrphanLibrary
    @State private var projects: ProjectLibrary
    @State private var installers: InstallerLibrary
    @State private var tweaks = TweakLibrary()
    @State private var terminal = TerminalLibrary()
    @State private var shell = ShellLibrary()
    @State private var git = GitLibrary()
    @State private var ssh = SSHLibrary()
    @State private var terminalTools = TerminalToolLibrary()
    @State private var extensions = ExtensionLibrary()
    @State private var cloud = CloudLibrary()
    @State private var backgroundItems: BackgroundItemLibrary
    @State private var packages = PackageLibrary()
    @State private var developer: DeveloperLibrary
    @State private var duplicates: DuplicateLibrary
    @State private var fileSearch: FileSearchLibrary
    @State private var plugins = PluginLibrary()
    @State private var homebrew: HomebrewLibrary
    @State private var helper: HelperModel
    @State private var updater = PeelUpdater()
    @State private var home: HomeModel
    @State private var history: RemovalHistoryStore
    @State private var outcome: RemovalOutcome
    @State private var intel = IntelLibrary()
    @State private var space: SpaceLibrary
    @State private var carrier: SelectionCarrier
    @State private var background = StandingWork()
    @State private var selfUninstall: SelfUninstall
    @State private var textEditing = TextEditing()
    @State private var sheetInFront = SheetInFront()
    @State private var alerts = WindowAlerts()
    @State private var settingsAlerts = WindowAlerts()
    @State private var hasLaunched = false
    private let exclusions = ExclusionsStore.shared

    /// Sets the notification delegate before launch finishes, which `UNUserNotificationCenter.h` requires for
    /// clicks on notifications to reach it. A view's task can run later than that. The storage tools are made here
    /// too, so the carrier of their selection reads the same libraries their pages show.
    init() {
        PeelPreferences.keepFullScreenOutOfTheViewMenu()
        HistorySeal.useTheKeychain()
        PrivilegedHelper.consentPrompt = String(localized: "This account isn’t an administrator, so Peel’s helper does this only with an administrator’s approval.")
        PrivilegedHelper.changePrompt = String(localized: "This account is not an administrator, so Peel installs, repairs, or removes its helper only with the approval of an administrator.")
        SettingsKey.showInMenuBarAsBefore()
        SettingsKey.keepSidebarChoicesAsBefore()
        let notifications = PeelNotifications()
        notifications.activate()
        _notifications = State(initialValue: notifications)
        let helper = HelperModel()
        _helper = State(initialValue: helper)
        let home = HomeModel(helper: helper)
        _home = State(initialValue: home)
        _backgroundItems = State(initialValue: BackgroundItemLibrary(canAskTheHelper: { helper.canAct }))

        let outcome = RemovalOutcome()
        let selfUninstall = SelfUninstall()
        _selfUninstall = State(initialValue: selfUninstall)
        let library = AppLibrary()
        // One list for both, so History says when the last command could not be written down.
        let deletions = HomebrewDeletionLog()
        let homebrew = HomebrewLibrary(
            appsOfCask: { [library] in library.apps(of: $0) }, deletions: deletions,
            appManagementKept: { home.record(appManagement: .missing, refusedApp: $0) },
            whileUpgrading: { [library] apps, work in await library.whileHomebrewUpgrades(apps, work) }
        )
        _homebrew = State(initialValue: homebrew)
        let history = RemovalHistoryStore(
            deletions: deletions, outcome: outcome, removesPeel: { selfUninstall.isRunning }
        )
        let (orphans, space, developer, projects) = (
            OrphanLibrary(homebrew: homebrew), SpaceLibrary(), DeveloperLibrary(), ProjectLibrary()
        )
        let (installers, duplicates, fileSearch) = (InstallerLibrary(), DuplicateLibrary(), FileSearchLibrary())
        _library = State(initialValue: library)
        _trashMonitor = State(initialValue: TrashMonitor { trashed in
            // An old copy thrown away while another is installed, or a link to an app, leaves nothing behind.
            guard AppInspector.isAnAppThatLeft(trashed.url, among: library.apps) else { return }
            guard trashed.cameInAFolder else {
                notifications.notify(applicationTrashed: trashed.url)
                return
            }
            // A folder can hold apps that were never installed, such as a build or an old copy.
            Task {
                guard await library.hasListed(trashed.url) else { return }
                notifications.notify(applicationTrashed: trashed.url)
            }
        })
        _history = State(initialValue: history)
        _outcome = State(initialValue: outcome)
        _orphans = State(initialValue: orphans)
        _space = State(initialValue: space)
        _developer = State(initialValue: developer)
        _projects = State(initialValue: projects)
        _installers = State(initialValue: installers)
        _duplicates = State(initialValue: duplicates)
        _fileSearch = State(initialValue: fileSearch)
        _carrier = State(initialValue: SelectionCarrier(
            tools: [
                .orphans: orphans,
                .space: space,
                .developer: developer,
                .projects: projects,
                .installers: installers,
                .duplicates: duplicates,
                .fileSearch: fileSearch,
            ],
            apps: library,
            history: history,
            outcome: outcome
        ))
    }

    /// Keeps what Space and Orphaned Files select in step with the helper whichever page is open, since their
    /// selections travel to the other storage pages.
    private func followHelper() async {
        for await canAct in Observations({ helper.canAct }) {
            space.follow(canUseHelper: canAct)
            orphans.follow(canUseHelper: canAct)
            packages.follow(canUseHelper: canAct)
            installers.follow(canUseHelper: canAct)
        }
    }

    /// Brings every new reading of Homebrew to Applications, whoever started it: the Homebrew page's Update Homebrew
    /// too, after which Homebrew's own mark no longer changes.
    private func followHomebrew() async {
        for await _ in Observations({ (homebrew.revision, homebrew.evidenceRevision) }) {
            library.loadHomebrewCasks(homebrew.caskEvidence, knowsItsOwnApps: homebrew.knowsItsOwnApps)
        }
    }

    /// Asks again who removes each app after a removal, a Put Back, or a reading of Homebrew: each can change it.
    private func followWhoRemovesTheApps() async {
        for await _ in Observations({ (history.revision, homebrew.revision) }) where library.hasLoaded {
            await library.readWhoRemoves()
        }
    }

    /// Tells of the updates no notification has named yet, once no round of checks runs, whoever found them, and once
    /// macOS shows Peel's notifications, so what was found before they were on is told then.
    private func followUpdates() async {
        for await _ in Observations({
            (library.updatesRevision, library.revision, library.appsCheckingForUpdates, home.notificationStatus)
        }) {
            let found = library.updatesToAnnounce(canTell: await PeelNotifications.mayShow())
            guard let first = found.first else { continue }
            notifications.notify(updatesAvailable: found.count, firstName: first.name, firstApp: first.url)
        }
    }

    /// Tells the Trash watch where the listed apps are, so it watches the Trash of each other disk they are on.
    private func followAppsForTheTrash() async {
        for await _ in Observations({ library.revision }) {
            trashMonitor.follow(appsAt: library.apps.map(\.url))
        }
    }

    /// Keeps the app list current as apps are installed and removed while Peel is open, and as its folders change.
    /// The watch of the Applications folders never starts over, or a change inside an app meanwhile would go unseen.
    private func followFolders() async {
        let applications = Task { await followApps(in: AppCatalog.directories(adding: [])) }
        var chosen: [URL] = []
        var watch: Task<Void, Never>?
        defer {
            applications.cancel()
            watch?.cancel()
        }
        for await folders in Observations({ library.folders ?? [] }) where folders != chosen {
            chosen = folders
            watch?.cancel()
            watch = Task { await followApps(in: folders) }
        }
    }

    /// Reads the folders only once their watch has started, so no change falls between a reading and the watch. At
    /// launch that reading is the first one, or follows it.
    private func followApps(in folders: [URL]) async {
        let changes = await AppCatalog.changes(in: folders)
        guard !Task.isCancelled else { return }
        await library.refresh()
        var pace = ReadingPace()
        for await _ in changes {
            try? await Task.sleep(until: pace.reading(after: .now), tolerance: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let foundAChange = await library.refresh()
            pace.hasRead(at: .now, foundAChange: foundAChange)
        }
    }

    /// Homebrew and the rest run only when the list of apps changed.
    private func followAppList() async {
        await library.followChanges { changed in
            Task { await IconCache.warm(library.apps.map(\.url)) }
            await library.readWhoRemoves()
            await homebrew.refresh()
            // A newly installed app may match a cask Homebrew knows about, so the known casks are read again.
            await homebrew.loadKnownCasks(for: library.apps)
            library.loadHomebrewCasks(homebrew.caskEvidence, knowsItsOwnApps: homebrew.knowsItsOwnApps)
            // A bundle that changed on disk is a different build, and what was cached about it describes the old
            // one. Those apps are checked again at once, whoever updated them: Peel, the Homebrew page, or
            // `brew upgrade` in Terminal.
            await library.checkAgain(changed)
            // A newly installed app has never been checked, so it is due. The round checks only the apps that
            // are due.
            if checksForAppUpdates {
                await library.checkForUpdates(library.apps)
            }
        }
    }

    /// Looks again, each time Peel comes forward, at what may have changed while another app was in front. A
    /// window's scene phase is no sign of that: on macOS a window stays active while another app is in front.
    private func followActivations() async {
        for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
            guard !Task.isCancelled else { return }
            // `peel exclusions` may have changed the list while another app was in front.
            Task { await exclusions.load() }
            // History may have become readable again meanwhile, or stopped being, and `peel` may have moved something.
            Task { await history.checkReadability() }
            stats.reload()
            Task { await history.readAgainIfInUse() }
            Task { await homebrew.checkInstalled() }
            Task { await followHomebrewsChecks() }
            // Home's checks run again whatever page is showing: permissions change in System Settings, and the
            // badge on Home in the sidebar shows a missing one. They read the helper's status again too.
            Task { await home.refresh() }
            Task { await library.refreshUnlessRecent() }
            // A system extension may have been removed, or approved, while another app was in front.
            Task { await library.readWhoRemoves() }
            Task { await library.checkSigningTeamsAgainIfNotRecorded() }
            Task { await orphans.readOwnersAgainIfUnread(from: library) }
            // A watch that could not start, for want of Full Disk Access or for any other reason, is tried again.
            if watchesTrash, trashMonitor.status != .watching {
                trashMonitor.start()
            }
        }
    }

    /// Records what each tool finds, its page open or not, so the menu bar panel can list it. Each tool is followed on
    /// its own, so one that looks again leaves the others' dates as they were.
    private func followFindings() async {
        let tools: [(Tool, @MainActor @Sendable () -> Looked?)] = [
            (.orphans, { [orphans, helper] in orphans.looked(canUseHelper: helper.canAct) }),
            (.intel, { [intel] in intel.looked }),
            (.homebrew, { [homebrew] in homebrew.looked }),
            (.space, { [space] in space.looked }),
            (.developer, { [developer] in developer.looked }),
            (.projects, { [projects] in projects.looked }),
            (.installers, { [installers, helper] in installers.looked(canUseHelper: helper.canAct) }),
            (.duplicates, { [duplicates] in duplicates.looked }),
            (.cloud, { [cloud] in cloud.looked }),
        ]
        await withDiscardingTaskGroup { group in
            for (tool, looked) in tools {
                group.addTask { await follow(tool, looked) }
            }
        }
    }

    private func follow(_ tool: Tool, _ looked: @escaping @MainActor @Sendable () -> Looked?) async {
        for await value in Observations(looked) {
            guard !Task.isCancelled else { return }
            if let value {
                found.record(value, for: tool)
            }
        }
    }

    /// Runs the update round every hour while update checks are on. Each app's schedule decides whether the round
    /// checks it.
    private func askWhenDue() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Self.updateCheckInterval), tolerance: .seconds(60))
            guard !Task.isCancelled, checksForAppUpdates else { continue }
            await followHomebrewsChecks()
            await library.readAgainIfAnAppUpdatedItself()
            await library.checkForUpdates(library.apps)
        }
    }

    /// Reads Homebrew again once it checked for new versions since Peel last read it, as `brew update` in Terminal
    /// does, so what it says now reaches Applications.
    private func followHomebrewsChecks() async {
        guard await homebrew.readAgain(ifHomebrewCheckedAt: homebrew.lastUpdateCheck()) else { return }
        library.loadHomebrewCasks(homebrew.caskEvidence, knowsItsOwnApps: homebrew.knowsItsOwnApps)
    }

    private func watchFreeSpace() async {
        while !Task.isCancelled {
            if warnsWhenDiskIsNearlyFull {
                await checkFreeSpace()
            }
            try? await Task.sleep(for: .seconds(Self.freeSpaceCheckInterval), tolerance: .seconds(60))
        }
    }

    /// Asks for notifications, the only way Watch the Trash and the disk warning reach the person, and reads the
    /// answer again, since Home and Settings say when they are off.
    private func askForNotifications() async {
        await PeelNotifications.requestAuthorization()
        await home.refresh()
    }

    private func checkFreeSpace() async {
        let storage = await LowDiskSpace.storage()
        // Read before `told`, so two checks running at once can't both tell.
        let canTell = await PeelNotifications.mayShow()
        let defaults = PeelPreferences.store
        let told = defaults.bool(forKey: SettingsKey.toldDiskIsNearlyFull)
        let answer = LowDiskSpace.check(storage, told: told, canTell: canTell)
        // Written only when it changes: every write to the defaults makes each `AppStorage` in the app read again.
        if answer.told != told {
            defaults.set(answer.told, forKey: SettingsKey.toldDiskIsNearlyFull)
        }
        if answer.tell {
            notifications.notify(diskNearlyFull: storage)
        }
    }

    /// Starts what Peel does from launch to quit, from whichever shows first: the main window, or the menu bar item.
    /// Each piece starts once, and none is a child of the view that called it, so closing the window stops nothing.
    private func start() {
        #if DEBUG
        // A render or an export only draws and quits, so it contacts nothing and writes nothing of Peel's.
        guard HomeSnapshot.directory == nil, TerminalExport.directory == nil else { return }
        #endif
        Navigator.shared.openWindow = openWindow
        background.start(
            [
                followFolders, followAppList, followAppsForTheTrash, askWhenDue, followFindings, followActivations,
                watchFreeSpace, followHelper, followHomebrew, followWhoRemovesTheApps, followUpdates,
                exclusions.followSilentDisks,
            ],
            stoppingWithIt: [duplicates.stop, library.stopCheckingEveryApp]
        )
        textEditing.start()
        sheetInFront.start()
        // Work for Peel coming forward is in `followActivations`.
        guard !hasLaunched else { return }
        hasLaunched = true
        updater.start()
        Task { await launch() }
    }

    /// Loads what every page needs once, at launch: the exclusions, the apps, Homebrew, and Home's checks.
    private func launch() async {
        history.stats = stats
        // Beside the rest: only what writes or judges History waits for the key.
        HistorySeal.readTheKey()
        await history.checkReadability()
        // On the main actor, so it never runs between the SSH tab's own read and write.
        SSHFile.bringUpToDate(ssh.file)
        Task { await stats.takeInEarlierTotals() }
        // Read beside the rest and behind nothing: until the exclusions are read, nothing moves.
        async let exclusionsRead: Void = Marks.interval("Exclusions") { await exclusions.load() }
        // The apps and Homebrew don't depend on Home's checks, so they load in parallel with them.
        async let homebrewPackages: Void = Marks.interval("Homebrew") { await homebrew.refresh() }
        async let apps: Void = Marks.interval("Applications") { await library.load() }
        // Home's checks run at launch, whichever page opens first. They ask the helper whether it can act,
        // which every page reads to lock the rows that need it, so nothing below waits for them.
        async let homeChecked: Void = Marks.interval("Home checks") { await home.refresh() }
        await exclusionsRead
        Task { await selfUninstall.lookAhead(exclusions: exclusions.exclusions) }
        if watchesTrash {
            trashMonitor.start()
        }
        await apps
        Task { await IconCache.warm(library.apps.map(\.url)) }
        await library.readWhoRemoves()
        await homebrewPackages
        await Marks.interval("Known casks") { await homebrew.loadKnownCasks(for: library.apps) }
        library.loadHomebrewCasks(homebrew.caskEvidence, knowsItsOwnApps: homebrew.knowsItsOwnApps)
        await Marks.interval("Signing teams") { await library.checkSigningTeams() }
        if checksForAppUpdates {
            await Marks.interval("Update checks") { await library.checkForUpdates(library.apps) }
        }
        await homeChecked
    }

    /// Quits Peel once neither a window, its menu bar item, nor watching the Trash keeps it running, and otherwise puts
    /// it in the Dock or takes it out as the settings now say.
    private func quitWhenNothingKeepsPeelRunning() {
        let keepsRunning = DockPresence.keepsRunningWithoutAWindow(
            showsInMenuBar: showsInMenuBar, watchesTrash: watchesTrash
        )
        if !keepsRunning, !NSApp.windows.containsAnOpenWindow() {
            QuitGuard.quit()
        } else {
            DockPresence.shared.update()
        }
    }

    /// Whether the menu bar item shows. `MenuBarExtra` writes it back at every scene update, and each write to an
    /// `AppStorage` makes every `AppStorage` in the app read again, so a write of the value it holds is left out.
    private var menuBarItemIsInserted: Binding<Bool> {
        Binding {
            showsInMenuBar
        } set: { isInserted in
            if isInserted != showsInMenuBar { showsInMenuBar = isInserted }
        }
    }

    var body: some Scene {
        Window("Peel", id: Self.mainWindowID) {
            ContentView()
                .disabled(selfUninstall.isRunning)
                // On full screen macOS draws a line of its own across the columns, which no public setting takes away
                // on macOS 26, so the green button zooms the window instead.
                .windowFullScreenBehavior(.disabled)
                // Above every page, because removing an app takes its page away, along with any alert attached to it.
                .removalFailureAlert()
                .showsAlerts(alerts)
                .alert("Peel couldn’t reopen itself", isPresented: $home.couldNotRelaunch) {
                    Button("OK") {}
                } message: {
                    Text("Quit Peel and open it again.")
                }
                // Above every page too: the page that ran the command may be gone by the time it ends.
                .sheet(item: $homebrew.replacedPeel) { result in
                    HomebrewOutputView(result: result, replacedPeel: true)
                }
                // Every bordered button is a capsule, the shape Liquid Glass gives the system's own controls.
                .buttonBorderShape(.capsule)
                .environment(outcome)
                .environment(stats)
                .environment(found)
                .environment(library)
                .environment(updater)
                .environment(orphans)
                .environment(projects)
                .environment(installers)
                .environment(tweaks)
                .environment(terminal)
                .environment(shell)
                .environment(git)
                .environment(ssh)
                .environment(terminalTools)
                .environment(extensions)
                .environment(cloud)
                .environment(backgroundItems)
                .environment(packages)
                .environment(developer)
                .environment(duplicates)
                .environment(fileSearch)
                .environment(plugins)
                .environment(homebrew)
                .environment(helper)
                .environment(home)
                .environment(history)
                .environment(intel)
                .environment(background)
                .environment(space)
                .environment(carrier)
                .environment(selfUninstall)
                .environment(exclusions)
                // Settings also open from the sidebar, so this window needs everything they read, `trashMonitor` too.
                .environment(trashMonitor)
                .environment(\.notifications, notifications)
                .task {
                    #if DEBUG
                    await HomeSnapshot.runIfRequested()
                    TerminalExport.runIfRequested()
                    #endif
                    start()
                }
        }
        .defaultSize(width: 1120, height: 764)
        .commands {
            PeelCommands(
                library: library, home: home, updater: updater, homebrew: homebrew, tweaks: tweaks,
                selfUninstall: selfUninstall, textEditing: textEditing, sheetInFront: sheetInFront
            )
        }
        .onChange(of: watchesTrash) { _, isWatching in
            if isWatching {
                trashMonitor.start()
                Task { await askForNotifications() }
            } else {
                trashMonitor.stop()
                quitWhenNothingKeepsPeelRunning()
            }
        }
        .onChange(of: showsInMenuBar) {
            quitWhenNothingKeepsPeelRunning()
        }
        .onChange(of: hidesFromDock) {
            DockPresence.shared.update()
        }
        .onChange(of: checksForAppUpdates) { _, isChecking in
            guard isChecking else { return }
            Task { await library.checkForUpdates(library.apps) }
        }
        .onChange(of: warnsWhenDiskIsNearlyFull) { _, warns in
            // Turned on again, the warning is new: a disk that is already nearly full is told about at once.
            PeelPreferences.store.removeObject(forKey: SettingsKey.toldDiskIsNearlyFull)
            guard warns else { return }
            Task {
                await askForNotifications()
                await checkFreeSpace()
            }
        }

        MenuBarExtra(isInserted: menuBarItemIsInserted) {
            MenuBarPanel()
                .disabled(selfUninstall.isRunning)
                .environment(library)
                .environment(homebrew)
                .environment(stats)
                .environment(found)
                .environment(updater)
        } label: {
            // The update count sits next to the glyph, so updates show without opening Peel.
            let count = library.menuBarUpdateCount
            HStack(spacing: 3) {
                Image(.peelGlyph)
                if count > 0 {
                    // Monospaced digits keep the width steady between counts with the same number of digits. The
                    // menu bar lays out from the right, so a change in width would shift every item to its left.
                    Text(count, format: .number)
                        .monospacedDigit()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(count == 0 ? Text("Peel") : Text("Peel, ^[\(count) update](inflect: true) waiting"))
            // A launch that restores no window shows only this item, while Peel shows in the menu bar.
            .task { start() }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .disabled(selfUninstall.isRunning)
                .showsAlerts(settingsAlerts, leavingTheRestTo: alerts)
                .windowFullScreenBehavior(.disabled)
                .buttonBorderShape(.capsule)
                .environment(helper)
                .environment(trashMonitor)
                .environment(exclusions)
                .environment(library)
                .environment(homebrew)
                .environment(history)
                .environment(home)
                .environment(background)
                .environment(orphans)
                .environment(selfUninstall)
                .environment(tweaks)
        }
        .windowResizability(.contentSize)

        Window(Text(AboutView.title), id: AboutView.windowID) {
            AboutView()
                .disabled(selfUninstall.isRunning)
                .windowFullScreenBehavior(.disabled)
                .environment(updater)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .restorationBehavior(.disabled)
        .defaultPosition(.center)
        .commandsRemoved()
    }
}
