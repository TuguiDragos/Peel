import Foundation
import Observation
import PeelCore

@Observable
final class DeveloperLibrary {
    private(set) var environments: [DeveloperEnvironment]?
    @ObservationIgnored private var searchable = SearchableList<DeveloperEnvironment>([]) { $0.searchKey }
    /// The last search and what it found. A view asks again whenever it is drawn.
    @ObservationIgnored private var lastMatch: (query: String, environments: [DeveloperEnvironment])?
    /// The scan this page runs, which a newer one or the Stop button ends.
    let scanRun = ScanRun()
    var isScanning: Bool { scanRun.isRunning }
    var isRemoving = false
    var selection: DeveloperEnvironment.ID?
    var selectedURLs: Set<URL> = []
    private let scan: @Sendable (Exclusions) async -> [DeveloperEnvironment]

    init(
        scanning scan: @escaping @Sendable (Exclusions) async -> [DeveloperEnvironment] = {
            await DeveloperCaches.scan(exclusions: $0)
        }
    ) {
        self.scan = scan
    }

    func environment(_ id: DeveloperEnvironment.ID?) -> DeveloperEnvironment? {
        environments?.first { $0.id == id }
    }

    /// The tools whose name or folders hold `query`, every tool for an empty one.
    func environments(matching query: String) -> [DeveloperEnvironment] {
        guard environments != nil else { return [] }
        if let lastMatch, lastMatch.query == query { return lastMatch.environments }
        let found = searchable.matching(query)
        lastMatch = (query, found)
        return found
    }

    func refresh() async {
        let scan = scan
        guard let result = await scanRun.run({ await scan(ExclusionsStore.shared.exclusions) }) else { return }
        searchable = SearchableList(result) { $0.searchKey }
        lastMatch = nil
        keepSelection(in: result.map(\.selectableRows), after: environments?.map(\.selectableRows) ?? [])
        environments = result
        if let selection, !result.contains(where: { $0.id == selection }) {
            self.selection = nil
        }
    }

    private func environment(of page: CarriedSelection.Page) -> DeveloperEnvironment? {
        environments?.first { $0.page == page }
    }
}

extension DeveloperEnvironment {
    var page: CarriedSelection.Page { Tool.developer.page(id) }
}

extension DeveloperLibrary: CarriesSelection {
    var carriedParts: [CarriedSelection.Part] {
        (environments ?? []).compactMap { environment in
            let selected = environment.locations.filter { selectedURLs.contains($0.url) }
            guard !selected.isEmpty else { return nil }
            return CarriedSelection.Part(
                page: environment.page,
                title: environment.name,
                source: environment.name,
                sourceKey: nil,
                sizes: Dictionary(selected.map { ($0.url, $0.size) }, uniquingKeysWith: { first, _ in first })
            )
        }
    }

    func appToQuit(for part: CarriedSelection.Part) -> String? {
        environment(of: part.page)?.toQuit(beforeMoving: Set(part.sizes.keys))
    }

    /// Moves nothing while one of the environment's apps is open: files never move out from under a running app.
    func move(_ part: CarriedSelection.Part, apps: AppLibrary) async -> TrashResult? {
        guard let environment = environment(of: part.page) else { return TrashResult() }
        guard environment.toQuit(beforeMoving: Set(part.sizes.keys)) == nil else { return nil }
        let moving = environment.locations.filter { selectedURLs.contains($0.url) && part.sizes.keys.contains($0.url) }
        return await TrashService(exclusions: ExclusionsStore.shared.exclusions).trash(
            moving.map(\.url), refusing: TrashService.refusingWhatChangedSinceTheScan(moving)
        )
    }

    func lists(_ moved: MovedItems) -> Bool {
        environments?.contains { $0.locations.contains { moved.touches($0.url) } } == true
    }

    func refresh(after parts: [CarriedSelection.Part], moved: MovedItems, apps: AppLibrary) async {
        await refresh()
    }

    func choose(_ page: CarriedSelection.Page) {
        selection = page.scope
    }
}
