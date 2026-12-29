import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct PutBackThroughTheHelperTests {
    @Test func noRequestGoesAfterOneTheHelperLeftUnanswered() async throws {
        let directory = try TemporaryDirectory()
        let trash = try directory.directory("home/.Trash")
        let locked = try directory.directory("home/Library/org.example.locked")
        let first = try directory.file("home/Library/org.example.locked/first", contents: Data("first".utf8))
        let middle = try directory.file("home/Library/org.example.open/middle", contents: Data("middle".utf8))
        let last = try directory.file("home/Library/org.example.locked/last", contents: Data("last".utf8))
        let sent = Mutex<[[URL]]>([])
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            putBackThroughHelper: (isEnabled: { true }, needsNoApproval: { true }, restore: { items in
                sent.withLock { $0.append(items.map(\.originalURL)) }
                let left = items.map { _ in PrivilegedHelper.saidNothing }
                return PrivilegedHelper.PutBack(left: left, request: .unanswered)
            })
        ) { url in
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        let trashed = await service.trash([first, middle, last]).trashed
        let moved = [first, middle, last].compactMap { place in trashed.first { $0.originalURL == place } }
        let path = locked.path(percentEncoded: false)
        #expect(chmod(path, 0o555) == 0)
        defer { chmod(path, 0o755) }

        let result = await service.restore(moved, canUseHelper: true)

        #expect(sent.withLock { $0 } == [[first]])
        #expect(result.failures == [
            .failed(PrivilegedHelper.saidNothing), nil, .failed(HelperRefusal.ranOutOfTime.rawValue),
        ])
        #expect(middle.isThere)
    }

    @Test func whetherTheHelperRunsIsAskedOnceForAWholePutBack() async throws {
        let directory = try TemporaryDirectory()
        let trash = try directory.directory("home/.Trash")
        let locked = try directory.directory("home/Library/org.example.locked")
        let files = try ["one", "two", "three"].map {
            try directory.file("home/Library/org.example.locked/\($0)", contents: Data($0.utf8))
        }
        let asked = Mutex(0)
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            putBackThroughHelper: (isEnabled: {
                asked.withLock { $0 += 1 }
                return false
            }, needsNoApproval: { true }, restore: { items in
                PrivilegedHelper.PutBack(left: items.map { _ in nil }, request: .answered)
            })
        ) { url in
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        let trashed = await service.trash(files).trashed
        let path = locked.path(percentEncoded: false)
        try #require(chmod(path, 0o555) == 0)
        defer { chmod(path, 0o755) }
        try #require(!FileManager.default.createFile(atPath: path + "/probe", contents: nil))
        let before = asked.withLock { $0 }

        let result = await service.restore(trashed, canUseHelper: true)

        #expect(asked.withLock { $0 } - before == 1)
        #expect(result.failures == [.needsHelper, .needsHelper, .needsHelper])
    }

    @Test func anItemThatGoesBackAloneSendsNothingAfterTheHelperLeftARequestUnanswered() async throws {
        let places = try PutBackPlaces()
        defer { places.allowAgain() }
        let first = try places.file(locked: "first")
        let alone = try places.folder(open: "alone")
        let service = places.service(answering: .unanswered)
        var moved = try await places.trash([first, alone], with: service)
        let replacement = try places.folder(open: "alone", holding: "new")
        moved[1] = moved[1].replaced(by: replacement)
        try places.refuseMovingBack(moved[1])

        let result = await service.restore(moved, canUseHelper: true)

        #expect(places.sent.withLock { $0 } == [[first]])
        #expect(result.failures == [
            .failed(PrivilegedHelper.saidNothing), .failed(HelperRefusal.ranOutOfTime.rawValue),
        ])
        #expect(result.movedAside == [nil, nil])
        #expect(try String(contentsOf: replacement.appending(path: "inside"), encoding: .utf8) == "new")
    }

    @Test func noRequestGoesAfterOneAnItemGoingBackAloneLeftUnanswered() async throws {
        let places = try PutBackPlaces()
        defer { places.allowAgain() }
        let alone = try places.folder(open: "alone")
        let last = try places.file(locked: "last")
        let service = places.service(answering: .unanswered)
        var moved = try await places.trash([alone, last], with: service)
        moved[0] = moved[0].replaced(by: try places.folder(open: "alone", holding: "new"))
        try places.refuseMovingBack(moved[0])

        let result = await service.restore(moved, canUseHelper: true)

        #expect(places.sent.withLock { $0 } == [[alone]])
        #expect(result.failures == [
            .failed(PrivilegedHelper.saidNothing), .failed(HelperRefusal.ranOutOfTime.rawValue),
        ])
    }

    @Test func noRequestGoesAfterTheHelperDidNotAnswerWhetherItRuns() async throws {
        let places = try PutBackPlaces()
        defer { places.allowAgain() }
        let first = try places.file(locked: "first")
        let alone = try places.folder(open: "alone")
        let last = try places.file(locked: "last")
        let service = places.service(answering: .notSent)
        var moved = try await places.trash([first, alone, last], with: service)
        moved[1] = moved[1].replaced(by: try places.folder(open: "alone", holding: "new"))
        try places.refuseMovingBack(moved[1])

        let result = await service.restore(moved, canUseHelper: true)

        #expect(places.sent.withLock { $0 } == [[first]])
        #expect(result.failures == [RestoreFailure?](repeating: .failed(PrivilegedHelper.unavailable), count: 3))
    }

    @Test func whatThePermissionsKeepFromThePersonIsTheHelpersToPutBack() async throws {
        let places = try PutBackPlaces()
        defer { places.allowAgain() }
        let first = try places.file(locked: "first"), app = try places.folder(open: "app")
        let own = try places.folder(open: "own")
        let service = places.service(answering: .answered)
        let moved = try await places.trash([first, app, own], with: service)
        try places.refuseMovingBack(moved[1])

        let result = await service.restore(moved, canUseHelper: true)

        #expect(places.sent.withLock { $0 } == [[first, app]])
        #expect(result.failures.last == .some(nil) && own.isThere)
        #expect(service.refusal(ofPuttingBack: moved[1], canUseHelper: false) == .needsHelper)
    }

    /// Without Full Disk Access, macOS answers `EPERM` when a program takes out of the Trash what another one moved
    /// there. No test can bring that about, so each item here is marked append only, which `EPERM` answers too.
    @Test(arguments: [(true, true), (false, true), (true, false)])
    func whatTheHelperMovedGoesBackThroughItWithoutFullDiskAccess(knowsIt: Bool, needsNoApproval: Bool) async throws {
        let directory = try TemporaryDirectory()
        let trash = try directory.directory("home/.Trash"), place = try directory.directory("home/Applications")
        let sent = Mutex<[String]>([])
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            putBackThroughHelper: (isEnabled: { true }, needsNoApproval: { needsNoApproval }, restore: { items in
                sent.withLock { $0 += items.map(\.originalURL.lastPathComponent) }
                let left = items.map { item -> String? in
                    chflags(item.trashedURL.path(percentEncoded: false), 0)
                    let moves = knowsIt
                        && (try? FileManager.default.moveItem(at: item.trashedURL, to: item.originalURL)) != nil
                    return moves ? nil : HelperRefusal.notInRecord.rawValue
                }
                return PrivilegedHelper.PutBack(left: left, request: .answered)
            })
        ) { $0 }
        func putBack(_ access: AccessState) async throws -> RestoreFailure? {
            let app = try directory.directory("home/.Trash/Example.app")
            #expect(chflags(app.path(percentEncoded: false), UInt32(UF_APPEND)) == 0)
            defer { chflags(app.path(percentEncoded: false), 0) }
            let item = TrashedItem(
                originalURL: place.appending(path: "Example.app"), trashedURL: app, date: .now,
                identity: .init(ofItemAt: app)
            )
            return await FullDiskAccess.$listing.withValue(FullDiskAccess.keeping([trash], closedWith: access)) {
                await service.restore(item, canUseHelper: true)
            }
        }

        if knowsIt && needsNoApproval {
            #expect(try await putBack(.missing) == nil)
            #expect(place.appending(path: "Example.app").isThere)
        } else {
            #expect(try await putBack(.missing) == .needsFullDiskAccess)
            #expect(try await putBack(.granted) == .notPermitted)
        }
        #expect(sent.withLock { $0.isEmpty } == !needsNoApproval)
    }

    @Test func onlyAnAgentStartsAgainOnceTheHelperStoppedAnsweringThePutBack() async throws {
        let directory = try TemporaryDirectory()
        let daemon = try directory.file("root/Library/LaunchDaemons/org.example.daemon.plist", contents: job("daemon"))
        let agent = try directory.file("root/Library/LaunchAgents/org.example.agent.plist", contents: job("agent"))
        let started = Mutex<[String]>([])
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            startJob: { job, _ in started.withLock { $0.append(job.label) }; return .done },
            moveToTrash: { $0 }
        )

        for stopped in [HelperRefusal.ranOutOfTime.rawValue, PrivilegedHelper.unavailable] {
            var helper = TrashService.HelperOfThePutBack(isEnabled: true, stopped: stopped)
            let answers = await LoginItemsStatus.$standIn.withValue({ _ in .allowed }) {
                var answers: [TrashService.PutBackAnswer] = []
                for (plist, label) in [(daemon, "org.example.daemon"), (agent, "org.example.agent")] {
                    let back = TrashedItem(originalURL: plist, trashedURL: plist, date: .now, stoppedJob: label)
                    answers.append(
                        await service.putBackFinished(back, movedAside: nil, canUseHelper: true, helper: &helper)
                    )
                }
                return answers
            }

            #expect(answers.map(\.jobNotStarted) == [
                JobNotStarted(label: "org.example.daemon", reason: .answered(PrivilegedHelper.unavailable)), nil,
            ])
        }
        #expect(started.withLock { $0 } == ["org.example.agent", "org.example.agent"])
    }

    @Test func aDaemonTheHelperDoesNotStartStopsWhatIsLeftOfThePutBack() async throws {
        let directory = try TemporaryDirectory()
        let daemon = try directory.file("root/Library/LaunchDaemons/org.example.daemon.plist", contents: job("daemon"))
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            startJob: { _, _ in .unanswered },
            moveToTrash: { $0 }
        )
        var helper = TrashService.HelperOfThePutBack(isEnabled: true)
        let back = TrashedItem(originalURL: daemon, trashedURL: daemon, date: .now, stoppedJob: "org.example.daemon")

        let answer = await LoginItemsStatus.$standIn.withValue({ _ in .allowed }) {
            await service.putBackFinished(back, movedAside: nil, canUseHelper: true, helper: &helper)
        }

        #expect(answer.jobNotStarted?.reason == .answered(PrivilegedHelper.unavailable))
        #expect(helper.stopped == PrivilegedHelper.unavailable)
    }

    @Test func aDaemonIsNotStartedWhileMacOSDoesNotSayTheHelperRuns() async throws {
        let directory = try TemporaryDirectory()
        let plist = try directory.file("root/Library/LaunchDaemons/org.example.daemon.plist", contents: job("daemon"))
        let daemon = LaunchdCleanup.Job(label: "org.example.daemon", isDaemon: true, plist: plist)

        #expect(await LaunchdCleanup.start(daemon, canUseHelper: true, isEnabled: { false }) == .unanswered)
    }

    private func job(_ name: String) throws -> Data {
        try PropertyListSerialization.data(
            fromPropertyList: ["Label": "org.example.\(name)", "Program": "/usr/bin/true"], format: .xml, options: 0
        )
    }
}

/// A home with a folder only the helper can put back into and one the person can, and a helper that never puts
/// anything back.
private final class PutBackPlaces: Sendable {
    let directory: TemporaryDirectory
    let sent = Mutex<[[URL]]>([])
    private let trashFolder: URL
    private let locked: URL
    private let refused = Mutex<[URL]>([])

    init() throws {
        directory = try TemporaryDirectory()
        trashFolder = try directory.directory("home/.Trash")
        locked = try directory.directory("home/Library/org.example.locked")
        try directory.directory("home/Library/org.example.open")
    }

    func file(locked name: String) throws -> URL {
        try directory.file("home/Library/org.example.locked/\(name)", contents: Data(name.utf8))
    }

    func folder(open name: String, holding text: String? = nil) throws -> URL {
        try directory.file("home/Library/org.example.open/\(name)/inside", contents: Data((text ?? name).utf8))
            .deletingLastPathComponent()
    }

    func service(answering request: PrivilegedHelper.Request) -> TrashService {
        let trashFolder = trashFolder
        return TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            putBackThroughHelper: (isEnabled: { true }, needsNoApproval: { true }, restore: { [self] items in
                sent.withLock { $0.append(items.map(\.originalURL)) }
                let left = request == .notSent ? PrivilegedHelper.unavailable : PrivilegedHelper.saidNothing
                return PrivilegedHelper.PutBack(left: items.map { _ in left }, request: request)
            })
        ) { url in
            let destination = trashFolder.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
    }

    /// Moves `urls` to the Trash, then takes the folder only the helper can put back into away from the person.
    func trash(_ urls: [URL], with service: TrashService) async throws -> [TrashedItem] {
        let trashed = await service.trash(urls).trashed
        let moved = urls.compactMap { place in trashed.first { $0.originalURL == place } }
        try #require(moved.count == urls.count)
        try #require(chmod(locked.path(percentEncoded: false), 0o555) == 0)
        return moved
    }

    /// Makes the folder `item` is in the Trash one the person may not write to, which `rename` refuses to move into
    /// another folder, so its way back is through the helper although its place is the person's.
    func refuseMovingBack(_ item: TrashedItem) throws {
        try #require(chmod(item.trashedURL.path(percentEncoded: false), 0o555) == 0)
        refused.withLock { $0.append(item.trashedURL) }
    }

    /// Gives the person their folders back, so the temporary folder can go.
    func allowAgain() {
        chmod(locked.path(percentEncoded: false), 0o755)
        for url in refused.withLock({ $0 }) { chmod(url.path(percentEncoded: false), 0o755) }
    }
}

extension TrashedItem {
    fileprivate func replaced(by replacement: URL) -> TrashedItem {
        TrashedItem(
            originalURL: originalURL, trashedURL: trashedURL, date: date, identity: identity,
            replacedBy: .init(ofItemAt: replacement)
        )
    }
}
