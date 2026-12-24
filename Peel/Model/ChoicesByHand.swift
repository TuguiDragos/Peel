import Foundation
import PeelCore

/// What the person chose by hand on the pages of Applications, for each app while its checkbox in the list or its row
/// is chosen. A page is made again whenever the batch changes or its app updates, and starts from this.
final class ChoicesByHand {
    private(set) var byApp: [InstalledApp.ID: ChosenByHand] = [:]

    subscript(app: InstalledApp.ID) -> ChosenByHand? {
        get { byApp[app] }
        set { byApp[app] = newValue }
    }

    func keepOnly(_ apps: Set<InstalledApp.ID>) {
        byApp = byApp.filter { apps.contains($0.key) }
    }

    func forget(_ moved: Set<URL>) {
        for app in byApp.keys { byApp[app]?.forget(moved) }
    }
}
