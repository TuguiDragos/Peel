import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct RemovalGuardTests {
    @Test func refusesAnAddressThatIsNoFile() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let guardian = RemovalGuard(
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))
        )
        let cache = home.appending(path: "Library/Caches/org.example.app").path(percentEncoded: false)
        let address = try #require(URL(string: "https://example.com\(cache)"))

        #expect(guardian.refusal(of: address) == .protectedLocation)
        #expect(guardian.refusal(of: URL(filePath: cache)) == nil)
    }

    @Test func refusesAnAppTheExclusionsNameByItsIdentifierWhateverItsName() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("Applications/Kept.app")
        try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": "org.example.kept", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appending(path: "Contents/Info.plist"))
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"), rootDirectory: directory.url.appending(path: "root")
        )

        let kept = RemovalGuard(environment: environment, exclusions: Exclusions(bundleIdentifiers: ["org.example.kept"]))
        let other = RemovalGuard(environment: environment, exclusions: Exclusions(bundleIdentifiers: ["org.example.other"]))

        #expect(kept.refusal(of: app) == .excluded)
        #expect(other.refusal(of: app) == nil)
    }

    @Test func refusesAFolderHoldingTheFolderOfAnExcludedApp() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        _ = try directory.file("home/Library/Application Support/Vendor/org.example.kept/settings.plist")
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))
        let vendor = home.appending(path: "Library/Application Support/Vendor", directoryHint: .isDirectory)

        let kept = RemovalGuard(environment: environment, exclusions: Exclusions(bundleIdentifiers: ["org.example.kept"]))
        let other = RemovalGuard(environment: environment, exclusions: Exclusions(bundleIdentifiers: ["org.example.other"]))

        #expect(kept.refusal(of: vendor) == .excluded)
        #expect(other.refusal(of: vendor) == nil)
    }

    @Test func keepsByNameWhatALinkLeadsToOnASilentDisk() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let cache = try directory.directory("home/Library/Caches/org.example.tide")
        try directory.directory("home/Library/Application Support")
        for (link, target) in [
            ("nas", "/Volumes/org.example.Silent"), ("Movies", "/Volumes/org.example.Silent/Movies"),
            ("Library/Application Support/Bitcoin", "../../nas/Bitcoin"),
        ] {
            try FileManager.default.createSymbolicLink(
                atPath: home.appending(path: link).path(percentEncoded: false), withDestinationPath: target
            )
        }
        let disk = URL(filePath: "/Volumes/org.example.Silent")

        let guardian = SlowRead.$isSilent.withValue({ _ in true }) {
            RemovalGuard(environment: SearchEnvironment(
                homeDirectory: home, rootDirectory: directory.url.appending(path: "root")
            ))
        }

        #expect(guardian.refusal(of: home.appending(path: "Movies")) == .staysItself)
        #expect(guardian.refusal(of: disk.appending(path: "Movies")) == .staysItself)
        #expect(guardian.refusal(of: home.appending(path: "Library/Application Support/Bitcoin")) == .holdsProtectedData)
        #expect(guardian.refusal(of: disk.appending(path: "Bitcoin/wallets/main/wallet.dat")) == .protectedLocation)
        #expect(guardian.refusal(of: cache) == nil)
    }

    @Test func keepsByNameAPlaceWhereADiskThatDoesNotAnswerIsMounted() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let cache = try directory.directory("home/Library/Caches/org.example.tide")
        let mounted = [
            try directory.directory("home/Movies"), try directory.directory("home/Library/Application Support/Bitcoin"),
        ]
        let environment = SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root")
        )

        let refusals = UnansweringDisk.mounted(at: mounted) {
            let guardian = RemovalGuard(environment: environment)
            return ["Movies/Tide.mov", "Library/Application Support/Bitcoin", "Library/Application Support", "Movies"]
                .map { guardian.refusal(of: home.appending(path: $0)) } + [guardian.refusal(of: cache)]
        }

        #expect(refusals == [.diskDidNotAnswer, .diskDidNotAnswer, .staysItself, .diskDidNotAnswer, nil])
    }

    @Test func refusesWhatIsOnADiskThatFellSilentSinceItWasMade() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let nas = try directory.directory("home/nas")
        let film = try directory.file("home/nas/Tide.mov")
        let link = home.appending(path: "Tide.mov")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: film)
        let guardian = RemovalGuard(environment: SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root")
        ))
        let isSilent = Mutex(false)

        let refusals = UnansweringDisk.mounted(at: [nas], while: { isSilent.withLock { $0 } }) {
            [false, true, false].map { silence in
                isSilent.withLock { $0 = silence }
                return [film, link].map(guardian.refusal(of:))
            }
        }

        #expect(refusals == [[nil, nil], [.diskDidNotAnswer, .diskDidNotAnswer], [nil, nil]])
    }

    @Test func whereASilentLinkLeadsIsNotKnownWithoutTheMountsSoNothingMoves() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let movies = home.appending(path: "Movies")
        try FileManager.default.createSymbolicLink(at: movies, withDestinationURL: URL(filePath: "/Volumes/Silent"))
        let places = { (mounts: MountTable) in
            SlowRead.$isSilent.withValue({ _ in true }) {
                ProtectedPlaces([movies.path()], home: home.path(), mounts: mounts)
            }
        }

        #expect(places(MountTable(mounts: [], isKnown: false)).isOnASilentDisk("/Users/me/Downloads/file"))
        #expect(!places(.now()).isOnASilentDisk("/Users/me/Downloads/file"))
    }

    /// The protected trees sit in the same few folders, so each folder above them is read once.
    @Test func protectedObjectsReadEachPathOnce() throws {
        let directory = try TemporaryDirectory()
        let shared = try directory.directory("shared")
        let trees = try (0..<100).map { try directory.directory("shared/tree\($0)").path(percentEncoded: false) }
        let reads = Mutex<[String: Int]>([:])

        _ = ProtectedObjects(trees: trees, folders: trees + trees) { path, followingLinks in
            reads.withLock { $0["\(path) \(followingLinks)", default: 0] += 1 }
            return ProtectedObjects.object(at: path, followingLinks: followingLinks)
        }

        #expect(reads.withLock { $0.filter { $0.value > 1 }.keys.sorted() } == [])
        #expect(reads.withLock { $0["\(PathPattern.comparablePath(of: shared)) false"] } == 1)
    }

    /// Making a service is what a page does on the main thread when a move is confirmed, so the guard waits for its
    /// first use, which the moves make away from it.
    @Test func aServiceMakesItsGuardOnlyOnceItIsUsed() throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: try directory.directory("home"), rootDirectory: try directory.directory("root")
        )
        let made = Mutex(0)
        let service = TrashService(environment: environment, makingTheGuard: {
            made.withLock { $0 += 1 }
            return RemovalGuard(environment: environment)
        }) { $0 }

        #expect(service.knowsTheExclusions)
        #expect(service.refusalOfEveryMove == nil)
        #expect(made.withLock { $0 } == 0)
        _ = service.refusal(of: directory.url.appending(path: "home/file"))
        _ = service.refusal(of: directory.url.appending(path: "home/other"))
        #expect(made.withLock { $0 } == 1)
    }

    @MainActor
    @Test func theCheckBeforeAnAppMovesMakesTheGuardAwayFromTheMainThread() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: try directory.directory("home"), rootDirectory: try directory.directory("root")
        )
        let wasTheMainThread = Mutex<Bool?>(nil)
        let service = TrashService(environment: environment, makingTheGuard: {
            wasTheMainThread.withLock { $0 = Thread.isMainThread }
            return RemovalGuard(environment: environment)
        }) { $0 }

        _ = await service.refusalsNow(ofApps: [directory.url], lettingTheirProgramsRun: [])
        #expect(wasTheMainThread.withLock { $0 } == false)
    }

    /// The footprint covers the whole process, and suites running in parallel would add their own allocations to it,
    /// so the check runs in a process of its own.
    @Test func theGuardLetsGoOfWhatEachQuestionMade() async {
        await #expect(processExitsWith: .success, "5,000 questions held what they made until their caller let go") {
            if try RemovalGuardTests.heldByQuestions(5_000) >= 5_000 * 2_048 {
                exit(EXIT_FAILURE)
            }
        }
    }

    /// How much more memory the process holds after the guard is asked about `count` files, before the pool of the
    /// loop that asked drains.
    private static func heldByQuestions(_ count: Int) throws -> UInt64 {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("home/Downloads/Copies")
        let files = (0..<count).map { folder.appending(path: "copy-\($0).txt") }
        for file in files {
            FileManager.default.createFile(atPath: file.path(percentEncoded: false), contents: Data("x".utf8))
        }
        let guardian = RemovalGuard(environment: SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        ))
        let before = FileSizeTests.footprint()
        var held: UInt64 = 0
        autoreleasepool {
            for file in files {
                _ = guardian.refusal(of: file)
            }
            let after = FileSizeTests.footprint()
            held = after > before ? after - before : 0
        }
        return held
    }
}
