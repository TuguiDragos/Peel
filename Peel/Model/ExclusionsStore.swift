import Foundation
import Observation
import PeelCore

/// What the user told Peel to leave alone. Shared by every tool, so nothing excluded is ever scanned or removed.
@Observable
final class ExclusionsStore {
    static let shared = ExclusionsStore()

    private let store: ExclusionStore
    private(set) var exclusions = Exclusions.notYetRead
    /// Incremented whenever the list changes. Pages scan again, or narrow their list, when it does, because
    /// what they show was filtered by the exclusions as they stood when the scan ran.
    private(set) var revision = 0
    /// The last change could not be written, so it will not be there after a relaunch.
    private(set) var couldNotSave = false
    /// Why the last change could not be written, when Peel knows.
    private(set) var whyNotSaved: FileProblem?
    /// The changes that could not be written. They stay in force until Peel quits, as Settings says, laid again
    /// over the list each time it is read, and the next change that is written takes them with it.
    @ObservationIgnored private var unsaved: [@Sendable (inout Exclusions) -> Void] = []
    /// The last read or change of the list, which the next one waits for, so they land in the order they were made.
    @ObservationIgnored private var last: Task<Void, Never>?
    /// The revision each page last scanned under. Kept here rather than in the page, because while Settings
    /// takes the whole pane, no page is on screen to notice a change.
    @ObservationIgnored private var scanned = ScannedRevisions()

    init(store: ExclusionStore = ExclusionStore()) {
        self.store = store
    }

    var file: URL { store.url }

    func needsRescan(_ page: String) -> Bool {
        scanned.needsRescan(page, at: revision)
    }

    /// Notes that `page` scanned again under `revision`, once that scan landed.
    func rescanned(_ page: String, at revision: Int) {
        scanned.scanned(page, at: revision)
    }

    /// Loads the saved list, at launch and whenever Peel comes forward, since `peel exclusions` can change it
    /// meanwhile. A page that scanned before it arrived filtered by nothing, so a loaded list that differs counts
    /// as a change.
    func load() async {
        await inTurn { [self] in show(withUnsaved(await store.load())) }
    }

    /// Leaves alone what a disk that was silent while the list was read names once it answers.
    func followSilentDisks() async {
        for await _ in Exclusions.lateAnswers() {
            await inTurn { [self] in show(exclusions.withLateAnswers()) }
        }
    }

    /// Adds `paths`, except those too broad to exclude, which it returns. Where a link among them leads is asked of
    /// its disk away from the main thread.
    func add(paths: [URL]) async -> [URL] {
        let tooBroad = await Self.tooBroad(among: paths)
        let kept = paths.filter { !tooBroad.contains($0) }
        if !kept.isEmpty { await change { $0.add(kept) } }
        return tooBroad
    }

    @concurrent
    private nonisolated static func tooBroad(among paths: [URL]) async -> [URL] {
        paths.filter { Exclusions.isTooBroad($0) }
    }

    func add(bundleIdentifier: String) async {
        await change { $0.bundleIdentifiers.insert(bundleIdentifier) }
    }

    func remove(paths: [URL]) async {
        await change { $0.remove(paths) }
    }

    func remove(bundleIdentifiers: [String]) async {
        await change { $0.bundleIdentifiers.subtract(bundleIdentifiers) }
    }

    /// Takes off the list what excludes the item at `url`, `app` being its identifier when it is an app. False when
    /// that is a folder or an app around it, which holds other things too, and stays for Settings to take off.
    func include(_ url: URL, app: String?) async -> Bool {
        let reasons = await Self.reasons(excluding: url, app: app, on: exclusions)
        guard !reasons.isEmpty, reasons.folders.isEmpty, reasons.apps.isEmpty else { return false }
        await change { list in
            if let identifier = reasons.identifier { list.bundleIdentifiers.remove(identifier) }
            list.remove(reasons.paths)
        }
        return true
    }

    @concurrent
    private nonisolated static func reasons(
        excluding url: URL, app: String?, on list: Exclusions
    ) async -> Exclusions.Reasons {
        list.reasons(excluding: url, app: app)
    }

    /// Replaces a list that could not be read, which the store keeps under another name, and reads the list again.
    @discardableResult
    func startOver() async -> StartOver {
        await inTurn { [self] in
            let answer = await store.startOver()
            if answer == .started {
                unsaved = []
                couldNotSave = false
                whyNotSaved = nil
            }
            show(withUnsaved(await store.load()))
            return answer
        }
    }

    /// Changes the saved list, which the store reads again under the file's lock, so a change made in Terminal
    /// meanwhile is kept. A change to a list that cannot be read starts a new one, as Settings says.
    private func change(_ transform: @escaping @Sendable (inout Exclusions) -> Void) async {
        await inTurn { [self] in
            let changes = unsaved + [transform]
            switch await store.change(startingOverIfUnreadable: true, { list in changes.forEach { $0(&list) } }) {
            case .saved(let saved):
                unsaved = []
                couldNotSave = false
                whyNotSaved = nil
                show(saved)
            case .notSaved(let changed, let why):
                unsaved.append(transform)
                couldNotSave = true
                whyNotSaved = why
                show(changed)
            case .unreadable(let why):
                show(.unreadable(because: why))
            }
        }
    }

    /// Runs `operation` once the read or change before it has landed.
    private func inTurn<Answer: Sendable>(_ operation: @escaping () async -> Answer) async -> Answer {
        let previous = last
        let current = Task {
            await previous?.value
            return await operation()
        }
        last = Task { _ = await current.value }
        return await current.value
    }

    /// `list` with the changes that could not be written laid over it. They started a new list if the saved one
    /// could not be read.
    private func withUnsaved(_ list: Exclusions) -> Exclusions {
        guard !unsaved.isEmpty else { return list }
        var changed = list.isUnreadable ? .none : list
        unsaved.forEach { $0(&changed) }
        return changed
    }

    private func show(_ list: Exclusions) {
        guard list != exclusions else { return }
        exclusions = list
        revision += 1
    }
}
