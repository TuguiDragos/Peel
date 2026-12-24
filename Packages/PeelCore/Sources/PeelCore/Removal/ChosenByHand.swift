public import Foundation

/// What the person changed of Peel's suggestion for an app, which the next page made for it starts from. A row left as
/// suggested follows the new page, since the other chosen apps can change what it suggests.
public struct ChosenByHand: Sendable, Equatable {
    fileprivate var selected: Set<URL> = []
    fileprivate var deselected: Set<URL> = []
    /// Whether the app stayed on that page, and whether it was deselected on the page of several apps, which keeps its
    /// files out of the selection too.
    fileprivate var stayed = false
    fileprivate var keepsItsFiles = false

    /// Without what moved to the Trash: put back, it is as new to the page as anything a scan finds.
    public mutating func forget(_ moved: Set<URL>) {
        selected.subtract(moved)
        deselected.subtract(moved)
    }
}

extension UninstallSelection {
    public func chosenByHand(_ selected: Set<URL>, in uninstallation: Uninstallation) -> ChosenByHand {
        let changes = changes(in: selected)
        if let before = changedBefore[uninstallation.app.url], changes.selected.isEmpty { return before }
        return ChosenByHand(
            selected: changes.selected, deselected: changes.deselected, stayed: keeps(uninstallation.app.reference)
        )
    }

    /// What the person changed for each chosen app, by where the app is.
    public func chosenByHand(_ selected: Set<URL>, in bulk: BulkUninstallation) -> [URL: ChosenByHand] {
        let changes = changes(in: selected)
        let apps = bulk.uninstallations.map(\.app)
        let kept = Set(apps.filter { changes.deselected.contains($0.url) }.map(\.reference))
        var chosen: [String: ChosenByHand] = [:]
        for item in bulk.items {
            for app in item.apps {
                // Every file of an app that was kept left with it, so each one selected since was selected by hand.
                if changes.selected.contains(item.url) || kept.contains(app) && selected.contains(item.url) {
                    chosen[app, default: ChosenByHand()].selected.insert(item.url)
                } else if changes.deselected.contains(item.url) {
                    chosen[app, default: ChosenByHand()].deselected.insert(item.url)
                }
            }
        }
        return Dictionary(apps.map { app in
            if let before = changedBefore[app.url], chosen[app.reference] == nil { return (app.url, before) }
            var ofApp = chosen[app.reference] ?? ChosenByHand()
            ofApp.stayed = keeps(app.reference)
            ofApp.keepsItsFiles = kept.contains(app.reference)
            return (app.url, ofApp)
        }) { first, _ in first }
    }

    /// The selection a page just made starts with: what Peel `suggested`, with what the person chose before over it.
    /// What they selected of an app that could go then and has to stay now is left out, or it would lose those files.
    public mutating func start(
        with suggested: Set<URL>, changedBy chosen: ChosenByHand, in uninstallation: Uninstallation
    ) -> Set<URL> {
        if hadToStay.contains(uninstallation.app.url) { changedBefore[uninstallation.app.url] = chosen }
        let selected = keeps(uninstallation.app.reference) && !chosen.stayed ? [] : chosen.selected
        return (chosen.keepsItsFiles ? [] : suggested)
            .union(selected.intersection(selectable)).subtracting(chosen.deselected)
    }

    public mutating func start(
        with suggested: Set<URL>, changedBy chosen: [URL: ChosenByHand], in bulk: BulkUninstallation
    ) -> Set<URL> {
        var (added, addedToKept, removed, kept): (Set<URL>, Set<URL>, Set<URL>, Set<URL>) = ([], [], [], [])
        for app in bulk.uninstallations.map(\.app) {
            guard let ofApp = chosen[app.url] else { continue }
            if hadToStay.contains(app.url) { changedBefore[app.url] = ofApp }
            let selected = keeps(app.reference) && !ofApp.stayed ? [] : ofApp.selected.intersection(selectable)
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
