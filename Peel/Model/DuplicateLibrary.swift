import Foundation
import Observation
import PeelCore

enum DuplicateRow: Hashable {
    case folder(DuplicateFolderGroup.ID)
    case file(DuplicateGroup.ID)
}

@Observable
final class DuplicateLibrary {
    private static let foldersKey = "duplicateFolders"
    private static let keptFoldersKey = "duplicateKeptFolders"

    /// The folders to scan. It has no initial value, so what `init` reads is not saved again: only a change is,
    /// and the default folders stay a default until the user changes the list.
    var folders: [URL] {
        didSet {
            defaults.set(folders.map { $0.path(percentEncoded: false) }, forKey: Self.foldersKey)
            let stillScanned = keptFolders.intersection(folders)
            if stillScanned != keptFolders { keptFolders = stillScanned }
        }
    }
    /// The folders whose copies always stay, always among `folders`.
    private(set) var keptFolders: Set<URL> {
        didSet {
            defaults.set(keptFolders.map { $0.path(percentEncoded: false) }.sorted(), forKey: Self.keptFoldersKey)
        }
    }
    private(set) var names: [URL: String] = [:]
    private(set) var reasons: [URL: DuplicateFinder.Refusal] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    var kind = FileKind.any
    var minimumSize = DuplicateScanOptions.defaultMinimumSize
    private(set) var scan: DuplicateScan? {
        didSet {
            listChanges += 1
            readScan()
        }
    }
    @ObservationIgnored private var listChanges = 0
    /// The space each duplicate file frees, by path. Built once per scan, with `reclaimableFolders` and the
    /// counts below, so reading the selection's sizes doesn't walk the whole scan on every change.
    private(set) var reclaimable: [URL: Int64] = [:]
    private(set) var reclaimableFolders: [URL: Int64] = [:]
    private(set) var copyCount = 0
    private(set) var groupCount = 0
    private(set) var progress: DuplicateScanProgress?
    /// Whether the scan has reached its file step. Set by the first `.collecting`, which only the file step
    /// reports, or from the start when a kind is chosen, since folders are then not compared.
    private(set) var isOnFiles = false
    private(set) var isScanning = false
    /// True when the last scan was stopped before it ended, so the page says so rather than offer a first scan.
    private(set) var wasStopped = false
    var isRemoving = false
    var selection: DuplicateRow?
    private(set) var selectedURLs: Set<URL> = []
    private(set) var selectedFolders: Set<URL> = []
    /// What each selected copy frees, kept with the selection: a check changes one entry, so the move bar does not
    /// walk a selection that can reach a hundred thousand copies at every check.
    @ObservationIgnored private var selectedSizes: [URL: Int64?] = [:]
    /// The exclusions the list is filtered by: those the scan ran under, or those it was narrowed to since.
    private var filteredBy = Exclusions.none

    private var finder: DuplicateFinder { DuplicateFinder(exclusions: exclusionsStore.exclusions) }
    private var scanTask: Task<Void, Never>?
    /// Numbers each scan, so a stopped scan that finishes late can't replace a newer scan's results.
    private var generation = 0
    /// A move waits for it, so no copy goes from a folder the person has just chosen to keep.
    @ObservationIgnored private var judging: Task<Void, Never>?

    typealias Scanning = @Sendable (
        DuplicateScanOptions, Exclusions, @escaping @Sendable (DuplicateScanProgress) -> Void
    ) async throws -> DuplicateScan
    @ObservationIgnored private let scanning: Scanning
    @ObservationIgnored private let exclusionsStore: ExclusionsStore

    init(
        defaults: UserDefaults = PeelPreferences.store,
        exclusions: ExclusionsStore = .shared,
        scanning: @escaping Scanning = {
            try await DuplicateFinder(exclusions: $1, digestMemory: DigestMemory()).scan($0, progress: $2)
        }
    ) {
        self.defaults = defaults
        self.scanning = scanning
        exclusionsStore = exclusions
        let saved = { (key: String) in defaults.stringArray(forKey: key)?.map(Self.folder(atPath:)) }
        let folders = saved(Self.foldersKey) ?? DuplicateFinder().defaultFolders
        self.folders = folders
        keptFolders = Set(saved(Self.keptFoldersKey) ?? []).intersection(folders)
    }

    private static func folder(atPath path: String) -> URL {
        URL(filePath: path, directoryHint: .isDirectory)
    }

    func group(of row: DuplicateRow?) -> DuplicateGroup? {
        guard case .file(let id) = row else { return nil }
        return scan?.groups.first { $0.id == id }
    }

    func folderGroup(of row: DuplicateRow?) -> DuplicateFolderGroup? {
        guard case .folder(let id) = row else { return nil }
        return scan?.folderGroups.first { $0.id == id }
    }

    var selectedCount: Int {
        selectedURLs.count + selectedFolders.count
    }

    private func readScan() {
        guard let scan else {
            reclaimable = [:]
            reclaimableFolders = [:]
            copyCount = 0
            groupCount = 0
            return
        }
        reclaimable = Dictionary(
            scan.groups.flatMap(\.files).map { ($0.url, $0.reclaimableSize) }
        ) { first, _ in first }
        reclaimableFolders = Dictionary(
            scan.folderGroups.flatMap(\.folders).map { ($0.url, $0.reclaimableSize) }
        ) { first, _ in first }
        copyCount =
            scan.groups.reduce(0) { $0 + $1.files.count } + scan.folderGroups.reduce(0) { $0 + $1.folders.count }
        groupCount = scan.groups.count + scan.folderGroups.count
    }

    /// Adds the folders Peel can scan and returns the others, each with why.
    func add(_ urls: [URL]) async -> [DuplicateScan.FolderSetAside] {
        let reasons = await finder.refusals(of: urls)
        var refused: [DuplicateScan.FolderSetAside] = []
        for (url, reason) in zip(urls, reasons) {
            if let reason {
                refused.append(DuplicateScan.FolderSetAside(url: url, reason: reason))
            } else if !folders.contains(url) {
                folders.append(url)
            }
        }
        return refused
    }

    func lookAtFolders() async {
        await withTaskGroup { group in
            for folder in folders { group.addTask { await self.look(at: folder) } }
        }
    }

    func look(at folder: URL) async {
        let look = await finder.look(at: folder)
        if let name = look.name { names[folder] = name }
        reasons[folder] = look.reason
    }

    /// A scan clears the list, so none starts while a move to the Trash is taking what it lists.
    var canScan: Bool { !folders.isEmpty && !isRemoving }

    var scanOptions: DuplicateScanOptions {
        var options = DuplicateScanOptions(folders: folders)
        options.keptFolders = folders.filter(keptFolders.contains)
        options.kind = kind
        options.minimumSize = minimumSize
        return options
    }

    /// Starts a new scan. The previous one is canceled but not waited for, since a read stuck on a network
    /// share would hold back every later scan. Whatever it returns is dropped by its `generation`.
    func startScan() {
        guard canScan else { return }
        scanTask?.cancel()
        generation += 1
        let current = generation
        scanTask = Task { await runScan(current) }
    }

    /// Shows the scan stopped at once, as the other pages do. The scan itself ends a moment later, or once a read
    /// stuck on a network share returns, and what it found is dropped by its `generation`.
    func stop() {
        scanTask?.cancel()
        generation += 1
        progress = nil
        if isScanning { wasStopped = true }
        isScanning = false
    }

    func clearResults() {
        scan = nil
        selection = nil
        select([], folders: [])
    }

    func keepCopies(_ isKept: Bool, in folder: URL) {
        if isKept { keptFolders.insert(folder) } else { keptFolders.remove(folder) }
        judging = Task { [earlier = judging] in
            await earlier?.value
            while let scan {
                let files = selectedURLs, folders = selectedFolders, current = listChanges
                let judged = await scan.keeping(isKept, copiesIn: folder, files: files, folders: folders)
                // What changed the list or the selection meanwhile is judged with them.
                guard current == listChanges, files == selectedURLs, folders == selectedFolders else { continue }
                return show(judged.scan, files: judged.files, folders: judged.folders)
            }
        }
    }

    /// Narrows the list to what `exclusions` leave, since Duplicates scans only when asked, or starts the scan that
    /// compared nothing while they could not be read.
    func leaveOut(_ exclusions: Exclusions) async {
        guard let scan, exclusions != filteredBy else { return }
        guard !scan.exclusionsNotKnown else {
            if exclusions.isKnown { startScan() }
            return
        }
        let current = generation
        let excluded = await scan.excluded(by: exclusions)
        guard current == generation, let latest = self.scan else { return }
        filteredBy = exclusions
        guard !excluded.isEmpty else { return }
        narrow(latest, leavingOut: excluded)
    }

    /// Shows `scan` without `gone`, keeping selected only what it still lists, and never every copy of a group.
    private func narrow(_ scan: DuplicateScan, leavingOut gone: Set<URL>) {
        let narrowed = scan.narrowed(leavingOut: gone, files: selectedURLs, folders: selectedFolders)
        show(narrowed.scan, files: narrowed.files, folders: narrowed.folders)
    }

    private func show(_ scan: DuplicateScan, files: Set<URL>, folders: Set<URL>) {
        self.scan = scan
        select(files, folders: folders)
        if let selection, !scan.holds(selection) {
            self.selection = nil
        }
    }

    private func runScan(_ current: Int) async {
        clearResults()
        isScanning = true
        wasStopped = false
        progress = nil
        isOnFiles = kind != .any
        let options = scanOptions
        // Read at launch, so only a scan asked for in its first moments waits for them.
        if !exclusionsStore.exclusions.isKnown, !exclusionsStore.exclusions.isUnreadable {
            await exclusionsStore.load()
            guard current == generation else { return }
        }
        let exclusions = exclusionsStore.exclusions

        let (updates, continuation) = AsyncStream.makeStream(
            of: DuplicateScanProgress.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        // Whichever way this ends: a stream never finished keeps the task reading it suspended for good.
        defer { continuation.finish() }
        let progressUpdates = Task {
            for await update in updates {
                // A scan stopped or replaced reports on until it notices, over the newer scan's progress otherwise.
                guard current == generation else { break }
                if case .collecting = update {
                    isOnFiles = true
                }
                progress = update
            }
        }
        do {
            let result = try await scanning(options, exclusions) { continuation.yield($0) }
            await IconCache.warm(files: result.groups.map(\.files[0].url), side: AppIcon.inAList)
            guard current == generation else { return }
            scan = result
            filteredBy = exclusions
            select(result.suggestedSelection, folders: result.suggestedFolderSelection)
        } catch {}
        continuation.finish()
        await progressUpdates.value
        guard current == generation else { return }
        progress = nil
        isScanning = false
        // The scan ran under the exclusions as they were when it started, so leave out anything excluded since.
        await leaveOut(exclusionsStore.exclusions)
    }

    func isSelected(_ file: DuplicateFile) -> Bool {
        selectedURLs.contains(file.url)
    }

    func canChange(_ file: DuplicateFile, in group: DuplicateGroup) -> Bool {
        DuplicateScan.canChange(file, in: group, selected: selectedURLs)
    }

    /// How many copies of `group` are not selected, which a page counts once and gives each copy's checkbox.
    func staying(in group: DuplicateGroup) -> Int {
        DuplicateScan.staying(in: group, selected: selectedURLs)
    }

    func canChange(_ file: DuplicateFile, staying: Int) -> Bool {
        DuplicateScan.canChange(file, staying: staying, selected: selectedURLs)
    }

    /// Changes nothing that would leave the group with no copy.
    func setSelected(_ isSelected: Bool, _ file: DuplicateFile, in group: DuplicateGroup) {
        guard canChange(file, in: group) else { return }
        if isSelected {
            selectedURLs.insert(file.url)
            selectedSizes.updateValue(reclaimable[file.url], forKey: file.url)
        } else {
            unselect([file.url])
        }
    }

    func toggle(_ copy: URL, in group: DuplicateGroup) -> Bool {
        guard !isRemoving, let file = group.files.first(where: { $0.url == copy }),
              canChange(file, in: group) else { return false }
        setSelected(!isSelected(file), file, in: group)
        return true
    }

    /// What the selection in `group` would free.
    func selectedSize(in group: DuplicateGroup) -> Int64 {
        group.files.filter { selectedURLs.contains($0.url) }.map(\.reclaimableSize).cappedSum
    }

    func isSelected(_ folder: DuplicateFolder) -> Bool {
        selectedFolders.contains(folder.url)
    }

    func canChange(_ folder: DuplicateFolder, in group: DuplicateFolderGroup) -> Bool {
        canChange(folder, staying: staying(in: group))
    }

    /// How many copies of `group` are not selected, which a page counts once and gives each copy's checkbox.
    func staying(in group: DuplicateFolderGroup) -> Int {
        group.folders.count { !selectedFolders.contains($0.url) }
    }

    func canChange(_ folder: DuplicateFolder, staying: Int) -> Bool {
        DuplicateScan.canChange(folder, staying: staying, selected: selectedFolders)
    }

    /// Changes nothing that would leave the group with no copy.
    func setSelected(_ isSelected: Bool, _ folder: DuplicateFolder, in group: DuplicateFolderGroup) {
        guard canChange(folder, in: group) else { return }
        if isSelected {
            selectedFolders.insert(folder.url)
            selectedSizes.updateValue(reclaimableFolders[folder.url], forKey: folder.url)
        } else {
            unselect([folder.url])
        }
    }

    func toggle(_ copy: URL, in group: DuplicateFolderGroup) -> Bool {
        guard !isRemoving, let folder = group.folders.first(where: { $0.url == copy }),
              canChange(folder, in: group) else { return false }
        setSelected(!isSelected(folder), folder, in: group)
        return true
    }

    func selectedSize(in group: DuplicateFolderGroup) -> Int64 {
        group.folders.filter { selectedFolders.contains($0.url) }.map(\.reclaimableSize).cappedSum
    }

    /// Selects in `groups` and `folderGroups` what Peel suggests, as after a scan, and nothing else of theirs.
    func selectRecommended(in groups: [DuplicateGroup], _ folderGroups: [DuplicateFolderGroup]) {
        guard let scan else { return }
        let chosen = scan.selectingRecommended(in: groups, folderGroups, files: selectedURLs, folders: selectedFolders)
        select(chosen.files, folders: chosen.folders)
    }

    func deselectAll(in groups: [DuplicateGroup], _ folderGroups: [DuplicateFolderGroup]) {
        guard let scan else { return }
        let chosen = scan.deselecting(groups, folderGroups, files: selectedURLs, folders: selectedFolders)
        select(chosen.files, folders: chosen.folders)
    }

    /// Selects exactly `files` and `folders`.
    private func select(_ files: Set<URL>, folders: Set<URL>) {
        selectedURLs = files
        selectedFolders = folders
        selectedSizes = [:]
        for url in files { selectedSizes.updateValue(reclaimable[url], forKey: url) }
        for url in folders { selectedSizes.updateValue(reclaimableFolders[url], forKey: url) }
    }

    private func unselect(_ urls: some Collection<URL>) {
        selectedURLs.subtract(urls)
        selectedFolders.subtract(urls)
        for url in urls { selectedSizes.removeValue(forKey: url) }
    }
}

private extension DuplicateScan {
    func holds(_ row: DuplicateRow) -> Bool {
        switch row {
        case .folder(let id): folderGroups.contains { $0.id == id }
        case .file(let id): groups.contains { $0.id == id }
        }
    }
}

extension DuplicateLibrary: StoppableWork {
    var isRunning: Bool { isScanning }
    /// At once, since it runs only when the person asks for it.
    var saysItRuns: Bool { isScanning }
}

extension DuplicateLibrary: CarriesSelection {
    var carriedParts: [CarriedSelection.Part] {
        guard selectedCount > 0 else { return [] }
        return [CarriedSelection.Part(
            page: Tool.duplicates.page(),
            title: String(localized: Tool.duplicates.title),
            source: Tool.duplicates.title.inEnglish,
            sourceKey: "tool",
            sizes: selectedSizes,
            movesLast: true
        )]
    }

    func move(_ part: CarriedSelection.Part, apps: AppLibrary) async -> TrashResult? {
        await judging?.value
        guard let scan else { return TrashResult() }
        let result = await DuplicateRemoval.trash(
            selectedURLs.filter { part.sizes.keys.contains($0) },
            folders: selectedFolders.filter { part.sizes.keys.contains($0) },
            from: scan,
            using: TrashService(exclusions: exclusionsStore.exclusions),
            correcting: DigestMemory()
        )
        guard !result.isStopped else { return result }
        // What turned out not to hold the bytes it was kept with is no copy of it either.
        let gone = Set(result.trashed.map(\.originalURL))
            .union(result.failures.filter { $0.reason == .notTheSameBytes }.map(\.url))
        // Reads the list again, since an exclusion can have narrowed it while the move ran.
        guard let latest = self.scan else { return result }
        narrow(latest, leavingOut: gone)
        return result
    }

    func lists(_ moved: MovedItems) -> Bool {
        scan?.copies(touchedBy: moved).isEmpty == false
    }

    /// Takes out of the list what another page moved, which may be a copy this page shows and never had selected, even
    /// the one it keeps, and a folder copy that held what moved. What this page's own move took is out already.
    func refresh(after parts: [CarriedSelection.Part], moved: MovedItems, apps: AppLibrary) async {
        let asked = selectedURLs.union(selectedFolders).union(parts.flatMap(\.sizes.keys))
        guard let scan else { return }
        let gone = scan.copiesGone(inGroupsHolding: asked).union(scan.copies(touchedBy: moved))
        guard !gone.isEmpty else { return }
        narrow(scan, leavingOut: gone)
    }

    func deselect(_ part: CarriedSelection.Part) {
        unselect(part.sizes.keys)
    }
}
