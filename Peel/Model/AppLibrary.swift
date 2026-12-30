import AppKit
import Foundation
import Observation
import PeelCore

enum AppSort: String, CaseIterable, Identifiable {
    case name
    case size
    case lastOpened
    case dateAdded

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .name: "Name"
        case .size: "Size"
        case .lastOpened: "Last Opened"
        case .dateAdded: "Date Added"
        }
    }
}

extension AppSource {
    var title: LocalizedStringResource {
        switch self {
        case .appStore: "App Store"
        case .homebrew: "Homebrew"
        case .setapp: LocalizedStringResource("Setapp", comment: "A product's name, never translated.")
        // Peel knows only that it came from none of the others, not that it was downloaded.
        case .direct: "Other"
        }
    }
}

/// The apps the Applications list shows: those with an update waiting, drawn first, and the rest.
struct VisibleApps {
    let waiting: [InstalledApp]
    let rest: [InstalledApp]

    var isEmpty: Bool { waiting.isEmpty && rest.isEmpty }
    var ids: [InstalledApp.ID] { (waiting + rest).map(\.id) }
}

private enum UpdateMemoryStore {
    static func load(from defaults: UserDefaults) -> UpdateMemories {
        defaults.data(forKey: SettingsKey.updateMemory).flatMap(UpdateMemories.init(data:)) ?? UpdateMemories()
    }

    static func save(_ memory: UpdateMemories, to defaults: UserDefaults) {
        guard let data = memory.data else { return }
        defaults.set(data, forKey: SettingsKey.updateMemory)
    }
}

@Observable
final class AppLibrary {
    private static let concurrentUpdateChecks = 6
    /// The apps whose check began and had no answer when Peel last stopped, perhaps because of what came back: the
    /// first round takes each as a check that failed, rather than ask again at once.
    private var checksCutShort: Set<String>
    private var beingChecked: Set<String> = []
    private static let concurrentSizeReads = 4
    /// The number of months without being opened after which an app counts as unused.
    static let unusedMonths = 6

    private(set) var apps: [InstalledApp] = []
    /// Incremented whenever the apps listed change: one installed, removed, moved, or replaced by another build.
    /// Work is keyed to this rather than to `apps.count`, because an upgrade replaces a bundle without changing the
    /// count. When an app was last opened is not part of it, since opening an app changes nothing that is installed.
    private(set) var revision = 0
    /// Incremented when only the dates the apps were last opened changed, which the list shows, sorts by, and
    /// filters on.
    private(set) var lastOpenedRevision = 0
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    /// The folders the person chose for apps, beside the Applications folders, or nil when their list cannot be read.
    /// `PeelApp` watches them and reads the apps again when they change.
    private(set) var folders: [URL]?
    /// The folders on the list that are no longer read, which Settings names.
    private(set) var foldersLeftOut: [AppFolders.LeftOut] = []
    /// How many folders the list holds, those read and those left out, or nil while it cannot be read.
    var foldersAdded: Int? { folders.map { $0.count + foldersLeftOut.count } }
    /// Counts the changes the person makes to that list, so a reading that began before one never shows its older list.
    @ObservationIgnored private var folderChanges = 0
    private(set) var couldNotSaveFolders = false
    /// Why the last change of that list couldn't be saved, when Peel knows.
    private(set) var whyFoldersNotSaved: FileProblem?
    /// What the last reading of the folders could not read, so the apps in it are missing from `apps`
    /// (`AppScan.unreadable`).
    private(set) var unreadable: [URL] = []
    /// Whether Full Disk Access would open what the last reading could not read.
    private(set) var unreadableNeedsFullDiskAccess = false
    /// Where Microsoft AutoUpdate is, which installs the updates of Office, read with every reading of the apps.
    private(set) var microsoftAutoUpdate: URL?
    /// Whether the last reading could not read the list of chosen folders (`AppScan.listOfFoldersUnreadable`).
    private(set) var listOfFoldersUnreadable = false
    private(set) var whyListOfFoldersUnreadable: FileProblem?

    /// Whether the last reading read every app, which Orphaned Files waits for.
    var readEverything: Bool { listing.readEverything }
    /// True while a reading the person asked for runs, the first or Rescan's: the list tells VoiceOver only those, and
    /// the readings Peel starts on its own change it quietly.
    var isReadingAsAsked: Bool { scanRun.isRunning && askedForReading }
    private var askedForReading = false
    /// The removals of apps under way, which a reading of the folders waits for: it would take the apps that left off
    /// the list, and with them the page that shows the removal.
    private(set) var removalsOfApps = 0
    /// The apps Homebrew is upgrading. A reading keeps those it doesn't find: `keptForAnUpgrade` then has the folders
    /// read again as the upgrade ends, since one may be gone for good.
    @ObservationIgnored private var beingUpgraded: Set<InstalledApp.ID> = []
    @ObservationIgnored private var keptForAnUpgrade = false
    private(set) var updateStatuses: [InstalledApp.ID: UpdateStatus] = [:] {
        didSet { updatesRevision += 1 }
    }

    /// Incremented by anything that changes which known updates are waiting, so the list redraws.
    private(set) var updatesRevision = 0
    private var updateRounds = UpdateRounds<InstalledApp.ID>() {
        didSet {
            if updateRounds.checking.isEmpty {
                heldUpdates = nil
            } else if oldValue.checking.isEmpty {
                heldUpdates = Set(apps.filter(hasUpdate).map(\.id))
            }
        }
    }
    var appsCheckingForUpdates: Set<InstalledApp.ID> { updateRounds.checking }
    /// Whether a round has asked about apps since Peel opened. The first one also asks about every app whose answer is
    /// a day old, whatever its schedule says, so opening Peel shows what came out meanwhile.
    private var hasAskedSinceLaunch = false
    /// The apps with an update when the current round of checks began. The menu bar shows them until the round
    /// ends, rather than a count that climbs as answers arrive seconds apart, and the list draws only them first.
    private var heldUpdates: Set<InstalledApp.ID>? {
        didSet { updatesRevision += 1 }
    }
    private(set) var sizes: [InstalledApp.ID: Int64] = [:] {
        didSet { sizesRevision += 1 }
    }
    /// The apps whose bundle could not be measured, by time or by macOS, so their size is not known rather than
    /// still to come. The list reads "Unknown" for them and sorts them first.
    private(set) var unmeasured: Set<InstalledApp.ID> = [] {
        didSet { sizesRevision += 1 }
    }

    /// The apps whose bundle shares most of its storage with another copy (`AppSize.sharesStorage`), so its size is
    /// far below the space it takes.
    private(set) var sharingStorage: Set<InstalledApp.ID> = []

    /// Incremented when a size arrives. Only the size sort depends on it, so other sorts keep their cached list.
    private(set) var sizesRevision = 0
    private(set) var lastUpdateChecks: [InstalledApp.ID: Date] = [:]
    /// Why the last check of each app's own source failed, when it did, which the note behind Update check failed says.
    private(set) var updateFailures: [InstalledApp.ID: UpdateFailure] = [:]
    /// How the last upgrade run from each app's page went. Kept here rather than on the page: a successful upgrade
    /// is another build, so the page is built again, and the new one shows the result.
    private var upgrades: [InstalledApp.ID: Upgrade] = [:]
    /// Apps whose signing team changed without the user acknowledging it yet, by bundle identifier.
    private(set) var teamChanges: [String: TeamRegistry.Change] = [:]
    /// Why the record of who signs each app is not being kept, or nil while it is.
    private(set) var teamRecordProblem: TeamRegistry.Problem?
    /// The casks Homebrew knows, installed or not, for telling where an app came from and comparing versions.
    private(set) var casks: [HomebrewPackage] = []
    /// The cask each Homebrew-installed app came from. Matched with the same evidence everything else uses,
    /// rather than by guessing a token from the app's name.
    private(set) var homebrewApps: [InstalledApp.ID: HomebrewPackage] = [:]
    /// Moves whenever the apps Homebrew installed are others, which the list filtered by source follows.
    @ObservationIgnored private var homebrewAppsRevision = 0
    /// The apps Homebrew didn't install whose versions its catalog lists (`UpdateChecker.catalogCask(for:in:)`).
    private var appsInTheCatalog: Set<InstalledApp.ID> = []
    /// The same, by cask, since the Homebrew page asks about every outdated cask each time it is drawn.
    private var appsOfCasks: [HomebrewPackage.ID: [InstalledApp]] = [:]
    /// The row chosen in the list, which the page beside it shows.
    var selection: InstalledApp.ID? {
        didSet {
            if selection != nil { flippedLast = nil }
            if selection != nil, picked.isEmpty { askedWithTheBatch = [] }
            forgetChoicesOfOtherApps()
        }
    }
    /// An app something asked to show that Peel couldn't read, and why, which the window says.
    var couldNotShow: CouldNotShow?
    /// The apps selected with their checkboxes, to be removed together. Kept apart from `selection`, so
    /// choosing a row to look at never clears the batch.
    var picked: Set<InstalledApp.ID> = [] {
        didSet {
            if picked != oldValue { askedWithTheBatch = [] }
            forgetChoicesOfOtherApps()
        }
    }
    @ObservationIgnored let choicesByHand = ChoicesByHand()

    /// In this order, an app shown and then picked never leaves both, and keeps what was changed on its page.
    func setPicked(_ isPicked: Bool, _ app: InstalledApp.ID) {
        if isPicked { picked.insert(app) } else { picked.remove(app) }
        selection = nil
        flippedLast = app
    }

    /// Where the keyboard stands while the page shows the batch and no row is chosen.
    @ObservationIgnored private var flippedLast: InstalledApp.ID?

    func toggleChosen(in listed: [InstalledApp.ID]) -> Bool {
        guard let app = selection ?? flippedLast, listed.contains(app), !neverMoved.contains(app) else { return false }
        setPicked(!picked.contains(app), app)
        return true
    }

    /// Answers the app it chose, and nil with a row chosen, when the list moves by itself.
    func goOn(by step: Int, in listed: [InstalledApp.ID]) -> InstalledApp.ID? {
        guard selection == nil, let flippedLast, let place = listed.firstIndex(of: flippedLast) else { return nil }
        selection = listed[min(max(place + step, 0), listed.count - 1)]
        return selection
    }

    private func forgetChoicesOfOtherApps() {
        choicesByHand.keepOnly(picked.union([selection].compactMap(\.self)))
    }

    /// The apps asked for with the batch that Peel never moves: its page lists them until the batch changes or, with
    /// no app in it, until a row is chosen.
    private var askedWithTheBatch: Set<InstalledApp.ID> = []
    /// The apps no page of Peel's moves, whose checkboxes can't be selected.
    private(set) var neverMoved: Set<InstalledApp.ID> = []
    /// Who removes each app, as last asked. An app not asked about yet is not in it.
    private(set) var whoRemoves: [InstalledApp.ID: WhoRemoves] = [:]
    @ObservationIgnored private var whoRemovesAsked = 0
    @ObservationIgnored private var revealsAsked = 0
    @ObservationIgnored private var newestRevealShown = 0
    private(set) var ignoredApps: Set<String> {
        didSet { updatesRevision += 1 }
    }

    private(set) var skippedVersions: [String: String] {
        didSet { updatesRevision += 1 }
    }
    /// The order of the list, kept across launches.
    var sort: AppSort {
        didSet { defaults.set(sort.rawValue, forKey: SettingsKey.applicationsSort) }
    }
    var sources: Set<AppSource> = []
    /// The developer whose apps the list shows, or nil for all developers.
    var selectedDeveloper: String?
    var showsOnlyUnused = false
    /// How many of the three filters `visible(matching:)` applies are on.
    var activeFilters: Int { [!sources.isEmpty, selectedDeveloper != nil, showsOnlyUnused].count { $0 } }

    private var memory: UpdateMemories
    @ObservationIgnored private var announced: AnnouncedUpdates
    /// What is new in each waiting update, read at launch, so a page shows it with no connection too.
    private(set) var releaseNotes = ReleaseNotesMemory()
    private let releaseNotesStore: ReleaseNotesStore
    private let defaults: UserDefaults
    private let updateChecks: UpdateChecks
    private let appFolders: AppFolders
    private let appMemory: AppMemory
    /// The home of the account each app is read for, since what an app runs can be kept there (`runningVersion`).
    private let home: URL
    /// Apps shown from outside the scanned folders, such as one in Downloads or in the Trash. Kept apart,
    /// because the next reading of the folders doesn't find them and would drop their row and their page.
    private var revealed: [InstalledApp] = []
    /// The listed apps that are in a Trash, which only a revealed one can be: Watch the Trash leads to them so what
    /// they left behind can go. They are on their way out, so no round checks them, and no update is counted.
    private var appsInATrash: Set<InstalledApp.ID> = []
    /// Runs the reading of the folders. A new reading stops one still running, since the older one could
    /// finish last with a list that lacks an app installed in between.
    let scanRun = ScanRun()
    private var lastRead: ContinuousClock.Instant?
    @ObservationIgnored private var firstReading: Task<Void, Never>?
    /// The revision `followChanges` last ran its work for.
    @ObservationIgnored private(set) var followedRevision = 0
    /// The apps readings found at another build since that work last ran.
    @ObservationIgnored private var changedBuilds: [InstalledApp.ID: InstalledApp] = [:]
    private let updateChecker: UpdateChecker
    /// How long a round holds the answers that came before it writes them together, since each write draws the
    /// Applications list again.
    private let answersWrittenEvery: Duration
    /// When the answer last written for each app came, so an answer a round held never replaces a later one.
    @ObservationIgnored private var answerArrivals: [InstalledApp.ID: ContinuousClock.Instant] = [:]
    private let teamRegistry: TeamRegistry
    private let systemExtensions: AppExtensions.SystemExtensionsAnswer
    private let scan: @Sendable (AppFolders, URL) async -> AppScan
    private let measuring: @Sendable (InstalledApp) async -> AppSize?

    init(
        defaults: UserDefaults = PeelPreferences.store,
        updateChecker: UpdateChecker = UpdateChecker(),
        releaseNotesStore: ReleaseNotesStore = ReleaseNotesStore(),
        appFolders: AppFolders = AppFolders(),
        appMemory: AppMemory = AppMemory(),
        teamRegistry: TeamRegistry = TeamRegistry(),
        home: URL = .homeDirectory,
        systemExtensions: @escaping AppExtensions.SystemExtensionsAnswer = AppExtensions.askingMacOS,
        scanning scan: @escaping @Sendable (AppFolders, URL) async -> AppScan = {
            await AppCatalog.scan(choices: $0, home: $1)
        },
        measuring: @escaping @Sendable (InstalledApp) async -> AppSize? = { await AppSize.measure($0) },
        answersWrittenEvery: Duration = .milliseconds(500)
    ) {
        self.defaults = defaults
        self.scan = scan
        self.measuring = measuring
        updateChecks = UpdateChecks(defaults: defaults)
        self.updateChecker = updateChecker
        self.answersWrittenEvery = answersWrittenEvery
        self.systemExtensions = systemExtensions
        self.releaseNotesStore = releaseNotesStore
        self.appFolders = appFolders
        self.appMemory = appMemory
        self.teamRegistry = teamRegistry
        self.home = home
        let savedFolders = appFolders.load()
        folders = savedFolders?.folders
        foldersLeftOut = savedFolders?.leftOut ?? []
        sort = defaults.string(forKey: SettingsKey.applicationsSort).flatMap(AppSort.init(rawValue:)) ?? .name
        ignoredApps = Set(defaults.stringArray(forKey: SettingsKey.ignoredUpdateApps) ?? [])
        skippedVersions = defaults.dictionary(forKey: SettingsKey.skippedUpdateVersions) as? [String: String] ?? [:]
        announced = AnnouncedUpdates(
            versions: defaults.dictionary(forKey: SettingsKey.announcedUpdates) as? [String: String] ?? [:]
        )
        memory = UpdateMemoryStore.load(from: defaults)
        checksCutShort = Set(defaults.stringArray(forKey: SettingsKey.updatesBeingChecked) ?? [])
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rememberChecks(asPeelQuits: true) }
        }
    }

    /// The apps the page beside the list shows: the chosen row, or the batch and what was asked for with it.
    var shown: Set<InstalledApp.ID> {
        selection.map { [$0] } ?? picked.union(askedWithTheBatch)
    }

    func apps(_ ids: Set<InstalledApp.ID>) -> [InstalledApp] {
        apps.filter { ids.contains($0.id) }
    }

    /// The apps listed, and what could not be read of them, which Orphaned Files checks its files against.
    struct Listing: Equatable {
        let revision: Int
        let unreadable: [URL]
        let listOfFoldersUnreadable: Bool

        var readEverything: Bool { unreadable.isEmpty && !listOfFoldersUnreadable }
    }

    var listing: Listing {
        Listing(revision: revision, unreadable: unreadable, listOfFoldersUnreadable: listOfFoldersUnreadable)
    }

    /// The first reading of the folders, at launch or when a request to show an app or a reading arrives before it. A
    /// reading asked for meanwhile, as when the folder watch hears of a change, waits for this one, which alone puts
    /// back what earlier runs learned, and whoever asks for it second waits for the same one.
    func load() async {
        if let firstReading { return await firstReading.value }
        guard !hasLoaded else { return }
        // Every page waits for this list, so a reading that was stopped starts over.
        let reading = Task { while !hasLoaded, !Task.isCancelled { await readFirst() } }
        firstReading = reading
        await reading.value
        firstReading = nil
    }

    private func readFirst() async {
        isLoading = true
        lastRead = .now
        if !hasLoaded {
            releaseNotes = await releaseNotesStore.load()
        }
        let changes = folderChanges
        askedForReading = true
        let shown = revealed.map(\.url)
        let read = await scanRun.run { [appFolders, home, scan] in
            (
                await scan(appFolders, home), await AppCatalog.gone(shown),
                await MicrosoftAutoUpdate.installedCopy()
            )
        }
        if !scanRun.isRunning { askedForReading = false }
        guard case let (found, vanished, autoUpdate)? = read else { return }
        microsoftAutoUpdate = autoUpdate
        showFolders(of: found, readSince: changes)
        keepUnreadable(of: found)
        adopt(found.apps, vanished: vanished)
        // Launch does for this reading what `followChanges` does for the others.
        followedRevision = revision
        recall()
        isLoading = false
        hasLoaded = true
        await appMemory.remember(found.apps)
    }

    /// Runs `work`, a removal of apps, with the readings of the folders waiting until it ends. Whoever runs it reads
    /// the folders again only once it has ended.
    func whileRemovingApps<Result>(_ work: () async -> Result) async -> Result {
        removalsOfApps += 1
        defer { removalsOfApps -= 1 }
        return await work()
    }

    /// Runs `work`, an upgrade of `apps` by Homebrew, and keeps them listed meanwhile: between the old version and the
    /// new one, a reading finds no app in its place.
    func whileHomebrewUpgrades<Result>(
        _ apps: Set<InstalledApp.ID>, _ work: () async -> Result
    ) async -> Result {
        beingUpgraded = apps
        let result = await work()
        let mayListWhatIsGone = keptForAnUpgrade || !beingUpgraded.isEmpty && scanRun.isRunning
        (beingUpgraded, keptForAnUpgrade) = ([], false)
        if mayListWhatIsGone { await refresh() }
        return result
    }

    /// What a reading found, with the apps Homebrew is upgrading that it did not. `stillThere` keeps the revealed ones.
    private func withWhatIsBeingUpgraded(_ found: [InstalledApp]) -> [InstalledApp] {
        let (listed, shown) = (Set(found.map(\.id)), Set(revealed.map(\.id)))
        let missing = apps.filter { beingUpgraded.contains($0.id) && !listed.contains($0.id) }
        if !missing.isEmpty { keptForAnUpgrade = true }
        return found + missing.filter { !shown.contains($0.id) }
    }

    func untilNoRemovalOfApps() async {
        guard removalsOfApps > 0 else { return }
        for await count in Observations({ self.removalsOfApps }) where count == 0 {
            break
        }
    }

    /// Calls `refresh()` unless a reading of the folders started in the last 30 seconds, even one still running. For
    /// Peel coming forward: the folder watcher sees every change in the folders of apps, so a recent read is enough
    /// for all but an app that updated itself outside its bundle.
    func refreshUnlessRecent(at now: ContinuousClock.Instant = .now) async {
        if let lastRead, now - lastRead < .seconds(30) {
            await readAgainIfAnAppUpdatedItself()
        } else {
            await refresh()
        }
    }

    /// Reads the folders again when an app runs another version than it is listed with, which nothing in the watched
    /// folders shows. An app shown from outside them is left out: no reading reads it again.
    func readAgainIfAnAppUpdatedItself() async {
        let scanned = apps.filter { app in !revealed.contains { $0.id == app.id } }
        guard await AppCatalog.runsAnotherVersion(oneOf: scanned, home: home) else { return }
        await refresh()
    }

    func addFolders(_ urls: [URL]) {
        changeFolders { $0.add(urls) }
    }

    func removeFolders(_ urls: [URL]) {
        changeFolders { $0.remove(urls) }
    }

    /// Sets the list of folders aside when it cannot be read, so the folders can be chosen again.
    func startFoldersOver() async -> StartOver {
        let answer = await appFolders.startOver()
        if answer == .started {
            couldNotSaveFolders = false
            whyFoldersNotSaved = nil
        }
        folderChanges += 1
        showSavedFolders()
        return answer
    }

    var foldersFile: URL { appFolders.url }

    private func changeFolders(_ change: (AppFolders) -> ListChange) {
        switch change(appFolders) {
        case .saved:
            couldNotSaveFolders = false
            whyFoldersNotSaved = nil
        case .notSaved(let why):
            couldNotSaveFolders = true
            whyFoldersNotSaved = why
        }
        folderChanges += 1
        showSavedFolders()
    }

    /// Shows the list as saved, less what the last reading left out, until the reading that follows the change judges
    /// it: judging a folder asks its disk, which may not answer.
    private func showSavedFolders() {
        let saved = appFolders.load()
        let stillListed = foldersLeftOut.filter { saved?.folders.contains($0.folder) == true }
        folders = saved?.folders.filter { folder in !stillListed.contains { $0.folder == folder } }
        foldersLeftOut = (saved?.leftOut ?? []) + stillListed
    }

    /// Shows the list of chosen folders the reading looked in, so Settings and the pages say the same of it, unless
    /// the person changed the list since the reading began: that change brings a reading of its own.
    private func showFolders(of scan: AppScan, readSince changes: Int) {
        guard changes == folderChanges else { return }
        if scan.chosenFolders != folders { folders = scan.chosenFolders }
        if scan.foldersLeftOut != foldersLeftOut { foldersLeftOut = scan.foldersLeftOut }
    }

    /// Reads the folders again without emptying the list first, so an app installed while Peel is open
    /// appears in its place instead of the whole list blinking. An upgrade keeps the path, and with it the app's
    /// identity, so what was cached about the old build (its size, its update status, when it was last checked)
    /// is dropped rather than shown for a version it doesn't describe. Answers whether the list changed.
    @discardableResult
    func refresh() async -> Bool {
        if let firstReading {
            await firstReading.value
        } else if !hasLoaded {
            // Asked for before the first reading, it is the first reading, which alone puts back what earlier runs
            // learned, and launch waits for it instead of reading again.
            await load()
            return true
        }
        await untilNoRemovalOfApps()
        lastRead = .now
        let changes = folderChanges
        let shown = revealed.map(\.url)
        let read = await scanRun.run { [appFolders, home, scan] in
            (
                await scan(appFolders, home), await AppCatalog.gone(shown),
                await MicrosoftAutoUpdate.installedCopy()
            )
        }
        if !scanRun.isRunning { askedForReading = false }
        guard case let (scan, vanished, autoUpdate)? = read else { return false }
        microsoftAutoUpdate = autoUpdate
        showFolders(of: scan, readSince: changes)
        keepUnreadable(of: scan)
        let found = withWhatIsBeingUpgraded(scan.apps)
        let listed = AppCatalog.sorted(found + stillThere(revealed, beside: found, vanished: vanished))
        guard listed != apps else { return false }
        guard !AppCatalog.listsTheSameApps(listed, as: apps) else {
            apps = listed
            groupHomebrewApps()
            lastOpenedRevision += 1
            return false
        }
        let gone = Set(apps.compactMap(\.bundleIdentifier)).subtracting(listed.compactMap(\.bundleIdentifier))
        for app in adopt(found, vanished: vanished) { changedBuilds[app.id] = app }
        // Remembered whenever the list changes, so an app installed and removed between two visits to Orphaned
        // Files is still known. Done last, so nothing above is left half done while this waits.
        await appMemory.remember(found, gone: gone)
        return true
    }

    /// Runs `work` for each change of the list, with the apps found at another build. Changes that arrive while it
    /// runs are one more run. Whichever reading comes first, the folder watch, Rescan, or Peel coming forward, the
    /// others find nothing new, so what depends on the list follows it here and not after a reading.
    func followChanges(_ work: ([InstalledApp]) async -> Void) async {
        for await revision in Observations({ self.revision }) where revision != followedRevision {
            followedRevision = revision
            let changed = Array(changedBuilds.values)
            changedBuilds = [:]
            await work(changed)
        }
    }

    func removedElsewhere(_ app: InstalledApp) -> RemovedElsewhere? { whoRemoves[app.id]?.removedElsewhere }

    /// Asks again who removes each listed app, and takes those no page of Peel's moves out of the batch. It can change
    /// with the list, with what Peel moves, puts back or reads of Homebrew, and while Peel is behind another app.
    func readWhoRemoves() async {
        whoRemovesAsked += 1
        let asked = whoRemovesAsked
        let among = apps
        let answers = await askWhoRemoves(among)
        // A question asked meanwhile, for a newer list or as Peel came forward again, answers in its place.
        guard asked == whoRemovesAsked else { return }
        if whoRemoves != answers { whoRemoves = answers }
        let found = Self.neverMoved(among, answers)
        if neverMoved != found { neverMoved = found }
        if !picked.isDisjoint(with: found) { picked.subtract(found) }
        // One that can go by now leaves the page, since its checkbox is not selected.
        let movable = Set(among.map(\.id)).subtracting(found)
        if !askedWithTheBatch.isDisjoint(with: movable) { askedWithTheBatch.subtract(movable) }
    }

    private func askWhoRemoves(_ apps: [InstalledApp]) async -> [InstalledApp.ID: WhoRemoves] {
        let elsewhere = await InstalledApp.removedElsewhere(among: apps, asking: systemExtensions)
        var answers: [InstalledApp.ID: WhoRemoves] = [:]
        for app in apps { answers[app.id] = elsewhere[app.id].map(WhoRemoves.elsewhere) ?? .itsPage }
        return answers
    }

    static func neverMoved(
        _ apps: [InstalledApp], _ answers: [InstalledApp.ID: WhoRemoves]
    ) -> Set<InstalledApp.ID> {
        Set(apps.filter { $0.isSystemProtected || answers[$0.id]?.removedElsewhere != nil }.map(\.id))
    }

    /// Checks again what a reading found at another build: whether it has an update and who signs it, since what
    /// Peel learned was about the old build.
    func checkAgain(_ changed: [InstalledApp]) async {
        guard !changed.isEmpty else { return }
        await checkForUpdates(changed, force: true)
        await checkSigningTeams()
    }

    /// Reads the folders again and asks about every app's updates, in a round of its own so the list isn't held.
    func rescan() async {
        askedForReading = true
        await refresh()
        checkEveryAppAgain()
    }

    /// The round of checks Rescan started, which the next Rescan stops before it starts its own.
    @ObservationIgnored private(set) var recheck: Task<Void, Never>?
    @ObservationIgnored private var rechecks = 0
    /// True while the round Rescan started runs, so the list can tell VoiceOver what that round found.
    private(set) var isCheckingEveryApp = false

    func checkEveryAppAgain() {
        recheck?.cancel()
        rechecks += 1
        guard showsUpdates else {
            isCheckingEveryApp = false
            return
        }
        let round = rechecks
        isCheckingEveryApp = true
        recheck = Task {
            await checkForUpdates(apps, force: true)
            if round == rechecks { isCheckingEveryApp = false }
        }
    }

    /// Stops the round Rescan started, which `recheck` runs.
    func stopCheckingEveryApp() {
        recheck?.cancel()
        rechecks += 1
        isCheckingEveryApp = false
    }

    private func keepUnreadable(of scan: AppScan) {
        if unreadable != scan.unreadable { unreadable = scan.unreadable }
        if listOfFoldersUnreadable != scan.listOfFoldersUnreadable {
            listOfFoldersUnreadable = scan.listOfFoldersUnreadable
        }
        if whyListOfFoldersUnreadable != scan.whyListOfFoldersUnreadable {
            whyListOfFoldersUnreadable = scan.whyListOfFoldersUnreadable
        }
        if unreadableNeedsFullDiskAccess != scan.needsFullDiskAccess {
            unreadableNeedsFullDiskAccess = scan.needsFullDiskAccess
        }
    }

    /// Takes a new reading of the folders and returns the apps whose build changed. Drops whatever was cached
    /// about an app that is gone or a build that was replaced, so an app removed and installed again never
    /// shows the old copy's size or update status. Both `load()` and `refresh()` come through here.
    @discardableResult
    private func adopt(_ found: [InstalledApp], vanished: Set<URL>) -> [InstalledApp] {
        revealed = stillThere(revealed, beside: found, vanished: vanished)
        appsInATrash = Set(revealed.filter { TrashService.isInsideATrash($0.url) }.map(\.id))
        let listed = AppCatalog.sorted(found + revealed)
        let previous = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let changed = listed.filter { app in previous[app.id].map { !$0.isTheSameBuild(as: app) } ?? false }
        let present = Set(listed.map(\.id))
        IconCache.forget(previous.keys.filter { !present.contains($0) } + changed.map(\.url))
        apps = listed
        revision += 1
        matchHomebrewApps()

        let stale = Set(changed.map(\.id))
        let keeps = { (id: InstalledApp.ID) in present.contains(id) && !stale.contains(id) }
        sizes = sizes.filter { keeps($0.key) }
        unmeasured = unmeasured.filter(keeps)
        sharingStorage = sharingStorage.filter(keeps)
        updateStatuses = updateStatuses.filter { keeps($0.key) }
        lastUpdateChecks = lastUpdateChecks.filter { keeps($0.key) }
        updateFailures = updateFailures.filter { keeps($0.key) }
        if let selection, !present.contains(selection) { self.selection = nil }
        picked.formIntersection(present)

        // Forgets what was learned about a build that was replaced, including when to check it again.
        let recalled = memory.recalled(for: listed)
        if recalled != memory {
            memory = recalled
            UpdateMemoryStore.save(memory, to: defaults)
        }
        return changed
    }

    /// The revealed apps the new reading of the folders did not find, but for those `vanished` says are gone, which
    /// was read off the main thread: one revealed since then is still there, and so is one Homebrew is upgrading.
    private func stillThere(
        _ revealed: [InstalledApp],
        beside found: [InstalledApp],
        vanished: Set<URL>
    ) -> [InstalledApp] {
        let listed = Set(found.map(\.id))
        return revealed.filter { app in
            !listed.contains(app.id) && (!vanished.contains(app.url) || beingUpgraded.contains(app.id))
        }
    }

    /// Restores the update answers saved by earlier runs, for apps still at the build they describe.
    private func recall() {
        for app in apps {
            guard let remembered = remembered(app) else { continue }
            updateStatuses[app.id] = remembered.status
            if let checked = remembered.checked {
                lastUpdateChecks[app.id] = checked
            }
            if let failure = remembered.failure {
                updateFailures[app.id] = failure
            }
        }
        // Before Peel noted what it told of, the updates found earlier were told of as they were found.
        if !apps.isEmpty, defaults.object(forKey: SettingsKey.announcedUpdates) == nil {
            announced.note(appsWithUpdates, version: { updateStatuses[$0.id]?.version })
            defaults.set(announced.versions, forKey: SettingsKey.announcedUpdates)
        }
    }

    /// Measures the apps with no size yet. Each bundle needs a walk of every file, so sizes arrive after the list.
    /// A bundle that could not be measured is asked once more after `remeasureDelay`: a walk that ran out of time
    /// goes on, and its answer is kept for the next question.
    func loadSizes() async {
        await measure(apps.filter { sizes[$0.id] == nil })
        guard !unmeasured.isEmpty, (try? await Task.sleep(for: Self.remeasureDelay)) != nil else { return }
        await measure(apps.filter { unmeasured.contains($0.id) })
    }

    private static let remeasureDelay = Duration.seconds(30)

    private func measure(_ missing: [InstalledApp]) async {
        guard !missing.isEmpty else { return }
        let asked = Dictionary(missing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let measuring = measuring
        await withTaskGroup(of: (InstalledApp.ID, AppSize?).self) { group in
            var pending = missing.makeIterator()
            for _ in 0..<Self.concurrentSizeReads {
                guard let app = pending.next() else { break }
                _ = group.addTaskUnlessCancelled { (app.id, await measuring(app)) }
            }
            while let (id, measured) = await group.next() {
                // A walk given up because the list changed says nothing about the bundle, and a bundle replaced
                // while it was walked is another build, so neither answer is kept.
                if !Task.isCancelled, let app = asked[id],
                   apps.contains(where: { $0.id == id && $0.isTheSameBuild(as: app) }) {
                    if let measured {
                        sizes[id] = measured.freed
                        unmeasured.remove(id)
                        if measured.sharesStorage {
                            sharingStorage.insert(id)
                        } else {
                            sharingStorage.remove(id)
                        }
                    } else {
                        unmeasured.insert(id)
                    }
                }
                if !Task.isCancelled, let app = pending.next() {
                    _ = group.addTaskUnlessCancelled { (app.id, await measuring(app)) }
                }
            }
        }
    }

    func source(of app: InstalledApp) -> AppSource {
        AppSource.of(app, installedByHomebrew: homebrewApps[app.id] != nil)
    }

    func developer(of app: InstalledApp) -> String? {
        appDevelopers.developer(of: app, remembered: app.bundleIdentifier.flatMap(memory.developer(of:)))
    }

    var developers: [String] {
        AppDevelopers.offered(apps.compactMap(developer(of:)), chosen: selectedDeveloper)
    }

    private var appDevelopers: AppDevelopers {
        if let lastTeams, lastTeams.revision == revision { return lastTeams.developers }
        let developers = AppDevelopers(apps)
        lastTeams = (revision, developers)
        return developers
    }

    /// The cask this app was installed from, which is the name `brew upgrade` has to be given.
    func cask(for app: InstalledApp) -> HomebrewPackage? {
        homebrewApps[app.id]
    }

    func apps(of cask: HomebrewPackage) -> [InstalledApp] {
        appsOfCasks[cask.id] ?? []
    }

    func whyItCannotCheck(_ app: InstalledApp) -> CannotCheck {
        updateChecker.whyItCannotCheck(app, preference: updateSource, casks: casks)
    }

    func isUnused(_ app: InstalledApp) -> Bool {
        AppOrder.isUnused(app, forMonths: Self.unusedMonths)
    }

    /// The last answer of `visibleApps(matching:)`. This and the caches below are written while a view's
    /// body is evaluated, so they are kept out of Observation: a change there would trigger another update.
    @ObservationIgnored private var lastVisible: (key: VisibleKey, apps: VisibleApps)?
    @ObservationIgnored private var lastExcluded: (revision: Int, exclusions: Exclusions, ids: Set<InstalledApp.ID>)?
    @ObservationIgnored private var lastNames: (revision: Int, names: [String: String])?
    @ObservationIgnored private var lastTeams: (revision: Int, developers: AppDevelopers)?

    /// The apps the user excluded. Worked out again only when the apps or the exclusions change.
    func excludedIDs(by exclusions: Exclusions) -> Set<InstalledApp.ID> {
        if let lastExcluded, lastExcluded.revision == revision, lastExcluded.exclusions == exclusions {
            return lastExcluded.ids
        }
        let ids = Set(apps.filter(exclusions.excludesByName).map(\.id))
        lastExcluded = (revision, exclusions, ids)
        return ids
    }

    private struct VisibleKey: Hashable {
        let revision: Int
        let lastOpened: Int
        let updates: Int
        let showsUpdates: Bool
        let sizes: Int
        let homebrew: Int
        let sort: AppSort
        let sources: Set<AppSource>
        let developer: String?
        let showsOnlyUnused: Bool
        let searchText: String
    }

    /// The apps the list shows. Those with an update waiting are split out and drawn first, since a badge
    /// alone is easy to miss in a long list. Both parts keep the chosen sort.
    ///
    /// The answer is cached until one of its inputs changes, so a size or an update status arriving doesn't
    /// filter and sort the whole list again.
    func visibleApps(matching searchText: String) -> VisibleApps {
        let key = VisibleKey(
            revision: revision,
            lastOpened: lastOpenedRevision,
            updates: updatesRevision,
            showsUpdates: showsUpdates,
            sizes: sort == .size ? sizesRevision : 0,
            homebrew: sources.isEmpty ? 0 : homebrewAppsRevision,
            sort: sort,
            sources: sources,
            developer: selectedDeveloper,
            showsOnlyUnused: showsOnlyUnused,
            searchText: searchText
        )
        if let lastVisible, lastVisible.key == key { return lastVisible.apps }
        let answer = visible(matching: searchText)
        lastVisible = (key, answer)
        return answer
    }

    private func visible(matching searchText: String) -> VisibleApps {
        let filter = AppListFilter(
            text: searchText, sources: sources, developer: selectedDeveloper, onlyUnused: showsOnlyUnused
        )
        let result = apps.filter {
            filter.keeps($0, source: source(of: $0), developer: developer(of: $0), isUnused: isUnused($0))
        }

        var waiting: [InstalledApp] = []
        var rest: [InstalledApp] = []
        for app in sorted(result) {
            // An update found while a round runs moves its row up once the round ends, not under the pointer.
            if hasUpdate(app), heldUpdates?.contains(app.id) ?? true {
                waiting.append(app)
            } else {
                rest.append(app)
            }
        }
        return VisibleApps(waiting: waiting, rest: rest)
    }

    private func sorted(_ apps: [InstalledApp]) -> [InstalledApp] {
        switch sort {
        case .name:
            apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .size:
            AppOrder.sortedBySize(apps, sizes: sizes, unmeasured: unmeasured)
        case .lastOpened:
            AppOrder.sorted(apps) { $0.lastUsedDate ?? .distantPast }
        case .dateAdded:
            AppOrder.sorted(apps) { $0.dateAdded ?? .distantPast }
        }
    }

    /// Checks the apps in `targets` that are due, and schedules when each is due next.
    ///
    /// `force` checks every target that isn't ignored, whatever the schedule says. It is for checks the user
    /// asked for, and for bundles that changed on disk, which are not the build the last answer described.
    func checkForUpdates(_ targets: [InstalledApp], force: Bool = false) async {
        // Read here, where every caller passes. Settings promises that with this off, Peel contacts nothing on
        // its own, so even Rescan on an app's page only rescans files.
        guard showsUpdates else { return }
        // What Homebrew says lasts only a day after its last check, so its casks decide again in every round.
        applyHomebrewStatuses()
        let now = Date.now
        let isFirstRound = !force && !hasAskedSinceLaunch && !targets.isEmpty
        if isFirstRound { hasAskedSinceLaunch = true }
        // An app is checked on a schedule kept by its identifier, so an app with none is left to Homebrew's answer.
        let wanted = targets.filter { app in
            guard app.bundleIdentifier != nil, isAskedAboutUpdates(app) else { return false }
            guard !force else { return true }
            // An app shown from outside the app folders, by a link, Finder, or the Dock, is asked about only when the
            // person asks: it may be a download that was never installed.
            guard !revealed.contains(where: { $0.id == app.id }) else { return false }
            // Already being checked by another round: a second answer could double the wait for the next check.
            guard !appsCheckingForUpdates.contains(app.id) else { return false }
            // An update whose notes are still to be asked for is checked now rather than on its next turn.
            let notesWait = releaseNotes.asks(about: updateStatuses[app.id], of: app, with: updatePreferences)
            let saved = remembered(app)
            let isDue = saved?.schedule.isDue(at: now) ?? true
            return isDue || notesWait || isFirstRound && saved?.isADayOld(at: now) == true
        }
        // The list's own entry, not the caller's: a page that was open through an upgrade still holds the old build.
        .map { app in apps.first { $0.id == app.id } ?? app }
        guard !wanted.isEmpty else { return }
        // With no network at all, each request would wait out its whole time, and nothing is learned of any app, so the
        // first round that asks about answers a day old is still to come.
        guard await updateChecker.canReachTheNetwork() else {
            if isFirstRound { hasAskedSinceLaunch = false }
            return
        }
        let asked = Dictionary(wanted.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let round = updateRounds.begin(wanted.map(\.id))
        // However the round ends, no app is left marked as being checked by it.
        defer { updateRounds.end(round) }
        let checker = updateChecker
        let preference = updateSource
        let casks = casks
        let notesBefore = releaseNotes
        let repliesBefore = checker.serverReplies

        @MainActor func take(
            _ answer: UpdateAnswer, of id: InstalledApp.ID, came: ContinuousClock.Instant
        ) -> ReleaseNotesQuestion? {
            // The answer describes the build that was asked about, which may have been replaced since.
            guard let app = asked[id], apps.contains(where: { $0.id == id && $0.isTheSameBuild(as: app) }) else {
                return nil
            }
            if let later = answerArrivals[id], later > came { return nil }
            answerArrivals[id] = came
            let kept = answer.following(updateStatuses[id])
            // Homebrew's answer stands in for the app's own only where it is the status kept.
            let standsInFor = kept == answer.status ? answer.standsInFor : nil
            // Homebrew may have been read again while this answer was on its way: its casks decide where they can.
            let shown = casks == self.casks
                ? kept
                : checker.statusWithoutAsking(
                    for: app, preference: preference, casks: self.casks, known: standsInFor ?? kept
                ) ?? kept
            // Any write redraws the whole Applications list, so an answer that changes nothing is not written.
            if updateStatuses[id] != shown {
                updateStatuses[id] = shown
            }
            if answer.status != .failed {
                lastUpdateChecks[id] = .now
            }
            if updateFailures[id] != answer.failure {
                updateFailures[id] = answer.failure
            }
            guard let identifier = app.bundleIdentifier else { return nil }
            let before = remembered(app)
            memory.keep(UpdateMemory(
                status: kept,
                // A feed that failed is asked again on its own count, even where Homebrew answered in its place.
                schedule: UpdateSchedule.next(
                    after: answer.standsInFor ?? answer.status, following: before?.schedule
                ),
                checked: answer.status == .failed ? before?.checked : .now,
                describing: app,
                developer: answer.developer ?? memory.developer(of: identifier),
                standsInFor: standsInFor,
                isNotListed: answer.isNotListed,
                failure: answer.failure
            ), for: app)
            // Only an answer that found this update can say what is new in it; a failed one keeps what was known.
            guard case .updateAvailable(let version, _, _, _) = kept, answer.status == kept else { return nil }
            if let notes = answer.notes {
                releaseNotes.record(.found(notes), of: identifier, version: version)
            } else if releaseNotes.asks(about: kept, of: app, with: updatePreferences, force: force) {
                return ReleaseNotesQuestion(app: app, answer: answer, version: version)
            }
            return nil
        }
        let held = HeldAnswers(every: answersWrittenEvery) { [self] answers in
            // Once the update source changed, what the round heard is about the old one.
            guard updateRounds.isCurrent(round) else { return [] }
            return answers.compactMap { take($0.answer, of: $0.id, came: $0.came) }
        }

        await withTaskGroup(of: (InstalledApp.ID, UpdateAnswer).self) { group in
            var pending = wanted.makeIterator()
            var unreached: [HeldAnswers.Answer] = []
            @MainActor func askNext() {
                guard showsUpdates, let app = pending.next() else { return }
                // A stopped round asks nothing more: what it didn't ask keeps its mark and isn't being checked.
                if let identifier = app.bundleIdentifier, checksCutShort.remove(identifier) != nil {
                    if group.addTaskUnlessCancelled(operation: { (app.id, UpdateAnswer(status: .failed)) }) {
                        rememberChecks()
                    } else {
                        checksCutShort.insert(identifier)
                    }
                    return
                }
                app.bundleIdentifier.map { noteChecking($0, isChecking: true) }
                let earlier = updateStatuses[app.id]
                let notListedBefore = remembered(app)?.isNotListed == true
                let isAsked = group.addTaskUnlessCancelled {
                    let answer = await checker.answer(
                        for: app, preference: preference, casks: casks,
                        earlier: earlier, notListedBefore: notListedBefore
                    )
                    return (app.id, answer)
                }
                if !isAsked { app.bundleIdentifier.map { noteChecking($0, isChecking: false) } }
            }
            for _ in 0..<Self.concurrentUpdateChecks {
                askNext()
            }
            while case let (id, answer)? = await group.next() {
                asked[id]?.bundleIdentifier.map { noteChecking($0, isChecking: false) }
                // The update source changed since this round began, and the round that change started answers now.
                guard updateRounds.answered(id, in: round) else {
                    group.cancelAll()
                    continue
                }
                // Whatever comes of this answer, the next app is asked, so one that left the list costs no place.
                askNext()
                // In a canceled round every pending request ends as a failure. Recording those would erase
                // what was known and put off the next check for hours, and so would recording a check made while
                // this Mac wasn't online, which leaves the app due at the next round.
                guard !Task.isCancelled, !answer.wasOffline else { continue }
                if answer.reachedNoServer {
                    unreached.append((id, answer, .now))
                } else {
                    held.add((id, answer, .now))
                }
            }
            held.writeNow()
            // With no server answering at all the fault is this Mac's network, and nothing was learned of any app.
            guard !Task.isCancelled, checker.serverReplies > repliesBefore else { return }
            held.writeNow(adding: unreached)
        }
        guard !Task.isCancelled, updateRounds.isCurrent(round) else { return }
        UpdateMemoryStore.save(memory, to: defaults)
        await ask(held.questions, checker: checker)
        var waiting: [String: String] = [:]
        for app in apps {
            if let version = updateStatuses[app.id]?.version, let identifier = app.bundleIdentifier {
                waiting[identifier] = version
            }
        }
        releaseNotes.keep(only: waiting)
        if releaseNotes != notesBefore {
            await releaseNotesStore.save(releaseNotes)
        }
    }

    /// What is new in the update `app` is waiting for, when it is known.
    func releaseNotes(of app: InstalledApp) -> ReleaseNotes? {
        guard let identifier = app.bundleIdentifier else { return nil }
        return updateStatuses[app.id]?.version.flatMap { releaseNotes.notes(of: identifier, version: $0) }
    }

    /// What is known of the notes of the update `app` is waiting for.
    func releaseNotesStanding(of app: InstalledApp) -> ReleaseNotesMemory.Standing {
        guard let identifier = app.bundleIdentifier, let version = updateStatuses[app.id]?.version else {
            return .notAskedYet
        }
        return releaseNotes.standing(of: identifier, version: version)
    }

    /// An update whose answer did not say what is new in it.
    private struct ReleaseNotesQuestion: Sendable {
        let app: InstalledApp
        let answer: UpdateAnswer
        let version: String
    }

    /// The answers a round has had and not yet written, written together once `every` has passed since the first of
    /// them came, or when the round ends.
    @MainActor private final class HeldAnswers {
        typealias Answer = (id: InstalledApp.ID, answer: UpdateAnswer, came: ContinuousClock.Instant)

        private(set) var questions: [ReleaseNotesQuestion] = []
        private var held: [Answer] = []
        private var timer: Task<Void, Never>?
        private let every: Duration
        private let write: @MainActor ([Answer]) -> [ReleaseNotesQuestion]

        init(every: Duration, write: @escaping @MainActor ([Answer]) -> [ReleaseNotesQuestion]) {
            self.every = every
            self.write = write
        }

        func add(_ answer: Answer) {
            held.append(answer)
            guard timer == nil else { return }
            timer = Task { [weak self, every] in
                do { try await Task.sleep(for: every) } catch { return }
                self?.writeNow()
            }
        }

        func writeNow(adding answers: [Answer] = []) {
            timer?.cancel()
            timer = nil
            let due = held + answers
            held = []
            if !due.isEmpty { questions += write(due) }
        }
    }

    private func noteChecking(_ identifier: String, isChecking: Bool) {
        if isChecking {
            beingChecked.insert(identifier)
        } else {
            beingChecked.remove(identifier)
        }
        rememberChecks()
    }

    /// Keeps where the next launch reads them the apps being checked and those whose check Peel's last stop cut short
    /// that no round has answered yet. A check under way as Peel quits didn't stop it.
    private func rememberChecks(asPeelQuits: Bool = false) {
        let kept = asPeelQuits ? checksCutShort : beingChecked.union(checksCutShort)
        if kept.isEmpty {
            defaults.removeObject(forKey: SettingsKey.updatesBeingChecked)
        } else {
            defaults.set(kept.sorted(), forKey: SettingsKey.updatesBeingChecked)
        }
    }

    /// Asks the app's own addresses for the notes the round's answers did not carry, a few at a time.
    private func ask(_ questions: [ReleaseNotesQuestion], checker: UpdateChecker) async {
        await withTaskGroup(of: (ReleaseNotesQuestion, ReleaseNotesLookup).self) { group in
            var pending = questions.makeIterator()
            @MainActor func askNext() {
                guard showsUpdates, let question = pending.next() else { return }
                group.addTask { (question, await checker.releaseNotes(for: question.app, answer: question.answer)) }
            }
            for _ in 0..<Self.concurrentUpdateChecks {
                askNext()
            }
            while let (question, lookup) = await group.next() {
                // A stopped round's requests end without an answer, which would put the notes off for hours.
                guard !Task.isCancelled else { continue }
                if let identifier = question.app.bundleIdentifier {
                    releaseNotes.record(lookup, of: identifier, version: question.version)
                }
                askNext()
            }
        }
    }

    /// The user's update settings as one value. The command line reads the same settings from the same keys,
    /// so the app and `peel` can't disagree about what is waiting.
    var updatePreferences: UpdatePreferences {
        UpdatePreferences(
            source: updateSource,
            ignoredApps: ignoredApps,
            skippedVersions: skippedVersions
        )
    }

    /// Whether Peel looks for updates of the apps and shows them. While Check for app updates is off it asks nobody and
    /// shows none, and what it knew shows again once it is on.
    var showsUpdates: Bool { updateChecks.isOn }

    /// Whether an update is waiting for `app`. An ignored app has none, and neither has one whose waiting
    /// version was skipped. The list, the menu bar, and the notification all ask this, so they always agree.
    /// Peel's own updates are Sparkle's (`PeelUpdater`).
    func hasUpdate(_ app: InstalledApp) -> Bool {
        showsUpdates && !app.isPeelItself && updatePreferences.isWaiting(updateStatuses[app.id], for: app)
    }

    /// The answer about `app`'s updates that its page shows: an update the user muted is not announced again.
    func shownUpdateStatus(of app: InstalledApp) -> UpdateStatus? {
        // A web app updates with its website, so there is nothing to check, and nothing is said.
        guard showsUpdates, !app.isPeelItself, app.webApp == nil else { return nil }
        return updatePreferences.shownStatus(updateStatuses[app.id], for: app)
    }

    /// The apps the reading of the folders found, without those shown on the list from elsewhere: what is installed,
    /// as `peel inventory` lists it.
    var installedApps: [InstalledApp] {
        apps.filter { app in !revealed.contains { $0.id == app.id } }
    }

    /// The installed apps with an update waiting, which the menu bar, its notification and the list's summary count.
    /// An app shown from elsewhere keeps its update on its row and its page.
    var appsWithUpdates: [InstalledApp] { installedApps.filter(hasUpdate) }

    /// The apps the menu bar item and its panel count. They follow `hasUpdate(_:)`, but while a round of checks runs
    /// they are the ones from when the round began.
    var menuBarUpdates: [InstalledApp] {
        guard showsUpdates else { return [] }
        guard let heldUpdates else { return appsWithUpdates }
        return installedApps.filter { heldUpdates.contains($0.id) }
    }

    var menuBarUpdateCount: Int { menuBarUpdates.count }

    /// The installed apps whose waiting update no notification has named, which then count as named
    /// (`AnnouncedUpdates`), kept across launches. None while Check for app updates is off.
    func updatesToAnnounce(canTell: Bool) -> [InstalledApp] {
        let new = announced.takeNew(
            appsWithUpdates,
            version: { updateStatuses[$0.id]?.version },
            whileChecking: !appsCheckingForUpdates.isEmpty,
            checksAreOn: showsUpdates,
            canTell: canTell
        )
        if !new.isEmpty {
            defaults.set(announced.versions, forKey: SettingsKey.announcedUpdates)
        }
        return new
    }

    var updateSource: UpdateSource {
        UpdateSource(rawValue: defaults.string(forKey: SettingsKey.updateSource) ?? "") ?? .automatic
    }

    /// Forgets every update answer and schedule, then checks every app again. The answers shown were found
    /// under the old source, and the badge would explain them in terms of the new one.
    func updateSourceChanged() async {
        updateRounds.sourceChanged()
        updateStatuses = [:]
        lastUpdateChecks = [:]
        updateFailures = [:]
        memory = UpdateMemories()
        UpdateMemoryStore.save(memory, to: defaults)
        await checkForUpdates(apps, force: true)
    }

    func isIgnored(_ app: InstalledApp) -> Bool {
        updatePreferences.isIgnored(app)
    }

    func isInATrash(_ app: InstalledApp) -> Bool {
        appsInATrash.contains(app.id)
    }

    func setIgnored(_ isIgnored: Bool, for app: InstalledApp) {
        var references = ignoredApps
        if isIgnored {
            references.insert(app.reference)
        } else {
            references.remove(app.reference)
        }
        ignoredApps = references
        defaults.set(Array(references).sorted(), forKey: SettingsKey.ignoredUpdateApps)
    }

    func skippedVersion(for app: InstalledApp) -> String? {
        skippedVersions[app.reference]
    }

    func skip(version: String, for app: InstalledApp) {
        skippedVersions[app.reference] = version
        defaults.set(skippedVersions, forKey: SettingsKey.skippedUpdateVersions)
    }

    /// Undoes both a skipped version and "never check this app", by `InstalledApp.reference`: what was muted may not
    /// be installed anymore, and then there is no `InstalledApp` to name it with.
    func unmute(_ reference: String) {
        ignoredApps.remove(reference)
        skippedVersions.removeValue(forKey: reference)
        defaults.set(ignoredApps.sorted(), forKey: SettingsKey.ignoredUpdateApps)
        defaults.set(skippedVersions, forKey: SettingsKey.skippedUpdateVersions)
    }

    struct Upgrade {
        /// The app as the upgrade left it.
        let app: InstalledApp
        let ending: HomebrewLibrary.CommandResult.Ending

        /// Nil where the new version beside the name of the app already says that the upgrade worked.
        init?(of before: InstalledApp, to after: InstalledApp, ending: HomebrewLibrary.CommandResult.Ending) {
            let showsANewVersion = after.versionItRuns != nil && after.versionItRuns != before.versionItRuns
            guard ending != .finished || !showsANewVersion else { return nil }
            app = after
            self.ending = ending
        }
    }

    /// How the last upgrade of `app` went, while `app` is still the build it left.
    func upgrade(of app: InstalledApp) -> Upgrade? {
        upgrades[app.id].flatMap { $0.app.isTheSameBuild(as: app) ? $0 : nil }
    }

    func record(_ upgrade: Upgrade?, of app: InstalledApp) {
        upgrades[app.id] = upgrade
    }

    /// True once casks came from a reading of Homebrew that says of every app whether it installed it.
    private(set) var hasMatchedHomebrew = false
    /// Whether `cask(for:)` answers for every app listed: the apps were read, and matched to such a reading. Until
    /// then an app Homebrew installed may still look like one it didn't.
    var knowsHomebrewsApps: Bool { hasLoaded && hasMatchedHomebrew }

    /// Called whenever Homebrew is read again. Apps are matched to casks again only when the casks changed, since
    /// `adopt` already does it when the apps change, and matching holds the main thread. `knowsItsOwnApps` is true
    /// when `packages` says of every app whether Homebrew installed it, and not while Homebrew could not be read.
    func loadHomebrewCasks(_ packages: [HomebrewPackage], knowsItsOwnApps: Bool) {
        let casks = packages.filter { $0.kind == .cask }
        if casks != self.casks {
            self.casks = casks
            matchHomebrewApps()
        }
        if knowsItsOwnApps {
            forgetUpdatesHomebrewNoLongerOffers()
            hasMatchedHomebrew = true
        }
        applyHomebrewStatuses()
    }

    /// Forgets an update Homebrew reported and no longer reports, for an app it no longer counts as its own or lists in
    /// its catalog, or whose cask is no longer behind, saved answer included, so the app is due and its own feed
    /// answers at the next round. One that stands in for the app's own source is decided again from that source's
    /// answer instead.
    private func forgetUpdatesHomebrewNoLongerOffers() {
        let outlived = Set(apps.filter { app in
            guard let status = updateStatuses[app.id], remembered(app)?.standsInFor == nil else { return false }
            let homebrew = homebrewApps[app.id] == nil && !appsInTheCatalog.contains(app.id)
                ? nil : updateChecker.homebrewStatus(for: app, casks: casks)
            return !status.holds(whileHomebrewSays: homebrew)
        }.map(\.id))
        guard !outlived.isEmpty else { return }
        updateStatuses = updateStatuses.filter { !outlived.contains($0.key) }
        lastUpdateChecks = lastUpdateChecks.filter { !outlived.contains($0.key) }
        updateFailures = updateFailures.filter { !outlived.contains($0.key) }
        for app in apps where outlived.contains(app.id) {
            memory.forget(app)
        }
        UpdateMemoryStore.save(memory, to: defaults)
    }

    /// Shows what a check would answer without asking a server, for each app Homebrew installed or lists in its
    /// catalog, or answers for in place of its own source. Reading Homebrew costs no network request, so this doesn't
    /// wait for the update schedule, and Applications agrees with the Homebrew page.
    private func applyHomebrewStatuses() {
        let preference = updateSource
        for app in apps where isAskedAboutUpdates(app) {
            let saved = remembered(app)
            guard homebrewApps[app.id] != nil || appsInTheCatalog.contains(app.id) || saved?.standsInFor != nil
            else { continue }
            let decided = updateChecker.statusWithoutAsking(
                for: app, preference: preference, casks: casks, known: saved.map { $0.standsInFor ?? $0.status }
            )
            guard let decided, decided != updateStatuses[app.id] else { continue }
            updateStatuses[app.id] = decided
        }
    }

    /// The answer saved for `app`, while it is about the build installed.
    private func remembered(_ app: InstalledApp) -> UpdateMemory? {
        memory.entry(for: app)
    }

    /// Whether update checks ask about `app`. Never about Peel's own copies, which Sparkle keeps current, checking
    /// the one running, nor about a web app, nor an app the user told Peel never to check or a copy in a Trash.
    private func isAskedAboutUpdates(_ app: InstalledApp) -> Bool {
        !app.isPeelItself && app.webApp == nil && !isIgnored(app) && !appsInATrash.contains(app.id)
    }

    private func matchHomebrewApps() {
        let casks = casks
        let matched = Dictionary(uniqueKeysWithValues: apps.compactMap { app in
            CaskEvidence.installedCask(for: app, in: casks).map { (app.id, $0) }
        })
        if Set(matched.keys) != Set(homebrewApps.keys) { homebrewAppsRevision += 1 }
        homebrewApps = matched
        appsInTheCatalog = Set(apps.filter { app in
            homebrewApps[app.id] == nil && UpdateChecker.catalogCask(for: app, in: casks) != nil
        }.map(\.id))
        groupHomebrewApps()
    }

    private func groupHomebrewApps() {
        appsOfCasks = Dictionary(grouping: apps.filter { homebrewApps[$0.id] != nil }) { homebrewApps[$0.id]?.id ?? "" }
    }

    /// Records the team that signs each app, and keeps the apps whose team changed. The registry reports each
    /// change again on every launch until the user acknowledges it.
    func checkSigningTeams() async {
        let outcome = await teamRegistry.check(apps)
        teamChanges = Dictionary(
            outcome.changes.map { ($0.bundleIdentifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        teamRecordProblem = outcome.problem
    }

    func checkSigningTeamsAgainIfNotRecorded() async {
        if teamRecordProblem != nil { await checkSigningTeams() }
    }

    func acknowledgeTeamChange(for app: InstalledApp) async {
        guard let identifier = app.bundleIdentifier else { return }
        teamChanges.removeValue(forKey: identifier)
        if let problem = await teamRegistry.acknowledge(identifier) {
            teamRecordProblem = problem
        }
    }

    /// Keeps a record of signers that cannot be read beside a new one, and records who signs each app now.
    @discardableResult
    func startTeamRecordOver() async -> StartOver {
        let answer = await teamRegistry.startOver()
        if case .couldNotSetAside = answer {} else { await checkSigningTeams() }
        return answer
    }

    var teamRecordFile: URL { teamRegistry.url }

    /// Shows the apps something outside the list asked for: a link, the Finder item, a drop. It waits for the first
    /// reading of the apps, since a page scanned before it knows no other app and would take their files for its own.
    @discardableResult
    func revealRequested(_ urls: [URL]) async -> Bool {
        await load()
        return await reveal(urls)
    }

    /// Shows apps from anywhere, one as the chosen row, several as the batch, beside those Peel never moves. The first
    /// it could not read is left in `couldNotShow`, and false means it read none.
    @discardableResult
    func reveal(_ urls: [URL]) async -> Bool {
        revealsAsked += 1
        let asked = revealsAsked
        var chosen: Set<InstalledApp.ID> = []
        var unread: [CouldNotShow] = []
        for url in urls {
            switch await AppCatalog.requested(url, among: apps) {
            case .listed(let app): chosen.insert(app.id)
            case .read(let app): chosen.insert(await listedFromElsewhere(app))
            case .unreadable(let reason): unread.append(CouldNotShow(url: url, reason: reason))
            }
        }
        if let first = unread.first {
            couldNotShow = first
        }
        guard let first = chosen.first else { return false }
        let batch = chosen.count == 1 ? [] : apps(chosen)
        let staying = Self.neverMoved(batch, await askWhoRemoves(batch))
        // A request that ends late gives way to a newer one already shown.
        guard asked > newestRevealShown else { return true }
        newestRevealShown = asked
        if chosen.count == 1 {
            selection = first
        } else {
            picked = chosen.subtracting(staying)
            askedWithTheBatch = staying
            selection = nil
        }
        return true
    }

    /// Lists an app something outside the list asked for, and returns it.
    private func listedFromElsewhere(_ app: InstalledApp) async -> InstalledApp.ID {
        // Its page shows at once, so its icon is built first, or the page would start with any app's icon.
        await IconCache.warm([app.url])
        let vanished = await AppCatalog.gone(revealed.map(\.url))
        // Checked again, since two drops of the same bundle can both get this far before either is listed.
        if !apps.contains(where: { $0.id == app.id }) {
            revealed.append(app)
            adopt(apps.filter { listed in !revealed.contains { $0.id == listed.id } }, vanished: vanished)
        }
        return app.id
    }

    @concurrent
    nonisolated static func inspect(_ url: URL) async -> InstalledApp? {
        AppInspector.inspect(url)
    }

    /// The name of the app `reference` names (`InstalledApp.reference`): the listed app's, or the one Finder shows
    /// for an app macOS knows elsewhere by that identifier, such as a helper or a Nightly build on another disk. The
    /// reference itself when macOS knows none.
    func name(forReference reference: String) -> String {
        if lastNames?.revision != revision {
            lastNames = (
                revision,
                Dictionary(apps.map { ($0.reference, $0.name) }, uniquingKeysWith: { first, _ in first })
            )
        }
        if let name = lastNames?.names[reference] { return name }
        let name = AppInspector.knownName(forBundleIdentifier: reference)
        lastNames?.names[reference] = name
        return name
    }

    /// Whether Peel has listed the app at `url`, now or before, by its identifier. The memory of apps keeps those that
    /// left, so the answer doesn't depend on whether the list was read again since the app went.
    func hasListed(_ url: URL) async -> Bool {
        guard let identifier = AppInspector.inspect(url)?.bundleIdentifier?.lowercased() else { return false }
        if apps.contains(where: { $0.bundleIdentifier?.lowercased() == identifier }) { return true }
        return await appMemory.load().contains { $0.bundleIdentifier.lowercased() == identifier }
    }
}

/// Rescan's work: the reading of the folders, and then the round of checks it starts.
extension AppLibrary: StoppableWork {
    var isRunning: Bool { scanRun.isRunning || isCheckingEveryApp }
    var saysItRuns: Bool { scanRun.saysItRuns || isCheckingEveryApp }

    func stop() {
        scanRun.stop()
        stopCheckingEveryApp()
    }
}

/// What `AppLibrary.reveal` couldn't show, and why.
struct CouldNotShow: Equatable {
    let url: URL
    let reason: AppInspector.Unreadable
}
