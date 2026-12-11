import Foundation
internal import PeelPrivileged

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
        if output.contains("Indexing disabled.") || output.contains("Indexing and searching disabled") {
            return .notIndexing
        }
        return nil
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

    /// Whether Spotlight keeps the index of the disk holding `home` up to date. False when it can't say.
    static func keepsUpToDate(theDiskHolding home: URL) async -> Bool {
        guard let disk = disks(in: .home, home: home).first else { return false }
        return await state(disk.volume) == .indexing
    }

    /// Whether a search of This Mac reads the volume mounted at `volume`: a local one, but not a disk image mounted
    /// read only, as an installer's is, which Spotlight doesn't index and which holds nothing a search is for.
    static func isSearched(_ volume: URL) -> Bool {
        // Read now: a URL keeps what it read, and a disk can be mounted again read only at the same place.
        var volume = volume
        volume.removeAllCachedResourceValues()
        let values = try? volume.resourceValues(forKeys: [.volumeIsLocalKey, .volumeIsReadOnlyKey])
        guard values?.volumeIsLocal == true else { return false }
        return values?.volumeIsReadOnly != true
            || Disks.volume(mountedAt: volume.path(percentEncoded: false)).map(Disks.isADiskImage) != true
    }

    /// The disks a search in `scope` reads: the one holding `home` and, for This Mac, every other local disk mounted.
    /// The startup disk is asked about through the volume that holds the person's files.
    static func disks(in scope: FileSearchCriteria.Scope, home: URL) -> [Disk] {
        let keys: [URLResourceKey] = [.volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeLocalizedNameKey]
        let homeVolume = (try? home.resourceValues(forKeys: [.volumeURLKey]))?.volume ?? URL(filePath: "/")
        let others = scope == .home ? [] : (FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]
        ) ?? []).filter(isSearched)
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
