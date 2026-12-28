import Foundation
import Observation
import PeelCore
import SwiftUI

@Observable
final class BackgroundItemLibrary {
    private(set) var items: [BackgroundItem]?
    /// The kinds of job some of which may be missing, because macOS answered about them in a form Peel cannot read.
    private(set) var unanswered = BackgroundItems.Unanswered()
    /// The folders that kept Peel from listing a folder of job files.
    private(set) var unreadableFolders: [URL] = []
    /// The scan this page runs, which a newer one or the Stop button ends.
    let scanRun = ScanRun()
    var isScanning: Bool { scanRun.isRunning }
    /// Whether a scan runs that VoiceOver is told of. An action says how it went itself, and its own scan follows.
    var isScanningAsAsked: Bool { isScanning && runningActionItemIDs.isEmpty }
    /// Counts the scans that finished: what an action did is told to VoiceOver only once a scan after it has ended.
    private(set) var scans = 0
    /// The items with an action in progress. Each is tracked on its own, so one row's action ending never
    /// clears another row's busy state.
    private(set) var runningActionItemIDs: Set<BackgroundItem.ID> = []
    var selection: BackgroundItem.ID?
    /// Actions run on several items at once, so what each has to say waits its turn rather than replace another.
    private(set) var alerts = AlertQueue<ActionAlert>()

    func item(_ id: BackgroundItem.ID?) -> BackgroundItem? {
        items?.first { $0.id == id }
    }

    /// The installed apps passed to the last scan, reused by the rescan after an action. Without them no item
    /// could be traced to the app that owns it.
    private var installedApps: [InstalledApp] = []
    private let scan: @MainActor ([InstalledApp], Exclusions, Bool) async -> BackgroundItems.Scan
    /// Whether the helper can act for this account, so a scan asks it about the programs this account can't open.
    private let canAskTheHelper: @MainActor () -> Bool
    private let control: @MainActor (Action, BackgroundItem) async throws(BackgroundItemActions.Failure)
        -> BackgroundItemActions.StillEnding?
    private let edit: @MainActor (LaunchAgentFile, String, BackgroundItem, Exclusions) async -> LaunchAgentFile.Outcome
    /// The reads of the list started so far, so that a job just enabled is judged by a read started after it.
    private var readsStarted = 0
    private var enabledJobs: [(job: BackgroundItem, readsBefore: Int)] = []

    init(
        scan: @escaping @MainActor ([InstalledApp], Exclusions, Bool) async -> BackgroundItems.Scan = {
            await BackgroundItemLibrary.scan($0, $1, askingTheHelper: $2)
        },
        control: @escaping @MainActor (Action, BackgroundItem) async throws(BackgroundItemActions.Failure)
            -> BackgroundItemActions.StillEnding? = BackgroundItemLibrary.control,
        edit: @escaping @MainActor (LaunchAgentFile, String, BackgroundItem, Exclusions) async
            -> LaunchAgentFile.Outcome = { await $0.save($1, for: $2, exclusions: $3) },
        canAskTheHelper: @escaping @MainActor () -> Bool = { false }
    ) {
        self.canAskTheHelper = canAskTheHelper
        self.scan = scan
        self.control = control
        self.edit = edit
    }

    /// The scan the page runs, which asks the helper about the programs this account can't open while it can act.
    private static func scan(
        _ apps: [InstalledApp], _ exclusions: Exclusions, askingTheHelper: Bool
    ) async -> BackgroundItems.Scan {
        let teamsOfDaemons: (@Sendable ([String]) async -> [String: String]?)? = if askingTheHelper {
            { await PrivilegedHelper.teamsOfDaemonPrograms($0) }
        } else {
            nil
        }
        return await BackgroundItems.scan(
            installedApps: apps, remembered: await AppMemory().load(), exclusions: exclusions,
            teamsOfDaemons: teamsOfDaemons
        )
    }

    /// Starts, stops, enables or disables a job through launchd.
    private static func control(
        _ action: Action, _ item: BackgroundItem
    ) async throws(BackgroundItemActions.Failure) -> BackgroundItemActions.StillEnding? {
        switch action {
        case .load, .runNow: try await BackgroundItemActions.start(item)
        case .stop, .unload, .remove: return try await BackgroundItemActions.stop(item)
        case .restart: try await BackgroundItemActions.restart(item)
        case .enable: try await BackgroundItemActions.setEnabled(true, for: item)
        case .disable: try await BackgroundItemActions.setEnabled(false, for: item)
        case .moveToTrash: break
        }
        return nil
    }

    func refresh(installedApps: [InstalledApp]) async {
        self.installedApps = installedApps
        readsStarted += 1
        let read = readsStarted
        let scan = scan
        let asksTheHelper = canAskTheHelper()
        guard
            let result = await scanRun.run({
                await scan(installedApps, ExclusionsStore.shared.exclusions, asksTheHelper)
            })
        else { return }
        show(result, read: read)
    }

    /// Reads the list again without showing a scan, once it has been read: System Settings and other apps change what
    /// launchd runs. Never while an action runs, whose own scan follows it.
    func readAgain(installedApps: [InstalledApp]) async {
        guard items != nil, runningActionItemIDs.isEmpty else { return }
        self.installedApps = installedApps
        readsStarted += 1
        let read = readsStarted
        let scan = scan
        let asksTheHelper = canAskTheHelper()
        guard
            let result = await scanRun.runQuietly({
                await scan(installedApps, ExclusionsStore.shared.exclusions, asksTheHelper)
            }),
            runningActionItemIDs.isEmpty
        else { return }
        show(result, read: read)
    }

    /// The read that follows an action, which only the action's own buttons show. While a scan runs, a newer one takes
    /// its place, so that what is shown was read after the action.
    private func readAfterAction() async {
        guard !isScanning else { return await refresh(installedApps: installedApps) }
        readsStarted += 1
        let read = readsStarted
        let scan = scan
        let installedApps = installedApps
        let asksTheHelper = canAskTheHelper()
        guard
            let result = await scanRun.runQuietly({
                await scan(installedApps, ExclusionsStore.shared.exclusions, asksTheHelper)
            })
        else { return }
        show(result, read: read)
    }

    /// launchd can let a job's process run long after Peel stopped waiting for it, and the list says so once it ends.
    private func readAgain(onceItEnds pid: Int32) {
        Task { [weak self] in
            for await _ in ProcessEnds.of([pid]) {}
            guard let self else { return }
            await readAgain(installedApps: installedApps)
        }
    }

    /// Notes a job just enabled. The first read of the list started after now says whether it left the list, whoever
    /// asked for that read: the action's own scan may be overtaken by another.
    func noteEnabled(_ item: BackgroundItem) {
        enabledJobs.append((item, readsStarted))
    }

    private func show(_ result: BackgroundItems.Scan, read: Int) {
        items = result.items
        unanswered = result.unanswered
        unreadableFolders = result.unreadableFolders
        scans += 1
        if let selection, items?.contains(where: { $0.id == selection }) != true {
            self.selection = nil
        }
        let judged = enabledJobs.filter { $0.readsBefore < read }.map(\.job)
        enabledJobs.removeAll { $0.readsBefore < read }
        for job in judged {
            if let alert = Self.alertAfterEnabling(job, listed: items) {
                alerts.add(alert)
            }
        }
    }

    enum Action {
        case load
        case runNow
        case stop
        case unload
        case restart
        /// Stop under the name the page gives it for a job its gone app left loaded.
        case remove
        case enable
        case disable
        case moveToTrash
    }

    struct ActionFailure {
        let label: String
        let action: Action
        let reason: BackgroundItemActions.Failure
        /// The job's file is in the Trash, and `reason` is why launchd still runs the job.
        var fileMoved = false
        var stopsForGood: LocalizedStringResource?
    }

    /// What the list says after an action: why it failed, or that an enabled job left the list until macOS loads it.
    enum ActionAlert {
        case failed(ActionFailure)
        case enabledUntilLoaded(label: String, kind: BackgroundItem.Kind)
        /// The edited file is in place, but launchd doesn't run the job from it yet.
        case edited(label: String, reload: LaunchAgentFile.Reload, endsAtLogout: Bool)
        /// The old file is in the Trash, and the edited one isn't whole in its place.
        case notEdited(label: String, url: URL, problem: LaunchAgentFile.Problem)
        case notOpened(label: String, url: URL?, problem: LaunchAgentFile.Problem)
        case stillStopping(label: String, exitTimeOut: Int?)
    }

    func dismissAlert() {
        alerts.dismissCurrent()
    }

    /// What VoiceOver hears once an action on `item` is done and the list read again: the state it is in now, which
    /// its badge shows without a word, or nil when it left the list.
    static func announcement(for item: BackgroundItem, in listed: [BackgroundItem]?) -> AttributedString? {
        guard let now = listed?.first(where: { $0.id == item.id }) else { return nil }
        return AttributedString(localized: "\(now.label): \(String(localized: now.stateWords()))")
    }

    /// A job enabled while launchd doesn't have it leaves the list, since it is listed only while disabled or loaded.
    static func alertAfterEnabling(_ item: BackgroundItem, listed: [BackgroundItem]?) -> ActionAlert? {
        guard let listed, !listed.contains(where: { $0.id == item.id }) else { return nil }
        return .enabledUntilLoaded(label: item.label, kind: item.kind)
    }

    /// The file of `item` for the editor, or nil once an alert says why it can't be opened.
    func fileToEdit(of item: BackgroundItem) async -> LaunchAgentFile? {
        switch await LaunchAgentFile.open(item) {
        case .success(let file): return file
        case .failure(let problem):
            alerts.add(.notOpened(label: item.label, url: item.plistURL, problem: problem))
            return nil
        }
    }

    /// Saves `text` over the file of `item` that `file` opened, as a move to the Trash is made: the job is busy
    /// meanwhile, a quit waits until History has the file that moved, and the list is read again after. Answers nil
    /// when another action on the job is under way.
    func save(
        _ text: String, editing file: LaunchAgentFile, of item: BackgroundItem,
        recording record: (TrashResult) async -> Void
    ) async -> LaunchAgentFile.Outcome? {
        guard runningActionItemIDs.insert(item.id).inserted else { return nil }
        defer { runningActionItemIDs.remove(item.id) }
        let exclusions = ExclusionsStore.shared.exclusions
        let outcome = await QuitGuard.shared.run { () async -> LaunchAgentFile.Outcome in
            let outcome = await edit(file, text, item, exclusions)
            let moved = outcome.moved
            if !moved.trashed.isEmpty || !moved.failures.isEmpty {
                await record(moved)
            }
            return outcome
        }
        switch outcome {
        case .saved(_, let reload?):
            alerts.add(.edited(label: item.label, reload: reload, endsAtLogout: item.endsAtLogout))
        case .oldFileInTheTrash(let problem, _):
            alerts.add(.notEdited(label: item.label, url: file.url, problem: problem))
        case .saved, .unchanged: break
        }
        await readAfterAction()
        return outcome
    }

    /// Runs `action` on `item`, then scans again. What a move to the Trash moved and refused goes to `record` before
    /// the rescan, which can take a while: History is the way back for what just moved.
    func perform(
        _ action: Action, on item: BackgroundItem, recording record: (TrashResult) async -> Void = { _ in }
    ) async {
        // A second action on the job while one runs does nothing: its buttons turn off only once the work shows.
        guard runningActionItemIDs.insert(item.id).inserted else { return }
        defer { runningActionItemIDs.remove(item.id) }
        var failed = false
        var stillEnding: BackgroundItemActions.StillEnding?
        do {
            switch action {
            case .load, .runNow, .stop, .unload, .restart, .remove, .disable:
                stillEnding = try await control(action, item)
            case .enable:
                _ = try await control(action, item)
                noteEnabled(item)
            case .moveToTrash:
                let exclusions = ExclusionsStore.shared.exclusions
                let moved = try await QuitGuard.shared.run {
                    () async throws(BackgroundItemActions.Failure) -> BackgroundItemActions.Moved in
                    let moved = try await BackgroundItemActions.moveToTrash(item, exclusions: exclusions)
                    await record(moved.result)
                    return moved
                }
                if let refusal = moved.result.failures.first {
                    let failure = ActionFailure(label: item.label, action: action, reason: .trash(refusal.reason))
                    alerts.add(.failed(failure))
                }
                if let reason = moved.stillRunning {
                    let failure = ActionFailure(
                        label: item.label, action: action, reason: reason, fileMoved: true,
                        stopsForGood: item.stopsForGood
                    )
                    alerts.add(.failed(failure))
                }
            }
        } catch {
            failed = true
            alerts.add(.failed(ActionFailure(label: item.label, action: action, reason: error)))
        }
        let shown = scans
        await readAfterAction()
        if let stillEnding {
            alerts.add(.stillStopping(label: item.label, exitTimeOut: stillEnding.exitTimeOut))
            readAgain(onceItEnds: stillEnding.pid)
        } else if action == .restart, failed, let now = items?.first(where: { $0.id == item.id }),
                  case .running(let pid) = now.state {
            // Not asked whether it still runs: only this account's processes answer that, and a daemon's is root's.
            readAgain(onceItEnds: pid)
        }
        // History tells of a move to the Trash, and an alert of a failure.
        if action != .moveToTrash, !failed, scans > shown, let words = Self.announcement(for: item, in: items) {
            AccessibilityNotification.Announcement(words).post()
        }
    }
}

extension BackgroundItemLibrary {
    /// What the page says when some jobs may be missing, a paragraph for each reason, or nil when none is.
    var missingNote: String? {
        let parts = (unanswered.lists.missingJobsNote.map { [String(localized: $0)] } ?? [])
            + (unanswered.overrides.isEmpty ? [] : [
                String(localized: "macOS didn’t say which jobs are disabled, so Peel can’t tell whether they run, and a disabled one may be missing here."),
            ])
            + (unanswered.jobs.isEmpty ? [] : [
                String(localized: "macOS didn’t answer for some jobs that apps added, so they may be missing here."),
            ])
            + unreadableFolders.map {
                String(localized: "Peel can’t look in \($0.abbreviatedPath), so a job whose file is there shows here only while macOS has it loaded.")
            }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }
}

extension Set<BackgroundItem.Kind> {
    /// What a page says when jobs of these kinds may be missing from it, or nil when there are none.
    var missingJobsNote: LocalizedStringResource? {
        switch (contains(.agent), contains(.daemon)) {
        case (true, true): "macOS didn’t list the agents and daemons that apps added, so some may be missing here."
        case (true, false): "macOS didn’t list the agents that apps added, so some may be missing here."
        case (false, true): "macOS didn’t list the daemons that apps added, so some may be missing here."
        case (false, false): nil
        }
    }
}
