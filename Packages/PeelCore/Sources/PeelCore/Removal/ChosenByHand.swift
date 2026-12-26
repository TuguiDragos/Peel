public import Foundation

/// What the person changed of Peel's suggestion for an app, which the next page made for it starts from.
public struct ChosenByHand: Sendable, Equatable {
    struct Changes: Equatable {
        fileprivate var selected: Set<URL> = []
        fileprivate var deselected: Set<URL> = []
        fileprivate var stayed = false
        fileprivate var keepsItsFiles = false

        func leavingOut(_ stillSelected: Set<URL>) -> Changes {
            var changes = self
            changes.selected.subtract(stillSelected)
            return changes
        }

        fileprivate func after(_ earlier: Changes?, of app: URL) -> Changes {
            guard let earlier else { return self }
            var both = self
            both.selected.formUnion(earlier.selected)
            both.deselected.formUnion(earlier.deselected.subtracting(selected))
            both.keepsItsFiles = keepsItsFiles || earlier.keepsItsFiles && !selected.contains(app)
            return both
        }

        fileprivate mutating func forget(_ moved: Set<URL>) {
            selected.subtract(moved)
            deselected.subtract(moved)
        }
    }

    var changes = Changes()
    /// For an app that had to stay, what they had changed before it had to, which counts again once it can go.
    var before: Changes?

    /// Without what moved to the Trash: put back, it is as new to the page as anything a scan finds.
    public mutating func forget(_ moved: Set<URL>) {
        changes.forget(moved)
        before?.forget(moved)
    }
}

extension UninstallSelection {
    public mutating func chosenByHand(_ selected: Set<URL>, in uninstallation: Uninstallation) -> ChosenByHand {
        let (app, changes) = (uninstallation.app, changes(in: selected))
        return withWhatWasChangedBefore(
            .init(selected: changes.selected, deselected: changes.deselected, stayed: keeps(app.reference)), of: app.url
        )
    }

    private mutating func withWhatWasChangedBefore(_ changes: ChosenByHand.Changes, of app: URL) -> ChosenByHand {
        let before = changedBefore[app]?.leavingOut(changes.selected)
        changedBefore[app] = before
        return hadToStay.contains(app)
            ? ChosenByHand(changes: changes, before: before) : ChosenByHand(changes: changes.after(before, of: app))
    }

    public mutating func chosenByHand(_ selected: Set<URL>, in bulk: BulkUninstallation) -> [URL: ChosenByHand] {
        let changes = changes(in: selected)
        let apps = bulk.uninstallations.map(\.app)
        let kept = Set(apps.filter { changes.deselected.contains($0.url) }.map(\.reference))
        var chosen: [String: ChosenByHand.Changes] = [:]
        for item in bulk.items {
            for app in item.apps {
                // Every file of an app that was kept left with it, so each one selected since was selected by hand.
                if changes.selected.contains(item.url) || kept.contains(app) && selected.contains(item.url) {
                    chosen[app, default: .init()].selected.insert(item.url)
                } else if changes.deselected.contains(item.url) {
                    chosen[app, default: .init()].deselected.insert(item.url)
                }
            }
        }
        return Dictionary(apps.map { app in
            var ofApp = chosen[app.reference] ?? .init()
            ofApp.stayed = keeps(app.reference)
            ofApp.keepsItsFiles = kept.contains(app.reference)
            return (app.url, withWhatWasChangedBefore(ofApp, of: app.url))
        }) { first, _ in first }
    }

    /// What was selected of an app that has to stay now is left out, or it would lose those files, until it can go.
    private mutating func changes(of app: InstalledApp, from chosen: ChosenByHand) -> ChosenByHand.Changes {
        var changes = chosen.changes
        guard keeps(app.reference) else { return changes.after(chosen.before, of: app.url) }
        changes.selected = changes.stayed ? changes.selected.intersection(selectable) : []
        if hadToStay.contains(app.url) {
            changedBefore[app.url] = chosen.before ?? chosen.changes.leavingOut(changes.selected)
        }
        return changes
    }

    public mutating func start(
        with suggested: Set<URL>, changedBy chosen: ChosenByHand, in uninstallation: Uninstallation
    ) -> Set<URL> {
        let changes = changes(of: uninstallation.app, from: chosen)
        return (changes.keepsItsFiles ? [] : suggested)
            .union(changes.selected.intersection(selectable)).subtracting(changes.deselected)
    }

    public mutating func start(
        with suggested: Set<URL>, changedBy chosen: [URL: ChosenByHand], in bulk: BulkUninstallation
    ) -> Set<URL> {
        var (added, addedToKept, removed, kept): (Set<URL>, Set<URL>, Set<URL>, Set<URL>) = ([], [], [], [])
        for app in bulk.uninstallations.map(\.app) {
            guard let ofApp = chosen[app.url].map({ changes(of: app, from: $0) }) else { continue }
            let selected = ofApp.selected.intersection(selectable)
            if ofApp.keepsItsFiles {
                kept.formUnion(ofApp.deselected.intersection([app.url]))
                addedToKept.formUnion(selected)
            } else {
                added.formUnion(selected)
            }
            removed.formUnion(ofApp.deselected)
        }
        // The files first, so those deselected by hand stay so when an app that was kept is selected again.
        let files = suggested.union(added).subtracting(removed.subtracting(kept))
        var started = personChanged(from: suggested, to: files, in: bulk)
        started = personChanged(from: started, to: started.subtracting(kept), in: bulk)
        return personChanged(from: started, to: started.union(addedToKept), in: bulk)
    }
}
