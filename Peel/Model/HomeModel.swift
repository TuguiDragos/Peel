import AppKit
import FinderSync
import Foundation
import Observation
import PeelCore
import ServiceManagement
import UserNotifications

@Observable
final class HomeModel {
    enum Permission: String, CaseIterable, Identifiable {
        case fullDiskAccess
        case helper
        case appManagement
        case notifications
        case finderExtension
        case openAtLogin
        case commandLine

        var id: String { rawValue }

        var isRequired: Bool {
            switch self {
            case .fullDiskAccess, .helper, .appManagement: true
            case .notifications, .finderExtension, .openAtLogin, .commandLine: false
            }
        }

        init(_ subject: PermissionStep.Subject) {
            self = switch subject {
            case .fullDiskAccess: .fullDiskAccess
            case .helper: .helper
            case .appManagement: .appManagement
            }
        }

        var title: LocalizedStringResource {
            switch self {
            case .fullDiskAccess: "Full Disk Access"
            case .helper: "Helper"
            case .appManagement: "App Management"
            case .notifications: "Notifications"
            case .finderExtension: "Finder Extension"
            case .openAtLogin: "Open Peel at Login"
            case .commandLine: "Command-Line Tool"
            }
        }

        var detail: LocalizedStringResource {
            switch self {
            case .fullDiskAccess: "Lets Peel look inside the Trash and the private folders where apps keep their data. Without it, Peel can’t find everything an app leaves behind."
            case .helper: "Moves the leftovers that sit in folders only an administrator can change. macOS asks you to approve it once, in Login Items & Extensions."
            case .appManagement: "macOS stops an app from moving an app by another developer to the Trash unless you allow it. Without this, macOS may refuse to move an app, and Peel then leaves the files of that app where they are too."
            case .notifications: "Tells you about app updates and Homebrew upgrades and, if you turn them on in Settings, about apps you move to the Trash and a disk that is almost full."
            case .finderExtension: "Adds Uninstall with Peel to the menu you get when you Control-click an app in Finder."
            case .openAtLogin: "Starts Peel when you log in. “Watch the Trash” works only while Peel is running."
            case .commandLine: "Lets you uninstall apps and clear leftovers, caches, and duplicates from Terminal."
            }
        }

        var symbol: String {
            switch self {
            case .fullDiskAccess: "internaldrive"
            case .helper: "lock.shield"
            case .appManagement: "square.grid.2x2"
            case .notifications: "bell.badge"
            case .finderExtension: "cursorarrow.click.2"
            case .openAtLogin: "power"
            case .commandLine: "terminal"
            }
        }
    }

    enum State: Hashable {
        case on
        case off
        case missing
        case pending
        /// Only an administrator can set it up, so this account has nothing to do here.
        case notThisAccount
        /// The helper's row until the helper is first checked, which can take the whole of the check's wait.
        case checking

        var isMissing: Bool { self == .missing }
    }

    /// The install command runs `sudo`, which only an administrator can use, so a standard account has nothing to run.
    static func commandLineState(isOnThePath: Bool, isAdministrator: Bool) -> State {
        isOnThePath ? .on : isAdministrator ? .off : .notThisAccount
    }

    private static let appManagementKey = "appManagementState"
    private static let refusedAppKey = "appManagementRefusedApp"
    private static let refusedOnKey = "appManagementRefusedOn"
    private static let modelNameKey = "modelName."
    private static let helperStillWaitingKey = "helperStillWaitingSince"

    let helper: HelperModel
    private(set) var device: DeviceInfo?
    /// The Finder extension is on, but macOS runs the one inside another copy of Peel, so this copy reads it as off.
    private(set) var isFinderExtensionFromAnotherCopy = false
    private let refreshes = OneRunAtATime()
    private var found: [Permission: State] = [:]
    private(set) var notificationStatus: UNAuthorizationStatus = .notDetermined
    private(set) var appManagement: AccessState = .unknown
    /// The App Management state a removal revealed since Peel opened. That answer came from macOS itself,
    /// weighing everything, including the signature the permission was given to, so it outranks the privacy
    /// database.
    private var appManagementSeenThisLaunch: AccessState?
    /// The app macOS refused to move for want of App Management, and the day, while that refusal stands. Nil for one
    /// recorded before Peel kept them.
    private(set) var appManagementRefusal: AppManagementRefusal?
    /// How many times System Settings had come forward when macOS refused, while the refusal stands.
    private var systemSettingsShowsAtRefusal: Int?
    /// Full Disk Access only applies to a new process, so Peel offers to reopen itself.
    private(set) var needsRelaunchForFullDiskAccess = false
    private(set) var fullDiskAccess = AccessState.unknown
    /// Whether System Settings had come forward since Peel started when Full Disk Access was last read, so a step
    /// that follows a visit there is decided from a reading taken after it.
    private var systemSettingsCameForwardAtRead = false
    /// When Home first read the helper still waiting after System Settings came forward, kept across a restart.
    private var helperStillWaitingSince: Date?
    /// The wait of this run of Peel that `helperStillWaitingSince` belongs to, nil for one kept from an earlier run.
    private var helperStillWaitingFor: Date?
    private let bootedAt: Date?
    /// When the install command was copied from Home, until a reading of Home begun after that.
    private(set) var commandCopiedAt: Date?
    /// Peel could not open a fresh copy of itself, so it stayed.
    var couldNotRelaunch = false
    /// False until the first check finishes. Until then no state is shown, so the panel never flashes a wrong one. The
    /// helper's row is checked apart and says so until its own answer.
    private(set) var hasChecked = false
    private let frontmost: FrontmostApp
    private let defaults: UserDefaults
    private let readsFinderExtension: FinderExtensionReads
    private let finderExtension: SlowQuestion<Bool>
    private var waitsForTheFinderExtension = false
    private let readsFullDiskAccess: @Sendable () async -> AccessState
    private let readsModelName: @Sendable () async -> String?
    private let readsNotifications: @Sendable () async -> UNAuthorizationStatus
    /// The release of macOS the steps are for, which decides them and their words alike.
    let release: PermissionStep.Release
    private var hasAskedForTheModelName = false
    typealias FinderExtensionReads = (
        isEnabled: @Sendable () -> Bool, runsFromAnotherCopy: @Sendable () async -> Bool
    )
    static let finderExtensionWait: TimeInterval = 2

    /// The login item Settings switches too, so Home shows each change as it lands.
    let loginItem: LoginItem

    init(
        helper: HelperModel,
        loginItem: LoginItem = .ofTheMainApp(),
        defaults: UserDefaults = PeelPreferences.store,
        frontmost: FrontmostApp = .shared,
        readsFinderExtension: FinderExtensionReads = (
            isEnabled: { isFinderExtensionEnabled() },
            runsFromAnotherCopy: { await finderExtensionRunsFromAnotherCopy() }
        ),
        readsFullDiskAccess: @escaping @Sendable () async -> AccessState = { await FullDiskAccess.state() },
        readsModelName: @escaping @Sendable () async -> String? = { await DeviceInfo.marketingName() },
        readsNotifications: @escaping @Sendable () async -> UNAuthorizationStatus = {
            await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        },
        release: PermissionStep.Release = .running,
        bootedAt: Date? = SystemBoot.date
    ) {
        self.helper = helper
        self.loginItem = loginItem
        self.defaults = defaults
        self.frontmost = frontmost
        self.readsFinderExtension = readsFinderExtension
        finderExtension = SlowQuestion(readsFinderExtension.isEnabled)
        self.readsFullDiskAccess = readsFullDiskAccess
        self.readsModelName = readsModelName
        self.readsNotifications = readsNotifications
        self.release = release
        self.bootedAt = bootedAt
        helperStillWaitingSince = defaults.object(forKey: Self.helperStillWaitingKey) as? Date
        let stored = AccessState(stored: defaults.string(forKey: Self.appManagementKey))
        appManagement = stored == .missing ? .unknown : stored
        if stored == .missing, let app = defaults.string(forKey: Self.refusedAppKey),
           let day = defaults.object(forKey: Self.refusedOnKey) as? Date {
            appManagementRefusal = AppManagementRefusal(app: app, day: day)
        }
    }

    /// What each row shows. The helper's row is the helper model's, as it changes, from Home's first read on.
    var states: [Permission: State] {
        var states = found
        if hasChecked {
            states[.helper] = helperState
        }
        states[.openAtLogin] = loginItem.status.map { $0 == .enabled ? .on : .off } ?? .checking
        return states
    }

    /// The one step Home asks of the person now, or nil until the first check and when nothing is asked.
    var step: PermissionStep? {
        guard hasChecked else { return nil }
        return PermissionStep(readings, on: release)
    }

    /// The step the helper asks for, in the words of Home, for Settings and the pages that need the helper. Nil until
    /// the helper is checked and while it can act.
    var helperStep: PermissionStep? {
        PermissionStep.ofTheHelper(readings, on: release)
    }

    private var readings: PermissionStep.Readings {
        PermissionStep.Readings(
            fullDiskAccess: fullDiskAccess,
            systemSettingsCameForward: systemSettingsCameForwardAtRead,
            helper: helper.hasChecked ? helper.standing : nil,
            helperBelongsToAnotherCopy: helper.isRegisteredByAnotherCopy,
            helperWait: helperWait,
            isAdministrator: helper.isAdministrator,
            macOSAsksFirst: helper.macOSAsksFirst ?? false,
            appManagementRefused: state(of: .appManagement) == .missing,
            refusedApp: appManagementRefusal?.app
        )
    }

    /// Does what the button of `step` offers, and answers how an install or a repair of the helper failed.
    func act(on step: PermissionStep) async -> HelperModel.Failure? {
        switch step {
        case .turnOnFullDiskAccess, .fullDiskAccessStillOff: openFullDiskAccessSettings()
        case .reopenForFullDiskAccess: relaunch()
        case .installTheHelper: return await helper.install()
        case .allowTheHelper, .helperStillWaiting: openLoginItemsSettings()
        case .repairTheHelper: return await helper.repair()
        case .appManagementRefused: openAppManagementSettings()
        case .checkFullDiskAccess, .helperOfAnotherCopy, .helperWaitingAfterARestart: break
        }
        return nil
    }

    var needsAttention: Bool { step?.asksToAct == true }

    /// What Home read, for Report an Issue: fixed English words, like the rest of the form, and never a path or a name.
    func whatPeelRead(appFoldersAdded: Int?) -> String {
        let words = { (state: State) in state == .on ? "On" : state == .missing ? "Off" : "Not known" }
        let helperWords = switch (helper.hasChecked, helper.standing) {
        case (false, _), (_, nil): "Not checked"
        case (_, .ready): "Ready"
        case (_, .waitingForApproval): "Waiting to be allowed"
        case (_, .notAnswering): "Not answering"
        case (_, .notInstalled): helper.isRegisteredByAnotherCopy ? "Installed by another copy of Peel" : "Not installed"
        }
        let disk = device?.homeIsOnTheStartupDisk.map { $0 ? "yes" : "no" } ?? "not known"
        return [
            "Full Disk Access: \(words(state(of: .fullDiskAccess)))",
            "App Management: \(words(state(of: .appManagement)))",
            "Helper: \(helperWords)",
            "Account: \(helper.isAdministrator ? "administrator" : "standard")",
            "Home folder on the startup disk: \(disk)",
            "App folders added: \(appFoldersAdded.map(String.init) ?? "not known")",
        ].joined(separator: "\n")
    }

    /// How far the wait to allow the helper has gone, from the checks shown, System Settings and the time kept.
    var helperWait: HelperWait {
        guard let since = helper.waitingSince, let read = helper.readBegan else { return .toBeAllowed }
        let kept = helperStillWaitingFor == nil || helperStillWaitingFor == since ? helperStillWaitingSince : nil
        return HelperWait(
            waitingSince: since, readAt: read, systemSettingsShownAt: frontmost.systemSettingsLastShown,
            stillWaitingSince: kept, bootedAt: bootedAt
        )
    }

    /// Keeps the time Home first read the helper still waiting after System Settings came forward, so a restart is
    /// told from the wait it followed, and forgets it once the helper no longer waits or waits anew.
    private func noteHelperWait() {
        guard helper.hasChecked else { return }
        guard let since = helper.waitingSince else {
            forgetHelperStillWaiting()
            return
        }
        if let kept = helperStillWaitingFor, kept != since { forgetHelperStillWaiting() }
        if helperStillWaitingSince != nil {
            helperStillWaitingFor = since
        } else if helperWait == .afterSystemSettings, let read = helper.readBegan {
            helperStillWaitingSince = read
            helperStillWaitingFor = since
            defaults.set(read, forKey: Self.helperStillWaitingKey)
        }
    }

    private func forgetHelperStillWaiting() {
        guard helperStillWaitingSince != nil || helperStillWaitingFor != nil else { return }
        helperStillWaitingSince = nil
        helperStillWaitingFor = nil
        defaults.removeObject(forKey: Self.helperStillWaitingKey)
    }

    /// The steps System Settings asks for on macOS 27.3, where its address for Full Disk Access opens
    /// Privacy & Security and macOS first offers folders instead. Nil before 27.3, where it opens the list itself.
    static var fullDiskAccessSteps: String? {
        if #available(macOS 27.3, *) {
            String(localized: "In Privacy & Security, click Full Disk Access and turn on Peel. When macOS offers to choose folders instead, click Bypass System Protections, then Turn On Full Disk Access.")
        } else {
            nil
        }
    }

    /// Where to turn on the Finder extension on macOS 27.3, whose window for it may say File Providers. Nil before.
    static var finderExtensionSteps: String? {
        if #available(macOS 27.3, *) {
            String(localized: "In the window System Settings opens for it, turn on Peel, even when the window says File Providers.")
        } else {
            nil
        }
    }

    /// Said wherever Peel offers to reopen: Full Disk Access reaches only an app opened after it was turned on.
    static var reopenForFullDiskAccess: String {
        String(localized: "If you turned on Full Disk Access, reopen Peel: macOS gives it only to an app opened after that.")
    }

    /// Why the Command Line row offers no command to copy, said in its note. Nil once the tool is on the path, and
    /// while the row offers the command, whose button and line say what to do.
    static func commandLineNextStep(
        state: State, standing: CommandLineTool.Standing, place: CommandLineTool.Place
    ) -> LocalizedStringResource? {
        guard state != .on else { return nil }
        switch place {
        case .temporaryCopy:
            return "Peel is running from a copy macOS made because it is still marked as downloaded. Move Peel to the Applications folder and open it from there."
        case .readOnlyVolume:
            return "Peel is running from a read-only disk, such as the disk image it came on. Move Peel to the Applications folder and open it from there."
        case .applications, .elsewhere:
            break
        }
        if state == .notThisAccount {
            return "Only an administrator can put it on the path. Settings gives a line for your shell instead."
        }
        if case .somethingElse(let other) = standing { return inTheToolsPlace(other) }
        return nil
    }

    /// What stands where the link to the tool goes, which Peel never replaces, as Home and Settings say it.
    static func inTheToolsPlace(_ other: CommandLineTool.Other) -> LocalizedStringResource {
        switch other {
        case .file:
            "A file, not a link, is at \(CommandLineTool.path), so it may not be Peel’s, and Peel offers no command that would replace it."
        case .link(let target):
            "\(CommandLineTool.path) is a link to \(target), not to Peel’s tool, and Peel offers no command that would replace it."
        }
    }

    func state(of permission: Permission) -> State {
        states[permission] ?? .pending
    }

    var isStillChecking: Bool {
        states.values.contains(.checking)
    }

    /// Reads again what Home shows: the Mac's details and the state of every permission. One call runs at a
    /// time, since two overlapping calls would both find nothing read yet, and a call made meanwhile, such as the
    /// one when Peel comes forward, runs once more when it ends.
    func refresh() async {
        await refreshes.run { await read() }
        // The model's marketing name is the only slow part (a `system_profiler` process), so it is read outside
        // the runs, which it would otherwise hold up.
        await readModelName()
    }

    private func read() async {
        let began = Date.now
        // The card needs none of the checks below, so it is read first and arrives with the window.
        let isFirstRead = device == nil
        if isFirstRead {
            device = await DeviceInfo.withoutTheModelName()
            // `modelName` reads the identifier off `device`.
            if let known = modelName {
                device = device?.named(known)
            }
        }
        async let access = readsFullDiskAccess()
        async let helperChecked: Void = helper.checkConnection()
        async let finderExtensionAnswer = finderExtension.answer(within: Self.finderExtensionWait)
        async let loginItemRead: Void = loginItem.refresh()

        notificationStatus = await readsNotifications()
        let isFinderExtensionEnabled = await finderExtensionAnswer

        let fullDisk = await access
        let reachesARunningApp = if #available(macOS 27, *) { true } else { false }
        fullDiskAccess = fullDisk
        systemSettingsCameForwardAtRead = frontmost.hasShownSystemSettings
        needsRelaunchForFullDiskAccess = FullDiskAccess.offersReopen(
            fullDisk, systemSettingsWasInFront: frontmost.hasShownSystemSettings, reachesARunningApp: reachesARunningApp
        )
        await loginItemRead
        followSystemSettings()
        found = [
            .fullDiskAccess: state(for: fullDisk),
            .appManagement: state(for: appManagementSeenThisLaunch ?? appManagement),
            .notifications: notificationStatus == .authorized ? .on : .off,
            .finderExtension: isFinderExtensionEnabled.map { $0 ? .on : .off } ?? .checking,
            .commandLine: Self.commandLineState(
                isOnThePath: CommandLineTool.isOnThePath(
                    embedded: Bundle.main.bundleURL.appending(path: "Contents/Helpers/peel")
                ),
                isAdministrator: helper.isAdministrator
            ),
        ]
        if let copied = commandCopiedAt, copied < began {
            commandCopiedAt = nil
        }
        hasChecked = true
        if isFinderExtensionEnabled == nil { readAgainWhenTheFinderExtensionAnswers() }

        // Only a word of an optional row hangs on this, and `pluginkit` can take seconds, so no row waits for it.
        isFinderExtensionFromAnotherCopy = isFinderExtensionEnabled == false
            ? await readsFinderExtension.runsFromAnotherCopy() : false
        await helperChecked
        noteHelperWait()

        // Free space is read every time, since it is how the user sees that a cleanup worked.
        if !isFirstRead { await readFreeSpace() }
    }

    private func readAgainWhenTheFinderExtensionAnswers() {
        guard !waitsForTheFinderExtension else { return }
        waitsForTheFinderExtension = true
        Task {
            await finderExtension.whenAnswered()
            waitsForTheFinderExtension = false
            await refresh()
        }
    }

    /// Reads again what is free on the disk, as Home appears after another page may have freed some: a Homebrew
    /// uninstall or Clean Up deletes for good with Peel in front. Nothing before the first reading.
    func readFreeSpace() async {
        guard let device else { return }
        self.device = await device.withStorageRead().named(modelName)
    }

    /// The saved marketing name of the Mac's model. A model never changes, so the name is read once and kept,
    /// under the model identifier so a disk moved to another Mac doesn't bring the wrong name.
    private var modelName: String? {
        let identifier = device?.modelIdentifier ?? ""
        guard !identifier.isEmpty else { return nil }
        return defaults.string(forKey: Self.modelNameKey + identifier)
    }

    /// Reads the marketing name with `system_profiler` and saves it, when none is saved for this model yet. It is asked
    /// once a launch: a `system_profiler` that didn't answer would otherwise take seconds each time Peel comes forward.
    private func readModelName() async {
        guard !hasAskedForTheModelName, let identifier = device?.modelIdentifier, !identifier.isEmpty, modelName == nil
        else { return }
        hasAskedForTheModelName = true
        guard let name = await readsModelName() else { return }
        defaults.set(name, forKey: Self.modelNameKey + identifier)
        device = device?.named(name)
    }

    func record(appManagement state: AccessState, refusedApp: String? = nil) {
        appManagementSeenThisLaunch = state
        systemSettingsShowsAtRefusal = state == .missing ? frontmost.systemSettingsShows : nil
        appManagementRefusal = state == .missing ? refusedApp.map { AppManagementRefusal(app: $0, day: .now) } : nil
        defaults.set(appManagementRefusal?.app, forKey: Self.refusedAppKey)
        defaults.set(appManagementRefusal?.day, forKey: Self.refusedOnKey)
        guard state != appManagement else { return }
        appManagement = state
        defaults.set(state.stored, forKey: Self.appManagementKey)
        found[.appManagement] = self.state(for: state)
    }

    func noteCommandCopied() {
        commandCopiedAt = .now
    }

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(FullDiskAccess.settingsURL)
    }

    /// A refusal stands until System Settings has come forward, by whichever button or by hand: only a removal updates
    /// it, so it would keep Home red after the person turned the permission on.
    func followSystemSettings() {
        guard let shows = systemSettingsShowsAtRefusal, frontmost.systemSettingsShows > shows else { return }
        systemSettingsShowsAtRefusal = nil
        appManagementSeenThisLaunch = nil
        appManagement = .unknown
        found[.appManagement] = .pending
    }

    /// Opens the App Management settings, where the person can turn off what a removal found on, so that answer no
    /// longer holds.
    func openAppManagementSettings() {
        if (appManagementSeenThisLaunch ?? appManagement) == .granted {
            appManagementSeenThisLaunch = nil
            appManagement = .unknown
            defaults.removeObject(forKey: Self.appManagementKey)
            found[.appManagement] = state(for: .unknown)
        }
        NSWorkspace.shared.open(AppManagement.settingsURL)
    }

    func openAboutThisMac() {
        NSWorkspace.shared.open(DeviceInfo.aboutURL)
    }

    func openLoginItemsSettings() {
        PrivilegedHelper.openLoginItemsSettings()
    }

    func openNotificationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") else { return }
        NSWorkspace.shared.open(url)
    }

    func requestNotifications() async {
        guard notificationStatus == .notDetermined else {
            openNotificationSettings()
            return
        }
        await PeelNotifications.requestAuthorization()
        // Through `refresh`, so a read already running reads again rather than showing what it found before.
        await refresh()
    }

    func openFinderExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    /// It may never return, so it is asked only through `finderExtension`.
    private nonisolated static func isFinderExtensionEnabled() -> Bool {
        FIFinderSyncController.isExtensionEnabled
    }

    private nonisolated static func finderExtensionRunsFromAnotherCopy() async -> Bool {
        guard let own = Bundle.main.builtInPlugInsURL.flatMap({ Bundle(url: $0.appending(path: "PeelFinder.appex")) }),
              let identifier = own.bundleIdentifier
        else { return false }
        return await AppExtensions.runsAnotherCopy(of: identifier, than: own.bundleURL)
    }

    /// Full Disk Access reaches Peel only after it quits, and a copy Homebrew put in its place only once it is
    /// opened, so this opens a new copy and quits this one. It quits only once the new copy is open, so the user is
    /// never left without Peel.
    func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            Task { @MainActor in
                guard error == nil else {
                    self.couldNotRelaunch = true
                    return
                }
                QuitGuard.quit()
            }
        }
    }

    private var helperState: State {
        guard helper.hasChecked, let standing = helper.standing else { return .checking }
        return switch standing {
        case .ready: .on
        case .waitingForApproval: .pending
        case .notInstalled, .notAnswering: .missing
        }
    }

    private func state(for access: AccessState) -> State {
        switch access {
        case .granted: .on
        case .missing: .missing
        case .unknown: .pending
        }
    }

    static var commandLineStanding: CommandLineTool.Standing {
        CommandLineTool.standingOnThePath(embedded: Bundle.main.bundleURL.appending(path: "Contents/Helpers/peel"))
    }
}

extension HomeModel {
    struct AppManagementRefusal: Equatable {
        let app: String
        let day: Date
    }
}

extension AccessState {
    init(stored: String?) {
        switch stored {
        case "granted": self = .granted
        case "missing": self = .missing
        default: self = .unknown
        }
    }

    var stored: String {
        switch self {
        case .granted: "granted"
        case .missing: "missing"
        case .unknown: "unknown"
        }
    }
}
