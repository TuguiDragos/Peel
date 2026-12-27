import Foundation
import Observation
import PeelCore

@Observable
final class FileSearchLibrary {
    var criteria = FileSearchCriteria()
    private(set) var results: FileSearchResults?
    private(set) var searchedCriteria: FileSearchCriteria?
    /// The criteria `results` answer.
    private var answered: FileSearchCriteria?
    let scanRun = ScanRun()
    /// True while a search runs, and while one is due because the words changed since the last was asked, so the
    /// page stays busy between two searches while someone types.
    var isSearching: Bool {
        scanRun.isRunning || (criteria.isSearchable && criteria != searchedCriteria)
    }
    var isRemoving = false
    var selectedURLs: Set<URL> = [] {
        didSet {
            if selection.outside.keys.contains(where: { !selectedURLs.contains($0) }) {
                selection.forgetUnselected(selectedURLs)
            }
        }
    }
    /// The file the detail shows. The files selected for the Trash are `selectedURLs`.
    var chosen: URL?
    /// The files Peel recommends: not the ones that need an administrator, the ones an app keeps for itself, nor the
    /// ones held back, in a repository or in /Users/Shared.
    private(set) var recommendedURLs: Set<URL> = []
    /// The selected files a newer search no longer lists, which stay selected until the person deselects them.
    private(set) var selection = SearchSelection()
    /// True once the person chose to keep those files selected, until another search leaves out others.
    private(set) var keepsWhatIsOutside = false
    private var sizes: [URL: Int64] = [:]
    private var generation = 0
    /// The exclusions the list is filtered by: those the search ran under, or those it was narrowed to since.
    private var filteredBy = Exclusions.none
    /// Where files left the list that answered these words. Spotlight can take half a minute to find one put back.
    private var movedFrom: (answering: FileSearchCriteria, places: Set<URL>)?
    private let run: @Sendable (FileSearchCriteria, Exclusions, Set<URL>) async -> FileSearchResults
    private let narrowing: @Sendable ([FoundFile], Exclusions) async -> [FoundFile]
    private let exclusionsNow: () -> Exclusions
    /// Moves whenever another list lands, so that narrowing the one before it writes nothing over it.
    private var listsLanded = 0
    /// The last narrowing asked for. Each waits for the one before, or both would count what they leave out.
    @ObservationIgnored private var lastNarrowing: Task<Void, Never>?

    init(
        run: @escaping @Sendable (FileSearchCriteria, Exclusions, Set<URL>) async -> FileSearchResults = {
            await FileSearch.run($0, exclusions: $1, alsoAt: $2)
        },
        narrowing: @escaping @Sendable ([FoundFile], Exclusions) async -> [FoundFile] = {
            await keeping($0, under: $1)
        },
        exclusionsNow: @escaping () -> Exclusions = { ExclusionsStore.shared.exclusions }
    ) {
        self.run = run
        self.narrowing = narrowing
        self.exclusionsNow = exclusionsNow
    }

    func file(at url: URL?) -> FoundFile? {
        results?.files.first { $0.url == url }
    }

    /// Selects the chosen file or takes it out, for the keyboard: a list takes focus as a whole, so Tab never reaches
    /// a row's checkbox. False where that checkbox is off.
    func toggleChosen() -> Bool {
        guard let file = file(at: chosen), !file.isLeftAlone, !isRemoving else { return false }
        setSelected(!isSelected(file.url), for: file.url)
        return true
    }

    /// Searches once the typing rests, unless a search for these words has answered or a page still waits for it.
    func searchIfDue() async {
        guard criteria != searchedCriteria || scanRun.isAbandoned else { return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        await ScanRun.$isAskedFor.withValue(true) { await search() }
    }

    func search() async {
        generation += 1
        let current = generation
        let criteria = criteria
        searchedCriteria = criteria
        guard criteria.isSearchable else {
            scanRun.stop()
            forgetResults()
            return
        }
        let exclusions = exclusionsNow()
        let run = run, places = movedFrom?.answering == criteria ? movedFrom?.places ?? [] : []
        guard let found = await scanRun.run({
            let found = await run(criteria, exclusions, places)
            await IconCache.warm(files: found.files.map(\.url), side: AppIcon.inATable)
            return found
        }) else {
            // Canceled with the task that asked for it, as when the page goes away, the search answered nothing,
            // so the page asks again when it comes back. Stopped or replaced by a newer search, it counts as asked.
            if !scanRun.wasStopped, current == generation { searchedCriteria = nil }
            // Stopped, it leaves no list that answers other words than those now asked.
            if scanRun.wasStopped, current == generation, criteria != answered { forgetResults() }
            return
        }
        let known = results?.files ?? []
        listsLanded += 1
        results = found
        answered = criteria
        filteredBy = exclusions
        recommendedURLs = Set(found.files.filter(\.isRecommended).map(\.url))
        keepSelection(was: known, now: found.files)
        // The search ran under the exclusions as they were when it started, so leave out anything excluded since.
        await leaveOut(exclusionsNow())
    }

    private func forgetResults() {
        let known = results?.files ?? []
        listsLanded += 1
        results = nil
        answered = nil
        recommendedURLs = []
        keepSelection(was: known, now: [])
    }

    private func keepSelection(was known: [FoundFile], now files: [FoundFile]) {
        let outsideBefore = Set(selection.outside.keys)
        selectedURLs = selection.update(selectedURLs, was: known, now: files)
        if Set(selection.outside.keys) != outsideBefore { keepsWhatIsOutside = false }
        sizes = Dictionary(
            (files + selection.outside.values).map { ($0.url, $0.size) }, uniquingKeysWith: { first, _ in first }
        )
    }

    /// Keeps selected the files no longer listed, and stops saying so until another search leaves out others.
    func keepWhatIsOutside() {
        keepsWhatIsOutside = true
    }

    func deselectWhatIsOutside() {
        let outside = selection.outside.keys
        selectedURLs = selection.deselectOutside(from: selectedURLs)
        for url in outside {
            sizes[url] = nil
        }
    }

    /// Narrows the list to what `exclusions` leave. File Search runs only when asked, so without this a file
    /// excluded from its own row would stay listed and selected until the move refused it.
    func leaveOut(_ exclusions: Exclusions) async {
        guard results != nil || !selection.outside.isEmpty, exclusions != filteredBy else { return }
        // Exclusions Peel couldn't read left everything out for a reason now gone, and an entry taken off the list
        // brings back what it left out: narrowing brings nothing back.
        let leftOutAsExcluded = (results?.leftOut[.excluded] ?? 0) > 0
        if !filteredBy.isKnown && exclusions.isKnown
            || leftOutAsExcluded && exclusions.bringsBackSomethingLeftOut(by: filteredBy) {
            await search()
            return
        }
        let before = lastNarrowing
        let turn = Task {
            await before?.value
            await narrow(to: exclusions)
        }
        lastNarrowing = turn
        await turn.value
    }

    private func narrow(to exclusions: Exclusions) async {
        guard exclusions != filteredBy else { return }
        let listed = results?.files ?? []
        let current = generation
        let list = listsLanded
        let kept = await narrowing(listed, exclusions)
        let outside = Array(selection.outside.values)
        let keptOutside = await narrowing(outside, exclusions)
        guard current == generation else { return }
        guard list == listsLanded else {
            await narrow(to: exclusions)
            return
        }
        filteredBy = exclusions
        let goneOutside = Set(outside.map(\.url)).subtracting(keptOutside.map(\.url))
        selection.forget(goneOutside)
        selectedURLs.subtract(goneOutside)
        guard kept.count < listed.count else { return }
        let gone = Set(listed.map(\.url)).subtracting(kept.map(\.url))
        self.results?.files = kept
        self.results?.leftOut[.excluded, default: 0] += gone.count
        selectedURLs.subtract(gone)
        recommendedURLs.subtract(gone)
        for url in gone {
            sizes[url] = nil
        }
    }

    /// Runs off the main actor, since checking each file resolves links on disk.
    @concurrent
    private static func keeping(_ files: [FoundFile], under exclusions: Exclusions) async -> [FoundFile] {
        exclusions.keeping(files, url: \.url)
    }

}

extension FileSearchLibrary: CarriesSelection {
    var carriedParts: [CarriedSelection.Part] {
        guard !selectedURLs.isEmpty else { return [] }
        return [CarriedSelection.Part(
            page: Tool.fileSearch.page(),
            title: String(localized: Tool.fileSearch.title),
            source: Tool.fileSearch.title.inEnglish,
            sourceKey: "tool",
            sizes: Dictionary(uniqueKeysWithValues: selectedURLs.map { ($0, sizes[$0]) })
        )]
    }

    func move(_ part: CarriedSelection.Part, apps: AppLibrary) async -> TrashResult? {
        let files = ((results?.files ?? []) + selection.outside.values).filter {
            selectedURLs.contains($0.url) && part.sizes.keys.contains($0.url) && !$0.isLeftAlone
        }
        return await FileSearch.trash(files, using: TrashService(exclusions: ExclusionsStore.shared.exclusions))
    }

    func lists(_ moved: MovedItems) -> Bool {
        results?.files.contains { moved.touches($0.url) } == true
    }

    func refresh(after parts: [CarriedSelection.Part], moved: MovedItems, apps: AppLibrary) async {
        if let answered {
            let gone = results?.files.map(\.url).filter(moved.touches) ?? []
            let earlier = movedFrom?.answering == answered ? movedFrom?.places ?? [] : []
            movedFrom = (answered, earlier.union(gone))
        }
        await search()
    }
}
