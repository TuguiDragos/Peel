import Foundation
@testable import PeelCore
@testable import PeelPrivileged
import Security
import Synchronization
import Testing

struct HelperListenerTests {
    private static let anotherProgram = "identifier \"org.example.nobody\""

    private func thisProgram() throws -> String {
        var code: SecCode?
        #expect(SecCodeCopySelf([], &code) == errSecSuccess)
        let signer = CodeSigning.signer(ofRunning: try #require(code))
        return "identifier \"\(try #require(signer?.identifier))\""
    }

    private func helper(
        serving requirement: String, on listener: NSXPCListener,
        lifetime: HelperLifetime = HelperLifetimeTests.Clock().lifetime()
    ) -> HelperListener {
        HelperListener(build: "270101", requirement: requirement, lifetime: lifetime, on: listener)
    }

    private func start(_ helper: HelperListener, in root: URL) {
        let path = root.path(percentEncoded: false)
        helper.start(in: path + "db/Helper.Ledger", earlierFolder: path + "db/Helper") { user in
            user == getuid() ? path + "home" : nil
        }
    }

    private func version(from listener: NSXPCListener) async -> Int? {
        let endpoint = listener.endpoint
        return await PrivilegedHelper.ask(
            connecting: { NSXPCConnection(listenerEndpoint: endpoint) },
            waitingAtMost: PrivilegedHelper.requestWait, fallback: nil
        ) { helper, finish in
            helper.protocolVersion { finish($0) }
        }
    }

    @Test func servesTheProgramItsRequirementNames() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("db")
        let listener = NSXPCListener.anonymous()
        let helper = helper(serving: try thisProgram(), on: listener)
        start(helper, in: directory.url)

        #expect(await version(from: listener) == HelperIdentity.protocolVersion)
        withExtendedLifetime(helper) { listener.invalidate() }
    }

    @Test func turnsAnotherProgramAwayAsItConnects() async {
        let listener = NSXPCListener.anonymous()
        _ = helper(serving: Self.anotherProgram, on: listener)
        let door = OpenDoor(to: HelperService(lifetime: HelperLifetimeTests.Clock().lifetime()))
        listener.delegate = door
        listener.resume()

        #expect(await version(from: listener) == nil)
        withExtendedLifetime(door) { listener.invalidate() }
    }

    @Test func answersNoMessageOfAnotherProgramOnAConnectionItTook() async {
        let helper = helper(serving: Self.anotherProgram, on: .anonymous())
        let listener = NSXPCListener.anonymous()
        listener.delegate = helper
        listener.resume()

        #expect(await version(from: listener) == nil)
        withExtendedLifetime(helper) { listener.invalidate() }
    }

    @Test func servesOnlyItsOwnTeamAndNoBuildOlderThanItsOwn() throws {
        let helper = try #require(HelperListener(team: "6R6J264YA2", build: "270101", on: .anonymous()))
        #expect(helper.requirement == CodeSigning.requirement(
            identifier: "com.tuguidragos.Peel", teamIdentifier: "6R6J264YA2", minimumBuild: "270101"
        ))
        #expect(HelperListener(team: nil, build: "270101", on: .anonymous()) == nil)
        #expect(HelperListener(team: "6R6J264YA2", build: nil, on: .anonymous()) == nil)
    }

    @Test func takesOnlyStringsOnAConnection() throws {
        let listener = NSXPCListener.anonymous()
        let helper = helper(serving: Self.anotherProgram, on: listener)
        let connection = NSXPCConnection(listenerEndpoint: listener.endpoint)
        defer { connection.invalidate() }
        #expect(helper.listener(listener, shouldAcceptNewConnection: connection))

        let move = #selector((any PeelHelperProtocol).moveItemsToTrash(version:sentAt:approval:atPaths:withReply:))
        let classes = try #require(connection.exportedInterface).classes(for: move, argumentIndex: 3, ofReply: false)
        #expect(classes.compactMap { ($0.base as? AnyClass).map(NSStringFromClass) }.sorted() == ["NSArray", "NSString"])
    }

    @Test func sendsWhatACutMoveLeftToItsTrashAsItStarts() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("home/.Trash")
        try directory.file("db/Helper.Ledger/Staging/\(getuid()).\(UUID().uuidString).notes.txt")
        for folder in ["db/Helper.Ledger", "db/Helper.Ledger/Staging"] { try directory.setPermissions(0o700, of: folder) }
        let listener = NSXPCListener.anonymous()

        start(helper(serving: Self.anotherProgram, on: listener), in: directory.url)
        listener.invalidate()

        let trash = directory.url.appending(path: "home/.Trash").path(percentEncoded: false)
        #expect(try FileManager.default.contentsOfDirectory(atPath: trash) == ["notes.txt"])
    }

    @Test func staysForAsLongAsAConnectionIsOpen() async throws {
        let clock = HelperLifetimeTests.Clock()
        let listener = NSXPCListener.anonymous()
        let directory = try TemporaryDirectory()
        try directory.directory("db")
        let helper = helper(serving: Self.anotherProgram, on: listener, lifetime: clock.lifetime())
        start(helper, in: directory.url)
        let connection = NSXPCConnection(listenerEndpoint: listener.endpoint)
        #expect(helper.listener(listener, shouldAcceptNewConnection: connection))

        clock.runChecks()
        #expect(clock.exitCount == 0)

        connection.invalidate()
        try await until("the closed connection was not counted out") { clock.delays.withLock { $0.count } == 2 }
        clock.runChecks()
        #expect(clock.exitCount == 1)
        listener.invalidate()
    }

    /// No test runs the program of the helper, so nothing it decides is kept there.
    @Test func theProgramOfTheHelperOnlyStartsItsListener() throws {
        let folder = StringCatalogTests.repository.appending(path: "PeelHelper")
        let sources = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        #expect(sources.filter { $0.hasSuffix(".swift") } == ["main.swift"])
        let main = try String(contentsOf: folder.appending(path: "main.swift"), encoding: .utf8)
        #expect(main.contains("HelperListener(\n    team: CodeSigning.currentTeam, build: CodeSigning.currentBuild,\n"))
        #expect(main.contains("helper.start()\n"))
    }
}
