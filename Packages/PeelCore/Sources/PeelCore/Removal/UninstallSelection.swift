public import Foundation

/// What is selected on an app's page, or on several apps' page, kept across its scans (`KeptSelection`) and as the
/// helper comes and goes.
///
/// When an app comes to stay, what it holds was chosen for it going, so none of it stays selected: its files would
/// go and leave it without them. When it can go again, Peel's suggestion comes back for it as the person had changed
/// it, but only if they left the selection as Peel made it meanwhile. On several apps' page, an app whose bundle the
/// person deselects stays too, and selecting the bundle again brings back its files as they were
/// (`personChanged(from:to:in:)`). Two copies of an app share its files, which stay while either copy does, and each
/// copy's bundle goes or stays on its own.
public struct UninstallSelection: Sendable {
    /// Whether an app stays, and what it holds: its files, and the bundle of each chosen copy.
    private struct App {
        var stays: Bool
        var files: Set<URL>
        var bundles: Set<URL>
    }

    private var kept = KeptSelection()
    /// Whether each app stayed at the last change, by `InstalledApp.reference`.
    private var stayed: [String: Bool] = [:]
    /// The files that left the selection as apps came to stay, each with the apps keeping it out, by
    /// `InstalledApp.reference`: those that came to stay after it was selected.
    private var setAside: [URL: Set<String>] = [:]
    /// The apps that had to stay at the last update, by where each is, and what the person had changed of an app before
    /// it had to, but for what stayed selected, until the suggestion for it comes back.
    var hadToStay: Set<URL> = []
    var changedBefore: [URL: ChosenByHand.Changes] = [:]
    /// What a checkbox can select as of the last update.
    public private(set) var selectable: Set<URL> = []
    /// Whether the last update suggested everything a checkbox can select, rather than what Peel recommends.
    private var suggestedEverything = false

    public init() {}

    public mutating func update(
        _ selected: Set<URL>,
        in uninstallation: Uninstallation,
        canUseHelper: Bool,
        suggestingEverything everything: Bool = false
    ) -> Set<URL> {
        let app = App(
            stays: uninstallation.appStays(canUseHelper: canUseHelper),
            files: Set(uninstallation.scan.leftovers.map(\.url)),
            bundles: [uninstallation.app.url]
        )
        let selectable = uninstallation.selectable(canUseHelper: canUseHelper)
        let (chosen, isAsMade) = (chosenByHand(selected, in: uninstallation), selected == kept.made)
        let updated = update(
            selected,
            apps: [uninstallation.app.reference: app],
            selectable: selectable,
            suggested: everything ? selectable : uninstallation.suggestedSelection(canUseHelper: canUseHelper),
            everything: everything
        )
        let staying = app.stays ? app.bundles : []
        let back = changed([uninstallation.app.url: chosen], nowStaying: staying, isAsMade: isAsMade, now: updated)
        return back.first.map { start(with: updated, changedBy: $0.value, in: uninstallation) } ?? updated
    }

    public mutating func update(
        _ selected: Set<URL>,
        in bulk: BulkUninstallation,
        canUseHelper: Bool,
        suggestingEverything everything: Bool = false
    ) -> Set<URL> {
        let selectable = bulk.selectable(canUseHelper: canUseHelper)
        var apps: [String: App] = [:]
        var haveToStay: Set<URL> = []
        for uninstallation in bulk.uninstallations {
            let reference = uninstallation.app.reference
            let bundle = uninstallation.app.url
            let isKept = kept.hasOffered(bundle) && selectable.contains(bundle) && !selected.contains(bundle)
            var app = apps[reference] ?? App(stays: false, files: bulk.files(of: reference), bundles: [])
            if uninstallation.appStays(canUseHelper: canUseHelper) { haveToStay.insert(bundle) }
            app.stays = app.stays || haveToStay.contains(bundle) || isKept
            app.bundles.insert(bundle)
            apps[reference] = app
        }
        let (chosen, isAsMade) = (chosenByHand(selected, in: bulk), selected == kept.made)
        let updated = update(
            selected,
            apps: apps,
            selectable: selectable,
            suggested: everything ? selectable : bulk.suggestedSelection(canUseHelper: canUseHelper),
            everything: everything
        )
        let back = changed(chosen, nowStaying: haveToStay, isAsMade: isAsMade, now: updated)
        return back.isEmpty ? updated : start(with: updated, changedBy: back, in: bulk)
    }

    /// Keeps what was `chosen` for the apps that have to stay from now on and is not `selected` any more, and answers
    /// what was chosen for those whose suggestion just came back.
    private mutating func changed(
        _ chosen: [URL: ChosenByHand], nowStaying staying: Set<URL>, isAsMade: Bool, now selected: Set<URL>
    ) -> [URL: ChosenByHand] {
        for app in staying.subtracting(hadToStay) { changedBefore[app] = chosen[app]?.changes.leavingOut(selected) }
        let back = isAsMade ? chosen.filter { hadToStay.contains($0.key) && !staying.contains($0.key) } : [:]
        for app in back.keys { changedBefore[app] = nil }
        hadToStay = staying
        return back
    }

    /// Carries a change the person made on several apps' page from `previous` to `selected` over to the files of
    /// each app it touches: an app whose bundle they deselect stays, so none of its files stays selected, and a file
    /// comes back as it was once every app that came to stay after it was selected goes again, each copy of it. A
    /// file the person selects or deselects themselves is theirs from then on.
    public mutating func personChanged(
        from previous: Set<URL>,
        to selected: Set<URL>,
        in bulk: BulkUninstallation
    ) -> Set<URL> {
        for file in previous.symmetricDifference(selected) {
            setAside[file] = nil
        }
        let staying = bulk.staying(selected: selected)
        var result = selected
        for reference in bulk.staying(selected: previous).symmetricDifference(staying) {
            if staying.contains(reference) {
                for file in bulk.files(of: reference) where result.contains(file) || setAside[file] != nil {
                    result.remove(file)
                    setAside[file, default: []].insert(reference)
                }
            } else {
                for (file, apps) in setAside where apps.contains(reference) {
                    let keepingItOut = apps.subtracting([reference])
                    setAside[file] = keepingItOut.isEmpty ? nil : keepingItOut
                    if keepingItOut.isEmpty, selectable.contains(file) { result.insert(file) }
                }
            }
            stayed[reference] = staying.contains(reference)
        }
        return result
    }

    /// Whether the app known by `reference` stayed at the last change.
    func keeps(_ reference: String) -> Bool { stayed[reference] == true }

    /// What `selected` changes of the last suggestion, but for the files that left the selection with their app.
    func changes(in selected: Set<URL>) -> (selected: Set<URL>, deselected: Set<URL>) {
        let changes = kept.changes(in: selected)
        return (changes.selected, changes.deselected.subtracting(setAside.keys))
    }

    /// `apps` says, for each app by `InstalledApp.reference`, whether it stays now and what it holds.
    private mutating func update(
        _ selected: Set<URL>,
        apps: [String: App],
        selectable: Set<URL>,
        suggested: Set<URL>,
        everything: Bool
    ) -> Set<URL> {
        var suggested = suggested
        let isAsMade = selected == kept.made
        // Once the setting changes, a page the person changed nothing on starts over with the new suggestion.
        if isAsMade, everything != suggestedEverything { kept = KeptSelection() }
        suggestedEverything = everything
        for (reference, app) in apps {
            if app.stays {
                suggested.subtract(app.files)
            }
            guard let before = stayed[reference], before != app.stays else {
                // Every file of an app that stays left the selection with it, so one selected since is the person's.
                if app.stays { kept.keepAsChosen(selected.intersection(app.files)) }
                continue
            }
            let holds = app.files.union(app.bundles)
            if app.stays || isAsMade {
                kept.forget(holds)
            } else {
                suggested.subtract(holds)
            }
        }
        stayed = apps.mapValues(\.stays)
        self.selectable = selectable
        return kept.update(selected, selectable: selectable, suggested: suggested)
    }
}
