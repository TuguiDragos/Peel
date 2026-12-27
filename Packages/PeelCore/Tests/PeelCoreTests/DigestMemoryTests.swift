import Darwin
import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct DigestMemoryTests {
    private func randomData(count: Int) -> Data {
        var data = Data(count: count)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, count) }
        return data
    }

    private func scan(_ directory: borrowing TemporaryDirectory, memory: DigestMemory) async throws -> DuplicateScan {
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        return try await DuplicateFinder(homeDirectory: home, digestMemory: memory)
            .scan(.everySize(in: [home]))
    }

    private func names(_ scan: DuplicateScan) -> [[String]] {
        scan.groups.map { $0.files.map { $0.url.pathComponents.drop { $0 != "home" }.dropFirst().joined(separator: "/") } }
    }

    private func digest(_ byte: UInt8) -> ContentDigest {
        ContentDigest(bytes: [UInt8](repeating: byte, count: 32))!
    }

    /// Creates two files of the same size with different bytes. Only a remembered digest that is trusted can
    /// make them match.
    private func twoDifferentFiles(in directory: borrowing TemporaryDirectory) throws -> (URL, URL) {
        let length = FileDigest.sampleLength * 4
        return (
            try directory.file("home/Documents/first.bin", contents: randomData(count: length)),
            try directory.file("home/Documents/second.bin", contents: randomData(count: length))
        )
    }

    private func remember(_ digest: ContentDigest, for urls: [URL], in memory: DigestMemory) throws {
        let known = memory.load()
        for url in urls {
            let identity = try #require(FileIdentity.of(url))
            known.keep(sample: digest, of: identity)
            known.keep(full: digest, of: identity)
        }
        memory.save(known)
    }

    @Test func neverReadsAnExcludedFile() async throws {
        let directory = try TemporaryDirectory()
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let contents = randomData(count: FileDigest.sampleLength * 4)
        let first = try directory.file("home/Documents/first.bin", contents: contents)
        try directory.file("home/Pictures/second.bin", contents: contents)
        let excluded = try directory.file("home/Desktop/excluded.bin", contents: contents)
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let finder = DuplicateFinder(
            homeDirectory: home,
            exclusions: Exclusions(paths: [excluded]),
            digestMemory: memory
        )

        let result = try await finder.scan(.everySize(in: [home]))

        #expect(names(result).map(Set.init) == [["Documents/first.bin", "Pictures/second.bin"]])
        let known = memory.load()
        #expect(known.sample(of: try #require(FileIdentity.of(excluded))) == nil, "the excluded file was read")
        #expect(known.sample(of: try #require(FileIdentity.of(first))) != nil)
    }

    @Test func readsNothingBeforeTheExclusionsAreKnown() async throws {
        let directory = try TemporaryDirectory()
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let contents = randomData(count: FileDigest.sampleLength * 4)
        let first = try directory.file("home/Documents/first.bin", contents: contents)
        try directory.file("home/Pictures/second.bin", contents: contents)
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)

        let result = try await DuplicateFinder(homeDirectory: home, exclusions: .notYetRead, digestMemory: memory)
            .scan(.everySize(in: [home]))

        #expect(result.groups.isEmpty)
        #expect(memory.load().sample(of: try #require(FileIdentity.of(first))) == nil, "a file was read")
    }

    @Test func comparesNoFoldersWhileTheExclusionsCantBeRead() async throws {
        let directory = try TemporaryDirectory()
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let contents = randomData(count: FileDigest.sampleLength * 4)
        let first = try directory.file("home/Documents/Taxes/2025.bin", contents: contents)
        try directory.file("home/Documents/Taxes copy/2025.bin", contents: contents)
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)

        let unreadable = Exclusions.unreadable(because: nil)
        let result = try await DuplicateFinder(homeDirectory: home, exclusions: unreadable, digestMemory: memory)
            .scan(.everySize(in: [home]))

        #expect(result.exclusionsNotKnown)
        #expect(result.groups.isEmpty && result.folderGroups.isEmpty)
        #expect(memory.load().sample(of: try #require(FileIdentity.of(first))) == nil, "a file was read")
    }

    @Test func aScanRemembersWhatItRead() async throws {
        let directory = try TemporaryDirectory()
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let contents = randomData(count: FileDigest.sampleLength * 4)
        let first = try directory.file("home/Documents/first.bin", contents: contents)
        let second = try directory.file("home/Pictures/second.bin", contents: contents)

        #expect(names(try await scan(directory, memory: memory)).map(Set.init) == [["Documents/first.bin", "Pictures/second.bin"]])

        let known = memory.load()
        for url in [first, second] {
            let identity = try #require(FileIdentity.of(url))
            #expect(known.sample(of: identity) == FileDigest.sample(of: url, identity: identity))
            #expect(known.full(of: identity) == FileDigest.full(of: url, identity: identity))
        }
    }

    /// A remembered digest of a file that has not changed is trusted, so the file is not read again.
    @Test func believesWhatItRemembersOfAFileThatIsStillTheSame() async throws {
        let directory = try TemporaryDirectory()
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let (first, second) = try twoDifferentFiles(in: directory)
        try remember(digest(7), for: [first, second], in: memory)

        #expect(names(try await scan(directory, memory: memory)).map(Set.init) == [["Documents/first.bin", "Documents/second.bin"]])
    }

    /// A file rewritten in place and given its old dates back, as a sync tool does, keeps its size and
    /// modification time. Only its status change time shows the write, since nothing can set that one back.
    @Test func readsAgainAFileWrittenSinceEvenUnderItsOldDate() async throws {
        let directory = try TemporaryDirectory()
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let (first, second) = try twoDifferentFiles(in: directory)
        try remember(digest(7), for: [first, second], in: memory)

        let path = second.path(percentEncoded: false)
        let before = try #require(FileIdentity.of(second))
        var original = stat()
        #expect(lstat(path, &original) == 0)
        let handle = try FileHandle(forWritingTo: second)
        try handle.write(contentsOf: randomData(count: 4_096))
        try handle.close()
        var times = [original.st_atimespec, original.st_mtimespec]
        #expect(utimensat(AT_FDCWD, path, &times, 0) == 0)
        let after = try #require(FileIdentity.of(second))
        #expect(
            after.link == before.link && after.size == before.size && after.modificationTime == before.modificationTime
        )

        #expect(names(try await scan(directory, memory: memory)).isEmpty)
    }

    @Test func readsAgainAFileAProcessMapsForWriting() async throws {
        let directory = try TemporaryDirectory()
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let (first, second) = try twoDifferentFiles(in: directory)
        try remember(digest(7), for: [first, second], in: memory)
        let before = try #require(FileIdentity.of(second))
        let file = open(second.path(percentEncoded: false), O_RDWR)
        try #require(file >= 0)
        defer { close(file) }
        let length = Int(before.size)
        let mapping = try #require(mmap(nil, length, PROT_READ | PROT_WRITE, MAP_SHARED, file, 0))
        try #require(mapping != MAP_FAILED)
        defer { munmap(mapping, length) }
        mapping.storeBytes(of: 0xAB, toByteOffset: length / 2, as: UInt8.self)

        #expect(FileIdentity.of(second) == before, "the write moved a time, so this proves nothing")
        #expect(names(try await scan(directory, memory: memory)).isEmpty)
    }

    @Test func aFileMappedWhereAnotherWasIsSeenWhileThatOneDoesNotAnswer() throws {
        let directory = try TemporaryDirectory()
        let disk = try directory.directory("Disk")
        let length = Int(getpagesize())
        let silent = try directory.file("silent.bin", bytes: length), other = try directory.file("other.bin", bytes: length)
        func map(_ url: URL, at place: UnsafeMutableRawPointer? = nil) throws -> UnsafeMutableRawPointer {
            let file = open(url.path(percentEncoded: false), O_RDWR)
            defer { close(file) }
            let flags = place == nil ? MAP_SHARED : MAP_SHARED | MAP_FIXED
            let mapping = mmap(place, length, PROT_READ | PROT_WRITE, flags, file, 0)
            return try #require(mapping == MAP_FAILED ? nil : mapping)
        }
        let place = try map(silent)
        defer { munmap(place, length) }
        let address = UInt64(UInt(bitPattern: place))
        let answer = DispatchSemaphore(value: 0)
        defer { answer.signal() }
        let timesAsked = Mutex(0)

        let seen = try UnansweringDisk.mounted(at: [disk]) {
            try ProcessQuestion.$limit.withValue(0.2) {
                try ProcessQuestion.$waits.withValue({ question in
                    guard question.pid == getpid(), case .region(address, _) = question.subject,
                          timesAsked.withLock({ $0 += 1; return $0 }) == 1 else { return }
                    answer.wait()
                    answer.signal()
                }) {
                    let first = MappedForWriting.files()
                    _ = try map(other, at: place)
                    return [first, MappedForWriting.files()]
                }
            }
        }

        #expect(!seen[0].contains(try #require(FileIdentity.of(silent)).link))
        #expect(seen[1].contains(try #require(FileIdentity.of(other)).link))
    }

    @Test(arguments: ["ExFAT", "MS-DOS FAT32"])
    func readsAgainAFileOnADiskThatKeepsNoStatusChangeTime(fileSystem: String) async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(
            fileSystem: fileSystem, mountedAt: directory.url.appending(path: "home", directoryHint: .isDirectory)
        )
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let (first, second) = try twoDifferentFiles(in: directory)
        try remember(digest(7), for: [first, second], in: memory)

        let path = second.path(percentEncoded: false)
        let before = try #require(FileIdentity.of(second))
        var original = stat()
        #expect(lstat(path, &original) == 0)
        let handle = try FileHandle(forWritingTo: second)
        try handle.write(contentsOf: randomData(count: 4_096))
        try handle.close()
        var times = [original.st_atimespec, original.st_mtimespec]
        #expect(utimensat(AT_FDCWD, path, &times, 0) == 0)
        #expect(try #require(FileIdentity.of(second)) == before)

        #expect(names(try await scan(directory, memory: memory)).isEmpty)
        withExtendedLifetime(disk) {}
    }

    @Test func forgetsWhatWasUsedLeastRecentlyPastItsLimit() throws {
        let directory = try TemporaryDirectory()
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"), limit: 2)
        var identities: [FileIdentity] = []
        for (index, day) in [30.0, 10, 20].enumerated() {
            let url = try directory.file("file\(index).bin", contents: randomData(count: 100))
            let identity = try #require(FileIdentity.of(url))
            identities.append(identity)
            let known = memory.load(now: Date(timeIntervalSinceReferenceDate: day * 86_400))
            known.keep(sample: digest(UInt8(index)), of: identity)
            memory.save(known)
        }

        let known = memory.load()
        #expect(known.sample(of: identities[0]) == digest(0))
        #expect(known.sample(of: identities[1]) == nil)
        #expect(known.sample(of: identities[2]) == digest(2))
    }

    /// The app and `peel` can scan at once, so each adds what it learned to the file instead of writing over it.
    @Test func keepsWhatTwoScansLearnedAtOnce() throws {
        let directory = try TemporaryDirectory()
        let memory = DigestMemory(url: directory.url.appending(path: "digests.bin"))
        let one = try #require(FileIdentity.of(try directory.file("one.bin", contents: randomData(count: 100))))
        let other = try #require(FileIdentity.of(try directory.file("other.bin", contents: randomData(count: 100))))

        let first = memory.load()
        let second = memory.load()
        first.keep(sample: digest(1), of: one)
        second.keep(sample: digest(2), of: other)
        memory.save(first)
        memory.save(second)

        let known = memory.load()
        #expect(known.sample(of: one) == digest(1))
        #expect(known.sample(of: other) == digest(2))
    }

    /// The memory only saves time, so a file that makes no sense is started again rather than trusted. Here the
    /// damage would make two different files read as the same one.
    @Test func startsAgainFromAFileThatMakesNoSense() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "digests.bin")
        let memory = DigestMemory(url: url)
        let (first, second) = try twoDifferentFiles(in: directory)
        try remember(digest(7), for: [first], in: memory)
        try remember(digest(8), for: [second], in: memory)
        var damaged = try Data(contentsOf: url)
        while let range = damaged.range(of: Data(digest(8).bytes)) {
            damaged.replaceSubrange(range, with: digest(7).bytes)
        }
        try damaged.write(to: url)

        #expect(names(try await scan(directory, memory: memory)).isEmpty)
        let identity = try #require(FileIdentity.of(first))
        #expect(memory.load().sample(of: identity) == FileDigest.sample(of: first, identity: identity))
    }
}
