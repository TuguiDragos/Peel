import Foundation
internal import PeelPrivileged

/// An updater built from the one of Chromium, such as GoogleUpdater: one copy keeps all the apps of its maker up to
/// date, and removes itself once the last of them has gone (chromium/src, `docs/updater/functional_spec.md`).
struct SharedUpdater: Sendable {
    let identifiers: [String]
    /// The account's Library or the Mac's: a copy for one says nothing of the files of a copy for the other.
    private let library: String
    private let folders: [String]

    private static let endsOfItsLabel = [".wake", ".wake.system"]

    static func isItsJob(named name: String) -> Bool {
        endsOfItsLabel.contains { name.hasSuffix($0 + ".plist") }
    }

    /// Read from the job it writes (`chrome/updater/mac/setup/wake_task.mm`), while the program of that job is there.
    init?(job url: URL) {
        guard let job = JobDefinition(contentsOf: url), job.arguments.contains("--wake-all"),
              let identifier = job.associated.first,
              Self.endsOfItsLabel.contains(where: { job.label == identifier + $0 }),
              let path = job.program.flatMap({ PathComponents.outermostApp(of: $0) })
        else { return nil }
        // The bundle is at `<Library>/Application Support/<maker>/<updater>/Current/<updater>.app`.
        let bundle = URL(filePath: path, directoryHint: .isDirectory)
        let folder = bundle.deletingLastPathComponent().deletingLastPathComponent()
        let maker = folder.deletingLastPathComponent(), support = maker.deletingLastPathComponent()
        let library = support.deletingLastPathComponent()
        guard support.lastPathComponent == "Application Support", Plugins.declaredIdentifier(at: bundle) == identifier
        else { return nil }
        // The older updater it carries is installed and removed with it (`chrome/updater/mac/setup/keystone.mm`).
        let older = (try? FileManager.default.contentsOfDirectory(
            at: bundle.appending(path: "Contents/Helpers"), includingPropertiesForKeys: nil
        ))?.filter { $0.pathExtension == "bundle" } ?? []
        let foldersOfOlder = older.map {
            library.appending(path: maker.lastPathComponent)
                .appending(path: $0.deletingPathExtension().lastPathComponent)
        }
        identifiers = ([identifier] + older.compactMap { Plugins.declaredIdentifier(at: $0) }).map { $0.lowercased() }
        self.library = PathPattern.comparablePath(of: library)
        folders = ([folder] + foldersOfOlder).map { PathPattern.comparablePath(of: $0) }
    }

    func keeps(_ leftover: Leftover) -> Bool {
        let key = LeftoverMatcher.key(from: leftover.url.lastPathComponent, kind: leftover.kind).lowercased()
        let path = PathPattern.comparablePath(of: leftover.url)
        guard PathComponents.isPath(path, inside: library) else { return false }
        return identifiers.contains { key == $0 || key.hasPrefix($0 + ".") } || folders.contains {
            PathComponents.isPath(path, atOrInside: $0) || PathComponents.isPath($0, inside: path)
        }
    }
}

extension LeftoverScanner {
    func sharedUpdaters(besides app: InstalledApp) async -> [SharedUpdater] {
        var updaters: [SharedUpdater] = []
        for location in environment.locations where location.kind == .launchAgents || location.kind == .launchDaemons {
            guard case .names(let names) = await reads.listing(ofThePlace: location.url) else { continue }
            for job in names.filter(SharedUpdater.isItsJob).map({ location.url.appending(path: $0) }) {
                // The program a job names can be on a disk that no longer answers.
                let read = await SlowRead.answer(about: PathPattern.comparablePath(of: job)) { SharedUpdater(job: job) }
                if let updater = read ?? nil { updaters.append(updater) }
            }
        }
        return updaters.filter { !$0.identifiers.contains(app.bundleIdentifier?.lowercased() ?? "") }
    }
}

extension LeftoverScan {
    func holdingBack(whatStaysWith updaters: [SharedUpdater]) -> LeftoverScan {
        guard !updaters.isEmpty else { return self }
        return LeftoverScan(
            leftovers: leftovers.map { leftover in
                updaters.contains { $0.keeps(leftover) } ? leftover.heldBack(.sharedUpdater) : leftover
            },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }
}
