import PeelCore

enum WhoRemoves: Equatable {
    case itsPage
    case elsewhere(RemovedElsewhere)

    var removedElsewhere: RemovedElsewhere? {
        if case .elsewhere(let removed) = self { removed } else { nil }
    }
}
