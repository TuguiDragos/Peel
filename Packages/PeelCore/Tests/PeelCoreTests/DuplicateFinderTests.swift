import Darwin
import Foundation
import Synchronization
@testable import PeelCommandLine
@testable import PeelCore
import PeelPrivileged
import Testing

struct DuplicateFinderTests {
    @Test func startsWithTheFoldersOfTheHomeWithoutAskingWhereALinkLeads() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.directory("home/Documents")
        try FileManager.default.createSymbolicLink(
            at: home.appending(path: "Movies"), withDestinationURL: URL(filePath: "/Volumes/org.example.Away/Movies")
        )

        let folders = DuplicateFinder(homeDirectory: home, exclusions: .none).defaultFolders

        #expect(folders.map(\.lastPathComponent) == ["Documents", "Movies"])
    }

    @Test func oneCopyOfAGroupCanNeverBeSelected() {
        let copies = ["/a/one", "/b/one", "/c/one"].map { URL(filePath: $0) }

        #expect(DuplicateScan.canChange(copies[0], staying: 3, selected: []))
        #expect(DuplicateScan.canChange(copies[1], staying: 2, selected: [copies[0]]))
        #expect(!DuplicateScan.canChange(copies[2], staying: 1, selected: [copies[0], copies[1]]))
        #expect(DuplicateScan.canChange(copies[1], staying: 1, selected: [copies[0], copies[1]]), "a selected copy can always go back")
    }

    @Test func theStepThatLooksForFilesCountsWhatItReadBelowTheSmallestSize() async throws {
        let folder = try TemporaryDirectory()
        for index in 0..<300 { try folder.file("empty-\(index)", bytes: 0) }
        let reports = Mutex<[(found: Int, read: Int)]>([])

        _ = try await DuplicateFinder(homeDirectory: folder.url).scan(.everySize(in: [folder.url])) { progress in
            if case .collecting(let found, let read) = progress { reports.withLock { $0.append((found, read)) } }
        }

        #expect(reports.withLock { $0 }.contains { $0.found == 0 && $0.read >= 256 })
    }

    @Test func foldersOfSparseFilesLongerThanAnyTotalCanHoldAreCompared() async throws {
        let folder = try TemporaryDirectory()
        for index in 0..<300 {
            let file = try folder.file("a/sparse-\(index)", bytes: 0)
            try #require(truncate(file.path(percentEncoded: false), (1 << 55) - 1) == 0)
        }
        var options = DuplicateScanOptions(folders: [folder.url])
        options.minimumSize = 1

        let scan = try await DuplicateFinder(homeDirectory: folder.url).scan(options)

        #expect(scan.folderGroups.isEmpty)
    }

    @Test func aReadThatNeverAnswersHoldsNeitherAStoppedScanNorItsThreads() async throws {
        let stuck = Stuck()
        let reading = Task {
            await FileDigest.many(Array(0..<8)) { _, _ -> ContentDigest? in
                stuck.hold()
                return nil
            }
        }
        await stuck.untilHeld()

        reading.cancel()
        _ = await reading.value

        #expect(stuck.isStillHeld, "the stopped scan waited for its reads to answer")
        stuck.letGo()
    }

    @Test func aStoppedScanStopsReadingTheFileItIsReadingWhole() async throws {
        let directory = try TemporaryDirectory()
        let length = 64 << 20
        let file = try directory.file("big.bin", contents: Data(count: length))
        var info = stat()
        #expect(lstat(file.path(percentEncoded: false), &info) == 0)
        let identity = FileIdentity(info)
        let bytesRead = Mutex(0)
        let stop = Mutex<(@Sendable () -> Void)?>(nil)
        let (ended, end) = AsyncStream.makeStream(of: Void.self)
        let reading = Task {
            await FileDigest.many([file]) { url, isGivenUp in
                defer { end.finish() }
                return FileDigest.full(of: url, identity: identity, isGivenUp: isGivenUp) { count in
                    bytesRead.withLock { $0 += count }
                    untilNow("the digest is given up", pause: .microseconds(100)) {
                        stop.withLock { $0 }?()
                        return isGivenUp()
                    }
                }
            }
        }
        stop.withLock { $0 = { reading.cancel() } }

        for await _ in ended {}
        _ = await reading.value

        #expect(bytesRead.withLock { $0 } < length)
    }

    @Test func aWalkThatNeverAnswersHoldsNeitherAStoppedScanNorItsThreads() async throws {
        let stuck = Stuck()
        let walking = Task {
            try await DuplicateFinder.walk { _ throws(CancellationError) in
                stuck.hold()
                return 0
            }
        }
        await stuck.untilHeld()

        walking.cancel()
        let result = await walking.result

        #expect(stuck.isStillHeld, "the stopped scan waited for its walk to answer")
        #expect(throws: CancellationError.self) { try result.get() }
        stuck.letGo()
    }

    /// A read or a walk that never answers, as on a network volume that stopped answering. A test that would otherwise
    /// wait forever is let go after two minutes, so it fails rather than hangs.
    private final class Stuck: Sendable {
        private let gate = DispatchSemaphore(value: 0)
        private let isLetGo = Mutex(false)
        private let (holding, isHolding) = AsyncStream.makeStream(of: Void.self)

        var isStillHeld: Bool { isLetGo.withLock { !$0 } }

        func hold() {
            isHolding.yield()
            gate.wait()
        }

        func untilHeld() async {
            for await _ in holding { break }
            Task.detached { [self] in
                try? await Task.sleep(for: .seconds(120))
                letGo()
            }
        }

        /// Lets every read and walk held so far go, and any that comes after.
        func letGo() {
            let wasLetGo = isLetGo.withLock { isLetGo in
                defer { isLetGo = true }
                return isLetGo
            }
            guard !wasLetGo else { return }
            for _ in 0..<64 { gate.signal() }
        }
    }

    /// Verifying reads a mebibyte at a time, and each report is a transaction on the main actor. So reports are
    /// let through at most once every 50 ms, and the last one is always let through.
    @Test func reportsReadingAtARateTheScreenCanTake() {
        let reports = Mutex<[DuplicateScanProgress]>([])
        let reading = ReadProgress(bytesToRead: 1_000) { update in reports.withLock { $0.append(update) } }
        for _ in 0..<1_000 { reading.add(1) }

        let seen = reports.withLock { $0 }
        #expect(seen.count <= 3, "\(seen.count) reports for a thousand reads")
        #expect(seen.last == .verifying(bytesRead: 1_000, bytesToRead: 1_000))
    }

    private func randomData(count: Int) -> Data {
        var data = Data(count: count)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, count) }
        return data
    }

    @Test(.fillsAFolderPastALimit) func twoFoldersTooFullToReadAreNotComparedAsFolders() async throws {
        let directory = try TemporaryDirectory()
        for name in ["home/Exports/one", "home/Exports/two"] {
            let folder = try directory.directory(name)
            for number in 0...ScanReads.entryLimit {
                FileManager.default.createFile(atPath: folder.appending(path: "\(number).txt").path, contents: Data("x".utf8))
            }
        }

        // Each file holds one byte, under the floor, so only the folders are compared.
        let result = try await scan(directory) { $0.minimumSize = 2 }

        #expect(result.folderGroups.isEmpty)
    }

    @Test func findsTheCopiesInAHiddenFolderChosenToScan() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/.stash/one.bin", contents: Data(repeating: 7, count: 4_096))
        try directory.file("home/.stash/two.bin", contents: Data(repeating: 7, count: 4_096))

        let result = try await scan(directory, folders: ["home/.stash"])

        #expect(result.groups.count == 1)
        #expect(Set(names(result).flatMap(\.self)) == [".stash/one.bin", ".stash/two.bin"])
    }

    private func scan(
        _ directory: borrowing TemporaryDirectory,
        folders: [String] = ["home"],
        configure: (inout DuplicateScanOptions) -> Void = { _ in }
    ) async throws -> DuplicateScan {
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        var options = DuplicateScanOptions.everySize(
            in: folders.map { directory.url.appending(path: $0, directoryHint: .isDirectory) }
        )
        configure(&options)
        return try await DuplicateFinder(homeDirectory: home).scan(options)
    }

    private func names(_ scan: DuplicateScan) -> [[String]] {
        scan.groups.map { $0.files.map { $0.url.pathComponents.drop { $0 != "home" }.dropFirst().joined(separator: "/") } }
    }

    /// The times come from `lstat` on files Peel did not write, on whatever volume Duplicates is pointed at. In
    /// nanoseconds an `Int` runs from 1677 to 2262, and a date outside that (a share's unset date is 1601)
    /// must not crash the scan.
    @Test func aDateNoCalendarNeedsDoesNotCrashTheScan() {
        var late = stat()
        late.st_mtimespec.tv_sec = 10_000_000_000
        late.st_mtimespec.tv_nsec = 5
        var early = stat()
        early.st_mtimespec.tv_sec = -11_644_473_600

        #expect(FileIdentity(late) != FileIdentity(early))
        #expect(FileIdentity(late) == FileIdentity(late))
        #expect(FileIdentity(late).modificationDate == Date(timeIntervalSince1970: 10_000_000_000.000000005))
    }

    /// A name that may not move leaves the file to its next name, and a group left with one file is no group. A name
    /// the guard refuses because it syncs to other devices is kept, held back: the group shows it and never moves it.
    @Test func asksWhetherAFileMayMoveOnlyOnceItsBytesMatchAnother() throws {
        let directory = try TemporaryDirectory()
        for name in ["a", "b", "refused", "other", "alone", "partner", "synced", "twin"] {
            try directory.file("files/\(name)", contents: randomData(count: 10))
        }
        try FileManager.default.linkItem(at: directory.url.appending(path: "files/refused"), to: directory.url.appending(path: "files/linked"))
        func candidate(_ name: String) throws -> DuplicateFinder.Candidate {
            let url = directory.url.appending(path: "files/\(name)")
            var info = stat()
            try #require(lstat(url.path(percentEncoded: false), &info) == 0)
            return DuplicateFinder.Candidate(url: url, identity: FileIdentity(info))
        }
        let digest = try #require(ContentDigest(bytes: [UInt8](repeating: 7, count: 32)))
        let refused = try candidate("refused")
        let groups: [[DuplicateFinder.HashedCandidate]] = [
            [(try candidate("a"), digest), (try candidate("b"), digest)],
            [(refused, digest), (try candidate("other"), digest)],
            [(try candidate("alone"), digest), (try candidate("partner"), digest)],
            [(try candidate("synced"), digest), (try candidate("twin"), digest)],
        ]

        var asked: [String] = []
        let movable = try DuplicateFinder.movable(
            groups,
            names: [refused.identity.link: [refused, try candidate("linked")]],
            refusal: { url in
                asked.append(url.lastPathComponent)
                switch url.lastPathComponent {
                case "refused", "partner": return .protectedLocation
                case "synced": return .inTheCloud(.cloud)
                default: return nil
                }
            },
            syncKeeper: { $0.lastPathComponent == "synced" ? .cloud : nil },
            isGivenUp: { false }
        )

        #expect(asked == ["a", "b", "refused", "linked", "other", "alone", "partner", "synced", "twin"])
        #expect(movable.map { $0.map(\.item.url.lastPathComponent) } == [["a", "b"], ["linked", "other"], ["synced", "twin"]])
        #expect(movable[2].map(\.item.heldBack) == [.inTheCloud, nil])
    }

    @Test func groupsFilesWithIdenticalContents() async throws {
        let directory = try TemporaryDirectory()
        let photo = randomData(count: 4_000)
        try directory.file("home/Pictures/photo.jpg", contents: photo)
        try directory.file("home/Documents/photo copy.jpg", contents: photo)
        try directory.file("home/Documents/other.jpg", contents: randomData(count: 4_000))
        try directory.file("home/Desktop/note.txt", contents: Data("hello".utf8))
        try directory.file("home/Documents/note.txt", contents: Data("hello".utf8))

        let result = try await scan(directory)

        #expect(Set(names(result)) == [["Pictures/photo.jpg", "Documents/photo copy.jpg"], ["Desktop/note.txt", "Documents/note.txt"]])
        #expect(result.suggestedSelection.map(\.lastPathComponent).sorted() == ["note.txt", "photo copy.jpg"])
        #expect(result.groups.allSatisfy { !$0.holdsASyncedCopy })
    }

    @Test func aCopyWithTagsOrAForkTheOthersLackStays() async throws {
        let directory = try TemporaryDirectory()
        let contract = randomData(count: 4_000)
        try directory.file("home/Documents/Contract.pdf", contents: contract)
        var tagged = try directory.file("home/Desktop/Contract.pdf", contents: contract)
        try directory.file("home/Downloads/Contract.pdf", contents: contract)
        let sound = randomData(count: 4_000)
        let forked = try directory.file("home/Music/sound.aiff", contents: sound)
        try directory.file("home/Documents/sound.aiff", contents: sound)
        let notes = randomData(count: 4_000)
        try directory.file("home/Projects/a/notes.txt", contents: notes)
        var taggedInside = try directory.file("home/Projects/b/notes.txt", contents: notes)
        var red = URLResourceValues()
        red.tagNames = ["Red"]
        try tagged.setResourceValues(red)
        try taggedInside.setResourceValues(red)
        let fork = Data(randomData(count: 64))
        let written = fork.withUnsafeBytes {
            setxattr(forked.path(percentEncoded: false), "com.apple.ResourceFork", $0.baseAddress, fork.count, 0, 0)
        }
        #expect(written == 0)

        let result = try await scan(directory)

        let name = { (url: URL) in url.pathComponents.drop { $0 != "home" }.dropFirst().joined(separator: "/") }
        #expect(Set(names(result)) == [
            ["Documents/Contract.pdf", "Desktop/Contract.pdf", "Downloads/Contract.pdf"],
            ["Documents/sound.aiff", "Music/sound.aiff"], ["Projects/a/notes.txt", "Projects/b/notes.txt"],
        ])
        let staying = result.groups.flatMap(\.files).filter { $0.heldBack == .keepsWhatTheOthersLack }.map(\.url)
        #expect(Set(staying.map(name)) == ["Desktop/Contract.pdf", "Music/sound.aiff", "Projects/b/notes.txt"])
        #expect(Set(result.suggestedSelection.map(name)) == [
            "Documents/Contract.pdf", "Downloads/Contract.pdf", "Documents/sound.aiff", "Projects/a/notes.txt",
        ])
        #expect(result.folderGroups.isEmpty)
    }

    /// The kept copy ranks last by Peel's own order, in Downloads, so without the folder it would be suggested.
    @Test func aCopyInAFolderYouKeepStaysAndEveryOtherMayGo() async throws {
        let directory = try TemporaryDirectory()
        let photo = randomData(count: 4_000)
        try directory.file("home/Desktop/photo.jpg", contents: photo)
        try directory.file("home/Documents/photo.jpg", contents: photo)
        try directory.file("home/Downloads/Keep/photo.jpg", contents: photo)
        let edited = randomData(count: 4_000)
        try directory.file("home/Downloads/Keep/edited.jpg", contents: edited)
        try directory.file("home/Downloads/Keep/Edits/edited.jpg", contents: edited)

        let result = try await scan(directory, folders: ["home/Desktop", "home/Documents"]) {
            $0.keptFolders = [directory.url.appending(path: "home/Downloads/Keep", directoryHint: .isDirectory)]
        }

        let name = { (url: URL) in url.pathComponents.drop { $0 != "home" }.dropFirst().joined(separator: "/") }
        let copies: Set<String> = ["Desktop/photo.jpg", "Documents/photo.jpg", "Downloads/Keep/photo.jpg"]
        let held: [URL] = result.groups.flatMap(\.files).filter { $0.heldBack == .inAFolderYouKeep }.map(\.url)
        let suggested: Set<String> = Set(result.suggestedSelection.map(name))
        #expect(names(result).map { Set($0) } == [copies])
        #expect(held.map(name) == ["Downloads/Keep/photo.jpg"])
        #expect(suggested == ["Desktop/photo.jpg", "Documents/photo.jpg"])
        #expect(result.folderGroups.isEmpty)
    }

    @Test(.permissionsHold) func aCopyThatCannotLeaveItsFolderStaysWithTheReason() async throws {
        let directory = try TemporaryDirectory()
        let film = randomData(count: 4_000)
        for folder in ["Documents", "Movies", "Archive", "Closed", "Desktop"] {
            try directory.file("home/\(folder)/film.mov", contents: film)
        }
        let path = { (name: String) in directory.url.appending(path: "home/\(name)").path(percentEncoded: false) }
        try FileManager.default.setAttributes([.creationDate: Date.distantPast], ofItemAtPath: path("Documents/film.mov"))
        #expect(chflags(path("Movies/film.mov"), UInt32(UF_IMMUTABLE)) == 0)
        #expect(chflags(path("Archive"), UInt32(UF_IMMUTABLE)) == 0 && chmod(path("Closed"), 0o555) == 0)
        defer {
            for name in ["Movies/film.mov", "Archive"] { chflags(path(name), 0) }
            chmod(path("Closed"), 0o755)
        }

        let group = try #require(try await scan(directory).groups.first)
        let folder = { (file: DuplicateFile) in file.url.deletingLastPathComponent().lastPathComponent }
        let reasons = Dictionary(uniqueKeysWithValues: group.files.compactMap { file in
            file.heldBack.map { (folder(file), $0) }
        })

        #expect(reasons == ["Movies": .locked, "Archive": .inALockedFolder, "Closed": .beyondTheHelper])
        #expect(group.files.first.map(folder) == "Documents" && group.suggestedFiles.map(folder) == ["Desktop"])
    }

    @Test func theOthersMayGoWhenTheCopyPeelKeepsIsLocked() async throws {
        let directory = try TemporaryDirectory()
        let film = randomData(count: 4_000)
        let original = try directory.file("home/Documents/film.mov", contents: film)
        try directory.file("home/Downloads/film.mov", contents: film)
        let path = original.path(percentEncoded: false)
        #expect(chflags(path, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(path, 0) }

        let group = try #require(try await scan(directory).groups.first)

        #expect(names(DuplicateScan(groups: [group], unreadableLocations: [])) == [["Documents/film.mov", "Downloads/film.mov"]])
        #expect(group.files.map(\.heldBack) == [.locked, nil])
        #expect(group.suggestedFiles.map(\.url) == [group.files[1].url])
    }

    /// B was made first, so Peel's own order keeps it and offers A, which holds the folder kept.
    @Test func aFolderYouKeepIsNeverOfferedWholeNorIsAFolderAroundIt() async throws {
        let directory = try TemporaryDirectory()
        let song = randomData(count: 4_000)
        let cover = randomData(count: 4_000)
        for copy in ["B", "A"] {
            try directory.file("home/Archive/\(copy)/Keep/song.mp3", contents: song)
            try directory.file("home/Archive/\(copy)/cover.jpg", contents: cover)
        }

        let result = try await scan(directory) {
            $0.keptFolders = [directory.url.appending(path: "home/Archive/A/Keep", directoryHint: .isDirectory)]
        }

        let name = { (url: URL) in url.pathComponents.drop { $0 != "home" }.dropFirst().joined(separator: "/") }
        let held: [URL] = result.groups.flatMap(\.files).filter { $0.heldBack == .inAFolderYouKeep }.map(\.url)
        let suggested: [String] = result.suggestedSelection.map(name)
        #expect(result.folderGroups.isEmpty)
        #expect(held.map(name) == ["Archive/A/Keep/song.mp3"])
        #expect(suggested.contains("Archive/B/Keep/song.mp3"))
        #expect(!suggested.contains { $0.hasPrefix("Archive/A/Keep") })
    }

    @Test func aCopyWithAFinderCommentTheOthersLackStays() async throws {
        let directory = try TemporaryDirectory()
        let report = randomData(count: 4_000)
        try directory.file("home/Documents/Report.pdf", contents: report)
        let commented = try directory.file("home/Desktop/Report.pdf", contents: report)
        let memo = randomData(count: 4_000)
        var blue = try directory.file("home/Documents/Memo.pdf", contents: memo)
        var green = try directory.file("home/Downloads/Memo.pdf", contents: memo)
        var tags = URLResourceValues()
        tags.tagNames = ["Blue"]
        try blue.setResourceValues(tags)
        tags.tagNames = ["Green"]
        try green.setResourceValues(tags)
        let comment = try PropertyListSerialization.data(fromPropertyList: "Signed copy", format: .binary, options: 0)
        let written = comment.withUnsafeBytes {
            setxattr(
                commented.path(percentEncoded: false), "com.apple.metadata:kMDItemFinderComment", $0.baseAddress,
                comment.count, 0, 0
            )
        }
        #expect(written == 0)

        let result = try await scan(directory)

        #expect(names(result) == [["Documents/Report.pdf", "Desktop/Report.pdf"]])
        #expect(result.groups.first?.files.last?.heldBack == .keepsWhatTheOthersLack)
        #expect(result.suggestedSelection.map(\.lastPathComponent) == ["Report.pdf"])
    }

    /// Duplicates scans again only when asked, so what is excluded after a scan is taken out of it: the copy
    /// leaves its group, a group left with one copy goes, and a group that lost its kept copy keeps the next one.
    @Test func whatIsExcludedAfterTheScanLeavesIt() async throws {
        let directory = try TemporaryDirectory()
        let photo = randomData(count: 4_000)
        try directory.file("home/Pictures/photo.jpg", contents: photo)
        try directory.file("home/Documents/photo copy.jpg", contents: photo)
        try directory.file("home/Desktop/photo copy 2.jpg", contents: photo)
        try directory.file("home/Desktop/Notes/note.txt", contents: Data("hello".utf8))
        try directory.file("home/Documents/note.txt", contents: Data("hello".utf8))
        let result = try await scan(directory)
        let photos = try #require(result.groups.first { $0.files.count == 3 }).files.map(\.url)
        let note = try #require(
            result.groups.flatMap(\.files).first { $0.url.path(percentEncoded: false).contains("/Notes/") }
        ).url

        let excluded = await result.excluded(by: Exclusions(paths: [photos[0], note.deletingLastPathComponent()]))
        let remaining = result.removing(excluded)

        #expect(excluded == [photos[0], note])
        #expect(remaining.groups.map { $0.files.map(\.url) } == [Array(photos.dropFirst())])
        #expect(remaining.keepingOneOfEach(result.suggestedSelection) == [photos[2]])
        #expect(remaining.keepingOneOfEach([photos[1]]) == [photos[1]])
        #expect(await result.excluded(by: .none).isEmpty)
    }

    @Test func whatAnAppExcludedAfterTheScanKeepsInItsOwnFolderLeavesIt() async throws {
        let directory = try TemporaryDirectory()
        let photo = randomData(count: 4_000)
        try directory.file("home/Pictures/photo.jpg", contents: photo)
        try directory.file("home/Documents/org.example.Notes/photo.jpg", contents: photo)
        let result = try await scan(directory)
        let kept = try #require(
            result.groups.flatMap(\.files).first { $0.url.path(percentEncoded: false).contains("org.example.Notes") }
        ).url

        #expect(await result.excluded(by: Exclusions(bundleIdentifiers: ["org.example.Notes"])) == [kept])
    }

    /// A folder locked by ordinary file permissions is not one Full Disk Access would open, so the scan does not
    /// ask for it. Only macOS's privacy refusal does, and a test cannot stage that.
    @Test(.permissionsHold) func aFolderLockedByPermissionsDoesNotAskForFullDiskAccess() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Documents/locked/inside.txt", contents: Data("hello".utf8))
        try directory.setPermissions(0o000, of: "home/Documents/locked")
        defer { try? directory.setPermissions(0o755, of: "home/Documents/locked") }

        let result = try await scan(directory)

        #expect(result.unreadableLocations.map(\.lastPathComponent) == ["locked"])
        #expect(!result.needsFullDiskAccess)
    }

    @Test(.permissionsHold) func aFileItCannotReadIsNamedAsNotCompared() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 4_096)
        try directory.file("home/Documents/one.bin", contents: contents)
        try directory.file("home/Documents/two.bin", contents: contents)
        let locked = try ["a", "b"].map { try directory.file("home/Documents/locked-\($0).bin", contents: randomData(count: 8_192)) }
        for file in locked { try directory.setPermissions(0o000, of: file) }
        defer { for file in locked { try? directory.setPermissions(0o644, of: file) } }

        let result = try await scan(directory)

        #expect(result.groups.count == 1)
        #expect(Set(result.unreadFiles.map(\.lastPathComponent)) == ["locked-a.bin", "locked-b.bin"])
        #expect(result.unreadableLocations.isEmpty)
        #expect(DuplicatesCommand.notes(for: result).contains { $0.hasPrefix("Peel left out 2 files it could not read: ") })
    }

    @Test func comparesWholeContentsBeyondTheSamples() async throws {
        let directory = try TemporaryDirectory()
        let length = FileDigest.sampleLength * 4
        var contents = randomData(count: length)
        try directory.file("home/Documents/a.bin", contents: contents)
        try directory.file("home/Documents/b.bin", contents: contents)
        contents[length / 2] &+= 1
        try directory.file("home/Documents/c.bin", contents: contents)

        #expect(names(try await scan(directory)) == [["Documents/a.bin", "Documents/b.bin"]])
    }

    /// Dotfiles kept in a repository at the top of the home folder make no folder inside it a repository's.
    @Test func aRepositoryOfTheHomeFolderLeavesItsFoldersToScan() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.file("home/.git/HEAD")
        try directory.file("home/Documents/a.bin", contents: contents)
        try directory.file("home/Documents/b.bin", contents: contents)

        let found = try await scan(directory, folders: ["home/Documents"])

        #expect(found.skippedLocations.isEmpty)
        #expect(names(found) == [["Documents/a.bin", "Documents/b.bin"]])
    }

    /// A repository is left alone whether it is the chosen folder or holds it. The walk never yields the chosen
    /// folder itself, so that case is checked on its own.
    @Test func leavesAloneAFolderThatIsOrIsInsideARepository() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.file("home/Developer/Thing/.git/HEAD")
        try directory.file("home/Developer/Thing/assets/a.bin", contents: contents)
        try directory.file("home/Developer/Thing/assets/b.bin", contents: contents)

        let root = try await scan(directory, folders: ["home/Developer/Thing"])
        #expect(root.groups.isEmpty)
        #expect(root.skippedLocations.map(\.reason) == [.insideARepository])
        #expect(root.readNothing)

        let inside = try await scan(directory, folders: ["home/Developer/Thing/assets"])
        #expect(inside.groups.isEmpty, "a folder inside a repository was scanned")
    }

    @Test(.everySyncAppOnThisMac) func tellsACloudFromASyncApp() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.directory("home/Synced/.stfolder")
        try directory.file("home/Synced/a.bin", contents: contents)
        try directory.file("home/Library/CloudStorage/Provider/a.bin", contents: contents)
        try directory.file("home/Documents/a.bin", contents: contents)

        let folders = ["home/Synced", "home/Library/CloudStorage/Provider", "home/Documents"]
        let scan = try await scan(directory, folders: folders)

        let group = try #require(scan.groups.first)
        let copies = Dictionary(
            uniqueKeysWithValues: group.files.map { ($0.url.deletingLastPathComponent().lastPathComponent, $0) }
        )
        #expect(copies["Synced"]?.heldBack == .inTheCloud)
        #expect(copies["Synced"]?.syncsThroughACloud == false)
        #expect(copies["Provider"]?.heldBack == .inTheCloud)
        #expect(copies["Provider"]?.syncsThroughACloud == true)
        #expect(copies["Documents"]?.syncsThroughACloud == false)
    }

    @Test(.everySyncAppOnThisMac) func countsOnlyTheGroupsWithSomethingToMove() async throws {
        let directory = try TemporaryDirectory()
        let synced = randomData(count: 3_000)
        let local = randomData(count: 3_000)
        try directory.directory("home/Synced/.stfolder")
        try directory.file("home/Synced/a.bin", contents: synced)
        try directory.file("home/Documents/a.bin", contents: synced)
        try directory.file("home/Documents/b.bin", contents: local)
        try directory.file("home/Documents/b copy.bin", contents: local)

        let scan = try await scan(directory, folders: ["home/Synced", "home/Documents"])

        #expect(scan.groups.count == 2)
        #expect(scan.groupsWithSomethingToMove == 1)
    }

    /// A folder that syncs to other devices is scanned, and each copy found in it is listed and held back: a copy
    /// moved there would be removed from every device. Nothing in such a group is suggested, since the one copy that
    /// could move is the only one that stays on this Mac.
    @Test(.everySyncAppOnThisMac) func listsACopyThatSyncsApartAndNeverSelectsIt() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.directory("home/Synced/.stfolder")
        try directory.file("home/Synced/a.bin", contents: contents)
        try directory.file("home/Documents/a.bin", contents: contents)

        let scan = try await scan(directory, folders: ["home/Synced", "home/Documents"])
        let group = try #require(scan.groups.first)

        #expect(scan.skippedLocations.isEmpty)
        let synced = try #require(group.files.first { $0.url.pathComponents.contains("Synced") })
        let local = try #require(group.files.first { $0.url.pathComponents.contains("Documents") })
        #expect(synced.heldBack == .inTheCloud)
        #expect(local.heldBack == nil)
        #expect(group.whyEveryCopyStays == nil)
        #expect(group.holdsASyncedCopy)
        #expect(group.movableFiles.map(\.url) == [local.url])
        #expect(group.reclaimableSize == 0)
        #expect(scan.suggestedSelection.isEmpty)
        #expect(!DuplicateScan.canChange(synced, in: group, selected: []))
        #expect(DuplicateScan.canChange(local, in: group, selected: []))
    }

    @Test(.everySyncAppOnThisMac) func aCopyInADropboxFolderOutsideFileProviderIsHeldBack() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.directory("home/Dropbox/.dropbox.cache")
        try directory.file("home/Dropbox/Shared/plan.bin", contents: contents)
        try directory.file("home/Documents/plan.bin", contents: contents)

        let scan = try await scan(directory, folders: ["home/Dropbox", "home/Documents"])
        let group = try #require(scan.groups.first)

        #expect(group.files.first { $0.url.pathComponents.contains("Dropbox") }?.heldBack == .inTheCloud)
        #expect(scan.suggestedSelection.isEmpty)
    }

    /// A group whose every copy syncs is listed too, under its own heading in the app, with nothing to free.
    @Test(.everySyncAppOnThisMac) func listsAGroupWhoseEveryCopySyncs() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.directory("home/.stfolder")
        try directory.file("home/Desktop/a.bin", contents: contents)
        try directory.file("home/Documents/a.bin", contents: contents)

        let scan = try await scan(directory, folders: ["home/Desktop", "home/Documents"])
        let group = try #require(scan.groups.first)

        #expect(scan.skippedLocations.isEmpty)
        #expect(group.files.count == 2)
        #expect(group.whyEveryCopyStays == .inTheCloud)
        #expect(group.holdsASyncedCopy)
        #expect(group.movableFiles.isEmpty)
        #expect(group.reclaimableSize == 0)
        #expect(scan.suggestedSelection.isEmpty)
        let syncthing = SyncKeeper.app(.syncthing, marker: directory.url.appending(path: "home/.stfolder"))
        #expect(group.files.map { $0.syncedBy?.resolved } == [syncthing.resolved, syncthing.resolved])
    }

    @Test(.noSyncAppOnThisMac) func aMarkerLeftByASyncAppThatIsGoneHoldsNoCopyBack() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.directory("home/.stfolder")
        try directory.file("home/Documents/pdf/Chemistry/furnace.pdf", contents: contents)
        try directory.file("home/Documents/Chemicals/books/furnace.pdf", contents: contents)
        try directory.file("home/Documents/Chemicals/books/notes.txt")

        let scan = try await scan(directory, folders: ["home/Documents"])
        let group = try #require(scan.groups.first)

        #expect(group.files.count == 2)
        #expect(group.files.allSatisfy { $0.heldBack == nil && $0.syncedBy == nil })
        #expect(!group.holdsASyncedCopy)
        #expect(group.movableFiles.count == 2)
        #expect(group.reclaimableSize == group.files[0].reclaimableSize)
    }

    /// A chosen folder that is not there, as a folder on a disk that isn't connected, is named rather than passed over.
    @Test func namesAChosenFolderThatIsNotThere() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("home")

        let scan = try await scan(directory, folders: ["home/Gone"])

        #expect(scan.skippedLocations.map(\.reason) == [.unreachable(.gone)])
        #expect(scan.readNothing)
    }

    /// Copies found elsewhere do not hide a chosen folder Peel did not look in: the page still names it.
    @Test func namesTheFoldersItDidNotLookInBesideWhatItFound() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.file("home/Developer/Thing/.git/HEAD")
        try directory.file("home/Documents/a.bin", contents: contents)
        try directory.file("home/Documents/b.bin", contents: contents)

        let found = try await scan(directory, folders: ["home/Developer/Thing", "home/Documents"])

        #expect(!found.groups.isEmpty)
        #expect(!found.readNothing)
        #expect(found.notLookedIn.map(\.lastPathComponent) == ["Thing"])
    }

    /// A project is left alone like a repository, even without one: it is known by its build file.
    @Test func leavesAloneAProjectKnownByItsBuildFile() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.file("home/Documents/Site/package.json")
        try directory.file("home/Documents/Site/assets/logo.bin", contents: contents)
        try directory.directory("home/Documents/App/App.xcodeproj")
        try directory.file("home/Documents/App/logo.bin", contents: contents)
        try directory.file("home/Pictures/logo.bin", contents: contents)
        try directory.file("home/Pictures/logo copy.bin", contents: contents)

        let found = names(try await scan(directory)).map { $0.sorted() }

        #expect(found == [["Pictures/logo copy.bin", "Pictures/logo.bin"]])
    }

    @Test func leavesAloneAProjectKnownOnlyByAHiddenBuildFile() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.file("home/Documents/Scripts/.ruff.toml")
        try directory.file("home/Documents/Scripts/data.bin", contents: contents)
        try directory.file("home/Pictures/data.bin", contents: contents)

        #expect(names(try await scan(directory)).isEmpty)
    }

    /// A stray build file makes no project of what was chosen, of the home folder, or of a folder every account
    /// starts with.
    @Test func aStrayBuildFileSkipsNothingThatWasChosen() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.file("home/package.json", contents: randomData(count: 20))
        try directory.file("home/Desktop/package.json", contents: randomData(count: 30))
        try directory.file("home/Desktop/a.bin", contents: contents)
        try directory.file("home/Desktop/b.bin", contents: contents)
        try directory.file("home/Stuff/requirements.txt")
        try directory.file("home/Stuff/c.bin", contents: contents)
        try directory.file("home/Stuff/d.bin", contents: contents)

        let home = names(try await scan(directory)).map { $0.sorted() }
        let stuff = names(try await scan(directory, folders: ["home/Stuff"])).map { $0.sorted() }

        #expect(home == [["Desktop/a.bin", "Desktop/b.bin"]])
        #expect(stuff == [["Stuff/c.bin", "Stuff/d.bin"]])
    }

    /// Between the listing and the read, a path can become a pipe. Opened without `O_NONBLOCK`, it would wait
    /// forever for a writer, and Stop could not interrupt it.
    @Test func doesNotWaitForeverOnAPipeWhereAFileWas() async throws {
        let directory = try TemporaryDirectory()
        let url = try directory.file("home/Documents/a.bin", bytes: 4_000)
        let identity = try #require(FileIdentity.of(url))
        try FileManager.default.removeItem(at: url)
        try #require(mkfifo(url.path(percentEncoded: false), 0o644) == 0)

        let read = await withCheckedContinuation { continuation in
            Thread.detachNewThread { continuation.resume(returning: FileDigest.full(of: url, identity: identity)) }
        }

        #expect(read == nil)
    }

    /// Mercurial and Subversion keep their store the same way git does.
    @Test func knowsEveryKindOfRepository() throws {
        let directory = try TemporaryDirectory()
        for mark in [".git", ".hg", ".svn"] {
            try directory.file("repo\(mark)/\(mark)/marker")
            #expect(DuplicateFinder.isRepository(directory.url.appending(path: "repo\(mark)")))
        }
        #expect(!DuplicateFinder.isRepository(try directory.directory("plain")))
    }

    @Test func leavesOutLinksPackagesHiddenFilesProjectsAndAppData() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 2_000)
        let original = try directory.file("home/Documents/original.bin", contents: contents)
        try directory.file("home/Pictures/copy.bin", contents: contents)
        let paths = [
            "home/Documents/.hidden/copy.bin",
            "home/Documents/Tool.app/Contents/copy.bin",
            "home/Documents/web/node_modules/package/copy.bin",
            "home/Documents/repository/copy.bin",
            "home/Library/Caches/copy.bin",
            "home/Music/Music/Media/copy.bin",
        ]
        for path in paths {
            try directory.file(path, contents: contents)
        }
        try directory.directory("home/Documents/repository/.git")
        try FileManager.default.linkItem(at: original, to: directory.url.appending(path: "home/Documents/hard link.bin"))
        try FileManager.default.createSymbolicLink(at: directory.url.appending(path: "home/Documents/symbolic link.bin"), withDestinationURL: original)
        try directory.file("home/Documents/empty-a", contents: Data())
        try directory.file("home/Documents/empty-b", contents: Data())

        let result = try await scan(directory)

        #expect(result.groups.count == 1)
        #expect(result.groups.first?.files.count == 2)
        #expect(
            result.groups.first?.files.contains {
                $0.url.lastPathComponent == "copy.bin" && $0.url.path(percentEncoded: false).contains("/home/Pictures/")
            } == true
        )
        #expect(result.folderGroups.map { $0.folders.map(\.url.lastPathComponent) } == [])
    }

    @Test func filtersByKindAndMinimumSize() async throws {
        let directory = try TemporaryDirectory()
        let image = randomData(count: 10_000)
        let text = Data("same text".utf8)
        try directory.file("home/Pictures/a.png", contents: image)
        try directory.file("home/Pictures/b.png", contents: image)
        try directory.file("home/Documents/a.txt", contents: text)
        try directory.file("home/Documents/b.txt", contents: text)

        let images = try await scan(directory) { $0.kind = .images }
        let large = try await scan(directory) { $0.minimumSize = 1_000 }

        #expect(names(images) == [["Pictures/a.png", "Pictures/b.png"]])
        #expect(names(large) == [["Pictures/a.png", "Pictures/b.png"]])
    }

    @Test func suggestsKeepingTheOriginalCopy() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 3_000)
        try directory.file("home/Downloads/report.pdf", contents: contents)
        try directory.file("home/Documents/report (1).pdf", contents: contents)
        try directory.file("home/Documents/Archive/report.pdf", contents: contents)

        let files = try #require(try await scan(directory).groups.first).files

        #expect(files.first?.url.path(percentEncoded: false).hasSuffix("Documents/Archive/report.pdf") == true)
        #expect(files.last?.url.path(percentEncoded: false).hasSuffix("Downloads/report.pdf") == true)
    }

    @Test func prefersTheShorterNameWhenCopiesAreOtherwiseAlike() async throws {
        let directory = try TemporaryDirectory()
        let original = try directory.file("home/Movies/clip.mov", contents: randomData(count: 3_000))
        let clone = directory.url.appending(path: "home/Movies/clip clone.mov")
        #expect(clonefile(original.path(percentEncoded: false), clone.path(percentEncoded: false), 0) == 0)

        #expect(names(try await scan(directory)) == [["Movies/clip.mov", "Movies/clip clone.mov"]])
    }

    @Test func keepsTheCopyThatFreesLessWhenPlaceAndNameAgree() async throws {
        let directory = try TemporaryDirectory()
        let text = Data(String(repeating: "Peel keeps one copy and offers the others. ", count: 10_000).utf8)
        let plain = try directory.file("home/Documents/a.txt", contents: text)
        let compressed = directory.url.appending(path: "home/Documents/report.txt")
        try directory.compressedCopy(of: plain, to: compressed)
        try #require(ReclaimableSpace.allocated(compressed) * 10 < ReclaimableSpace.allocated(plain))
        let earlier = Date.now.addingTimeInterval(-2 * 24 * 3_600)
        try FileManager.default.setAttributes([.creationDate: earlier], ofItemAtPath: plain.path(percentEncoded: false))

        let group = try #require(try await scan(directory).groups.first)

        #expect(PathPattern.comparablePath(of: group.files[0].url) == PathPattern.comparablePath(of: compressed))
        let suggested = group.suggestedFiles.map { PathPattern.comparablePath(of: $0.url) }
        #expect(suggested == [PathPattern.comparablePath(of: plain)])
        #expect(group.reclaimableSize == ReclaimableSpace.of(plain))
    }

    @Test func keepsTheFolderThatFreesLessWhenPlaceAndNameAgree() async throws {
        let directory = try TemporaryDirectory()
        let text = Data(String(repeating: "Peel keeps one folder and offers the others. ", count: 10_000).utf8)
        let plain = try directory.file("home/Documents/a/notes.txt", contents: text).deletingLastPathComponent()
        let compressed = directory.url.appending(path: "home/Documents/report", directoryHint: .isDirectory)
        try directory.compressedCopy(of: plain, to: compressed)
        try #require(
            ReclaimableSpace.allocated(compressed.appending(path: "notes.txt")) * 10
                < ReclaimableSpace.allocated(plain.appending(path: "notes.txt"))
        )
        let earlier = Date.now.addingTimeInterval(-2 * 24 * 3_600)
        try FileManager.default.setAttributes([.creationDate: earlier], ofItemAtPath: plain.path(percentEncoded: false))

        let group = try #require(try await scan(directory).folderGroups.first)

        #expect(PathPattern.comparablePath(of: group.folders[0].url) == PathPattern.comparablePath(of: compressed))
        #expect(group.reclaimableSize == ReclaimableSpace.of(plain.appending(path: "notes.txt")))
    }

    @Test func recognizesCopySuffixes() {
        #expect(DuplicateFinder.hasCopySuffix("Invoice copy"))
        #expect(DuplicateFinder.hasCopySuffix("Invoice Copy 2"))
        #expect(DuplicateFinder.hasCopySuffix("Invoice (3)"))
        #expect(DuplicateFinder.hasCopySuffix("Invoice 2"))
        #expect(DuplicateFinder.hasCopySuffix("Factură copie"))
        #expect(DuplicateFinder.hasCopySuffix("Rechnung Kopie"))
        #expect(!DuplicateFinder.hasCopySuffix("Invoice 2024"))
        #expect(!DuplicateFinder.hasCopySuffix("Copywriting"))
        #expect(DuplicateFinder.hasCopySuffix("Invoice copy 123"))
        #expect(DuplicateFinder.hasCopySuffix("Invoice COPY"))
        #expect(DuplicateFinder.hasCopySuffix("Отчёт копия 2"))
        #expect(DuplicateFinder.hasCopySuffix("Invoice (12345)"))
        #expect(!DuplicateFinder.hasCopySuffix("Invoice copy "))
        #expect(!DuplicateFinder.hasCopySuffix("(3)"))
        #expect(!DuplicateFinder.hasCopySuffix("copy"))
        #expect(!DuplicateFinder.hasCopySuffix("Invoice (3a)"))
    }

    @Test func recognizesTheNamesAppKitGivesADuplicateInEveryLanguage() {
        for name in [
            "契約書のコピー", "合同_副本", "合約副本", "Umowa-kopia", "Smlouva (kopie)", "Avtal (kopia)",
            "Copie de Contrat", "Копия Договор", "Contract - copie",
        ] {
            #expect(DuplicateFinder.hasCopySuffix(name), "\(name)")
        }
        for name in ["コピー", "副本", "Copie de", "Копия", "Kopia", "Copies of Contract", "Contrat Copie de", "ab-kopiat"] {
            #expect(!DuplicateFinder.hasCopySuffix(name), "\(name)")
        }
    }

    @Test func aJoinedCopyEndingCountsInANameWithSpaces() {
        for name in ["年次 報告のコピー", "年度 报告_副本", "Moja umowa-kopia", "年次 報告のコピー 123"] {
            #expect(DuplicateFinder.hasCopySuffix(name), "\(name)")
        }
        #expect(!DuplicateFinder.hasCopySuffix("年次 のコピー報告"))
    }

    @Test func aVirtualMachineIsADocumentEvenWithItsAppGone() async throws {
        let directory = try TemporaryDirectory()
        let disk = randomData(count: 200_000)
        let machines = [
            "Windows.pvm", "Windows copy.pvm", "Fedora.vmwarevm", "Fedora copy.vmwarevm", "Debian.utm",
            "Debian copy.utm", "Sonoma.vbvm", "Sonoma copy.vbvm", "Ventura.vimi", "Ventura copy.vimi",
        ]
        for machine in machines {
            try directory.file("home/Documents/\(machine)/disk.hds", contents: disk)
            try directory.file("home/Documents/\(machine)/\(machine.count).txt", contents: Data(machine.utf8))
        }

        let result = try await scan(directory)

        #expect(result.groups.isEmpty)
        #expect(result.folderGroups.isEmpty)
    }

    @Test func findsTheCopiesAnotherPageTookInAGroupItShows() async throws {
        let directory = try TemporaryDirectory()
        let bytes = randomData(count: 200_000)
        let kept = try directory.file("home/Documents/Film.mov", contents: bytes)
        try directory.file("home/Downloads/Film.mov", contents: bytes)
        let other = randomData(count: 200_000)
        try directory.file("home/Documents/Other.mov", contents: other)
        try directory.file("home/Downloads/Other.mov", contents: other)
        let result = try await scan(directory)
        try FileManager.default.removeItem(at: kept)
        let film = try #require(result.groups.first { $0.files[0].url.lastPathComponent == "Film.mov" })
        let selected = try #require(film.files.first { $0.url.path(percentEncoded: false).contains("/Downloads/") })

        let gone = result.copiesGone(inGroupsHolding: [selected.url])

        #expect(gone.map(\.lastPathComponent) == ["Film.mov"])
        #expect(gone.allSatisfy { $0.path(percentEncoded: false).contains("/Documents/") })
        #expect(result.removing(gone).groups.map { $0.files[0].url.lastPathComponent } == ["Other.mov"])
    }

    @Test func afterAnotherPageTookTheKeptCopyOneOfTheRestStillStays() async throws {
        let directory = try TemporaryDirectory()
        let bytes = randomData(count: 200_000)
        try directory.file("home/Documents/Film.mov", contents: bytes)
        try directory.file("home/Downloads/Film.mov", contents: bytes)
        try directory.file("home/Desktop/Film.mov", contents: bytes)
        let result = try await scan(directory)
        let group = try #require(result.groups.first)
        let selected = result.suggestedSelection
        try FileManager.default.removeItem(at: group.files[0].url)

        let gone = result.copiesGone(inGroupsHolding: selected)
        let narrowed = result.narrowed(leavingOut: gone, files: selected, folders: [])

        #expect(narrowed.scan.groups.first?.files.count == 2)
        #expect(narrowed.files.count == 1)
    }

    @Test func aMoveLeavesNoGroupOfCopiesThatCanNoLongerMove() {
        func file(_ name: String, heldBack: HoldBack? = nil) -> DuplicateFile {
            DuplicateFile(
                url: URL(filePath: "/Users/me/\(name)"), size: 100, reclaimableSize: 100, allocatedSize: 100,
                identity: FileIdentity(stat()), heldBack: heldBack
            )
        }
        let local = file("local")
        let group = DuplicateGroup(id: "a", files: [
            file("tagged", heldBack: .keepsWhatTheOthersLack), file("synced", heldBack: .inTheCloud), local,
        ])
        let synced = DuplicateGroup(id: "b", files: [
            file("one", heldBack: .inTheCloud), file("two", heldBack: .inTheCloud), file("three", heldBack: .inTheCloud),
        ])
        let scan = DuplicateScan(
            groups: [group, synced], folderGroups: [], unreadableLocations: [], skippedLocations: [],
            needsFullDiskAccess: false, unreadFiles: [URL(filePath: "/Users/me/unread")]
        )
        let left = scan.removing([local.url])

        #expect(left.groups.map(\.id) == ["b"])
        #expect(left.unreadFiles == scan.unreadFiles, "still unread")
    }

    @Test func aGroupSharesStorageOnlyInWhatItSuggestsMoving() {
        func file(_ name: String, reclaimable: Int64, heldBack: HoldBack? = nil) -> DuplicateFile {
            DuplicateFile(
                url: URL(filePath: "/Users/me/\(name)"), size: 100, reclaimableSize: reclaimable, allocatedSize: 100,
                identity: FileIdentity(stat()), heldBack: heldBack
            )
        }
        let clone = file("clone", reclaimable: 0)
        let plain = file("plain", reclaimable: 100)
        let tagged = file("tagged", reclaimable: 100, heldBack: .keepsWhatTheOthersLack)

        #expect(DuplicateGroup(id: "a", files: [clone, tagged, plain]).sharesStorage, "every copy may go here")
        #expect(!DuplicateGroup(id: "b", files: [clone, plain]).sharesStorage, "the first copy stays")
        #expect(DuplicateGroup(id: "c", files: [plain, clone]).sharesStorage)
    }

    @Test func aCopyIsLeftBehindWhenItMovedOrAFolderCopyLostWhatMoved() {
        func file(_ path: String) -> DuplicateFile {
            DuplicateFile(
                url: URL(filePath: path), size: 100, reclaimableSize: 100, allocatedSize: 100,
                identity: FileIdentity(stat())
            )
        }
        func folder(_ path: String) -> DuplicateFolder {
            DuplicateFolder(
                url: URL(filePath: path, directoryHint: .isDirectory), fileCount: 1, size: 100, reclaimableSize: 100,
                contents: "", entries: "", neverProjects: []
            )
        }
        let files = DuplicateGroup(id: "a", files: [file("/Users/me/Downloads/a.dmg"), file("/Users/me/Desktop/a.dmg")])
        let folders = DuplicateFolderGroup(
            id: "b", folders: [folder("/Users/me/Photos"), folder("/Users/me/Old/Photos")]
        )
        let scan = DuplicateScan(
            groups: [files], folderGroups: [folders], unreadableLocations: [], skippedLocations: [],
            needsFullDiskAccess: false
        )

        let touched = scan.copies(touchedBy: MovedItems([
            URL(filePath: "/Users/me/Downloads/a.dmg"), URL(filePath: "/Users/me/Old/Photos/1.jpg"),
        ]))

        #expect(touched == [
            URL(filePath: "/Users/me/Downloads/a.dmg"), URL(filePath: "/Users/me/Old/Photos", directoryHint: .isDirectory),
        ])
        #expect(scan.copies(touchedBy: MovedItems([URL(filePath: "/Users/me/Documents/a.dmg")])).isEmpty)
    }

    @Test func whatCopiesWouldFreeStopsAtTheLargestNumberAServerCanReport() {
        func file(_ name: String) -> DuplicateFile {
            DuplicateFile(
                url: URL(filePath: "/Volumes/Share/\(name)"), size: 100, reclaimableSize: .max, allocatedSize: .max,
                identity: FileIdentity(stat())
            )
        }
        func folder(_ name: String) -> DuplicateFolder {
            DuplicateFolder(
                url: URL(filePath: "/Volumes/Share/\(name)", directoryHint: .isDirectory), fileCount: 1, size: 100,
                reclaimableSize: .max, contents: "", entries: "", neverProjects: []
            )
        }
        let files = DuplicateGroup(id: "a", files: ["one", "two", "three"].map(file))
        let folders = DuplicateFolderGroup(id: "b", folders: ["four", "five", "six"].map(folder))
        let scan = DuplicateScan(
            groups: [files, files], folderGroups: [folders], unreadableLocations: [], skippedLocations: [],
            needsFullDiskAccess: false
        )

        #expect(files.reclaimableSize == .max)
        #expect(folders.reclaimableSize == .max)
        #expect(scan.reclaimableSize == .max)
    }

    @Test func neverSuggestsAFolderEveryAccountShares() {
        func folder(_ path: String) -> DuplicateFolder {
            DuplicateFolder(
                url: URL(filePath: path, directoryHint: .isDirectory), fileCount: 1, size: 100, reclaimableSize: 100,
                contents: "", entries: "", neverProjects: []
            )
        }
        let shared = DuplicateFolderGroup(id: "a", folders: [folder("/Users/me/Photos"), folder("/Users/Shared/Photos")])
        let three = DuplicateFolderGroup(
            id: "b", folders: [folder("/Users/me/Film"), folder("/Users/Shared/Film"), folder("/Users/me/Old/Film")]
        )
        func scan(_ folderGroups: [DuplicateFolderGroup]) -> DuplicateScan {
            DuplicateScan(
                groups: [], folderGroups: folderGroups, unreadableLocations: [], skippedLocations: [],
                needsFullDiskAccess: false
            )
        }
        let old = URL(filePath: "/Users/me/Old/Film", directoryHint: .isDirectory)

        #expect(scan([shared, three]).suggestedFolderSelection == [old])
        let recommended = scan([shared, three]).selectingRecommended(in: [], [shared, three], files: [], folders: [])
        #expect(recommended.folders == [old])
        #expect(shared.reclaimableSize == 0 && three.reclaimableSize == 100)
        #expect(scan([shared, three]).groupsWithSomethingToMove == 1)
        #expect(scan([shared]).whyNothingMoves == .theOthersAreShared)
    }

    @Test func prefersACopyOutsideTheFolderEveryAccountSharesAndNeverSuggestsOneThere() async throws {
        let order = DuplicateFinder.KeepOrder(home: URL(filePath: "/Users/me", directoryHint: .isDirectory))
        let identity = FileIdentity(stat())
        let shared = order.rank(of: URL(filePath: "/Users/Shared/Film.mov"), identity: identity, frees: 0)
        let own = order.rank(of: URL(filePath: "/Users/me/Downloads/Film.mov"), identity: identity, frees: 100)
        #expect(own < shared)
        func file(_ path: String) -> DuplicateFile {
            DuplicateFile(
                url: URL(filePath: path), size: 100, reclaimableSize: 100, allocatedSize: 100, identity: identity
            )
        }
        let group = DuplicateGroup(id: "a", files: [
            file("/Users/me/Documents/Film.mov"), file("/Users/Shared/Film.mov"), file("/Users/me/Downloads/Film.mov"),
        ])
        #expect(group.suggestedFiles.map(\.url.lastPathComponent) == ["Film.mov"])
        #expect(group.suggestedFiles.first?.url.path(percentEncoded: false) == "/Users/me/Downloads/Film.mov")
    }

    /// `hasCopySuffix` is asked once for every file in every group, so it has to stay fast on a large scan.
    @Test func recognizesCopySuffixesQuickly() {
        var copies = 0
        let took = processorTime {
            for index in 0..<20_000 where DuplicateFinder.hasCopySuffix("small-\(index) copy") {
                copies += 1
            }
        }
        #expect(copies == 20_000)
        #expect(took < .seconds(1))
    }

    @Test func scansOnlyUserContentFolders() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        for path in ["Documents", "Library/Application Support", "Library/Mobile Documents/com~apple~CloudDocs/Photos", "Library/CloudStorage/Dropbox", "Music/Music"] {
            try directory.directory("home/" + path)
        }
        let finder = DuplicateFinder(homeDirectory: home)

        #expect(finder.canScan(home))
        #expect(finder.canScan(home.appending(path: "Documents")))
        // A file removed from iCloud Drive is removed from every device: scanned, its copies are held back.
        #expect(finder.canScan(home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/Photos")))
        #expect(finder.canScan(home.appending(path: "Library/CloudStorage/Dropbox")))
        #expect(!finder.canScan(home.appending(path: "Library")))
        #expect(!finder.canScan(home.appending(path: "Library/Application Support")))
        #expect(!finder.canScan(home.appending(path: "Music/Music")))
        #expect(!finder.canScan(URL(filePath: "/")))
        #expect(!finder.canScan(URL(filePath: "/Applications")))
        #expect(!finder.canScan(URL(filePath: "/System/Library")))
        #expect(!finder.canScan(URL(filePath: "/Volumes/")))
    }

    /// Each refusal says why, so a chosen folder Peel won't scan is named with its reason rather than counted as a
    /// folder it couldn't read.
    @Test func saysWhyAFolderIsNotScanned() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        for path in ["Documents", "Library", "Music/Music", "Music/iTunes", "Movies/TV", "Pictures/Thing.app", "Synced/.stfolder"] {
            try directory.directory("home/" + path)
        }
        let finder = DuplicateFinder(homeDirectory: home)

        #expect(finder.refusal(of: home.appending(path: "Documents")) == nil)
        // A folder that syncs is scanned; what is found in it is held back, never moved.
        #expect(finder.refusal(of: home.appending(path: "Synced")) == nil)
        #expect(finder.refusal(of: home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs")) == nil)
        #expect(finder.refusal(of: home.appending(path: "Library/CloudStorage/Dropbox")) == nil)
        #expect(finder.refusal(of: home.appending(path: "Library")) == .library)
        #expect(finder.refusal(of: home.appending(path: "Music/Music")) == .mediaFolder(.music))
        #expect(finder.refusal(of: home.appending(path: "Music/iTunes")) == .mediaFolder(.music))
        #expect(finder.refusal(of: home.appending(path: "Movies/TV")) == .mediaFolder(.tv))
        #expect(finder.refusal(of: home.appending(path: "Library/Keychains")) == .protected)
        #expect(finder.refusal(of: home.appending(path: "Pictures/Thing.app")) == .inAPackage)
        #expect(finder.refusal(of: URL(filePath: "/")) == .outsideTheHome)
        #expect(finder.refusal(of: URL(filePath: "/Applications")) == .outsideTheHome)
    }

    @Test func refusesAnAppsDocumentAndAPackageAFolderLeadsInto() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let media = try directory.directory("home/Music/Song.logicx/Media")
        let resources = try directory.directory("home/Pictures/Thing.app/Contents/Resources")
        let link = home.appending(path: "Documents/Resources")
        try directory.directory("home/Documents")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: resources)
        let finder = DuplicateFinder(homeDirectory: home)

        #expect(finder.refusal(of: media.deletingLastPathComponent()) == .inAPackage)
        #expect(finder.refusal(of: media) == .inAPackage)
        #expect(finder.refusal(of: link) == .inAPackage)
    }

    @Test func refusesTheTrashOfEveryDisk() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let finder = DuplicateFinder(homeDirectory: home)

        #expect(!finder.canScan(URL(filePath: "/Volumes/Backup/.Trashes/501", directoryHint: .isDirectory)))
        #expect(!finder.canScan(URL(filePath: "/Volumes/Backup/.Trashes", directoryHint: .isDirectory)))
        #expect(!finder.canScan(home.appending(path: ".Trash", directoryHint: .isDirectory)))
        #expect(finder.canScan(URL(filePath: "/Volumes/Backup/Work", directoryHint: .isDirectory)))
    }


    /// A folder a sync app keeps in step is scanned like any other; what is found in it is held back, never moved.
    @Test func scansAFolderASyncAppKeepsInStep() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.directory("home/Sync/.stfolder")
        try directory.directory("home/Sync/Photos")
        try directory.directory("home/Documents")
        let finder = DuplicateFinder(homeDirectory: home)

        #expect(finder.canScan(home.appending(path: "Sync", directoryHint: .isDirectory)))
        #expect(finder.canScan(home.appending(path: "Sync/Photos", directoryHint: .isDirectory)))
        #expect(finder.canScan(home.appending(path: "Documents", directoryHint: .isDirectory)))
    }

    @Test func aFolderSpelledInAnotherCaseIsJudgedAsTheDiskSpellsIt() async throws {
        let directory = try TemporaryDirectory()
        let volume = try await ScratchVolume(
            fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk", directoryHint: .isDirectory)
        )
        let home = volume.url.appending(path: "home", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: home.appending(path: "Library/Application Support"), withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(at: home.appending(path: "Music/Music"), withIntermediateDirectories: true)
        let finder = DuplicateFinder(homeDirectory: home)

        for path in ["library", "LIBRARY/application support", "music/MUSIC"] {
            let url = home.appending(path: path)
            try #require(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)), "this disk does not fold \(path)")
            #expect(!finder.canScan(url), "\(path) was offered")
        }
    }

    @Test func aDiskThatCanOnlyBeReadIsSetAsideWhereverItIsMounted() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let disk = try await ScratchVolume(
            fileSystem: "APFS", mountedAt: home.appending(path: "Disk", directoryHint: .isDirectory)
        )
        let link = home.appending(path: "Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: disk.url)
        let finder = DuplicateFinder(homeDirectory: home)
        #expect([disk.url, link].map(finder.refusal(of:)) == [nil, nil])

        try await disk.remount(at: disk.url, readOnly: true)

        #expect([disk.url, link].map(finder.refusal(of:)) == [.readOnlyDisk, .readOnlyDisk])
        withExtendedLifetime(disk) {}
    }

    @Test func comparesAnotherDiskMountedInAChosenFolderOnlyWhenItIsChosen() async throws {
        let directory = try TemporaryDirectory()
        let file = Data((0..<4_000).map { _ in UInt8.random(in: 0...255) })
        let fileInAFolder = Data((0..<5_000).map { _ in UInt8.random(in: 0...255) })
        try directory.file("home/Documents/a.bin", contents: file)
        try directory.file("home/Documents/Pair/x.bin", contents: fileInAFolder)
        let volume = try await ScratchVolume(
            fileSystem: "APFS", mountedAt: directory.url.appending(path: "home/Documents/Disk", directoryHint: .isDirectory)
        )
        try file.write(to: volume.url.appending(path: "b.bin"))
        try FileManager.default.createDirectory(at: volume.url.appending(path: "Pair"), withIntermediateDirectories: true)
        try fileInAFolder.write(to: volume.url.appending(path: "Pair/x.bin"))
        func places(_ urls: [URL]) -> Set<String> {
            Set(urls.map { $0.deletingLastPathComponent().lastPathComponent + "/" + $0.lastPathComponent })
        }

        let documents = try await scan(directory, folders: ["home/Documents"])
        let both = try await scan(directory, folders: ["home/Documents", "home/Documents/Disk"])

        #expect(documents.groups.isEmpty)
        #expect(documents.folderGroups.isEmpty)
        #expect(both.groups.map { places($0.files.map(\.url)) } == [["Documents/a.bin", "Disk/b.bin"]])
        #expect(both.folderGroups.map { places($0.folders.map(\.url)) } == [["Documents/Pair", "Disk/Pair"]])
    }

    @Test func aStoppedScanLeavesItsQuestionAboutAFolderThatNeverAnswersToAThreadOfItsOwn() async throws {
        let directory = try TemporaryDirectory()
        let contents = Data((0..<4_000).map { _ in UInt8.random(in: 0...255) })
        try directory.file("home/Copies/a.bin", contents: contents)
        try directory.file("home/Copies/b.bin", contents: contents)
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let copies = home.appending(path: "Copies", directoryHint: .isDirectory)
        let disk = DispatchSemaphore(value: 0)
        defer { for _ in 1...4 { disk.signal() } }
        let asked = Mutex<[String]>([])
        let answered = Mutex(0)
        // Holds the thread that asks, as a call into a network disk that stopped answering does.
        let silent = DuplicateFinder(
            homeDirectory: home, exclusions: .none, digestMemory: nil, isDataless: { _ in false },
            setAside: { _ in
                asked.withLock { $0.append(String(cString: __dispatch_queue_get_label(nil))) }
                _ = disk.wait(timeout: .now() + 3_600)
                answered.withLock { $0 += 1 }
                return nil
            },
            budget: 3_600
        )

        for attempt in 1...4 {
            let finished = Mutex(false)
            let scan = Task(priority: .userInitiated) {
                _ = try? await silent.scan(.everySize(in: [copies]))
                finished.withLock { $0 = true }
                return answered.withLock { $0 }
            }
            try await until("the scan asks about its folder", pause: .milliseconds(2)) {
                asked.withLock { $0.count } >= attempt || finished.withLock { $0 }
            }
            try #require(asked.withLock { $0.count } >= attempt, "the scan finished without asking about its folder")
            try #require(asked.withLock { $0.last?.contains("cooperative") } == false)
            scan.cancel()
            #expect(await scan.value == 0)
        }
        let found = try await DuplicateFinder(homeDirectory: home).scan(.everySize(in: [copies]))

        #expect(found.groups.count == 1)
    }

    @Test func aChosenFolderThatDoesNotAnswerInTimeIsSetAsideAndTheOthersAreScanned() async throws {
        let directory = try TemporaryDirectory()
        let contents = Data((0..<4_000).map { _ in UInt8.random(in: 0...255) })
        try directory.file("home/Copies/a.bin", contents: contents)
        try directory.file("home/Copies/b.bin", contents: contents)
        let silentFolder = try directory.directory("home/Silent")
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let disk = DispatchSemaphore(value: 0)
        defer { disk.signal() }
        let finder = DuplicateFinder(
            homeDirectory: home, exclusions: .none, digestMemory: nil, isDataless: { _ in false },
            setAside: { folder in
                guard folder.lastPathComponent == "Silent" else { return nil }
                _ = disk.wait(timeout: .now() + 3_600)
                return nil
            },
            budget: 3
        )

        let scan = try await finder.scan(
            .everySize(in: [silentFolder, home.appending(path: "Copies", directoryHint: .isDirectory)])
        )

        #expect(scan.skippedLocations.map(\.url.lastPathComponent) == ["Silent"])
        #expect(scan.skippedLocations.map(\.reason) == [.unreachable(.didNotAnswer)])
        #expect(scan.groups.count == 1)
    }

    @Test func theListOfFoldersNamesOneAsFinderDoesUnlessItsDiskIsSilent() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("home/Pictures")
        let finder = DuplicateFinder(homeDirectory: directory.url.appending(path: "home"))
        let shown = FileManager.default.displayName(atPath: folder.path(percentEncoded: false))

        let look = await finder.look(at: folder)
        let silent = await SlowRead.$isSilent.withValue({ _ in true }) { await finder.look(at: folder) }

        #expect(look.name == shown && look.reason == nil)
        #expect(silent.name == nil && silent.reason == .unreachable(.didNotAnswer))
    }

    @Test func keepsTheCopyOnTheHomeDisk() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let volume = try await ScratchVolume(
            fileSystem: "APFS", mountedAt: home.appending(path: "Card", directoryHint: .isDirectory)
        )
        let contents = Data(repeating: 7, count: 200_000)
        let onTheMac = try directory.file("home/Pictures/Holiday/photo.jpg", contents: contents)
        let onTheCard = volume.url.appending(path: "Holiday/photo.jpg")
        try FileManager.default.createDirectory(
            at: onTheCard.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try contents.write(to: onTheCard)
        let earlier = Date.now.addingTimeInterval(-2 * 24 * 3_600)
        for url in [onTheCard, onTheCard.deletingLastPathComponent()] {
            try FileManager.default.setAttributes(
                [.creationDate: earlier, .modificationDate: earlier], ofItemAtPath: url.path(percentEncoded: false)
            )
        }

        let pictures = home.appending(path: "Pictures", directoryHint: .isDirectory)
        let finder = DuplicateFinder(homeDirectory: home)
        let kept = { (url: URL?) in url.map { PathPattern.comparablePath(of: $0) } }

        let folders = try await finder.scan(.everySize(in: [pictures, volume.url]))
        #expect(kept(folders.folderGroups.first?.folders.first?.url) == kept(onTheMac.deletingLastPathComponent()))

        try directory.file("home/Pictures/Holiday/notes.txt", contents: Data("only here".utf8))
        let files = try await finder.scan(.everySize(in: [pictures, volume.url]))
        #expect(kept(files.groups.first?.files.first?.url) == kept(onTheMac))
    }

    @Test func aCopyInAFolderAToolKeepsStaysAndTheOrderOfTheOthersHolds() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 200_000)
        let mine = try directory.file("home/Models/sd.safetensors", contents: contents)
        try directory.file("home/ComfyUI-Shared/models/checkpoints/sd.safetensors", contents: contents)
        try directory.file("home/invokeai/models/sd.safetensors", contents: contents)
        let earlier = Date.now.addingTimeInterval(-2 * 24 * 3_600)
        try FileManager.default.setAttributes([.creationDate: earlier], ofItemAtPath: mine.path(percentEncoded: false))

        let scan = try await scan(directory)

        #expect(scan.folderGroups.isEmpty)
        let group = try #require(scan.groups.first)
        let kept = try #require(group.files.first)
        #expect(PathPattern.comparablePath(of: kept.url) == PathPattern.comparablePath(of: mine))
        #expect(Set(group.files.filter { $0.heldBack == .holdsWhatAToolKeeps }.compactMap(\.keptBy?.name)) == ["ComfyUI", "InvokeAI"])
        #expect(group.suggestedFiles.isEmpty)
    }

    @Test(arguments: [
        (AppWithItsOwnFolder.obsidian, [".obsidian/app.json"], "Attachments"),
        (.logseq, ["logseq/config.edn"], "assets"),
        (.calibre, ["metadata.db", "metadata_db_prefs_backup.json"], "Author/Title (1)"),
        (.zotero, ["zotero.sqlite", "storage/ABCD2345/.zotero-ft-cache"], "storage/ABCD2345"),
        (.abletonLive, ["Ableton Project Info/Project8_1.cfg"], "Samples/Imported"),
    ])
    func aCopyAnAppFindsByItsPlaceStays(app: AppWithItsOwnFolder, marks: [String], folder: String) async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 200_000)
        let mine = try directory.file("home/Pictures/map.png", contents: contents)
        try directory.file("home/Pictures/only here.txt", contents: Data("a".utf8))
        try directory.file("home/Documents/Work/\(folder)/map.png", contents: contents)
        let earlier = Date.now.addingTimeInterval(-2 * 24 * 3_600)
        try FileManager.default.setAttributes([.creationDate: earlier], ofItemAtPath: mine.path(percentEncoded: false))

        let before = try #require(try await scan(directory).groups.first)
        #expect(before.suggestedFiles.map { $0.url.path(percentEncoded: false).contains("/Work/") } == [true])
        for mark in marks { try directory.file("home/Documents/Work/\(mark)", contents: Data(mark.utf8)) }

        let group = try #require(try await scan(directory).groups.first)
        #expect(group.files.map(\.keptBy) == [nil, .app(app)])
        #expect(group.suggestedFiles.isEmpty)
    }

    @Test(arguments: [
        ("VirtualBox", "Win/Win.vbox", "Win"),
        ("Wine", "Prefix/system.reg", "Prefix/drive_c/Games/Tide"),
        ("Steam", "SteamLibrary/steamapps/libraryfolder.vdf", "SteamLibrary/steamapps/common/Tide"),
    ])
    func aCopyAMachineOrAGameFindsByItsPlaceStays(app: String, mark: String, folder: String) async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 200_000)
        let mine = try directory.file("home/Pictures/disk.img", contents: contents)
        try directory.file("home/Pictures/only here.txt", contents: Data("a".utf8))
        try directory.file("home/Documents/\(folder)/disk.img", contents: contents)
        try directory.file("home/Documents/\(mark)", contents: Data("mark".utf8))
        let earlier = Date.now.addingTimeInterval(-2 * 24 * 3_600)
        try FileManager.default.setAttributes([.creationDate: earlier], ofItemAtPath: mine.path(percentEncoded: false))

        let group = try #require(try await scan(directory).groups.first)

        #expect(group.files.map(\.keptBy?.name) == [nil, app])
        #expect(group.suggestedFiles.isEmpty)
    }

    @Test func theGroupsInWhichEveryCopyStaysAreCounted() async throws {
        let directory = try TemporaryDirectory()
        let map = randomData(count: 200_000), film = randomData(count: 300_000)
        for name in ["map", "map copy"] { try directory.file("home/Notes/\(name).png", contents: map) }
        for name in ["sea", "sea copy"] { try directory.file("home/Films/\(name).mov", contents: film) }
        #expect(try await scan(directory).leftOut == nil)
        try directory.file("home/Notes/.obsidian/app.json", contents: Data("{}".utf8))

        let found = try await scan(directory)
        #expect(found.groups.map(\.files.count) == [2] && found.whyNothingMoves == nil)
        #expect(found.leftOut?.groups == 1 && found.leftOut?.keepers == ["Obsidian"])
        #expect(found.leftOut?.reasons == [.holdsWhatAToolKeeps])

        let films = directory.url.appending(path: "home/Films", directoryHint: .isDirectory)
        let kept = await found.keeping(true, copiesIn: films, files: [], folders: []).scan
        #expect(kept.groups.isEmpty && kept.leftOut?.groups == 2)
        #expect(kept.leftOut?.reasons == [.holdsWhatAToolKeeps, .inAFolderYouKeep])
        let sea = try #require(found.groups.first?.files.first?.url)
        #expect(kept.removing([sea]).leftOut == found.leftOut)
        #expect(await kept.keeping(false, copiesIn: films, files: [], folders: []).scan.leftOut == found.leftOut)
    }

    @Test func aGroupOnANetworkDiskIsListedAndNothingOfItMoves() async throws {
        let directory = try TemporaryDirectory()
        let film = randomData(count: 300_000)
        for name in ["film", "film copy"] { try directory.file("home/Films/\(name).mov", contents: film) }
        let found = try #require(try await scan(directory).groups.first)
        let held = { (reasons: [HoldBack?]) in
            DuplicateGroup(id: found.id, files: zip(found.files, reasons).map { file, reason in
                var file = file
                file.heldBack = reason
                return file
            })
        }
        let stays = HoldBack.onADiskWithoutATrash

        let scan = DuplicateScan(groups: [held([stays, stays])], unreadableLocations: []).judged(keeping: [])
        #expect(scan.groups.map(\.whyEveryCopyStays) == [stays] && scan.leftOut == nil)
        #expect(scan.groups.allSatisfy(\.movableFiles.isEmpty) && scan.suggestedSelection.isEmpty)

        let beside = held([nil, stays])
        #expect(beside.whyEveryCopyStays == nil && beside.suggestedFiles.isEmpty)
        #expect(beside.selectableRows.selectable == [found.files[0].url], "a copy on the Mac may go by hand")
    }

    @Test func aFolderAnAppKeepsIsNotOfferedWhole() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 200_000), note = randomData(count: 5_000)
        for place in ["Documents/Vault/Attachments", "Pictures/Maps"] {
            try directory.file("home/\(place)/map.png", contents: contents)
        }
        for place in ["Backup/Notes", "Desktop/Notes"] {
            try directory.file("home/\(place)/Vault/note.md", contents: note)
            try directory.file("home/\(place)/Vault/map.png", contents: contents)
        }
        #expect(try await !scan(directory).folderGroups.isEmpty)
        for vault in ["Documents/Vault", "Backup/Notes/Vault", "Desktop/Notes/Vault"] {
            try directory.file("home/\(vault)/.obsidian/app.json", contents: Data("{}".utf8))
        }

        #expect(try await scan(directory).folderGroups.isEmpty)
    }

    @Test func asksWhatAToolKeepsOnlyOfTheFoldersWithATwin() async throws {
        let directory = try TemporaryDirectory()
        for index in 0..<50 {
            try directory.file("home/Alone/\(index)/file.bin", contents: randomData(count: 1_000 + index))
        }
        let bytes = randomData(count: 5_000)
        for name in ["one", "two"] { try directory.file("home/Pair/\(name)/same.bin", contents: bytes) }
        let asked = Mutex<[String]>([])

        let groups = try await folderGroups(inTheHomeOf: directory.url) { folder in
            asked.withLock { $0.append(folder.lastPathComponent) }
            return false
        }

        #expect(groups.count == 1)
        #expect(asked.withLock { $0.sorted() } == ["one", "two"])
    }

    @Test func aStoppedScanWaitsForNoAnswerAboutAFolder() async throws {
        let directory = try TemporaryDirectory()
        let bytes = randomData(count: 5_000), stuck = Stuck(), folder = directory.url
        for name in ["one", "two"] { try directory.file("home/Pair/\(name)/same.bin", contents: bytes) }
        let scan = Task {
            try await folderGroups(inTheHomeOf: folder) { _ in
                stuck.hold()
                return false
            }
        }
        await stuck.untilHeld()

        scan.cancel()
        let result = await scan.result

        #expect(stuck.isStillHeld)
        #expect(throws: CancellationError.self) { try result.get() }
        stuck.letGo()
    }

    private func folderGroups(
        inTheHomeOf folder: URL, isKeptByATool: @escaping @Sendable (URL) -> Bool
    ) async throws -> [DuplicateFolderGroup] {
        let home = folder.appending(path: "home", directoryHint: .isDirectory)
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: folder)
        return try await FolderDuplicates(isKeptByATool: isKeptByATool).groups(
            in: [home], minimumSize: 1, keepOrder: DuplicateFinder.KeepOrder(home: home),
            removalGuard: RemovalGuard(environment: environment), progress: { _ in }
        )
    }

    @Test func aFolderKeptAfterTheScanIsJudgedAsAScanWouldJudgeIt() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        for (name, places) in [
            ("everywhere", ["Desktop", "Documents", "Pictures/Trip"]), ("kept twice", ["Pictures", "Pictures/Trip"]),
            ("tagged", ["Documents", "Pictures"]), ("locked", ["Documents", "Pictures"]), ("elsewhere", ["Desktop", "Documents"]),
        ] {
            let contents = randomData(count: 200_000)
            for place in places { try directory.file("home/\(place)/\(name).bin", contents: contents) }
        }
        var blue = URLResourceValues(), tagged = home.appending(path: "Pictures/tagged.bin")
        blue.tagNames = ["Blue"]
        try tagged.setResourceValues(blue)
        let locked = home.appending(path: "Pictures/locked.bin").path(percentEncoded: false)
        #expect(chflags(locked, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(locked, 0) }
        let pictures = home.appending(path: "Pictures", directoryHint: .isDirectory)
        let folders = ["Desktop", "Documents", "Pictures"].map { home.appending(path: $0, directoryHint: .isDirectory) }
        func scanned(keeping kept: [URL]) async throws -> DuplicateScan {
            var options = DuplicateScanOptions(folders: folders)
            options.keptFolders = kept
            return try await DuplicateFinder(homeDirectory: home).scan(options)
        }
        func listed(_ scan: DuplicateScan) -> [String] {
            scan.groups.map { group in
                let copies = group.files.map { "\($0.url.path(percentEncoded: false)) \(String(describing: $0.heldBack))" }
                return (copies + ["to free \(group.reclaimableSize)"]).joined(separator: "\n")
            }
        }
        let plain = try await scanned(keeping: []), kept = try await scanned(keeping: [pictures])

        let after = await plain.keeping(true, copiesIn: pictures, files: plain.suggestedSelection, folders: [])
        #expect(plain.groups.count == 5 && kept.groups.count == 4 && plain.folderGroups.isEmpty)
        #expect(listed(after.scan) == listed(kept) && after.files == kept.suggestedSelection)

        let back = await kept.keeping(false, copiesIn: pictures, files: kept.suggestedSelection, folders: [])
        #expect(listed(back.scan) == listed(plain) && back.files == plain.suggestedSelection)
    }

    @Test func theSelectionFollowsAFolderKeptAfterTheScan() async {
        func copy(_ path: String) -> DuplicateFile {
            DuplicateFile(
                url: URL(filePath: "/Users/me/\(path)"), size: 1, reclaimableSize: 1, allocatedSize: 1,
                identity: FileIdentity(stat())
            )
        }
        func folder(_ path: String) -> DuplicateFolder {
            DuplicateFolder(
                url: URL(filePath: "/Users/me/\(path)"), fileCount: 1, size: 1, reclaimableSize: 1, contents: "",
                entries: "", neverProjects: []
            )
        }
        let suggested = [copy("Documents/a"), copy("Pictures/a")]
        let changed = [copy("Documents/b"), copy("Pictures/b"), copy("Desktop/b")]
        let trips = [folder("Documents/Trip"), folder("Pictures/Trip")]
        let scan = DuplicateScan(
            groups: [DuplicateGroup(id: "a", files: suggested), DuplicateGroup(id: "b", files: changed)],
            folderGroups: [DuplicateFolderGroup(id: "trip", folders: trips)], unreadableLocations: []
        )
        let pictures = URL(filePath: "/Users/me/Pictures")

        let kept = await scan.keeping(
            true, copiesIn: pictures, files: [suggested[1].url, changed[1].url], folders: [trips[1].url]
        )
        #expect(kept.files == [suggested[0].url] && kept.folders == [trips[0].url])
        #expect(kept.scan.folderGroups.first?.folders.map(\.heldBack) == [nil, .inAFolderYouKeep])

        let inside = URL(filePath: "/Users/me/Documents/Trip/Day 1")
        let around = await kept.scan.keeping(true, copiesIn: inside, files: kept.files, folders: kept.folders)
        #expect(around.scan.folderGroups.isEmpty && around.folders.isEmpty, "moved whole, it would take what is kept")
        #expect(around.scan.leftOut?.groups == 1 && around.scan.leftOut?.reasons == [.inAFolderYouKeep])

        let back = await kept.scan.keeping(false, copiesIn: pictures, files: kept.files, folders: kept.folders)
        #expect(back.files == [suggested[1].url] && back.folders == [trips[1].url])
        #expect(Set(back.scan.groups) == Set(scan.groups))
    }

    @Test func aGroupWhoseCopiesAreAllInFoldersToolsKeepIsNotListed() async throws {
        let directory = try TemporaryDirectory()
        let contents = randomData(count: 200_000)
        try directory.file("home/ComfyUI-Shared/models/checkpoints/sd.safetensors", contents: contents)
        try directory.file("home/invokeai/models/sd.safetensors", contents: contents)

        let scan = try await scan(directory)

        #expect(scan.folderGroups.isEmpty)
        #expect(scan.groups.isEmpty)
    }

    @Test func keepsTheCopyOnTheHomeDiskEvenInDownloads() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let volume = try await ScratchVolume(
            fileSystem: "APFS", mountedAt: home.appending(path: "Card", directoryHint: .isDirectory)
        )
        let contents = Data(repeating: 9, count: 200_000)
        let onTheMac = try directory.file("home/Downloads/Holiday/photo.jpg", contents: contents)
        let onTheCard = volume.url.appending(path: "Holiday/photo.jpg")
        try FileManager.default.createDirectory(
            at: onTheCard.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try contents.write(to: onTheCard)

        let downloads = home.appending(path: "Downloads", directoryHint: .isDirectory)
        let finder = DuplicateFinder(homeDirectory: home)
        let kept = { (url: URL?) in url.map { PathPattern.comparablePath(of: $0) } }

        let folders = try await finder.scan(.everySize(in: [downloads, volume.url]))
        #expect(kept(folders.folderGroups.first?.folders.first?.url) == kept(onTheMac.deletingLastPathComponent()))

        try directory.file("home/Downloads/Holiday/notes.txt", contents: Data("only here".utf8))
        let files = try await finder.scan(.everySize(in: [downloads, volume.url]))
        #expect(kept(files.groups.first?.files.first?.url) == kept(onTheMac))
    }

    @Test func selectsWhatItRecommendsOnlyInTheGroupsShown() async throws {
        let directory = try TemporaryDirectory()
        let first = randomData(count: 4_000)
        let second = randomData(count: 4_000)
        for name in ["a", "b", "c"] {
            try directory.file("home/Documents/first-\(name).bin", contents: first)
            try directory.file("home/Pictures/second-\(name).bin", contents: second)
        }
        let result = try await scan(directory)
        let shown = try #require(result.groups.first { $0.files.first?.url.lastPathComponent.hasPrefix("first") == true })
        let other = try #require(result.groups.first { $0 != shown })
        let otherSelected = Set(other.files.map(\.url))

        let recommended = result.selectingRecommended(in: [shown], [], files: otherSelected, folders: [])
        #expect(recommended.files == otherSelected.union(shown.suggestedFiles.map(\.url)))
        #expect(shown.suggestedFiles.count == 2)

        let none = result.deselecting([shown], [], files: recommended.files, folders: [])
        #expect(none.files == otherSelected)
    }

    @Test func stopsWhenCanceled() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Documents/a.txt", contents: Data("same".utf8))
        try directory.file("home/Documents/b.txt", contents: Data("same".utf8))
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let options = DuplicateScanOptions.everySize(in: [home])

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await DuplicateFinder(homeDirectory: home).scan(options)
        }

        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func aFileThatSharesNoBlockFreesEveryBlockItTakes() {
        let freed = { (privateSize: Int64?, mayBeShared: Bool?, isCompressed: Bool) in
            ReclaimableSpace.freed(
                allocated: 4_096_000, privateSize: privateSize, mayBeShared: mayBeShared, isCompressed: isCompressed
            )
        }
        #expect(freed(0, false, false) == 4_096_000, "kept by a snapshot")
        #expect(freed(nil, nil, false) == 4_096_000)
        #expect(freed(1_000, true, false) == 1_000, "cloned")
        #expect(freed(0, true, true) == 0, "compressed and cloned")
        #expect(freed(0, false, true) == 4_096_000, "compressed")
    }

    @Test func reportsSpaceThatClonesAndHardLinksDoNotFree() throws {
        let directory = try TemporaryDirectory()
        let original = try directory.file("original.bin", contents: randomData(count: 1_048_576))
        let handle = try FileHandle(forWritingTo: original)
        try handle.synchronize()
        try handle.close()
        let clone = directory.url.appending(path: "clone.bin")
        #expect(clonefile(original.path(percentEncoded: false), clone.path(percentEncoded: false), 0) == 0)

        #expect(ReclaimableSpace.of(clone) < 1_048_576 / 2)

        let separate = try directory.file("separate.bin", contents: randomData(count: 1_048_576))
        let separateHandle = try FileHandle(forWritingTo: separate)
        try separateHandle.synchronize()
        try separateHandle.close()
        #expect(ReclaimableSpace.of(separate) >= 1_048_576)

        try FileManager.default.linkItem(at: separate, to: directory.url.appending(path: "link.bin"))
        #expect(ReclaimableSpace.of(separate) == 0)
    }

    /// What a row promises to free is the file's blocks on the disk, never the length it claims. On APFS, a file
    /// made only of holes, like an empty disk image, takes no blocks, so it promises nothing.
    @Test func promisesNothingForAFileMadeOfHoles() throws {
        let directory = try TemporaryDirectory()
        let url = try directory.file("holes.img", bytes: 0)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 100 * 1_048_576)
        try handle.close()

        #expect((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == 100 * 1_048_576)
        #expect(ReclaimableSpace.of(url) == 0)
        #expect(ReclaimableSpace.allocated(url) == 0)
    }

    /// The smallest size is a floor on what removing a copy frees, which for a file made of holes is its blocks.
    /// Two empty disk images of 100 MB each take none, so they are not listed.
    @Test func filesMadeOfHolesAreNoDuplicates() async throws {
        let directory = try TemporaryDirectory()
        for name in ["home/Documents/first.img", "home/Documents/second.img"] {
            let url = try directory.file(name, bytes: 0)
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: 100 * 1_048_576)
            try handle.close()
        }
        try directory.file("home/Documents/kept.bin", contents: randomData(count: 200_000))
        try directory.file("home/Documents/kept copy.bin", contents: try Data(contentsOf: directory.url.appending(path: "home/Documents/kept.bin")))

        let result = try await scan(directory) { $0.minimumSize = 100_000 }

        #expect(names(result) == [["Documents/kept.bin", "Documents/kept copy.bin"]])
    }

    /// Compression is not a hole: a compressed file's blocks hold its bytes written smaller. So the smallest size
    /// weighs a compressed copy by its length.
    @Test func aCompressedFileIsWeighedByItsLength() async throws {
        let directory = try TemporaryDirectory()
        for name in ["home/Documents/notes.txt", "home/Desktop/notes.txt"] {
            let copy = try directory.compressedTextFile(name)
            #expect(ReclaimableSpace.allocated(copy) < 100_000)
        }

        let result = try await scan(directory) { $0.minimumSize = 100_000 }

        #expect(names(result).map(Set.init) == [["Documents/notes.txt", "Desktop/notes.txt"]])
    }

    /// A compressed file keeps its bytes in its resource fork or an extended attribute, which the private size
    /// does not count. A copy never cloned frees every block it takes. Once cloned, it may share them all, so it
    /// is counted as freeing nothing.
    @Test func aCompressedCopyFreesItsBlocksUntilItIsCloned() throws {
        let directory = try TemporaryDirectory()
        let compressed = try directory.compressedTextFile("compressed.txt")
        #expect(ReclaimableSpace.allocated(compressed) > 0)
        #expect(ReclaimableSpace.of(compressed) == ReclaimableSpace.allocated(compressed))

        let clone = directory.url.appending(path: "clone.txt")
        #expect(clonefile(compressed.path(percentEncoded: false), clone.path(percentEncoded: false), 0) == 0)
        #expect(ReclaimableSpace.of(compressed) == 0)
        #expect(ReclaimableSpace.of(clone) == 0)
    }

    /// A USB stick or a card formatted exFAT or FAT can neither clone a file nor keep a snapshot, so its copies share
    /// no block, yet it answers the private size with zero. Removing a copy there frees every block the copy takes.
    @Test(arguments: ["ExFAT", "MS-DOS FAT32"])
    func aCopyOnADiskThatSharesNothingFreesAllItTakes(fileSystem: String) async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let volume = try await ScratchVolume(
            fileSystem: fileSystem,
            mountedAt: home.appending(path: "Stick", directoryHint: .isDirectory)
        )
        let photo = randomData(count: 1_048_576)
        for (path, contents) in [("one/photo.bin", photo), ("two/photo.bin", photo), ("two/other.bin", randomData(count: 4_096))] {
            let url = volume.url.appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try contents.write(to: url)
        }
        for folder in ["a", "b"] {
            let url = volume.url.appending(path: "\(folder)/scan.bin")
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try photo.prefix(524_288).write(to: url)
        }

        let result = try await DuplicateFinder(homeDirectory: home).scan(.everySize(in: [volume.url]))

        let photos = try #require(result.groups.first { $0.files.contains { $0.url.lastPathComponent == "photo.bin" } })
        let copy = try #require(photos.files.last)
        #expect(copy.reclaimableSize == copy.allocatedSize && copy.allocatedSize >= 1_048_576)
        #expect(!copy.sharesStorage)
        let folders = try #require(result.folderGroups.first { $0.folders.contains { $0.url.lastPathComponent == "b" } })
        #expect(folders.reclaimableSize >= 524_288)
    }
}

struct DuplicateRemovalTests {
    private func service(in directory: borrowing TemporaryDirectory) throws -> TrashService {
        let trash = try directory.directory("Trash")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        return TrashService(environment: environment) { url in
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
    }

    /// Creates and scans two identical files. The first is the copy Peel suggests keeping.
    private func duplicates(
        in directory: borrowing TemporaryDirectory
    ) async throws -> (scan: DuplicateScan, kept: URL, copy: URL) {
        let contents = Data((0..<5_000).map { _ in UInt8.random(in: 0...255) })
        try directory.file("home/Documents/kept.bin", contents: contents)
        try directory.file("home/Documents/kept copy.bin", contents: contents)
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let scan = try await DuplicateFinder(homeDirectory: home).scan(.everySize(in: [home]))
        let files = try #require(scan.groups.first).files
        #expect(files.map(\.url.lastPathComponent) == ["kept.bin", "kept copy.bin"])
        return (scan, files[0].url, files[1].url)
    }

    @Test func aCopyOnADiskThatWasEjectedSaysSo() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))
        let home = disk.url.appending(path: "home", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let contents = Data((0..<5_000).map { _ in UInt8.random(in: 0...255) })
        try contents.write(to: home.appending(path: "kept.bin"))
        try contents.write(to: home.appending(path: "kept copy.bin"))
        let scan = try await DuplicateFinder(homeDirectory: home).scan(.everySize(in: [home]))
        let copy = try #require(scan.groups.first?.files.last?.url)
        let service = TrashService(environment: SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )) { url in url }

        try disk.eject()
        let result = await DuplicateRemoval.trash([copy], from: scan, using: service)

        #expect(result.failures.map(\.reason) == [.diskNotConnected])
        withExtendedLifetime(disk) {}
    }

    @Test func neverTrashesEveryCopy() async throws {
        let directory = try TemporaryDirectory()
        let (scan, kept, copy) = try await duplicates(in: directory)

        let result = await DuplicateRemoval.trash([kept, copy], from: scan, using: try service(in: directory))

        #expect(result.trashed.isEmpty)
        #expect(Set(result.failures.map(\.reason)) == [.lastCopy])
        #expect(FileManager.default.fileExists(atPath: kept.path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
    }

    @Test func aCopyMovesOnlyOnceItsBytesWereReadAgain() async throws {
        let directory = try TemporaryDirectory()
        let (scan, _, copy) = try await duplicates(in: directory)
        let trash = try directory.directory("Trash")
        let count = MoveCount()
        let readingAtTheMove = Mutex<[Bool]>([])
        let service = TrashService(environment: SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )) { url in
            readingAtTheMove.withLock { $0.append(count.isReading) }
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }

        let result = await MoveCount.$current.withValue(count) {
            await DuplicateRemoval.trash([copy], from: scan, using: service)
        }

        #expect(result.trashed.map(\.originalURL) == [copy])
        #expect(readingAtTheMove.withLock { $0 } == [false])
    }

    /// The copies as the scan found them, the one Peel suggests keeping first.
    private func copies(
        _ paths: [String], holding contents: [Data], rememberedAlikeIn memory: DigestMemory? = nil,
        in directory: borrowing TemporaryDirectory
    ) async throws -> (scan: DuplicateScan, files: [URL]) {
        var files: [URL] = []
        for (path, contents) in zip(paths, contents) {
            files.append(try directory.file("home/\(path)", contents: contents))
        }
        if let memory {
            let known = memory.load()
            let madeUp = try #require(ContentDigest(bytes: [UInt8](repeating: 7, count: 32)))
            for url in files {
                let identity = try #require(FileIdentity.of(url))
                known.keep(sample: madeUp, of: identity)
                known.keep(full: madeUp, of: identity)
            }
            memory.save(known)
        }
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let scan = try await DuplicateFinder(homeDirectory: home, digestMemory: memory).scan(.everySize(in: [home]))
        let found = try #require(scan.groups.first).files.map(\.url)
        try #require(found.map(\.lastPathComponent) == files.map(\.lastPathComponent))
        return (scan, found)
    }

    @Test func readsOneOfTheCopiesThatStayAndNoOther() async throws {
        let directory = try TemporaryDirectory()
        let contents = Data((0..<5_000).map { _ in UInt8.random(in: 0...255) })
        let names = ["a", "b", "c", "d"].map { "Documents/\($0).bin" }
        let (scan, files) = try await copies(names, holding: Array(repeating: contents, count: 4), in: directory)
        let count = MoveCount()

        let result = try await MoveCount.$current.withValue(count) {
            await DuplicateRemoval.trash([files[3]], from: scan, using: try service(in: directory))
        }

        #expect(result.trashed.map(\.originalURL) == [files[3]])
        #expect(count.bytesToRead == 10_000)
        #expect(count.bytesRead == 10_000)
    }

    @Test func readsAnotherCopyThatStaysOnlyWhenTheOneReadHoldsOtherBytes() async throws {
        let directory = try TemporaryDirectory()
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let names = ["a", "b", "c"].map { "Documents/\($0).tif" }
        let (scan, files) = try await copies(
            names, holding: [1, 2, 2].map { Data(repeating: $0, count: 300_000) }, rememberedAlikeIn: memory,
            in: directory
        )
        let count = MoveCount()

        let result = try await MoveCount.$current.withValue(count) {
            await DuplicateRemoval.trash([files[2]], from: scan, using: try service(in: directory))
        }

        #expect(result.trashed.map(\.originalURL) == [files[2]])
        #expect(count.bytesRead == 900_000)
    }

    @Test func aStoppedReadingLeavesEveryCopyWithNothingToTell() async throws {
        let directory = try TemporaryDirectory()
        let (scan, _, copy) = try await duplicates(in: directory)
        let count = MoveCount(), service = try service(in: directory)
        count.stopReading()

        let result = await MoveCount.$current.withValue(count) {
            await DuplicateRemoval.trash([copy], from: scan, using: service)
        }

        #expect(result.isStopped)
        #expect(result.trashed.isEmpty && result.failures.isEmpty)
        #expect(count.bytesRead == 0)
        #expect(FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
    }

    @Test func aCopyThatStaysOnADiskThatDoesNotAnswerIsPassedOver() async throws {
        let directory = try TemporaryDirectory()
        let contents = Data((0..<5_000).map { _ in UInt8.random(in: 0...255) })
        let names = ["Desktop/a.bin", "Pictures/b.bin", "Documents/c.bin"]
        let (scan, files) = try await copies(names, holding: Array(repeating: contents, count: 3), in: directory)
        let service = try service(in: directory)
        let desktop = files[0].deletingLastPathComponent(), pictures = files[1].deletingLastPathComponent()

        let withBoth = await UnansweringDisk.mounted(at: [desktop, pictures]) {
            await DuplicateRemoval.trash([files[2]], from: scan, using: service)
        }
        #expect(withBoth.failures.map(\.reason) == [.keptCopyNotRead])

        let withOne = await UnansweringDisk.mounted(at: [desktop]) {
            await DuplicateRemoval.trash([files[2]], from: scan, using: service)
        }
        #expect(withOne.failures.isEmpty)
        #expect(withOne.trashed.map(\.originalURL) == [files[2]])
    }

    @Test func refusesWhenTheKeptCopyChanged() async throws {
        let directory = try TemporaryDirectory()
        let (scan, kept, copy) = try await duplicates(in: directory)
        let handle = try FileHandle(forWritingTo: kept)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([1]))
        try handle.close()

        let result = await DuplicateRemoval.trash([copy], from: scan, using: try service(in: directory))

        #expect(result.trashed.isEmpty)
        #expect(result.failures.map(\.reason) == [.lastCopy])
        #expect(FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
    }

    private func rewriteUnderItsOldDate(_ url: URL) throws {
        let path = url.path(percentEncoded: false)
        var original = stat()
        try #require(lstat(path, &original) == 0)
        let handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: Data(repeating: 0, count: 64))
        try handle.close()
        var times = [original.st_atimespec, original.st_mtimespec]
        try #require(utimensat(AT_FDCWD, path, &times, 0) == 0)
    }

    private func threeCopies(
        in directory: borrowing TemporaryDirectory,
        whileMovingTheFirst change: @escaping @Sendable ([URL]) throws -> Void
    ) async throws -> (scan: DuplicateScan, files: [URL], service: TrashService) {
        let contents = Data((0..<5_000).map { _ in UInt8.random(in: 0...255) })
        for name in ["kept.bin", "kept copy.bin", "kept copy 2.bin"] {
            try directory.file("home/Documents/\(name)", contents: contents)
        }
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let scan = try await DuplicateFinder(homeDirectory: home).scan(.everySize(in: [home]))
        let files = try #require(scan.groups.first).files.map(\.url)
        try #require(files.count == 3)
        let trash = try directory.directory("Trash")
        let environment = SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let first = files[1].lastPathComponent
        let service = TrashService(environment: environment) { url in
            if url.lastPathComponent == first { try change(files) }
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        return (scan, files, service)
    }

    @Test func refusesACopyRewrittenUnderItsOldDateWhileTheOthersMove() async throws {
        let directory = try TemporaryDirectory()
        let (scan, files, service) = try await threeCopies(in: directory) { try rewriteUnderItsOldDate($0[2]) }

        let result = await DuplicateRemoval.trash([files[1], files[2]], from: scan, using: service)

        #expect(result.trashed.map(\.originalURL) == [files[1]])
        #expect(result.failures.map(\.reason) == [.changedSinceScan])
    }

    @Test func refusesACopyWhoseKeptCopyIsRewrittenUnderItsOldDateWhileTheOthersMove() async throws {
        let directory = try TemporaryDirectory()
        let (scan, files, service) = try await threeCopies(in: directory) { try rewriteUnderItsOldDate($0[0]) }

        let result = await DuplicateRemoval.trash([files[1], files[2]], from: scan, using: service)

        #expect(result.trashed.map(\.originalURL) == [files[1]])
        #expect(result.failures.map(\.reason) == [.lastCopy])
    }

    @Test func refusesWhenTheKeptCopyWasRewrittenUnderItsOldDate() async throws {
        let directory = try TemporaryDirectory()
        let (scan, kept, copy) = try await duplicates(in: directory)
        try rewriteUnderItsOldDate(kept)

        let result = await DuplicateRemoval.trash([copy], from: scan, using: try service(in: directory))

        #expect(result.trashed.isEmpty)
        #expect(result.failures.map(\.reason) == [.lastCopy])
        #expect(FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
    }

    @Test func movesNoCopyThatOnlyARememberedDigestMadeAlike() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let contract = try directory.file("home/Documents/contract.tif", contents: Data(repeating: 1, count: 300_000))
        let taxes = try directory.file("home/Documents/tax return.tif", contents: Data(repeating: 2, count: 300_000))
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let known = memory.load()
        let madeUp = try #require(ContentDigest(bytes: [UInt8](repeating: 7, count: 32)))
        for url in [contract, taxes] {
            let identity = try #require(FileIdentity.of(url))
            known.keep(sample: madeUp, of: identity)
            known.keep(full: madeUp, of: identity)
        }
        memory.save(known)
        let scan = try await DuplicateFinder(homeDirectory: home, digestMemory: memory).scan(.everySize(in: [home]))
        try #require(scan.groups.count == 1)

        let service = try service(in: directory)

        let result = await DuplicateRemoval.trash(
            scan.suggestedSelection, from: scan, using: service, correcting: memory
        )

        #expect(result.trashed.isEmpty)
        #expect(result.failures.map(\.reason) == [.notTheSameBytes])
        for url in [contract, taxes] {
            #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        }
        let again = try await DuplicateFinder(homeDirectory: home, digestMemory: memory).scan(.everySize(in: [home]))
        #expect(again.groups.isEmpty)
    }

    @Test func refusesCopiesChangedSinceTheScan() async throws {
        let directory = try TemporaryDirectory()
        let (scan, _, copy) = try await duplicates(in: directory)
        try Data("changed".utf8).write(to: copy)

        let result = await DuplicateRemoval.trash([copy], from: scan, using: try service(in: directory))

        #expect(result.trashed.isEmpty)
        #expect(result.failures.map(\.reason) == [.changedSinceScan])
    }

    @Test func trashesUnchangedCopies() async throws {
        let directory = try TemporaryDirectory()
        let (scan, kept, copy) = try await duplicates(in: directory)

        let result = await DuplicateRemoval.trash([copy], from: scan, using: try service(in: directory))

        #expect(result.failures.isEmpty)
        #expect(result.trashed.map(\.originalURL) == [copy])
        #expect(FileManager.default.fileExists(atPath: kept.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
        #expect(scan.removing([copy]).groups.isEmpty)
    }

    /// While deciding, the user may open the copy Peel suggests keeping or add a tag to it. Each of those changes
    /// its status change time, which must not make removing another copy fail as "last copy".
    @Test func aTagOnTheKeptCopyDoesNotStopTheRemoval() async throws {
        let directory = try TemporaryDirectory()
        let (scan, kept, copy) = try await duplicates(in: directory)

        // What Finder does when a file is tagged, and what a sync client does for its own bookkeeping.
        let value = Data("peel".utf8)
        try #require(
            value.withUnsafeBytes {
                setxattr(kept.path(percentEncoded: false), "com.peel.test", $0.baseAddress, $0.count, 0, 0)
            } == 0
        )

        let result = await DuplicateRemoval.trash([copy], from: scan, using: try service(in: directory))

        #expect(result.failures.isEmpty, "the tagged copy was read as changed")
        #expect(result.trashed.map(\.originalURL) == [copy])
    }

    @Test func movesEveryCopyAsOneRemoval() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        for name in ["one", "two"] {
            let contents = Data((0..<4_000).map { _ in UInt8.random(in: 0...255) })
            try directory.file("home/Documents/\(name).bin", contents: contents)
            try directory.file("home/Documents/\(name) copy.bin", contents: contents)
        }
        let scan = try await DuplicateFinder(homeDirectory: home).scan(.everySize(in: [home]))
        #expect(scan.groups.count == 2)
        let journal = RemovalJournal(beside: home.appending(path: "removals.json"))
        let trash = try directory.directory("Trash")
        let environment = SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let service = TrashService(environment: environment, journal: journal) { url in
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }

        let result = await DuplicateRemoval.trash(scan.suggestedSelection, from: scan, using: service)

        #expect(result.trashed.count == 2)
        #expect(result.failures.isEmpty)
        #expect(Set(journal.entries().map(\.batch)).count == 1)
    }
}
