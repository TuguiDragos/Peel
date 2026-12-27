import CryptoKit
public import Foundation
import PeelPrivileged

public enum DuplicateRemoval {
    /// Moves the selected folders, then the selected copies, to the Trash as one removal: each only while it and an
    /// unselected one of its group are still what the scan compared, checked right before its own move, since a sync
    /// client, Finder, or another window can change the kept one meanwhile. Their bytes are read again first, with no
    /// memory, since what the scan remembered can be wrong, and each moves only while one that stays holds the same.
    /// When a copy and one that stays are both as the scan saw them and hold other bytes, the scan was wrong:
    /// `memory` gets what was read, and the copy stays as `notTheSameBytes`.
    @concurrent
    public static func trash(
        _ selection: Set<URL>,
        folders: Set<URL> = [],
        from scan: DuplicateScan,
        using trashService: TrashService,
        correcting memory: DigestMemory? = nil
    ) async -> TrashResult {
        guard let reading = await readAgain(selection, folders: folders, from: scan) else { return .stopped }
        return await trash(reading, using: trashService, correcting: memory)
    }

    /// The first half of `trash`, in which nothing moves. Nil once the person stopped it.
    @concurrent
    public static func readAgain(
        _ selection: Set<URL>, folders: Set<URL> = [], from scan: DuplicateScan
    ) async -> Reading? {
        let toRead = Reading(selection, folders: folders, from: scan)
        return await MoveCount.reading { [count = MoveCount.current] in
            var reading = toRead
            await reading.read(countingIn: count)
            return reading
        }
    }

    @concurrent
    public static func trash(
        _ reading: Reading, using trashService: TrashService, correcting memory: DigestMemory? = nil
    ) async -> TrashResult {
        if reading.provesTheScanWrong {
            memory?.correct(reading.readFiles.values.map { ($0.identity, $0.digest) } + reading.readInFolders)
        }
        return await trashService.trash(reading.urls, refusing: reading.refusal(of:))
    }

    /// Of the copies that stay, one is read again, and another only while none read so far holds the same.
    public struct Reading: Sendable {
        fileprivate typealias ReadFile = (identity: FileIdentity, digest: ContentDigest)
        fileprivate typealias ReadFolder = (contents: SHA256.Digest, entries: SHA256.Digest)

        fileprivate private(set) var urls: [URL] = []
        private var folders: [URL: (folder: DuplicateFolder, kept: [DuplicateFolder])] = [:]
        private var files: [URL: (file: DuplicateFile, kept: [DuplicateFile])] = [:]
        private var asked: Set<URL> = []
        private var readFolders: [URL: ReadFolder] = [:]
        fileprivate private(set) var readFiles: [URL: ReadFile] = [:]
        fileprivate private(set) var readInFolders: [ReadFile] = []

        fileprivate init(_ selection: Set<URL>, folders chosen: Set<URL>, from scan: DuplicateScan) {
            // The scan never offers a file on its own when it sits inside an offered folder, so the two selections
            // never ask for the same bytes.
            for group in scan.folderGroups {
                let kept = group.folders.filter { !chosen.contains($0.url) }
                for folder in group.folders where chosen.contains(folder.url) {
                    urls.append(folder.url)
                    folders[folder.url] = (folder, kept)
                }
            }
            for group in scan.groups {
                let kept = group.files.filter { !selection.contains($0.url) }
                for file in group.files where selection.contains(file.url) {
                    urls.append(file.url)
                    files[file.url] = (file, kept)
                }
            }
        }

        fileprivate mutating func read(countingIn count: MoveCount?) async {
            while !Task.isCancelled {
                let folders = Self.once(folders.values.flatMap(next), at: \.url)
                let files = Self.once(files.values.flatMap(next), at: \.url)
                guard !folders.isEmpty || !files.isEmpty else { return }
                asked.formUnion(folders.map(\.url) + files.map(\.url))
                count?.willRead((folders.map(\.size) + files.map(\.size)).cappedSum)

                let inFolders = await FolderDuplicates.readAgain(folders) { count?.didRead($0) }
                readFolders.merge(inFolders.folders) { _, new in new }
                readInFolders += inFolders.files
                let read = await files.concurrentMap(width: 4) { file in
                    (file.url, await Self.read(file.url, countingIn: count))
                }
                for case (let url, let read?) in read { readFiles[url] = read }
            }
        }

        private static func read(_ url: URL, countingIn count: MoveCount?) async -> ReadFile? {
            await BlockingWork.run(onTheDiskOf: url) { isGivenUp -> ReadFile? in
                guard let identity = FileIdentity.of(url) else { return nil }
                return FileDigest.full(
                    of: url, identity: identity, isGivenUp: isGivenUp, onRead: { count?.didRead($0) }
                ).map { (identity, $0) }
            } ?? nil
        }

        private func next(_ entry: (folder: DuplicateFolder, kept: [DuplicateFolder])) -> [DuplicateFolder] {
            guard asked.contains(entry.folder.url) else { return [entry.folder] + entry.kept.prefix(1) }
            guard let read = readFolders[entry.folder.url],
                  !entry.kept.contains(where: { readFolders[$0.url]?.contents == read.contents })
            else { return [] }
            return entry.kept.first { !asked.contains($0.url) }.map { [$0] } ?? []
        }

        private func next(_ entry: (file: DuplicateFile, kept: [DuplicateFile])) -> [DuplicateFile] {
            guard asked.contains(entry.file.url) else { return [entry.file] + entry.kept.prefix(1) }
            guard let read = readFiles[entry.file.url],
                  !entry.kept.contains(where: { readFiles[$0.url]?.digest == read.digest })
            else { return [] }
            return entry.kept.first { !asked.contains($0.url) }.map { [$0] } ?? []
        }

        private static func once<Copy>(_ copies: [Copy], at url: (Copy) -> URL) -> [Copy] {
            var seen: Set<URL> = []
            return copies.filter { seen.insert(url($0)).inserted }
        }

        fileprivate var provesTheScanWrong: Bool {
            files.contains { url, entry in
                guard let read = readFiles[url], read.identity == entry.file.identity else { return false }
                return entry.kept.contains { kept in
                    readFiles[kept.url].map { $0.identity == kept.identity && $0.digest != read.digest } ?? false
                }
            } || folders.contains { url, entry in
                guard let read = readFolders[url], read.entries.hexadecimal == entry.folder.entries
                else { return false }
                return entry.kept.contains { kept in
                    guard let other = readFolders[kept.url] else { return false }
                    return other.entries.hexadecimal == kept.entries && other.contents != read.contents
                }
            }
        }

        fileprivate func refusal(of url: URL) -> TrashFailure.Reason? {
            if let entry = folders[url] {
                refusal(of: entry.folder, kept: entry.kept)
            } else {
                files[url].flatMap { refusal(of: $0.file, kept: $0.kept) }
            }
        }

        private func refusal(of folder: DuplicateFolder, kept: [DuplicateFolder]) -> TrashFailure.Reason? {
            let isAsScanned = FolderDuplicates.holdsTheSameContents
            let unchanged = { (copy: DuplicateFolder) in
                readFolders[copy.url].flatMap { FolderDuplicates.entries(of: copy) == $0.entries ? $0 : nil }
            }
            let answering = kept.filter { !$0.url.isOnASilentDisk }
            let vouches = answering.contains { copy in
                guard let read = readFolders[folder.url], readFolders[copy.url]?.contents == read.contents
                else { return false }
                return isAsScanned(copy) && unchanged(copy) != nil
            }
            if vouches, isAsScanned(folder), unchanged(folder) != nil { return nil }

            let asScanned = answering.filter(isAsScanned)
            guard !asScanned.isEmpty else { return answering.count < kept.count ? .keptCopyNotRead : .lastCopy }
            guard isAsScanned(folder) else { return .changedSinceScan }
            guard readFolders[folder.url] != nil else { return .changeNotKnown }
            guard let read = unchanged(folder) else { return .changedSinceScan }
            let scanWasWrong = read.entries.hexadecimal == folder.entries && asScanned.contains { copy in
                unchanged(copy).map { $0.entries.hexadecimal == copy.entries } == true
            }
            if scanWasWrong { return .notTheSameBytes }
            return answering.count < kept.count || asScanned.contains { couldNotBeRead($0.url, readFolders[$0.url]) }
                ? .keptCopyNotRead : .lastCopy
        }

        private func refusal(of file: DuplicateFile, kept: [DuplicateFile]) -> TrashFailure.Reason? {
            if file.identity.isOnADiskThatLeft(file.url) { return .diskNotConnected }
            let isAsScanned = { (copy: DuplicateFile) in
                FileIdentity.of(copy.url)?.holdsTheSameContents(as: copy.identity) == true
            }
            let unchanged = { (copy: DuplicateFile) in
                readFiles[copy.url].flatMap { FileIdentity.of(copy.url) == $0.identity ? $0 : nil }
            }
            let answering = kept.filter { !$0.url.isOnASilentDisk }
            let asScanned = answering.filter(isAsScanned)
            guard !asScanned.isEmpty else { return answering.count < kept.count ? .keptCopyNotRead : .lastCopy }
            guard isAsScanned(file) else { return .changedSinceScan }
            guard readFiles[file.url] != nil else { return .changeNotKnown }
            guard let read = unchanged(file) else { return .changedSinceScan }
            if asScanned.contains(where: { unchanged($0)?.digest == read.digest }) { return nil }
            let scanWasWrong = read.identity == file.identity && asScanned.contains { copy in
                unchanged(copy).map { $0.identity == copy.identity } == true
            }
            if scanWasWrong { return .notTheSameBytes }
            return answering.count < kept.count || asScanned.contains { couldNotBeRead($0.url, readFiles[$0.url]) }
                ? .keptCopyNotRead : .lastCopy
        }

        private func couldNotBeRead<Read>(_ url: URL, _ read: Read?) -> Bool {
            asked.contains(url) && read == nil
        }
    }
}
