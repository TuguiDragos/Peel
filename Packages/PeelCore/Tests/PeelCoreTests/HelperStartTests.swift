import Darwin
import Foundation
@testable import PeelPrivileged
import Testing

/// Every helper up to Peel 1.4.1 keeps its ledger in the folder named `Helper` here, by the rule `HelperLedger.init`
/// still has, and moves nothing and puts nothing back without it.
struct HelperStartTests {
    private let build = "261230"
    private let laterBuild = "270115"

    private func path(_ relative: String, in root: URL) -> String {
        root.path(percentEncoded: false) + relative
    }

    private func start(_ build: String, in root: URL, isADebugBuild: Bool = false) {
        let home = path("home", in: root)
        HelperStart.run(
            build: build, folder: path("db/Helper.Ledger", in: root), earlierFolder: path("db/Helper", in: root),
            isADebugBuild: isADebugBuild, homeDirectory: { $0 == getuid() ? home : nil }
        )
    }

    private func served(_ build: String, in root: URL, isADebugBuild: Bool = false) -> Bool {
        NewestHelper(at: path("db/Helper", in: root), isADebugBuild: isADebugBuild).allows(build)
    }

    private func ledger(_ folder: String, in root: URL) -> HelperLedger? {
        HelperLedger(at: root.appending(path: "db/\(folder)/moved.plist"))
    }

    private func noted(in root: URL) -> String? {
        try? String(contentsOfFile: path("db/Helper", in: root), encoding: .utf8)
    }

    private func contents(_ folder: String, in root: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: path(folder, in: root)))?.sorted() ?? []
    }

    private func home() throws -> TemporaryDirectory {
        let directory = try TemporaryDirectory()
        try directory.directory("home/.Trash")
        try directory.directory("root/Library/Caches")
        try directory.directory("db")
        return directory
    }

    private func policy(in root: URL) -> PrivilegedPathPolicy {
        PrivilegedPathPolicy(
            homeDirectory: path("home", in: root),
            systemLocations: [path("root/Library/Caches", in: root)],
            applicationLocations: [],
            restoreLocations: [path("root/Library/Caches", in: root)]
        )
    }

    private func move(_ name: String, with ledger: HelperLedger, in root: URL) throws -> String {
        let policy = policy(in: root)
        let original = path("root/Library/Caches/\(name)", in: root)
        if !FileManager.default.fileExists(atPath: original) { try Data(count: 16).write(to: URL(filePath: original)) }
        let trash = try #require(policy.openTrash(ownedBy: getuid()))
        let result = try #require(TrashMover.moveRecorded(
            [(original, try policy.open(original).get())], into: trash, ledger: ledger, movedBy: getuid()
        ))
        return try #require(result.moved[original])
    }

    private func putBack(_ trashed: String, to name: String, in root: URL) -> String? {
        let ledger = ledger("Helper.Ledger", in: root)
        return HelperPutBack.run(
            trashed, to: path("root/Library/Caches/\(name)", in: root), for: getuid(),
            policy: policy(in: root), ledger: { ledger }
        )
    }

    @Test func aHelperOfAnEarlierPeelFindsNoLedgerOnceThisOneHasStarted() throws {
        for ranBefore in [true, false] {
            let directory = try home()
            if ranBefore { _ = try #require(ledger("Helper", in: directory.url)) }

            start(build, in: directory.url)

            #expect(ledger("Helper", in: directory.url) == nil, "a helper of an earlier Peel could still move files")
            #expect(ledger("Helper.Ledger", in: directory.url) != nil)
        }
    }

    @Test func putsBackWhatAHelperOfAnEarlierPeelMoved() throws {
        let directory = try home()
        let earlier = try #require(ledger("Helper", in: directory.url))
        let trashed = try move("org.example.tide", with: earlier, in: directory.url)

        start(build, in: directory.url)

        #expect(putBack(trashed, to: "org.example.tide", in: directory.url) == nil)
        #expect(contents("root/Library/Caches", in: directory.url) == ["org.example.tide"])
        #expect(contents("db/Helper.Ledger", in: directory.url) == ["Staging", "moved.plist"])
    }

    @Test func whatAMoveCutShortLeftWithAnEarlierHelperGoesToItsTrash() throws {
        let directory = try home()
        _ = try #require(ledger("Helper", in: directory.url))
        try directory.directory("db/Helper/Staging")
        try directory.setPermissions(0o700, of: "db/Helper/Staging")
        try directory.file("db/Helper/Staging/\(getuid()).\(UUID().uuidString).notes.txt")

        start(build, in: directory.url)

        #expect(contents("home/.Trash", in: directory.url) == ["notes.txt"])
    }

    @Test func takesInWhatAnOlderPeelMovedAfterSomeoneWentBackToIt() throws {
        let directory = try home()
        start(build, in: directory.url)
        let own = try #require(ledger("Helper.Ledger", in: directory.url))
        let before = try move("org.example.before", with: own, in: directory.url)
        try FileManager.default.removeItem(atPath: path("db/Helper", in: directory.url))
        let older = try #require(ledger("Helper", in: directory.url))
        let meanwhile = try move("org.example.meanwhile", with: older, in: directory.url)
        try directory.file("db/Helper/Staging/\(getuid()).\(UUID().uuidString).notes.txt")
        try directory.file("db/Helper/moved-damaged-2026-12-27-150000.plist")

        start(build, in: directory.url)

        #expect(ledger("Helper", in: directory.url) == nil)
        #expect(putBack(before, to: "org.example.before", in: directory.url) == nil)
        #expect(putBack(meanwhile, to: "org.example.meanwhile", in: directory.url) == nil)
        #expect(contents("home/.Trash", in: directory.url) == ["notes.txt"])
        let kept = try #require(contents("db/Helper.Ledger", in: directory.url).first { $0.hasPrefix("Earlier-") })
        let inside = contents("db/Helper.Ledger/\(kept)", in: directory.url)
        #expect(inside.contains("moved-damaged-2026-12-27-150000.plist"))

        // For Remove Peel, everything of the ledger becomes the person's, so emptying the Trash asks no password.
        let home = path("home", in: directory.url)
        let trash = try #require(policy(in: directory.url).openTrash(ownedBy: getuid()))
        var given: Set<String?> = []
        _ = try HelperLedger.moveFolder(
            path("db/Helper.Ledger", in: directory.url), into: trash, givingTo: getuid(), homeDirectory: { _ in home }
        ) { _, entry, _ in given.insert(entry).inserted }.get()
        #expect(given.isSuperset(of: [nil, "moved.plist", kept, "\(kept)/moved.plist"]))
    }

    @Test func ofTwoRecordsOfOneItemTheLaterCounts() throws {
        let directory = try home()
        start(build, in: directory.url)
        let own = try #require(ledger("Helper.Ledger", in: directory.url))
        let trashed = try move("org.example.first", with: own, in: directory.url)
        let takenOut = path("root/Library/Caches/org.example.second", in: directory.url)
        try FileManager.default.moveItem(atPath: trashed, toPath: takenOut)
        try FileManager.default.removeItem(atPath: path("db/Helper", in: directory.url))
        let older = try #require(ledger("Helper", in: directory.url))
        let trashedAgain = try move("org.example.second", with: older, in: directory.url)

        start(build, in: directory.url)

        #expect(putBack(trashedAgain, to: "org.example.second", in: directory.url) == nil)
    }

    @Test func aHelperOlderThanTheNewestThatRanServesNothingAndTouchesNothing() throws {
        let directory = try home()
        start(laterBuild, in: directory.url)
        try directory.directory("db/Helper.Ledger/Staging")
        try directory.setPermissions(0o700, of: "db/Helper.Ledger/Staging")
        let staged = "\(getuid()).\(UUID().uuidString).notes.txt"
        try directory.file("db/Helper.Ledger/Staging/\(staged)")

        start(build, in: directory.url)

        #expect(!served(build, in: directory.url), "an older helper is served after a newer one ran")
        #expect(noted(in: directory.url) == laterBuild + "\n")
        #expect(contents("db/Helper.Ledger/Staging", in: directory.url) == [staged])
        #expect(served(laterBuild, in: directory.url) && served("270116", in: directory.url))
        #expect(!served("99999", in: directory.url), "builds were compared as words, not as numbers")
    }

    @Test func servesAgainOnceTheFileIsGone() throws {
        let directory = try home()
        start(laterBuild, in: directory.url)
        try FileManager.default.removeItem(atPath: path("db/Helper", in: directory.url))

        #expect(served(build, in: directory.url))
        start(build, in: directory.url)

        #expect(noted(in: directory.url) == build + "\n")
    }

    @Test(arguments: ["", "\n", "damaged", "270115 or later", "270115.", "٢٧٠١١٥"])
    func aFileThatHoldsNoBuildCountsAsNoneAndIsWrittenAgain(_ text: String) throws {
        let directory = try home()
        try directory.file("db/Helper", contents: Data(text.utf8))

        #expect(served(build, in: directory.url))
        start(build, in: directory.url)

        #expect(noted(in: directory.url) == build + "\n")
        #expect(contents("db", in: directory.url) == ["Helper", "Helper.Ledger"])
    }

    @Test func everyAccountCanReadTheFileAndOnlyTheHelperChangesIt() throws {
        let directory = try home()
        start(build, in: directory.url)

        let attributes = try FileManager.default.attributesOfItem(atPath: path("db/Helper", in: directory.url))
        #expect(attributes[.type] as? FileAttributeType == .typeRegular)
        #expect(attributes[.posixPermissions] as? Int == 0o644)
    }

    @Test(arguments: ["Helper", "Helper.Ledger"])
    func sendsALedgerTakenOutOfTheTrashBackThereAndBelievesNothingInIt(_ name: String) throws {
        let directory = try home()
        let theirs = try #require(ledger(name, in: directory.url))
        let trashed = try move("org.example.tide", with: theirs, in: directory.url)
        try directory.setPermissions(0o755, of: "db/\(name)")

        start(build, in: directory.url)

        #expect(contents("home/.Trash", in: directory.url) == [name, "org.example.tide"])
        #expect(contents("home/.Trash/\(name)", in: directory.url).contains("moved.plist"))
        #expect(putBack(trashed, to: "org.example.tide", in: directory.url) == HelperRefusal.notInRecord.rawValue)
        #expect(noted(in: directory.url) == build + "\n")
    }

    @Test func aDebugBuildTakesTheLedgerButLeavesNoFileAndIsNotHeldByOne() throws {
        let directory = try home()
        let earlier = try #require(ledger("Helper", in: directory.url))
        let trashed = try move("org.example.tide", with: earlier, in: directory.url)

        start(build, in: directory.url, isADebugBuild: true)

        #expect(putBack(trashed, to: "org.example.tide", in: directory.url) == nil)
        #expect(contents("db", in: directory.url) == ["Helper.Ledger"], "a Debug build held an older one back")

        start(laterBuild, in: directory.url)
        #expect(served(build, in: directory.url, isADebugBuild: true))
        start(build, in: directory.url, isADebugBuild: true)
        #expect(noted(in: directory.url) == laterBuild + "\n")
    }
}
