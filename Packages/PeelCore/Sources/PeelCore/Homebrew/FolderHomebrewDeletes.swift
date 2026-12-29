public import Foundation
import PeelPrivileged

/// A folder Homebrew installed whole, which it also deletes whole, at an uninstall and at an upgrade, with what was
/// added to it since.
public struct FolderHomebrewDeletes: Sendable, Hashable {
    public let folder: URL
    /// What was added or changed since, by its path inside the folder. Nil when that is not known.
    public let added: [String]?

    public init(folder: URL, added: [String]?) {
        self.folder = folder
        self.added = added
    }

    /// The folders of `packages`, but for those that are still as Homebrew installed them.
    @concurrent
    public static func of(_ packages: [HomebrewPackage]) async -> [FolderHomebrewDeletes] {
        await of(packages, within: 2, reading: whatWasAdded)
    }

    typealias Read = @Sendable (_ folder: URL, _ installed: Date?, _ isGivenUp: () -> Bool) -> [String]?

    static func of(
        _ packages: [HomebrewPackage], within budget: TimeInterval, reading read: @escaping Read
    ) async -> [FolderHomebrewDeletes] {
        var found: [FolderHomebrewDeletes] = []
        for package in packages where package.installedVersion != nil {
            let installed = package.caskroomFolder.flatMap(installDate)
            let folders = package.suites.map { URL(filePath: $0, directoryHint: .isDirectory) }
            for folder in folders where folder.isRealFolder && !isAmongHomebrewsOwn(folder, of: package) {
                let added = await SlowRead.answer(within: budget) { read(folder, installed, $0) } ?? nil
                if added?.isEmpty != true { found.append(FolderHomebrewDeletes(folder: folder, added: added)) }
            }
        }
        return found
    }

    /// A tool Homebrew keeps in its own prefix, such as Flutter, writes in its folder as it runs.
    private static func isAmongHomebrewsOwn(_ folder: URL, of package: HomebrewPackage) -> Bool {
        guard let caskroom = package.caskroomFolder?.deletingLastPathComponent() else { return false }
        return PathComponents.isPath(
            PathPattern.comparablePath(of: folder),
            inside: PathPattern.comparablePath(of: caskroom.deletingLastPathComponent())
        )
    }

    /// The end of the second Homebrew wrote down in `caskroom` once everything of the cask was in place.
    private static func installDate(in caskroom: URL) -> Date? {
        struct Written: Decodable {
            let time: Double
        }
        guard let data = BoundedRead.data(at: caskroom.appending(path: ".metadata/INSTALL_RECEIPT.json")),
              let time = try? JSONDecoder().decode(Written.self, from: data).time,
              time <= Date.now.timeIntervalSince1970 else { return nil }
        return Date(timeIntervalSince1970: time + 1)
    }

    /// An app in the folder is left out, since it may update itself.
    @Sendable private static func whatWasAdded(
        to folder: URL, since installed: Date?, givingUpWhen isGivenUp: () -> Bool
    ) -> [String]? {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .addedToDirectoryDateKey, .contentModificationDateKey]
        var couldNotRead = false
        guard let installed, let walk = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(keys), options: .producesRelativePathURLs,
            errorHandler: { _, _ in
                couldNotRead = true
                return false
            }
        ) else { return nil }
        var added: [String] = []
        // Copied from another Mac, a folder arrives with everything in it, and the dates tell nothing apart.
        var holdsWhatHomebrewPut = false
        var isOver = false
        while !isOver {
            autoreleasepool {
                guard !isGivenUp(), let item = walk.nextObject() as? URL else {
                    isOver = true
                    return
                }
                guard item.lastPathComponent != ".DS_Store" else { return }
                let values = try? item.resourceValues(forKeys: keys)
                let isFolder = values?.isDirectory == true
                let dates = [values?.addedToDirectoryDate, isFolder ? nil : values?.contentModificationDate]
                let isNew = dates.contains { $0.map { $0 > installed } == true }
                if !isNew, walk.level == 1 { holdsWhatHomebrewPut = true }
                if isFolder, item.isNamedAsAnApp {
                    walk.skipDescendants()
                } else if isNew {
                    added.append(item.relativePath)
                    if isFolder { walk.skipDescendants() }
                }
            }
        }
        guard !couldNotRead, !isGivenUp(), added.isEmpty || holdsWhatHomebrewPut else { return nil }
        return added.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
