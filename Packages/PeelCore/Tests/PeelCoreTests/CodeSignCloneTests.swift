import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import Testing

struct CodeSignCloneTests {
    private static let browser = InstalledApp(
        url: URL(filePath: "/Applications/Browser.app", directoryHint: .isDirectory),
        bundleIdentifier: "org.example.browser", name: "Browser"
    )

    private func environment(in directory: borrowing TemporaryDirectory) -> SearchEnvironment {
        let cache = directory.url.appending(path: "var/C", directoryHint: .isDirectory)
        return SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory),
            userCacheDirectory: cache,
            userTemporaryDirectory: directory.url.appending(path: "var/T", directoryHint: .isDirectory),
            codeSignCloneDirectory: SearchEnvironment.codeSignClones(besideCache: cache)
        )
    }

    private func clones(_ urls: some Sequence<URL>) -> Set<String> {
        Set(urls.filter { $0.deletingLastPathComponent().lastPathComponent == "X" }.map(\.lastPathComponent))
    }

    @Test func takesTheFolderBesideTheCacheFolderOnlyWhenItIsARealFolder() throws {
        let directory = try TemporaryDirectory()
        let cache = try directory.directory("var/C")
        #expect(SearchEnvironment.codeSignClones(besideCache: cache) == nil)

        let clones = try directory.directory("var/X")
        #expect(SearchEnvironment.codeSignClones(besideCache: cache)?.path == clones.path)
        #expect(SearchEnvironment.codeSignClones(besideCache: try directory.directory("var/Caches")) == nil)

        let elsewhere = try directory.directory("elsewhere")
        let linked = try directory.directory("linked/C")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "linked/X"), withDestinationURL: elsewhere
        )
        #expect(SearchEnvironment.codeSignClones(besideCache: linked) == nil)
    }

    @Test func considersOnlyTheCloneOfAnAppNamedByItsIdentifier() {
        let kind = SearchLocation.Kind.codeSignClones

        #expect(kind.considers(fileName: "org.example.browser.code_sign_clone"))
        #expect(!kind.considers(fileName: "org.example.browser"))
        #expect(!kind.considers(fileName: "browser.code_sign_clone"))
        #expect(!kind.considers(fileName: "com.apple.Safari.code_sign_clone"))
        #expect(!kind.considers(fileName: "org.example..code_sign_clone"))
        #expect(!kind.considers(fileName: ".code_sign_clone"))
        #expect(!kind.considers(fileName: "code_sign_clone"))
        #expect(!kind.considers(fileName: "..code_sign_clone"))
        #expect(!kind.considers(fileName: "../org.example.browser.code_sign_clone"))
    }

    @Test func anIdentifierIsJudgedBeforeItNamesAPlace() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("var/X/org.example.browser.code_sign_clone")
        try directory.directory("var/outside.code_sign_clone")
        let location = SearchLocation(
            kind: .codeSignClones, url: directory.url.appending(path: "var/X", directoryHint: .isDirectory)
        )

        #expect(location.clones(of: ["../outside", "org.example.browser"]) == ["org.example.browser.code_sign_clone"])
    }

    @Test func theCloneIsLeftUnselectedWhileTheAppRuns() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("var/X/org.example.browser.code_sign_clone/code_sign_clone.tKdILk/data", bytes: 64)
        try directory.file("var/C/placeholder", bytes: 1)
        let app = InstalledApp(
            url: directory.url.appending(path: "Applications/Browser.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.browser", name: "Browser"
        )
        let clone = directory.url.appending(path: "var/X/org.example.browser.code_sign_clone")
        let program = try directory.runningProgram("Applications/Browser.app/Contents/MacOS/Browser")

        let running = await Uninstallation.prepare(app, installedApps: [app], environment: environment(in: directory))
        program.terminate()
        // Not `waitUntilExit`: on another thread than the one that started the program it can wait forever.
        try #require(await ProcessEnds.ends(program.processIdentifier, within: 60))
        let quit = await Uninstallation.prepare(app, installedApps: [app], environment: environment(in: directory))

        #expect(running.scan.leftovers.first { $0.kind == .codeSignClones }?.match.heldBack == .keptWhileTheAppRuns)
        #expect(clones(running.suggestedSelection(canUseHelper: false)).isEmpty)
        #expect(quit.scan.leftovers.first { $0.kind == .codeSignClones }?.match.heldBack == nil)
        #expect(clones(quit.suggestedSelection(canUseHelper: false)) == [clone.lastPathComponent])
    }

    /// A browser whose files its copy in `X/` holds too, as Chrome clones itself there, and the bytes they take.
    private func browserWithItsCopy(
        in directory: borrowing TemporaryDirectory
    ) throws -> (app: InstalledApp, copy: URL, bytes: Int64) {
        let pages = try directory.savedFile("Applications/Browser.app/Contents/Resources/pages.pak", bytes: 1_048_576)
        try directory.file("var/C/placeholder", bytes: 1)
        let app = InstalledApp(
            url: directory.url.appending(path: "Applications/Browser.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.browser", name: "Browser"
        )
        let copy = directory.url.appending(path: "var/X/org.example.browser.code_sign_clone")
        try directory.directory("var/X/org.example.browser.code_sign_clone/code_sign_clone.tKdILk")
        try directory.clone(app.url, to: copy.appending(path: "code_sign_clone.tKdILk/Browser.app.bundle"))
        return (app, copy, ReclaimableSpace.allocated(pages))
    }

    @Test func anAppAndTheCopyItLeftFreeWhatTheyHoldTogetherOnceBothGo() async throws {
        let directory = try TemporaryDirectory()
        let (app, copy, bytes) = try browserWithItsCopy(in: directory)

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment(in: directory))
        try directory.clone(app.url, to: directory.url.appending(path: "Another.app"))
        let kept = await Uninstallation.prepare(app, installedApps: [app], environment: environment(in: directory))

        #expect(plan.appSize == 0 && plan.scan.leftovers.map(\.size) == [0], "alone, each frees nothing")
        #expect(plan.sizes(moving: [app.url, copy]) == [app.url: bytes, copy: 0])
        #expect(plan.sizes(moving: [app.url]) == [app.url: 0])
        #expect(plan.foundSize == SizeTotal([bytes]))
        #expect(plan.movable(among: plan.scan.leftovers, withApp: true, canUseHelper: false).size == SizeTotal([bytes]))
        #expect(kept.sizes(moving: [app.url, copy]) == [app.url: 0, copy: 0], "a third clone keeps it all")
    }

    @Test func theCopyAnAppKeepsWhileItRunsGoesWithTheApp() async throws {
        let directory = try TemporaryDirectory()
        let (app, copy, bytes) = try browserWithItsCopy(in: directory)
        let program = try directory.runningProgram("Applications/Browser.app/Contents/MacOS/Browser")
        defer { program.terminate() }

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment(in: directory))

        #expect(plan.scan.leftovers.first { $0.url.lastPathComponent == copy.lastPathComponent }?.match.heldBack
            == .keptWhileTheAppRuns)
        #expect(try #require(plan.sizes(moving: [app.url])[app.url]) >= bytes)
    }

    @Test func anAppCountsWithTheCopyItKeepsOfItselfButNotWithOneThatStays() async throws {
        let directory = try TemporaryDirectory()
        let (app, copy, bytes) = try browserWithItsCopy(in: directory)
        let environment = environment(in: directory)
        let nothingElse = SearchEnvironment(
            homeDirectory: environment.homeDirectory, rootDirectory: environment.rootDirectory
        )

        #expect(await AppSize.measure(app, in: environment) == AppSize(freed: bytes, sharesStorage: false))
        #expect(await AppSize.measure(app, in: nothingElse) == AppSize(freed: 0, sharesStorage: true))
        let silent = await AppSize.measure(app, in: environment) {
            $0.lastPathComponent == copy.lastPathComponent ? nil : await FileSize.contents(of: $0)
        }
        #expect(silent == nil, "the copy did not answer")
        try directory.clone(app.url, to: directory.url.appending(path: "Another.app"))
        #expect(await AppSize.measure(app, in: environment) == AppSize(freed: 0, sharesStorage: true))
    }

    @Test func theRowOfAnAppCountsTheCopyItLeftWhileThatGoesToo() async throws {
        let directory = try TemporaryDirectory()
        let (app, copy, bytes) = try browserWithItsCopy(in: directory)
        let environment = environment(in: directory)

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)
        let excluded = await Uninstallation.prepare(
            app, installedApps: [app], exclusions: Exclusions(bundleIdentifiers: ["org.example.browser"]),
            environment: environment
        )
        let bulk = await BulkUninstallation.prepare([app], installedApps: [app], environment: environment)
        let row = try #require(bulk.items.first { $0.isApplication })

        #expect(plan.appSize(movedWith: [copy]) == bytes)
        #expect(plan.appSize(movedWith: []) == 0, "the copy that stays keeps it all")
        #expect(plan.appSize(movedWith: nil) == bytes)
        #expect(excluded.isExcluded && excluded.appSize(movedWith: nil) == bytes && !excluded.appSharesStorage)
        #expect(bulk.size(ofApp: row, movedWith: [copy]) == bytes)
        #expect(bulk.size(ofApp: row, movedWith: []) == 0)
        #expect(bulk.size(ofApp: row, movedWith: nil) == bytes)
        #expect(LeftoversCommand.measured(plan) == bytes)
    }

    @Test func severalAppsAreListedByTheSizeTheirRowsShow() async throws {
        let directory = try TemporaryDirectory()
        let (browser, _, _) = try browserWithItsCopy(in: directory)
        try directory.file("Applications/Tide.app/Contents/Resources/a", bytes: 65_536)
        let small = InstalledApp(
            url: directory.url.appending(path: "Applications/Tide.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.tide", name: "Tide"
        )

        let bulk = await BulkUninstallation.prepare(
            [small, browser], installedApps: [small, browser], environment: environment(in: directory)
        )

        #expect(bulk.items.filter(\.isApplication).map(\.url) == [browser.url, small.url])
    }

    @Test func intelSoftwareSizesAnAppAsTheListOfAppsDoes() async throws {
        let directory = try TemporaryDirectory()
        let (app, _, bytes) = try browserWithItsCopy(in: directory)
        let intel = InstalledApp(
            url: app.url, bundleIdentifier: app.bundleIdentifier, name: app.name, architectures: [.x86_64]
        )

        let scan = await IntelInspector.scan(installedApps: [intel], environment: environment(in: directory))

        #expect(scan.findings.map(\.size) == [bytes])
    }

    @Test func theCommandAndHistoryCountWhatAnAppAndItsCopyFree() async throws {
        let directory = try TemporaryDirectory()
        let (app, copy, bytes) = try browserWithItsCopy(in: directory)
        let uninstallation = await Uninstallation.prepare(
            app, installedApps: [app], environment: environment(in: directory)
        )

        let whole = UninstallPlan.make(uninstallation, keepLeftovers: false) { _ in nil }
        let withoutTheCopy = UninstallPlan.make(uninstallation, keepLeftovers: false) {
            $0.lastPathComponent == copy.lastPathComponent ? .changedSinceScan : nil
        }

        #expect(whole.total == SizeTotal([bytes]))
        #expect(whole.recordedAs("Browser").sizes[app.url] == bytes)
        #expect(whole.recordedAs("Browser").sharingStorage.isEmpty)
        #expect(withoutTheCopy.total == SizeTotal([0]))
        #expect(withoutTheCopy.recordedAs("Browser").sharingStorage == [app.url])
    }

    @Test func twoClonedAppsChosenTogetherCountWhatTheyShareOnce() async throws {
        let directory = try TemporaryDirectory()
        let (app, copy, bytes) = try browserWithItsCopy(in: directory)
        try directory.clone(app.url, to: directory.url.appending(path: "Applications/Browser copy.app"))
        let other = InstalledApp(
            url: directory.url.appending(path: "Applications/Browser copy.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.browser", name: "Browser copy"
        )

        let bulk = await BulkUninstallation.prepare(
            [app, other], installedApps: [app, other], environment: environment(in: directory)
        )

        #expect(bulk.total(canUseHelper: false) == SizeTotal([bytes]))
        #expect(bulk.foundSize == SizeTotal([bytes]))
        let all: Set = [app.url, other.url, copy]
        #expect(bulk.sizes(moving: all) == [app.url: bytes, other.url: 0, copy: 0], "with the first app chosen")
        #expect(bulk.sharingStorage(moving: all) == [other.url])
        #expect(bulk.items.filter(\.isApplication).map(\.url) == [app.url, other.url])
        #expect(bulk.sizes(moving: [app.url, other.url]) == [other.url: 0, app.url: 0], "the copy it left stays")
        #expect(bulk.sharingStorage(moving: [app.url]) == [app.url])
    }

    @Test func anUninstallAndOrphanedFilesListTheCloneOfTheAppAndNothingElseOfThatFolder() async throws {
        let directory = try TemporaryDirectory()
        for place in [
            "var/X/org.example.browser.code_sign_clone/code_sign_clone.tKdILk/Browser.app.bundle/Contents/Info.plist",
            "var/X/org.example.other.code_sign_clone/code_sign_clone.aB3dE5/Other.app.bundle/Contents/Info.plist",
            "var/X/com.apple.Safari.code_sign_clone/code_sign_clone.aB3dE5/Safari.app.bundle/Contents/Info.plist",
            "var/X/org.example.browser/data", "var/C/placeholder", "var/T/placeholder",
        ] {
            try directory.file(place, bytes: 64)
        }

        let plan = await Uninstallation.prepare(
            Self.browser, installedApps: [Self.browser], environment: environment(in: directory)
        )
        let found = plan.scan.leftovers.filter { $0.url.deletingLastPathComponent().lastPathComponent == "X" }

        #expect(clones(found.map(\.url)) == ["org.example.browser.code_sign_clone"])
        #expect(found.allSatisfy { $0.match.confidence == .certain })

        let gone = RememberedApp(
            bundleIdentifier: "org.example.browser", name: "Browser", teamIdentifier: nil, lastSeen: .now,
            lastPath: "/Applications/Browser.app"
        )
        let orphans = await OrphanScanner(environment: environment(in: directory)) { [] }
            .scan(installedApps: [], remembered: [gone])
        #expect(clones(orphans.groups.flatMap(\.items).map(\.url)) == ["org.example.browser.code_sign_clone"])
    }

    @Test(.permissionsHold) func theFolderIsNeverListedOnlyTheCloneIsLookedUp() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("var/X/org.example.browser.code_sign_clone/code_sign_clone.tKdILk/data", bytes: 64)
        try directory.file("var/C/placeholder", bytes: 1)
        try directory.setPermissions(0o311, of: "var/X")
        defer { try? directory.setPermissions(0o755, of: "var/X") }
        let gone = RememberedApp(
            bundleIdentifier: "org.example.browser", name: "Browser", teamIdentifier: nil, lastSeen: .now,
            lastPath: "/Applications/Browser.app"
        )

        let plan = await Uninstallation.prepare(
            Self.browser, installedApps: [Self.browser], environment: environment(in: directory)
        )
        let orphans = await OrphanScanner(environment: environment(in: directory)) { [] }
            .scan(installedApps: [], remembered: [gone])

        #expect(clones(plan.scan.leftovers.map(\.url)) == ["org.example.browser.code_sign_clone"])
        #expect(clones(orphans.groups.flatMap(\.items).map(\.url)) == ["org.example.browser.code_sign_clone"])
        #expect(!plan.scan.unreadableLocations.contains { $0.kind == .codeSignClones })
        #expect(!orphans.unreadableLocations.contains { $0.kind == .codeSignClones })
    }

    @Test func aCloneThatIsALinkIsNoClone() async throws {
        let directory = try TemporaryDirectory()
        let documents = try directory.directory("home/Documents/kept")
        try directory.file("var/C/placeholder", bytes: 1)
        try directory.directory("var/X")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "var/X/org.example.browser.code_sign_clone"),
            withDestinationURL: documents
        )

        let plan = await Uninstallation.prepare(
            Self.browser, installedApps: [Self.browser], environment: environment(in: directory)
        )

        #expect(clones(plan.scan.leftovers.map(\.url)).isEmpty)
    }

    @Test func theGuardKeepsTheFolderAndLetsTheCloneMoveUnderEachOfItsNames() throws {
        let directory = try TemporaryDirectory()
        try directory.file("var/X/org.example.browser.code_sign_clone/code_sign_clone.tKdILk/data", bytes: 1)
        try directory.file("var/C/placeholder", bytes: 1)
        let guardian = RemovalGuard(environment: environment(in: directory))
        let folder = directory.url.appending(path: "var/X", directoryHint: .isDirectory)
        let clone = folder.appending(path: "org.example.browser.code_sign_clone", directoryHint: .isDirectory)

        for spelling in try names(of: folder) {
            #expect(guardian.refusal(of: spelling) != nil, "\(spelling.path(percentEncoded: false)) may move")
        }
        for spelling in try names(of: clone) {
            #expect(guardian.refusal(of: spelling) == nil, "\(spelling.path(percentEncoded: false)) is refused")
        }
    }

    /// The names the guard judges an item by: as written, through `/private`, in other capitals, by its numbers, and
    /// behind `/.nofollow`, which only the kernel names as the item itself.
    private func names(of url: URL) throws -> [URL] {
        let real = PathPattern.canonical(url).path(percentEncoded: false)
        let numbers = try FileManager.default.attributesOfItem(atPath: real)
        let device = try #require(numbers[.systemNumber] as? Int)
        let inode = try #require(numbers[.systemFileNumber] as? Int)
        return [url, url.resolvingSymlinksInPath(), URL(filePath: real.uppercased())]
            + ["/.vol/\(device)/\(inode)", "/.nofollow" + real].map { URL(filePath: $0) }
    }
}
