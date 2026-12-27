import Foundation
internal import PeelPrivileged
import Synchronization

/// Whether Spotlight indexes a disk: File Search finds only what Spotlight has indexed.
enum SpotlightIndex {
    /// A disk a search reads: the volume `mdutil` is asked about, and the name Finder shows for it.
    struct Disk: Sendable, Hashable {
        let volume: URL
        let name: String
    }

    /// What Spotlight does with a volume's index.
    enum State: Sendable, Equatable {
        case indexing
        /// The index still answers searches with what it holds, but isn't kept up to date, as on a full disk.
        case readOnly
        case notIndexing
    }

    /// What `mdutil -s` printed about a volume, or nil when it couldn't say.
    static func state(mdutil output: String) -> State? {
        if output.contains("Index is read-only.") { return .readOnly }
        if output.contains("Indexing enabled.") { return .indexing }
        let words = ["Indexing disabled.", "Indexing and searching disabled", "No index.", "Spotlight server is disabled."]
        return words.contains(where: output.contains) ? .notIndexing : nil
    }

    /// What `mdutil` says in a test, which can't make an index read-only.
    @TaskLocal static var mdutilStandIn: (@Sendable (URL) -> State?)?

    /// Asks `mdutil -s` what Spotlight does with the index of the volume mounted at `volume`.
    @concurrent
    static func state(_ volume: URL) async -> State? {
        if let mdutilStandIn { return mdutilStandIn(volume) }
        guard case .success(let output) = await Subprocess.run(
            "/usr/bin/mdutil", ["-s", volume.path(percentEncoded: false)], timeout: 5
        ) else { return nil }
        return state(mdutil: output.text)
    }

    private static let told = Mutex<[URL: (state: State?, at: ContinuousClock.Instant)]>([:])

    /// The same, asked again only half a minute later, since a search runs at every letter typed. While a network disk
    /// is silent `mdutil` says nothing until its wait ends, whatever volume it is asked about.
    @concurrent
    static func recentState(_ volume: URL) async -> State? {
        if let told = told.withLock({ $0[volume] }), .now - told.at < .seconds(30) { return told.state }
        let state = await state(volume)
        if !Task.isCancelled { told.withLock { $0[volume] = (state, .now) } }
        return state
    }

    /// Whether Spotlight keeps the index of the disk holding `home` up to date. False when it can't say.
    static func keepsUpToDate(theDiskHolding home: URL) async -> Bool {
        guard let disk = disks(in: .home, home: home).first else { return false }
        return await state(disk.volume) == .indexing
    }

    /// Whether a search of This Mac reads `disk`: a local one, but not a disk image mounted read only, as an
    /// installer's is, which Spotlight doesn't index and which holds nothing a search is for.
    static func isSearched(_ disk: MountTable.Mount) -> Bool {
        guard !disk.isOnTheNetwork, !disk.isTheAutomounters, !disk.isHidden else { return false }
        return !disk.isReadOnly || Disks.volume(mountedAt: disk.path).map(Disks.isADiskImage) != true
    }

    /// The disks a search in `scope` reads: the one holding `home` and, for This Mac, every other local disk mounted.
    /// The startup disk is asked about through the volume that holds the person's files.
    static func disks(in scope: FileSearchCriteria.Scope, home: URL) -> [Disk] {
        let homeVolume = (try? home.resourceValues(forKeys: [.volumeURLKey]))?.volume ?? URL(filePath: "/")
        let others = scope == .home ? [] : MountTable.now().mounts.filter(isSearched)
            .map { URL(filePath: $0.path, directoryHint: .isDirectory) }
        var seen = Set<String>()
        return ([homeVolume] + others).compactMap { volume in
            let isStartup = PathPattern.comparablePath(of: volume) == "/"
            let asked = isStartup ? URL(filePath: "/System/Volumes/Data", directoryHint: .isDirectory) : volume
            guard seen.insert(PathPattern.comparablePath(of: asked)).inserted else { return nil }
            let name = (try? volume.resourceValues(forKeys: [.volumeLocalizedNameKey]))?.volumeLocalizedName
            return Disk(volume: asked, name: name ?? volume.lastPathComponent)
        }
    }
}
