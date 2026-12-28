import PeelCore

/// Who removes an app: its own page in Peel, or what `RemovedElsewhere` names.
enum WhoRemoves: Equatable {
    case itsPage
    case elsewhere(RemovedElsewhere)

    var removedElsewhere: RemovedElsewhere? {
        if case .elsewhere(let removed) = self { removed } else { nil }
    }
}
