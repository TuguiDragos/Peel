import CoreServices
import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct FolderWatchTests {
    /// Each wait returns at the first change, so only a broken watch, or an FSEvents service far behind, waits this
    /// long. The watch answers at utility quality, which gets no thread while every thread of Swift's pool is busy at a
    /// higher one, as for most of a whole test run on a Mac with few processors.
    private static let patience = Duration.seconds(600)

    /// The stream keeps the last change, so one that lands before anyone reads is not lost.
    @Test func saysWhenSomethingAppearsInAFolder() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("watched")
        let folder = directory.url.appending(path: "watched", directoryHint: .isDirectory)
        let witness = try Witness(quality: .utility)
        let changes = await AppCatalog.changes(in: [folder])

        try FileManager.default.createDirectory(at: folder.appending(path: "New.app"), withIntermediateDirectories: false)
        try witness.change()

        expectHeard(await firstChange(of: changes, within: Self.patience), besides: witness, "no change arrived")
    }

    @Test func saysWhenSomethingLeavesAFolder() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("watched/Old.app")
        let folder = directory.url.appending(path: "watched", directoryHint: .isDirectory)
        let witness = try Witness(quality: .utility)
        let changes = await AppCatalog.changes(in: [folder])

        try FileManager.default.removeItem(at: folder.appending(path: "Old.app"))
        try witness.change()

        expectHeard(await firstChange(of: changes, within: Self.patience), besides: witness, "no change arrived")
    }

    @Test func hearsWhatChangesWhereALinkLeads() async throws {
        let directory = try TemporaryDirectory()
        let target = try directory.directory("elsewhere")
        try FileManager.default.createSymbolicLink(
            atPath: directory.url.appending(path: "Applications").path(percentEncoded: false),
            withDestinationPath: "elsewhere"
        )
        let link = directory.url.appending(path: "Applications", directoryHint: .isDirectory)
        let witness = try Witness(quality: .utility)
        let changes = await AppCatalog.changes(in: [link])

        try FileManager.default.createDirectory(at: target.appending(path: "New.app"), withIntermediateDirectories: false)
        try witness.change()

        expectHeard(await firstChange(of: changes, within: Self.patience), besides: witness, "no change arrived")
    }

    /// The control: without this, a watcher that reported constantly would pass the tests above.
    @Test func staysSilentWhileNothingHappens() async throws {
        let directory = try TemporaryDirectory()
        let witness = try Witness(quality: .utility)
        // The fixture's own change is heard first, so the watch under test cannot take it for its first.
        let setup = await FolderWatch.changes(in: [directory.url])
        try directory.directory("watched/Untouched.app")
        try witness.change()
        let heard = await firstChange(of: setup, within: Self.patience)
        expectHeard(heard, besides: witness, "the fixture's own change was never heard")
        guard heard else { return }
        let folder = directory.url.appending(path: "watched", directoryHint: .isDirectory)
        let changes = await AppCatalog.changes(in: [folder])

        #expect(await firstChange(of: changes, within: .seconds(2)) == false, "a change was reported out of nothing")
    }

    /// `cp` writes an app one file at a time, and its program can come after the Info.plist.
    @Test(.timeLimit(.minutes(20))) func hearsTheProgramOfAnAppReadBeforeItCame() async throws {
        let directory = try TemporaryDirectory()
        let info = ["CFBundleIdentifier": "org.example.tool", "CFBundleExecutable": "Tool"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: directory.file("watched/Tool.app/Contents/Info.plist"))
        let program = try directory.directory("watched/Tool.app/Contents/MacOS").appending(path: "Tool")
        let folder = directory.url.appending(path: "watched", directoryHint: .isDirectory)
        let changes = await AppCatalog.changes(in: [folder])
        #expect(await AppCatalog.installedApps(in: [folder]).map(\.architectures) == [[]])

        try FileManager.default.copyItem(at: URL(filePath: "/bin/cat"), to: program)

        for await _ in changes {
            let read = await AppCatalog.installedApps(in: [folder])
            if read.first?.architectures.contains(.arm64) == true { break }
        }
    }

    /// XAMPP and MAMP keep the logs and databases of their servers in `/Applications`, beside their apps.
    @Test func staysSilentWhileAProgramWritesWhereNoReadingLooks() async throws {
        let directory = try TemporaryDirectory()
        let written = [
            try directory.file("watched/Server/logs/access.log"),
            try directory.file("watched/Server/data/db/tables/words.db"),
        ]
        let witness = try Witness(quality: .utility)
        let setup = await FolderWatch.changes(in: [directory.url])
        try directory.directory("watched/Server/htdocs")
        try witness.change()
        let heard = await firstChange(of: setup, within: Self.patience)
        expectHeard(heard, besides: witness, "the fixture's own change was never heard")
        guard heard else { return }
        let folder = directory.url.appending(path: "watched", directoryHint: .isDirectory)
        let everything = await FolderWatch.changes(in: [folder])
        let changes = await AppCatalog.changes(in: [folder])

        for file in written {
            let handle = try FileHandle(forWritingTo: file)
            try handle.write(contentsOf: Data("a line\n".utf8))
            try handle.close()
        }
        try witness.change()
        expectHeard(await firstChange(of: everything, within: Self.patience), besides: witness, "nothing was written")
        #expect(await firstChange(of: changes, within: .seconds(2)) == false, "a log was taken for a change of the apps")
    }

    private enum Item { case folder, file, link }

    private func change(_ path: String, _ item: Item, _ what: Int) -> FolderWatch.Change {
        let kind = switch item {
        case .folder: kFSEventStreamEventFlagItemIsDir
        case .file: kFSEventStreamEventFlagItemIsFile
        case .link: kFSEventStreamEventFlagItemIsSymlink
        }
        return FolderWatch.Change(
            folder: "/Applications", names: path.split(separator: "/").map(String.init),
            flags: FSEventStreamEventFlags(kind | what)
        )
    }

    private func isSeen(_ path: String, _ item: Item, _ what: Int) -> Bool {
        AppCatalog.isSeen(change(path, item, what))
    }

    @Test func countsWhatAReadingOfTheAppsSees() {
        let created = kFSEventStreamEventFlagItemCreated, modified = kFSEventStreamEventFlagItemModified

        #expect(isSeen("New.app", .folder, created))
        #expect(isSeen("Suite/Tools/New.APP", .folder, kFSEventStreamEventFlagItemRenamed))
        #expect(isSeen("Opened.app", .folder, kFSEventStreamEventFlagItemXattrMod))
        #expect(isSeen("Link.app", .link, created))
        #expect(isSeen("Suite/Tools", .folder, kFSEventStreamEventFlagItemRemoved))
        #expect(isSeen("Tool.app/Contents", .folder, kFSEventStreamEventFlagItemRenamed))
        #expect(isSeen("Tool.app/Contents/Info.plist", .file, modified))
        #expect(isSeen("Tool.app/Contents/Resources/uninstall.sh", .file, modified))
        #expect(isSeen("Game.app/WrappedBundle", .link, created))
        #expect(isSeen("Game.app/Wrapper/Game.app/Info.plist", .file, modified))
        #expect(isSeen("", .folder, kFSEventStreamEventFlagItemInodeMetaMod))
        #expect(isSeen("Suite/Tools/Deep/Deeper", .folder, kFSEventStreamEventFlagMustScanSubDirs))
        #expect(isSeen("Suite/Tools/Deep/Disk", .folder, kFSEventStreamEventFlagMount))
    }

    @Test func passesOverWhatNoReadingOfTheAppsSees() {
        let created = kFSEventStreamEventFlagItemCreated

        #expect(!isSeen("Server/logs/access.log", .file, created))
        #expect(!isSeen("Suite/Tools/Deep/New.app", .folder, created))
        #expect(!isSeen("Server/data/db/tables", .folder, created))
        #expect(!isSeen(".Trashes/501/Old.app", .folder, created))
    }

    @Test func tellsWhichAppsAreToBeReadAgain() {
        func whatChanged(_ path: String, _ item: Item, _ what: Int) -> String? {
            AppCatalog.whatChanged(in: change(path, item, what))
        }
        let created = kFSEventStreamEventFlagItemCreated, modified = kFSEventStreamEventFlagItemModified
        let renamed = kFSEventStreamEventFlagItemRenamed, lost = kFSEventStreamEventFlagMustScanSubDirs

        #expect(whatChanged("Tool.app/Contents/Resources/uninstall.sh", .file, modified) == "/Applications/Tool.app")
        #expect(whatChanged("Suite/Tool.app/Contents/MacOS/Tool", .file, created) == "/Applications/Suite/Tool.app")
        #expect(whatChanged("Suite/Tool.app", .folder, renamed) == "/Applications/Suite/Tool.app")
        #expect(whatChanged("Suite", .folder, renamed) == "/Applications/Suite")
        #expect(whatChanged("Suite/Tool.app/Contents/Resources", .folder, lost) == "/Applications/Suite/Tool.app")
        #expect(whatChanged("", .folder, lost) == "/Applications")

        #expect(whatChanged("Tool.app", .folder, kFSEventStreamEventFlagItemXattrMod) == nil, "opened, not changed")
        #expect(whatChanged("Suite", .folder, kFSEventStreamEventFlagItemInodeMetaMod) == nil)
        #expect(whatChanged("notes.txt", .file, created) == nil)
        #expect(whatChanged("Server/logs/2026/access.log", .file, created) == nil, "no app is that deep")
    }

    /// Adobe and Setapp keep their apps a folder or two down (`/Applications/Setapp/Foo.app`), where the
    /// catalog finds them. A watch on the top folder alone would miss an update to one of those.
    @Test func hearsAChangeTwoFoldersDown() async throws {
        let directory = try TemporaryDirectory()
        let vendor = try directory.directory("watched/Vendor")
        let witness = try Witness(quality: .utility)
        let changes = await AppCatalog.changes(in: [directory.url.appending(path: "watched", directoryHint: .isDirectory)])

        try FileManager.default.createDirectory(at: vendor.appending(path: "New.app/Contents"), withIntermediateDirectories: true)
        try witness.change()

        expectHeard(await firstChange(of: changes, within: Self.patience), besides: witness, "no change arrived")
    }

    /// `~/Applications` does not exist on a new Mac, and the first app put into it must still be noticed.
    @Test func hearsOfAFolderThatIsMadeLater() async throws {
        let directory = try TemporaryDirectory()
        let later = directory.url.appending(path: "Applications", directoryHint: .isDirectory)
        let witness = try Witness(quality: .utility)
        let changes = await AppCatalog.changes(in: [later])

        try FileManager.default.createDirectory(at: later.appending(path: "New.app"), withIntermediateDirectories: true)
        try witness.change()

        expectHeard(await firstChange(of: changes, within: Self.patience), besides: witness, "no change arrived")
    }

    /// Apple says an event stream ought always to start, and to fall back to looking again from time to time when
    /// it does not. A watch that could not start still says, every so often, that the folders may have changed.
    @Test func looksAgainFromTimeToTimeWhenTheWatchCannotStart() async throws {
        let directory = try TemporaryDirectory()
        let changes = await FolderWatch.changes(in: [directory.url], starting: { _ in false }, orEvery: 0.1)
        var iterator = changes.makeAsyncIterator()

        #expect(await iterator.next() != nil, "the stream ended instead of looking again")
        #expect(await iterator.next() != nil, "it looked again only once")
    }

    @Test func aFolderWhoseDiskDoesNotAnswerHoldsNeitherTheCallerNorTheOtherFolders() async throws {
        let directory = try TemporaryDirectory()
        let silent = try directory.directory("Silent")
        let answering = try directory.directory("Answering")
        let disk = DispatchSemaphore(value: 0)
        defer { disk.signal() }
        let answered = Mutex(false)

        let changes = await FolderWatch.changes(in: [silent, answering], starting: FSEventStreamStart, orEvery: 600) {
            folder, since, context in
            if folder == silent {
                _ = disk.wait(timeout: .now() + 3_600)
                answered.withLock { $0 = true }
            }
            return FolderWatch.stream(for: folder, since: since, with: context)
        }

        #expect(!answered.withLock { $0 }, "making the watch waited for a disk that does not answer")
        let witness = try Witness(quality: .utility)
        try FileManager.default.createDirectory(at: answering.appending(path: "New.app"), withIntermediateDirectories: false)
        try witness.change()
        let heard = await firstChange(of: changes, within: Self.patience)
        expectHeard(heard, besides: witness, "the folder that answers went unwatched")
    }

    @Test func holdsNoCallerWhileFSEventsDoesNotAnswer() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url
        let asked = DispatchSemaphore(value: 0)
        let never = DispatchSemaphore(value: 0)
        let ended = DispatchSemaphore(value: 0)
        defer { never.signal() }
        let watch = Task { @MainActor in
            let changes = await FolderWatch.changes(
                in: [url], starting: FSEventStreamStart, orEvery: 600,
                asking: { asked.signal(); never.wait(); return FSEventsGetCurrentEventId() }, within: 600
            )
            var iterator = changes.makeAsyncIterator()
            _ = await iterator.next()
            ended.signal()
        }

        #expect(await Self.signals(asked), "FSEvents was never asked")
        let answered = DispatchSemaphore(value: 0)
        Task { @MainActor in answered.signal() }
        #expect(await Self.signals(answered), "the main actor waited for FSEvents")
        watch.cancel()
        #expect(await Self.signals(ended), "the watch went on waiting for FSEvents once its task was canceled")
        withExtendedLifetime(directory) {}
    }

    @Test func aStartingPointFSEventsGivesLateCountsAsAChange() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url
        let late = DispatchSemaphore(value: 0)
        let returned = DispatchSemaphore(value: 0)
        defer { late.signal() }
        let watch = Task {
            let changes = await FolderWatch.changes(
                in: [url], starting: FSEventStreamStart, orEvery: 600,
                asking: { late.wait(); return FSEventsGetCurrentEventId() }, within: 0.1
            )
            returned.signal()
            return changes
        }

        let isReturned = await Self.signals(returned)
        #expect(isReturned, "the caller waited for FSEvents past the budget")
        guard isReturned else { return }
        let changes = await watch.value
        late.signal()
        #expect(await firstChange(of: changes, within: Self.patience), "the watch that started late said nothing")
        withExtendedLifetime(directory) {}
    }

    @Test func looksAgainFromTimeToTimeUntilFSEventsAnswers() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url
        let never = DispatchSemaphore(value: 0)
        let returned = DispatchSemaphore(value: 0)
        defer { never.signal() }
        let watch = Task {
            let changes = await FolderWatch.changes(
                in: [url], starting: FSEventStreamStart, orEvery: 0.1,
                asking: { never.wait(); return FSEventsGetCurrentEventId() }, within: 0.1
            )
            returned.signal()
            return changes
        }

        let isReturned = await Self.signals(returned)
        #expect(isReturned, "the caller waited for FSEvents past the budget")
        guard isReturned else { return }
        let changes = await watch.value
        #expect(await twoChanges(of: changes, within: Self.patience), "it did not look again while FSEvents was silent")
        withExtendedLifetime(directory) {}
    }

    private static let callback = Atomic<Int>(0)
    private static let listenerIsGone = Atomic<Bool>(false)
    private static let mayReturn = DispatchSemaphore(value: 0)

    private final class Listener {
        deinit { FolderWatchTests.listenerIsGone.store(true, ordering: .sequentiallyConsistent) }
    }

    @Test func whatTheCallbackUsesLastsUntilARunningCallbackReturns() async throws {
        Self.callback.store(0, ordering: .sequentiallyConsistent)
        Self.listenerIsGone.store(false, ordering: .sequentiallyConsistent)
        let directory = try TemporaryDirectory()
        var created: FSEventStreamRef?
        do {
            let listener = Listener()
            var context = FolderWatch.context(owning: listener)
            created = withExtendedLifetime(listener) {
                FSEventStreamCreate(
                    nil,
                    { _, _, _, _, _, _ in
                        let first = FolderWatchTests.callback
                            .compareExchange(expected: 0, desired: 1, ordering: .sequentiallyConsistent).exchanged
                        guard first else { return }
                        // It runs until the test has released the stream, however long the test takes to get there.
                        FolderWatchTests.mayReturn.wait()
                        FolderWatchTests.callback.store(2, ordering: .sequentiallyConsistent)
                    },
                    &context,
                    [directory.url.path(percentEncoded: false)] as CFArray,
                    FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                    0.05,
                    FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot)
                )
            }
        }
        let stream = Stream(reference: try #require(created))
        var isReleased = false
        defer { if !isReleased { Self.mayReturn.signal() } }
        let started = await Self.onAThreadOfItsOwn {
            FSEventStreamSetDispatchQueue(stream.reference, DispatchQueue.global(qos: .userInitiated))
            return FSEventStreamStart(stream.reference)
        }
        try #require(started == true, "FSEvents did not start the stream")
        let witness = try Witness(quality: .userInitiated)
        _ = try directory.file("change.txt")
        try witness.change()
        let deadline = ContinuousClock.now + Self.patience
        while Self.callback.load(ordering: .sequentiallyConsistent) == 0, .now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        let running = Self.callback.load(ordering: .sequentiallyConsistent)

        let stopped = await Self.onAThreadOfItsOwn {
            FSEventStreamStop(stream.reference)
            FSEventStreamInvalidate(stream.reference)
            FSEventStreamRelease(stream.reference)
            return true
        }
        try #require(stopped == true, "FSEvents did not stop the stream")
        guard running == 1 else {
            expectHeard(false, besides: witness, "no callback came")
            return
        }

        let goneWhileRunning = Self.listenerIsGone.load(ordering: .sequentiallyConsistent)
        #expect(!goneWhileRunning, "it went while the callback was running")
        Self.mayReturn.signal()
        isReleased = true
        let released = ContinuousClock.now + Self.patience
        while !Self.listenerIsGone.load(ordering: .sequentiallyConsistent), .now < released {
            try await Task.sleep(for: .milliseconds(1))
        }
        let callback = Self.callback.load(ordering: .sequentiallyConsistent)
        let gone = Self.listenerIsGone.load(ordering: .sequentiallyConsistent)
        #expect(callback == 2)
        #expect(gone, "the stream never let it go")
    }

    /// Records a change that was not heard, unless the witness heard nothing either: then FSEvents gave this process
    /// nothing in the time the test waited, which says nothing about the watch.
    private func expectHeard(
        _ heard: Bool, besides witness: Witness, _ comment: Comment, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let witnessHeard = witness.hasHeard
        withKnownIssue("FSEvents gave this process nothing in time") {
            #expect(heard, comment, sourceLocation: sourceLocation)
        } when: {
            !heard && !witnessHeard
        }
    }

    /// An event stream on a folder of its own, with nothing of Peel in it, told of a file written beside a change a
    /// test makes. Registering with the FSEvents service waits for its answer, so that happens on a queue of its own.
    private final class Witness {
        private final class Heard: Sendable {
            let value = Atomic<Bool>(false)
        }

        private let directory: TemporaryDirectory
        private let heard: Heard
        private let stream: Stream
        private let queue = DispatchQueue(label: "FolderWatchTests.Witness")

        init(quality: DispatchQoS.QoSClass) throws {
            let directory = try TemporaryDirectory()
            let heard = Heard()
            var context = FSEventStreamContext(
                version: 0, info: Unmanaged.passUnretained(heard).toOpaque(), retain: nil, release: nil,
                copyDescription: nil
            )
            let made = FSEventStreamCreate(
                nil,
                { _, info, _, _, _, _ in
                    guard let info else { return }
                    Unmanaged<Heard>.fromOpaque(info).takeUnretainedValue().value
                        .store(true, ordering: .sequentiallyConsistent)
                },
                &context,
                [directory.url.path(percentEncoded: false)] as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                0.05,
                FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)
            )
            let stream = Stream(reference: try #require(made))
            FSEventStreamSetDispatchQueue(stream.reference, DispatchQueue.global(qos: quality))
            self.directory = directory
            self.heard = heard
            self.stream = stream
            queue.async { _ = FSEventStreamStart(stream.reference) }
        }

        var hasHeard: Bool { heard.value.load(ordering: .sequentiallyConsistent) }

        func change() throws {
            _ = try directory.file("change.txt")
        }

        deinit {
            let stream = stream, heard = heard
            queue.async {
                FSEventStreamStop(stream.reference)
                FSEventStreamInvalidate(stream.reference)
                FSEventStreamRelease(stream.reference)
                withExtendedLifetime(heard) {}
            }
        }
    }

    private struct Stream: @unchecked Sendable {
        let reference: FSEventStreamRef
    }

    /// What `call` answers, made on a thread of its own, or nil when it answers nothing within `patience`.
    private static func onAThreadOfItsOwn<T: Sendable>(_ call: @escaping @Sendable () -> T) async -> T? {
        await SlowRead.answer(within: Double(patience.components.seconds)) { _ in call() }
    }

    /// Whether `semaphore` is signaled within `patience`, waited for on a thread of its own: what signals it may wait
    /// for a thread of Swift's pool as long as the watch does.
    private static func signals(_ semaphore: DispatchSemaphore) async -> Bool {
        let seconds = Int(patience.components.seconds)
        return await onAThreadOfItsOwn { semaphore.wait(timeout: .now() + .seconds(seconds)) == .success } == true
    }

    private func twoChanges(of changes: AsyncStream<Void>, within limit: Duration) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                var iterator = changes.makeAsyncIterator()
                guard await iterator.next() != nil else { return false }
                return await iterator.next() != nil
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }

    private func firstChange(of changes: AsyncStream<Void>, within limit: Duration) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                var iterator = changes.makeAsyncIterator()
                return await iterator.next() != nil
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }
}
