import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct ProjectArtifactsTests {
    @Test func aFolderOnADiskThatKeepsNoCountIsCountedAsItIsRead() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "ExFAT", mountedAt: directory.url.appending(path: "disk"))
        let root = disk.url.appending(path: "Projects", directoryHint: .isDirectory)
        let exports = root.appending(path: "exports", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)
        for number in 0..<6 {
            FileManager.default.createFile(atPath: exports.appending(path: "\(number).csv").path, contents: nil)
        }
        #expect(FolderEntries.count(at: exports.path(percentEncoded: false)) == nil)

        let walked = await ProjectArtifacts.artifacts(in: root, exclusions: .none, measure: { _ in nil }, entryLimit: 5)

        #expect(walked.crowded.map(\.url.lastPathComponent) == ["exports"])
    }

    @Test(.fillsAFolderPastALimit) func aFolderTooFullToReadIsNamedAndTheRestIsSearched() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Projects/app/package.json", bytes: 16)
        try directory.file("Projects/app/node_modules/left-pad/index.js", bytes: 16)
        let crowded = try directory.directory("Projects/exports")
        for number in 0...ScanReads.entryLimit {
            FileManager.default.createFile(atPath: crowded.appending(path: "\(number).csv").path, contents: nil)
        }

        let scan = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")])

        #expect(scan.artifacts.map(\.name) == ["node_modules"])
        #expect(scan.crowded.map(\.url.lastPathComponent) == ["exports"])
        #expect(scan.unreadableLocations.isEmpty)
    }

    @Test func aStoppedScanStops() async throws {
        let directory = try TemporaryDirectory()
        for index in 1...30 {
            try directory.file("Code/Project \(index)/package.json", contents: Data("{}".utf8))
            try directory.file("Code/Project \(index)/node_modules/left-pad/index.js", contents: Data("//".utf8))
        }
        let unanswered = Unanswered()

        let stop = try await unanswered.stop {
            _ = await ProjectArtifacts.scan(
                roots: [directory.url.appending(path: "Code", directoryHint: .isDirectory)],
                exclusions: .none,
                measure: unanswered.walk
            )
        }

        #expect(stop.took < Unanswered.returnsForTheCancel)
        #expect(stop.askedBefore < 30)
        #expect(stop.askedAfter == 0)
    }

    @Test func aFolderThatNeverAnswersHoldsNeitherTheWalkNorItsStop() async throws {
        let directory = try TemporaryDirectory()
        let root = try directory.directory("Code")
        let never = DispatchSemaphore(value: 0)
        defer { never.signal() }
        let listing = Mutex(false)
        let clock = ContinuousClock()
        let walk = Task(priority: .userInitiated) {
            _ = await ProjectArtifacts.artifacts(in: root, exclusions: .none, measure: { _ in nil }) { _ in
                listing.withLock { $0 = true }
                never.wait()
                return nil
            }
            return clock.now
        }
        try await until("the walk lists the folder") { listing.withLock { $0 } }
        let stopped = clock.now

        walk.cancel()
        let returned = await walk.value

        // The listing gives up at `FileSize.budget` on its own, so only a return well before it is the cancel's.
        #expect(returned - stopped < .seconds(FileSize.budget / 2))
    }

    @Test func aCountThatNeverAnswersHoldsNeitherTheWalkNorItsStop() async throws {
        let directory = try TemporaryDirectory()
        let root = try directory.directory("Code")
        let never = DispatchSemaphore(value: 0)
        defer { never.signal() }
        let counting = Mutex(false)
        let clock = ContinuousClock()
        let walk = Task(priority: .userInitiated) {
            _ = await ProjectArtifacts.artifacts(
                in: root, exclusions: .none, measure: { _ in nil },
                counting: { _, _ in
                    counting.withLock { $0 = true }
                    // Long past the walk's own patience, and never for good, so a walk that waits here still ends.
                    _ = never.wait(timeout: .now() + 30)
                    return nil
                }
            )
            return clock.now
        }
        try await until("the walk counts") { counting.withLock { $0 } }
        let stopped = clock.now

        walk.cancel()
        let returned = await walk.value

        #expect(returned - stopped < .seconds(FileSize.budget / 2))
    }

    /// A network disk whose server went away answers no read, so each folder asked after the first would cost a whole
    /// budget and a thread held until the server comes back.
    @Test func aVolumeOnAnotherComputerThatStopsAnsweringIsAskedNothingMore() async throws {
        let directory = try TemporaryDirectory()
        for index in 1...20 {
            try directory.file("Code/Project \(index)/package.json", contents: Data("{}".utf8))
        }
        let root = directory.url.appending(path: "Code", directoryHint: .isDirectory)
        let never = DispatchSemaphore(value: 0)
        defer { for _ in 1...20 { never.signal() } }
        let unanswered = Mutex(0)

        let walked = await ProjectArtifacts.artifacts(
            in: root, exclusions: .none, measure: { _ in nil }, budget: 3,
            listing: { folder in
                guard folder != root else { return ProjectArtifacts.contents(of: folder) }
                unanswered.withLock { $0 += 1 }
                _ = never.wait(timeout: .now() + 30)
                return nil
            },
            isLocal: { _ in false }
        )

        #expect(unanswered.withLock { $0 } == 1)
        #expect(walked.stoppedAnswering == [root])
        #expect(walked.unreadable.isEmpty)
    }

    @Test func aLocalFolderThatDoesNotAnswerIsNamedAndTheWalkGoesOn() async throws {
        let directory = try TemporaryDirectory()
        for index in 1...3 {
            try directory.file("Code/Project \(index)/package.json", contents: Data("{}".utf8))
        }
        let root = directory.url.appending(path: "Code", directoryHint: .isDirectory)
        let never = DispatchSemaphore(value: 0)
        defer { never.signal() }
        let listed = Mutex(0)

        let walked = await ProjectArtifacts.artifacts(
            in: root, exclusions: .none, measure: { _ in nil }, budget: 3,
            listing: { folder in
                listed.withLock { $0 += 1 }
                guard folder.lastPathComponent == "Project 2" else { return ProjectArtifacts.contents(of: folder) }
                _ = never.wait(timeout: .now() + 30)
                return nil
            }
        )

        #expect(listed.withLock { $0 } == 4)
        #expect(walked.unreadable.map(\.lastPathComponent) == ["Project 2"])
        #expect(walked.stoppedAnswering.isEmpty)
    }

    @Test func whatAScanFoundOnADiskThatStoppedAnsweringIsLeftOutAndTheDiskNamed() async throws {
        let directory = try TemporaryDirectory()
        for index in 1...3 {
            try directory.file("Code/Project \(index)/package.json", contents: Data("{}".utf8))
            try directory.file("Code/Project \(index)/node_modules/left-pad/index.js", contents: Data("//".utf8))
        }
        let root = directory.url.appending(path: "Code", directoryHint: .isDirectory)
        let never = DispatchSemaphore(value: 0)
        defer { for _ in 1...3 { never.signal() } }

        let scan = await ProjectArtifacts.scan(
            roots: [root], exclusions: .none, measure: { _ in nil }, within: 3,
            listing: { folder in
                guard folder.lastPathComponent == "Project 2" else {
                    return ProjectArtifacts.contents(of: folder)?.sorted { $0.lastPathComponent < $1.lastPathComponent }
                }
                _ = never.wait(timeout: .now() + 30)
                return nil
            },
            isLocal: { _ in false }
        )

        #expect(scan.artifacts.isEmpty)
        #expect(scan.unreadableLocations.isEmpty)
        #expect(scan.refusedRoots.map(\.url) == [root])
        #expect(scan.refusedRoots.map(\.reason) == [.unreachable(.didNotAnswer)])
    }

    @Test func suggestsTheFoldersPeopleKeepProjectsInAsTheDiskSpellsThem() async throws {
        let directory = try TemporaryDirectory()
        let volume = try await ScratchVolume(
            fileSystem: "APFS", mountedAt: directory.url.appending(path: "Volume", directoryHint: .isDirectory)
        )
        let home = volume.url.appending(path: "me", directoryHint: .isDirectory)
        let names = ["projects", "code", "Dev", "Workspace", "Repos"]
        for name in names {
            try directory.directory("Volume/me/\(name)")
        }

        let suggested = await ProjectArtifacts.suggestedRoots(home: home)

        #expect(suggested.map { $0.path(percentEncoded: false) } == names.map {
            home.appending(path: $0, directoryHint: .isDirectory).path(percentEncoded: false)
        })
    }

    @Test func suggestsTheProjectFoldersThatExistInTheHomeFolder() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Developer")
        try directory.directory("Code")
        try directory.file("Projects", bytes: 1)
        try directory.directory("Elsewhere/src")
        try FileManager.default.createSymbolicLink(
            atPath: directory.url.appending(path: "src").path(percentEncoded: false),
            withDestinationPath: directory.url.appending(path: "Elsewhere/src").path(percentEncoded: false)
        )

        let suggested = await ProjectArtifacts.suggestedRoots(home: directory.url)

        #expect(suggested.map(\.lastPathComponent) == ["Developer", "Code"])
    }

    @Test func judgesEachChosenFolderInItsOrder() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("Users/someone")
        let code = try directory.directory("Users/someone/Code")
        let roots = [home, URL(filePath: "/Applications"), code, directory.url.appending(path: "gone")]

        let reasons = await ProjectArtifacts.refusals(of: roots, home: home)

        #expect(reasons == [.tooBroad, .systemFolder, nil, .unreachable(.gone)])
    }

    /// Full Disk Access does not open a folder closed by ordinary file permissions, so the scan must not ask for it.
    /// The Time Machine checkbox marks only what a build certainly makes again, and never an artifact Time
    /// Machine already leaves out through a folder above it, whose exclusion is not its own to change. A project
    /// with nothing else gives the checkbox nothing to do.
    @Test func marksForBackupsOnlyWhatABuildCertainlyMakesAgain() {
        func artifact(_ name: String, isGeneric: Bool, isEnvironment: Bool = false) -> ProjectArtifact {
            ProjectArtifact(
                url: URL(filePath: "/Users/x/Code/App/\(name)"), project: URL(filePath: "/Users/x/Code/App"), name: name,
                tool: "tool", size: 10, lastActivity: nil, hasGenericName: isGeneric, isEnvironment: isEnvironment
            )
        }
        let target = artifact("target", isGeneric: true)
        let modules = artifact("node_modules", isGeneric: false)
        let pods = artifact("Pods", isGeneric: false)
        let terraform = artifact(".terraform", isGeneric: false, isEnvironment: true)

        func markable(_ artifacts: [ProjectArtifact], excludedFromAbove: Set<URL> = []) -> [URL] {
            ProjectArtifacts.BackupMarks(artifacts, excluded: excludedFromAbove, excludedFromAbove: excludedFromAbove)
                .markable
        }

        #expect(markable([target]).isEmpty)
        #expect(markable([terraform]).isEmpty, "no build makes it")
        #expect(markable([target, modules, pods], excludedFromAbove: [pods.url]) == [modules.url])
        #expect(markable([modules], excludedFromAbove: [modules.url]).isEmpty)
    }

    @Test func aDiskThatKeepsNoMarksOfItsOwnGetsNone() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "ExFAT", mountedAt: directory.url.appending(path: "disk"))
        let onTheDisk = disk.url.appending(path: "Projects", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: onTheDisk.appending(path: "app/node_modules/left-pad"), withIntermediateDirectories: true
        )
        FileManager.default.createFile(atPath: onTheDisk.appending(path: "app/package.json").path, contents: Data("{}".utf8))
        FileManager.default.createFile(
            atPath: onTheDisk.appending(path: "app/node_modules/left-pad/index.js").path, contents: Data("x".utf8)
        )
        try directory.file("Projects/app/package.json", bytes: 16)
        try directory.file("Projects/app/package-lock.json", bytes: 16)
        try directory.file("Projects/app/node_modules/left-pad/index.js", bytes: 16)

        let exFAT = await ProjectArtifacts.scan(roots: [onTheDisk]).artifacts
        let apfs = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")]).artifacts
        let onExFAT = ProjectArtifacts.BackupMarks(exFAT, excluded: [], excludedFromAbove: [])
        let onAPFS = ProjectArtifacts.BackupMarks(apfs, excluded: [], excludedFromAbove: [])

        #expect(exFAT.map(\.name) == ["node_modules"])
        #expect(onExFAT.markable.isEmpty)
        #expect(onExFAT.keepsNoMarks)
        #expect(onAPFS.markable.count == 1)
        #expect(!onAPFS.keepsNoMarks)
    }

    @Test func theBackupSwitchLeavesInBackupsWhatPeelHoldsBack() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Projects/site/package.json", bytes: 16)
        try directory.file("Projects/site/node_modules/coin/wallet.dat", bytes: 16)
        try directory.file("Projects/old/Package.swift", bytes: 16)
        try directory.file("Projects/old/.build/checkouts/dep/.git/HEAD", bytes: 16)
        try directory.file("Projects/app/package.json", bytes: 16)
        try directory.file("Projects/app/package-lock.json", bytes: 16)
        try directory.file("Projects/app/node_modules/left-pad/index.js", bytes: 16)

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")]).artifacts
        let markable = ProjectArtifacts.BackupMarks(found, excluded: [], excludedFromAbove: []).markable

        #expect(markable.map { $0.deletingLastPathComponent().lastPathComponent } == ["app"])
    }

    @Test(.permissionsHold) func whatTheAccountCannotMoveIsLeftAloneWithTheReason() async throws {
        let directory = try TemporaryDirectory()
        for project in ["sudo", "locked", "kept", "app"] {
            try directory.file("Projects/\(project)/package.json", bytes: 16)
            try directory.file("Projects/\(project)/package-lock.json", bytes: 16)
            try directory.file("Projects/\(project)/node_modules/left-pad/index.js", bytes: 16)
        }
        let path = { (name: String) in
            directory.url.appending(path: "Projects/\(name)").path(percentEncoded: false)
        }
        #expect(chmod(path("sudo/node_modules"), 0o555) == 0)
        #expect(["locked/node_modules", "kept"].allSatisfy { chflags(path($0), UInt32(UF_IMMUTABLE)) == 0 })
        defer {
            for name in ["locked/node_modules", "kept"] { chflags(path(name), 0) }
            chmod(path("sudo/node_modules"), 0o755)
        }

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")]).artifacts
        let reasons = Dictionary(uniqueKeysWithValues: found.compactMap { artifact in
            artifact.heldBack.map { (artifact.project.lastPathComponent, $0) }
        })

        #expect(found.count == 4)
        #expect(reasons == ["sudo": .beyondTheHelper, "locked": .locked, "kept": .inALockedFolder])
        #expect(found.selectableRows.selectable.map { $0.deletingLastPathComponent().lastPathComponent } == ["app"])
    }

    @Test func walksAChosenFolderThatIsALink() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Work/site/package.json", bytes: 16)
        try directory.file("Work/site/node_modules/left-pad/index.js", bytes: 16)
        try FileManager.default.createSymbolicLink(
            atPath: directory.url.appending(path: "Projects").path(percentEncoded: false), withDestinationPath: "Work"
        )
        let link = directory.url.appending(path: "Projects", directoryHint: .isDirectory)

        let scan = await ProjectArtifacts.scan(roots: [link])

        #expect(scan.unreadableLocations.isEmpty)
        #expect(scan.artifacts.map(\.name) == ["node_modules"])
    }

    @Test func refusesToMoveARowThatALinkNowLeadsAway() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Projects/app/package.json", bytes: 16)
        try directory.file("Projects/app/node_modules/left-pad/index.js", bytes: 16)
        try directory.file("Elsewhere/app/node_modules/kept/index.js", bytes: 16)
        try directory.file("Disk/Work/site/package.json", bytes: 16)
        try directory.file("Disk/Work/site/node_modules/left-pad/index.js", bytes: 16)
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "Work"), withDestinationURL: directory.url.appending(path: "Disk/Work")
        )
        let roots = ["Projects", "Work/site"].map { directory.url.appending(path: $0, directoryHint: .isDirectory) }
        let scan = await ProjectArtifacts.scan(roots: roots)
        let app = try #require(scan.artifacts.first { $0.project.lastPathComponent == "app" })
        let site = try #require(scan.artifacts.first { $0.project.lastPathComponent == "site" })

        let projects = directory.url.appending(path: "Projects")
        try FileManager.default.moveItem(at: projects.appending(path: "app"), to: directory.url.appending(path: "old"))
        try FileManager.default.createSymbolicLink(
            at: projects.appending(path: "app"), withDestinationURL: directory.url.appending(path: "Elsewhere/app")
        )
        let refusing = TrashService.refusingWhatChangedSinceTheScan([app, site])

        #expect(refusing(app.url) == .linkOnTheWay)
        #expect(refusing(site.url) == nil)
    }

    @Test func theBackupSwitchShowsAndTakesOffWhatPeelMarked() {
        func artifact(_ name: String, isGeneric: Bool = false, isEnvironment: Bool = false) -> ProjectArtifact {
            ProjectArtifact(
                url: URL(filePath: "/Users/x/Code/App/\(name)"), project: URL(filePath: "/Users/x/Code/App"), name: name,
                tool: "tool", size: 10, lastActivity: nil, hasGenericName: isGeneric, isEnvironment: isEnvironment
            )
        }
        let modules = artifact("node_modules")
        let venv = artifact(".venv", isEnvironment: true)
        let target = artifact("target", isGeneric: true)
        let artifacts = [modules, venv, target]
        func marks(
            excluded: Set<URL>, excludedFromAbove: Set<URL> = [], markedByPeel: Set<URL> = [],
            of list: [ProjectArtifact] = artifacts
        ) -> ProjectArtifacts.BackupMarks {
            ProjectArtifacts.BackupMarks(
                list, excluded: excluded, excludedFromAbove: excludedFromAbove, markedByPeel: markedByPeel
            )
        }

        #expect(!marks(excluded: []).isOn)
        #expect(marks(excluded: []).folders(turning: true) == [modules.url])
        #expect(marks(excluded: [modules.url]).isOn, "a project with an environment read off once marked")
        #expect(marks(excluded: [modules.url]).folders(turning: false) == [modules.url])
        #expect(marks(excluded: [modules.url, venv.url]).folders(turning: false) == [modules.url])
        let poetry = marks(excluded: [venv.url], of: [venv])
        #expect(!poetry.isOn && !poetry.canChange, "a tool's mark on an environment isn't Peel's to take off")
        #expect(poetry.markedByOthers == [venv.url])
        #expect(poetry.folders(turning: false).isEmpty)
        var held = modules
        held.heldBack = .notMeasured
        let xcode = marks(excluded: [held.url], of: [held])
        #expect(!xcode.isOn && !xcode.canChange && xcode.markedByOthers == [held.url])
        let own = marks(excluded: [held.url], markedByPeel: [held.url], of: [held])
        #expect(own.isOn && own.canChange && own.folders(turning: false) == [held.url] && own.markedByOthers.isEmpty)
        #expect(marks(excluded: [modules.url], excludedFromAbove: [modules.url], of: [modules]).isOn)
        #expect(!marks(excluded: [modules.url], excludedFromAbove: [modules.url], of: [modules]).canChange)
    }

    @Test func theBackupSwitchLeavesAToolsOwnMarkAlone() {
        func artifact(_ name: String, isGeneric: Bool = false) -> ProjectArtifact {
            ProjectArtifact(
                url: URL(filePath: "/Users/x/Code/App/\(name)"), project: URL(filePath: "/Users/x/Code/App"), name: name,
                tool: "tool", size: 10, lastActivity: nil, hasGenericName: isGeneric, isEnvironment: false
            )
        }
        let target = artifact("target", isGeneric: true)
        let modules = artifact("node_modules")

        let cargo = ProjectArtifacts.BackupMarks([target], excluded: [target.url], excludedFromAbove: [])
        #expect(!cargo.isOn && !cargo.canChange)
        #expect(cargo.markedByOthers == [target.url])
        let mixed = ProjectArtifacts.BackupMarks(
            [modules, target], excluded: [modules.url, target.url], excludedFromAbove: []
        )
        #expect(mixed.isOn)
        #expect(mixed.folders(turning: false) == [modules.url])
    }

    @Test func saysWhenAProjectLastChangedOnlyWhenItKnows() {
        func artifact(_ name: String, changed: Date?, certain: Bool) -> ProjectArtifact {
            let project = URL(filePath: "/Users/x/Code/App")
            var artifact = ProjectArtifact(
                url: project.appending(path: name), project: project, name: name, tool: "tool", size: 10,
                lastActivity: changed, hasGenericName: false, isEnvironment: false
            )
            artifact.lastActivityIsCertain = certain
            return artifact
        }
        let monthsAgo = Date.now.addingTimeInterval(-90 * 86_400)
        let yesterday = Date.now.addingTimeInterval(-86_400)

        let known = artifact("build", changed: monthsAgo, certain: true)
        #expect(ProjectArtifacts.lastChange(of: [known]) == .at(monthsAgo))
        #expect(ProjectArtifacts.lastChange(of: [artifact("build", changed: monthsAgo, certain: false)]) == .notKnown)
        #expect(ProjectArtifacts.lastChange(of: [artifact("build", changed: yesterday, certain: false)]) == .recently)
        #expect(ProjectArtifacts.lastChange(of: [artifact("build", changed: nil, certain: true)]) == .none)
    }

    /// A folder ordinary permissions close is named as not read, never taken for one with nothing built in it, and
    /// Full Disk Access, which would not open it either, is not blamed.
    @Test(.permissionsHold) func saysWhichFoldersItCouldNotReadWithoutBlamingFullDiskAccess() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Code/app/package.json", bytes: 16)
        try directory.file("Work/open/package.json", bytes: 16)
        try directory.file("Work/closed/package.json", bytes: 16)
        try directory.setPermissions(0, of: "Code")
        try directory.setPermissions(0, of: "Work/closed")
        defer {
            try? directory.setPermissions(0o755, of: "Code")
            try? directory.setPermissions(0o755, of: "Work/closed")
        }
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory)
        let work = directory.url.appending(path: "Work", directoryHint: .isDirectory)

        let scan = await ProjectArtifacts.scan(roots: [code, work])

        #expect(scan.artifacts.isEmpty)
        #expect(scan.unreadableLocations.map(PathPattern.comparablePath) == [
            PathPattern.comparablePath(of: code), PathPattern.comparablePath(of: work.appending(path: "closed")),
        ])
        #expect(!scan.needsFullDiskAccess)
    }

    @Test func namesEveryChosenFolderItCouldNotSearch() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Code/app/package.json", bytes: 16)
        try directory.file("Code/app/node_modules/left-pad/index.js", bytes: 16)
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory)
        let unplugged = directory.url.appending(path: "Disk/Projects", directoryHint: .isDirectory)

        let scan = await ProjectArtifacts.scan(roots: [unplugged, code])

        #expect(scan.artifacts.map(\.name) == ["node_modules"])
        #expect(scan.refusedRoots.map(\.url) == [unplugged])
        #expect(scan.refusedRoots.map(\.reason) == [.unreachable(.gone)])
    }

    @Test(arguments: [".codex/worktrees", ".t3/worktrees", ".t3/projects"])
    func suggestsAndTakesWhereAnAppKeepsProjectsButNothingElseHiddenOnTheWay(place: String) async throws {
        let directory = try TemporaryDirectory()
        let projects = try directory.directory(place)
        let installed = try directory.directory("\(place)/1a2b/app/node_modules/org-example-dep")
        let kept = try directory.directory("\(place)-kept")

        let suggested = await ProjectArtifacts.suggestedRoots(home: directory.url)
        #expect(suggested.map(PathPattern.comparablePath) == [PathPattern.comparablePath(of: projects)])
        #expect(ProjectArtifacts.refusal(for: projects, home: directory.url) == nil)
        let hidden = kept.deletingLastPathComponent()
        for folder in [hidden, kept] {
            #expect(ProjectArtifacts.refusal(for: folder, home: directory.url)
                == .neverSearched(.hidden(hidden.lastPathComponent)))
        }
        let npm = ProjectArtifacts.Skipped.filledBy(folder: "node_modules", tool: "npm")
        #expect(ProjectArtifacts.refusal(for: installed, home: directory.url) == .neverSearched(npm))
    }

    @Test func findsTheBuildsInTheWorktreesKeptInARepositoryAndNothingElseBesideThem() async throws {
        let directory = try TemporaryDirectory()
        for path in [
            "app/package.json", "app/.claude/settings.json", "app/.claude/worktrees/feature/package.json",
            "app/.claude/worktrees/feature/node_modules/org-example-dep/index.js",
            "app/.claude/other/package.json", "app/.claude/other/node_modules/org-example-dep/index.js",
        ] {
            try directory.file(path, bytes: 400_000)
        }
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map { "\($0.project.lastPathComponent)/\($0.name)" } == ["feature/node_modules"])
    }

    @Test func goesIntoNoWorktreeThroughALink() async throws {
        let directory = try TemporaryDirectory()
        for path in [
            "elsewhere/shared-claude/worktrees/feature/package.json",
            "elsewhere/shared-claude/worktrees/feature/node_modules/org-example-dep/index.js", "code/app/package.json",
        ] {
            try directory.file(path, bytes: 400_000)
        }
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "code/app/.claude"),
            withDestinationURL: directory.url.appending(path: "elsewhere/shared-claude")
        )
        try age(directory.url, days: 60)

        let code = directory.url.appending(path: "code", directoryHint: .isDirectory)
        #expect(await ProjectArtifacts.scan(roots: [code]).artifacts.isEmpty)
    }

    @Test func goesIntoNoWorktreeThatIsExcluded() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("site/package.json", bytes: 16)
        try directory.file("site/.claude/worktrees/draft/package.json", bytes: 16)
        let draft = directory.url.appending(path: "site/.claude/worktrees/draft", directoryHint: .isDirectory)
        let listed = Mutex<[String]>([])

        _ = await ProjectArtifacts.artifacts(
            in: directory.url, exclusions: Exclusions(paths: [draft]), measure: { _ in nil },
            listing: { folder in
                listed.withLock { $0.append(folder.lastPathComponent) }
                return ProjectArtifacts.contents(of: folder)
            }
        )

        #expect(listed.withLock { $0 }.contains("worktrees"))
        #expect(!listed.withLock { $0 }.contains("draft"))
    }

    /// An editor keeps an installed extension's `package.json` beside its `node_modules`, where the walk never goes.
    @Test func refusesAFolderTheWalkNeverEnters() async throws {
        let directory = try TemporaryDirectory()
        let home = URL(filePath: "/Users/x", directoryHint: .isDirectory)
        try directory.file("Tool/.editor/extensions/org.example.sample-1.0.0/package.json")
        try directory.file("Tool/.editor/extensions/org.example.sample-1.0.0/node_modules/org-example-dep/index.js")
        let extensions = directory.url.appending(path: "Tool/.editor/extensions", directoryHint: .isDirectory)
        let installed = try directory.directory("Code/app/node_modules/org-example-dep")
        let library = try directory.directory("Work/Library/Application Support/Editor")
        let dotted = try directory.directory("Code/my.projects")
        let real = try directory.directory("Code/real")
        let linkInside = directory.url.appending(path: "Tool/.editor/real")
        try FileManager.default.createSymbolicLink(at: linkInside, withDestinationURL: real)
        let linkToExtensions = directory.url.appending(path: "Code/extensions")
        try FileManager.default.createSymbolicLink(at: linkToExtensions, withDestinationURL: extensions)

        let npm = ProjectArtifacts.Skipped.filledBy(folder: "node_modules", tool: "npm")
        #expect(ProjectArtifacts.refusal(for: extensions, home: home) == .neverSearched(.hidden(".editor")))
        #expect(ProjectArtifacts.refusal(for: installed, home: home) == .neverSearched(npm))
        #expect(ProjectArtifacts.refusal(for: library, home: home) == .neverSearched(.library))
        #expect(ProjectArtifacts.refusal(for: linkToExtensions, home: home) == .neverSearched(.hidden(".editor")))
        #expect(ProjectArtifacts.refusal(for: linkInside, home: home) == nil)
        #expect(ProjectArtifacts.refusal(for: dotted, home: home) == nil)

        let scan = await ProjectArtifacts.scan(roots: [extensions])
        #expect(scan.artifacts.isEmpty)
        #expect(scan.refusedRoots.map(\.reason) == [.neverSearched(.hidden(".editor"))])
    }

    private struct Kind {
        let artifact: String
        let marker: String
        var markerIsAFolder = false
        let tool: String
        let isGeneric: Bool
        var isEnvironment = false
    }

    private func expectFound(_ kinds: [Kind]) async throws {
        for kind in kinds {
            let directory = try TemporaryDirectory()
            if kind.markerIsAFolder {
                try directory.directory("with/\(kind.marker)")
            } else {
                try directory.file("with/\(kind.marker)", bytes: 16)
            }
            try directory.file("with/README.md", bytes: 16)
            try directory.file("with/\(kind.artifact)/output.bin", bytes: 400_000)
            try directory.file("without/\(kind.artifact)/output.bin", bytes: 400_000)
            try age(directory.url, days: 60)

            let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

            let projects = found.map(\.project.lastPathComponent)
            #expect(projects == ["with"], "\(kind.artifact) was found in \(projects)")
            let artifact = found.first { $0.name == kind.artifact }
            #expect(artifact?.tool == kind.tool, "\(kind.artifact)")
            #expect(artifact?.hasGenericName == kind.isGeneric, "\(kind.artifact)")
            #expect(artifact?.isEnvironment == kind.isEnvironment, "\(kind.artifact)")
            #expect(artifact?.isRecommended == (!kind.isGeneric && !kind.isEnvironment), "\(kind.artifact)")
        }
    }

    @Test func looksInsideAFolderWithAGenericNameThatNoToolMade() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Code/public/site/package.json", bytes: 16)
        try directory.file("Code/public/site/node_modules/left-pad/index.js", bytes: 400_000)
        try directory.file("Code/shop/next.config.js", bytes: 16)
        try directory.file("Code/shop/.next/cache/data", bytes: 400_000)
        try directory.file("Code/shop/public/logo.svg", bytes: 16)
        try age(directory.url, days: 60)
        try FileManager.default.setAttributes(
            [.modificationDate: Date.now],
            ofItemAtPath: directory.url.appending(path: "Code/shop/public/logo.svg").path(percentEncoded: false)
        )

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Code")]).artifacts

        #expect(found.map(\.project.lastPathComponent).sorted() == ["shop", "site"])
        let next = try #require(found.first { $0.name == ".next" })
        #expect(next.isRecentlyActive, "a change in the project's own public folder was not counted")
    }

    @Test func findsAProjectHoweverDeepItSits() async throws {
        let directory = try TemporaryDirectory()
        let deep = "Code/Work/Clients/Acme/2025/Web/apps/site/examples/demo"
        try directory.file("\(deep)/package.json", contents: Data("{}".utf8))
        try directory.file("\(deep)/node_modules/left-pad/index.js", contents: Data("//".utf8))

        let scan = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Code")])

        #expect(scan.artifacts.map(\.project.lastPathComponent) == ["demo"])
        #expect(!scan.wasCutShort)
    }

    @Test func namesProjectsInFoldersOfTheSameNameApart() {
        let projects = [
            "/Users/me/Developer/acme/frontend", "/Users/me/Developer/globex/frontend", "/Users/me/Code/apps/web",
            "/Users/me/Code/examples/apps/web", "/Users/me/Code/site",
        ].map { URL(filePath: $0, directoryHint: .isDirectory) }

        #expect(ProjectArtifacts.names(of: projects) == [
            "acme/frontend", "globex/frontend", "Code/apps/web", "examples/apps/web", "site",
        ])
    }

    @Test func saysFirstTheReasonThatTimeDoesNotChange() {
        let project = URL(filePath: "/Users/me/Developer/App", directoryHint: .isDirectory)
        func artifact(
            _ name: String, recent: Bool = false, certain: Bool = true, generic: Bool = false,
            environment: Bool = false, heldBack: HoldBack? = nil
        ) -> ProjectArtifact {
            var artifact = ProjectArtifact(
                url: project.appending(path: name), project: project, name: name, tool: "Xcode", size: 20,
                lastActivity: .now.addingTimeInterval(recent ? -60 : -ProjectArtifacts.recentlyActive * 2),
                hasGenericName: generic, isEnvironment: environment, heldBack: heldBack
            )
            artifact.lastActivityIsCertain = certain
            return artifact
        }

        #expect(artifact(".venv", certain: false, environment: true).keptBecause == .installedPackages)
        #expect(artifact("target", recent: true, generic: true).keptBecause == .genericName)
        #expect(artifact("vendor", generic: true, environment: true, heldBack: .holdsRepository).keptBecause
            == .heldBack(.holdsRepository))
        #expect(artifact("build", recent: true).keptBecause == .changedRecently)
        #expect(artifact("build", certain: false).keptBecause == .lastChangeNotKnown)
        #expect(artifact("DerivedData").keptBecause == nil && artifact("DerivedData").isRecommended)
    }

    @Test func refusesASuggestedFolderWhoseProjectChangedSinceTheScan() async throws {
        let directory = try TemporaryDirectory()
        for project in ["app", "tool"] {
            try directory.file("Code/\(project)/package.json", bytes: 16)
            try directory.file("Code/\(project)/package-lock.json", bytes: 16)
            try directory.file("Code/\(project)/src/index.js", bytes: 16)
            try directory.file("Code/\(project)/node_modules/left-pad/index.js", bytes: 16)
        }
        try directory.file("Code/app/.venv/pyvenv.cfg", bytes: 16)
        try directory.file("Code/app/requirements.txt", bytes: 16)
        try age(directory.url, days: 60)
        let scan = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Code")])
        try FileManager.default.setAttributes(
            [.modificationDate: Date.now],
            ofItemAtPath: directory.url.appending(path: "Code/app/src/index.js").path(percentEncoded: false)
        )

        let changed = await ProjectArtifacts.changedSinceScan(scan.artifacts, among: scan.artifacts)

        #expect(scan.artifacts.filter(\.isRecommended).count == 2)
        #expect(changed.keys.map(\.lastPathComponent) == ["node_modules"])
        #expect(changed.keys.allSatisfy { $0.path(percentEncoded: false).contains("/app/") })
        #expect(changed.values.allSatisfy { $0 == .changedSinceScan })
    }

    @Test func findsWhatJavaScriptToolsBuild() async throws {
        try await expectFound([
            Kind(artifact: ".nuxt", marker: "nuxt.config.ts", tool: "Nuxt", isGeneric: false),
            Kind(artifact: ".output", marker: "nuxt.config.mjs", tool: "Nuxt", isGeneric: false),
            Kind(artifact: ".svelte-kit", marker: "svelte.config.js", tool: "SvelteKit", isGeneric: false),
            Kind(artifact: ".expo", marker: "app.json", tool: "Expo", isGeneric: false),
            Kind(artifact: ".angular", marker: "angular.json", tool: "Angular", isGeneric: false),
            Kind(artifact: ".turbo/cache", marker: "turbo.json", tool: "Turborepo", isGeneric: false),
            Kind(artifact: ".parcel-cache", marker: "package.json", tool: "Parcel", isGeneric: false),
            Kind(
                artifact: "storybook-static", marker: ".storybook", markerIsAFolder: true, tool: "Storybook",
                isGeneric: false
            ),
            Kind(artifact: "dist", marker: "vite.config.ts", tool: "Vite", isGeneric: true),
            Kind(artifact: "out", marker: "next.config.js", tool: "Next.js", isGeneric: true),
            Kind(artifact: "coverage", marker: "vitest.config.mts", tool: "Vitest", isGeneric: true),
            Kind(artifact: ".cache", marker: "gatsby-config.ts", tool: "Gatsby", isGeneric: true),
            Kind(artifact: "public", marker: "gatsby-config.js", tool: "Gatsby", isGeneric: true),
            Kind(artifact: ".trigger/tmp", marker: "trigger.config.ts", tool: "Trigger.dev", isGeneric: false),
            Kind(artifact: ".trigger/tmp-feature-login", marker: "trigger.config.ts", tool: "Trigger.dev", isGeneric: false),
            Kind(artifact: ".vercel/output", marker: ".vercel/project.json", tool: "Vercel", isGeneric: false),
            Kind(artifact: ".vercel/output", marker: "vercel.json", tool: "Vercel", isGeneric: false),
            Kind(artifact: "_site", marker: "eleventy.config.js", tool: "Eleventy", isGeneric: true),
        ])
    }

    @Test func findsWhatPythonToolsLeave() async throws {
        try await expectFound([
            Kind(artifact: ".pytest_cache", marker: "conftest.py", tool: "pytest", isGeneric: false),
            Kind(artifact: ".mypy_cache", marker: "mypy.ini", tool: "mypy", isGeneric: false),
            Kind(artifact: ".ruff_cache", marker: "ruff.toml", tool: "Ruff", isGeneric: false),
            Kind(artifact: ".pyre", marker: ".pyre_configuration", tool: "Pyre", isGeneric: false),
            Kind(artifact: ".pytype", marker: "setup.cfg", tool: "pytype", isGeneric: false),
            Kind(artifact: "htmlcov", marker: ".coveragerc", tool: "Coverage.py", isGeneric: false),
            Kind(artifact: ".tox", marker: "tox.ini", tool: "tox", isGeneric: false, isEnvironment: true),
            Kind(artifact: ".nox", marker: "noxfile.py", tool: "Nox", isGeneric: false, isEnvironment: true),
            Kind(artifact: "__pypackages__", marker: "pyproject.toml", tool: "PDM", isGeneric: false, isEnvironment: true),
            Kind(artifact: "dist", marker: "pyproject.toml", tool: "Python", isGeneric: true),
        ])
    }

    @Test func listsMesonsBuildFolderWhateverItsNameAndKeepsItsSetup() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("lib/meson.build", bytes: 16)
        try directory.file("lib/builddir/meson-private/coredata.dat", bytes: 400_000)
        try directory.file("lib/build/meson-private/coredata.dat", bytes: 400_000)
        let tag = "Signature: 8a477f597d28d172789f06886806bc55\n# This file is a cache directory tag created by meson.\n"
        try directory.file("lib/build/CACHEDIR.TAG", contents: Data(tag.utf8))
        try directory.file("lib/out/notes.txt", bytes: 400_000)
        try directory.file("lib/subprojects/zlib/meson.build", bytes: 16)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name).sorted() == ["build", "builddir"])
        #expect(found.allSatisfy { $0.tool == "Meson" && $0.heldBack == .keepsItsSetup && !$0.isRecommended })
    }

    @Test func terragruntsCacheHoldingTerraformsStateIsNeverSuggested() async throws {
        let directory = try TemporaryDirectory()
        for unit in ["local", "remote"] {
            try directory.file("\(unit)/terragrunt.hcl", bytes: 16)
            try directory.file("\(unit)/.terragrunt-cache/a/b/main.tf", bytes: 400_000)
        }
        try directory.file("local/.terragrunt-cache/a/b/terraform.tfstate", bytes: 2_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts
        let byUnit = Dictionary(uniqueKeysWithValues: found.map {
            ($0.url.deletingLastPathComponent().lastPathComponent, $0)
        })

        #expect(byUnit["local"]?.heldBack == .holdsTerraformState)
        #expect(byUnit["local"]?.isRecommended == false)
        #expect(byUnit["remote"]?.isRecommended == true)
    }

    @Test func aTaggedMesonBuildFolderOutsideItsProjectKeepsItsSetup() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("foo/meson.build", bytes: 16)
        try directory.file("build-foo/meson-private/coredata.dat", bytes: 400_000)
        let tag = "Signature: 8a477f597d28d172789f06886806bc55\n# This file is a cache directory tag created by meson.\n"
        try directory.file("build-foo/CACHEDIR.TAG", contents: Data(tag.utf8))
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == ["build-foo"])
        #expect(found.allSatisfy { $0.tool == "Meson" && $0.heldBack == .keepsItsSetup && !$0.isRecommended })
    }

    @Test func listsAstrosFolderAndKeepsItsPreferences() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("site/astro.config.mjs", bytes: 16)
        try directory.file("site/.astro/settings.json", bytes: 16)
        try directory.file("site/.astro/data-store.json", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".astro"])
        #expect(found.allSatisfy { $0.tool == "Astro" && $0.heldBack == .keepsItsSetup && !$0.isRecommended })
    }

    @Test func listsBloopsFolderAndKeepsItsWorkspaceSettings() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("app/build.sbt", bytes: 16)
        try directory.file("app/.bloop/app.json", bytes: 16)
        try directory.file("app/.bloop/bloop.settings.json", bytes: 16)
        try directory.file("app/.bloop/app/bloop-bsp-clients-classes/classes-Metals/Main.class", bytes: 400_000)
        try directory.file("lib/build.mill", bytes: 16)
        try directory.file("lib/.bloop/lib.json", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.project.lastPathComponent).sorted() == ["app", "lib"])
        #expect(found.allSatisfy { $0.name == ".bloop" && $0.tool == "Bloop" && $0.heldBack == .keepsItsSetup })
        #expect(found.allSatisfy { !$0.isRecommended })
    }

    @Test func listsRubySassCacheWhereverItRan() async throws {
        let directory = try TemporaryDirectory()
        let digest = String(repeating: "3f", count: 20)
        try directory.file("site/stylesheets/.sass-cache/\(digest)/screen.scssc", bytes: 400_000)
        try directory.file("site/stylesheets/screen.scss", bytes: 16)
        try directory.file("notes/.sass-cache/readme.txt", bytes: 400_000)
        try directory.file("other/.sass-cache/drafts/screen.scssc", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.project.lastPathComponent) == ["stylesheets"])
        #expect(found.allSatisfy { $0.name == ".sass-cache" && $0.tool == "Ruby Sass" && $0.isRecommended })
    }

    @Test func listsPDMsPackagesAndNothingInsideThem() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("app/pyproject.toml", bytes: 16)
        try directory.file("app/__pypackages__/3.13/lib/requests/__pycache__/api.cpython-313.pyc", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == ["__pypackages__"])
        #expect(found.allSatisfy { !$0.isRecommended })
    }

    @Test func findsWhatGameEnginesAndDotNetBuild() async throws {
        let unity = "ProjectSettings/ProjectVersion.txt"
        try await expectFound([
            Kind(artifact: "Library", marker: unity, tool: "Unity", isGeneric: true),
            Kind(artifact: "Temp", marker: unity, tool: "Unity", isGeneric: true),
            Kind(artifact: "Logs", marker: unity, tool: "Unity", isGeneric: true),
            Kind(artifact: "obj", marker: unity, tool: "Unity", isGeneric: true),
            Kind(artifact: "Binaries", marker: "Game.uproject", tool: "Unreal Engine", isGeneric: true),
            Kind(artifact: "Intermediate", marker: "Game.uproject", tool: "Unreal Engine", isGeneric: true),
            Kind(artifact: "DerivedDataCache", marker: "Game.uproject", tool: "Unreal Engine", isGeneric: false),
            Kind(artifact: ".godot/imported", marker: "project.godot", tool: "Godot", isGeneric: false),
            Kind(artifact: ".godot/shader_cache", marker: "project.godot", tool: "Godot", isGeneric: false),
            Kind(artifact: ".import", marker: "project.godot", tool: "Godot", isGeneric: false),
            Kind(artifact: "bin", marker: "App.csproj", tool: ".NET", isGeneric: true),
            Kind(artifact: "obj", marker: "Library.fsproj", tool: ".NET", isGeneric: true),
        ])
    }

    @Test func findsWhatOtherBuildToolsLeave() async throws {
        try await expectFound([
            Kind(artifact: "build", marker: "CMakeLists.txt", tool: "CMake", isGeneric: true),
            Kind(artifact: "build", marker: "App.xcodeproj", markerIsAFolder: true, tool: "Xcode", isGeneric: true),
            Kind(artifact: "zig-out", marker: "build.zig", tool: "Zig", isGeneric: false),
            Kind(artifact: ".zig-cache", marker: "build.zig", tool: "Zig", isGeneric: false),
            Kind(artifact: "zig-cache", marker: "build.zig", tool: "Zig", isGeneric: false),
            Kind(artifact: ".xwin-cache", marker: "Cargo.toml", tool: "xwin", isGeneric: false, isEnvironment: true),
            Kind(artifact: ".atspkg", marker: "atspkg.dhall", tool: "atspkg", isGeneric: false),
            Kind(artifact: "ats-deps", marker: "atspkg.dhall", tool: "atspkg", isGeneric: false),
            Kind(artifact: ".liquid", marker: "Main.hs", tool: "LiquidHaskell", isGeneric: false),
            Kind(artifact: ".reco-work", marker: "main.go", tool: "reco", isGeneric: false),
            Kind(artifact: "elm-stuff", marker: "elm.json", tool: "Elm", isGeneric: false),
            Kind(artifact: "elm-stuff", marker: "elm-package.json", tool: "Elm", isGeneric: false, isEnvironment: true),
            Kind(artifact: ".pulp-cache", marker: "bower.json", tool: "Pulp", isGeneric: false),
            Kind(artifact: ".pulp-cache", marker: "psc-package.json", tool: "Pulp", isGeneric: false),
            Kind(artifact: ".psc-package", marker: "psc-package.json", tool: "psc-package", isGeneric: false),
            Kind(artifact: ".spago", marker: "spago.yaml", tool: "Spago", isGeneric: false),
            Kind(artifact: ".spago", marker: "spago.dhall", tool: "Spago", isGeneric: false),
            Kind(artifact: "output", marker: "spago.yaml", tool: "PureScript", isGeneric: true),
            Kind(artifact: "output", marker: "psc-package.json", tool: "PureScript", isGeneric: true),
            Kind(artifact: "bower_components", marker: "bower.json", tool: "Bower", isGeneric: false),
            Kind(artifact: ".cxx", marker: "build.gradle.kts", tool: "Android Gradle plugin", isGeneric: false),
            Kind(artifact: ".stack-work", marker: "stack.yaml", tool: "Stack", isGeneric: false),
            Kind(artifact: "dist-newstyle", marker: "app.cabal", tool: "Cabal", isGeneric: false),
            Kind(artifact: "_build", marker: "mix.exs", tool: "Mix", isGeneric: true),
            Kind(artifact: "deps", marker: "mix.exs", tool: "Mix", isGeneric: true, isEnvironment: true),
            Kind(artifact: ".elixir_ls", marker: "mix.exs", tool: "ElixirLS", isGeneric: false),
            Kind(artifact: "lib", marker: "shard.lock", tool: "Shards", isGeneric: true, isEnvironment: true),
            Kind(artifact: "vendor", marker: "composer.json", tool: "Composer", isGeneric: true, isEnvironment: true),
            Kind(artifact: ".terragrunt-cache", marker: "terragrunt.hcl", tool: "Terragrunt", isGeneric: false),
            Kind(artifact: "_site", marker: "_config.yml", tool: "Jekyll", isGeneric: true),
            Kind(artifact: ".jekyll-cache", marker: "_config.toml", tool: "Jekyll", isGeneric: false),
            Kind(artifact: ".quarto", marker: "_quarto.yml", tool: "Quarto", isGeneric: false),
            Kind(artifact: "_site", marker: "_quarto.yaml", tool: "Quarto", isGeneric: true),
            Kind(artifact: "_book", marker: "_quarto.yml", tool: "Quarto", isGeneric: true),
            Kind(artifact: "_site", marker: "site.hs", tool: "Hakyll", isGeneric: true),
            Kind(artifact: "_cache", marker: "site.hs", tool: "Hakyll", isGeneric: true),
            Kind(artifact: "out", marker: "build.mill", tool: "Mill", isGeneric: true),
            Kind(artifact: "out", marker: "build.sc", tool: "Mill", isGeneric: true),
            Kind(artifact: "ios/Flutter/ephemeral", marker: "pubspec.yaml", tool: "Flutter", isGeneric: false),
            Kind(artifact: "macos/Flutter/ephemeral", marker: "pubspec.yaml", tool: "Flutter", isGeneric: false),
            Kind(artifact: "linux/flutter/ephemeral", marker: "pubspec.yaml", tool: "Flutter", isGeneric: false),
            Kind(artifact: "windows/flutter/ephemeral", marker: "pubspec.yaml", tool: "Flutter", isGeneric: false),
            Kind(artifact: ".ios", marker: "pubspec.yaml", tool: "Flutter", isGeneric: false),
            Kind(artifact: ".android", marker: "pubspec.yaml", tool: "Flutter", isGeneric: false),
        ])
    }

    @Test func neverListsTheResultsAQuartoProjectFroze() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("paper/_quarto.yml", bytes: 16)
        try directory.file("paper/_freeze/analysis/execute-results/html.json", bytes: 400_000)
        try directory.file("paper/.quarto/_freeze/analysis/execute-results/html.json", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".quarto"])
    }

    @Test func findsAidersTagsCacheOnlyWithItsDatabase() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("tool/main.py", bytes: 16)
        try directory.file("tool/.aider.tags.cache.v4/cache.db", bytes: 400_000)
        try directory.file("tool/.aider.chat.history.md", bytes: 16)
        try directory.file("notes/.aider.tags.cache.v3/notes.txt", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map { "\($0.project.lastPathComponent)/\($0.name)" } == ["tool/.aider.tags.cache.v4"])
        #expect(found.allSatisfy { $0.tool == "aider" && $0.isRecommended })
    }

    @Test func findsEveryBuildFolderCLionNamesForItsProfiles() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("engine/CMakeLists.txt", bytes: 16)
        try directory.file("engine/src/main.c", bytes: 16)
        try directory.file("engine/cmake-build-debug/engine", bytes: 400_000)
        try directory.file("engine/cmake-build-release-arm64/engine", bytes: 400_000)
        try directory.file("notes/cmake-build-debug/engine", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(Set(found.map { "\($0.project.lastPathComponent)/\($0.name)" }) == [
            "engine/cmake-build-debug", "engine/cmake-build-release-arm64",
        ])
        #expect(found.allSatisfy { $0.tool == "CLion" && $0.isRecommended })
    }

    @Test func findsWhatSbtBuildsBesideItsBuildFileAndInItsProjectFolder() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("service/build.sbt", bytes: 16)
        try directory.file("service/src/main/scala/Main.scala", bytes: 16)
        try directory.file("service/target/scala-3.7.3/classes/Main.class", bytes: 400_000)
        try directory.file("service/project/build.properties", bytes: 16)
        try directory.file("service/project/target/config-classes/Build.class", bytes: 400_000)
        try directory.file("notes/target/report.txt", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(Set(found.map { "\($0.project.lastPathComponent)/\($0.name)" }) == [
            "service/target", "service/project/target",
        ])
        #expect(found.allSatisfy { $0.tool == "sbt" })
    }

    @Test func offersGodotsCachesAndNeverItsExportCredentials() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("game/project.godot", bytes: 16)
        try directory.file("game/.godot/imported/icon.svg-org-example.ctex", bytes: 400_000)
        try directory.file("game/.godot/shader_cache/CanvasShaderRD/org-example.cache", bytes: 400_000)
        try directory.file("game/.godot/editor/filesystem_cache10", bytes: 16)
        try directory.file("game/.godot/export_credentials.cfg", bytes: 16)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(Set(found.map(\.name)) == [".godot/imported", ".godot/shader_cache"])
        #expect(found.allSatisfy { $0.isRecommended })
    }

    @Test func offersWhatAWSSAMBuildsAndNeverItsPipeline() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("api/template.yaml", bytes: 16)
        for part in ["build/HelloWorld/app.py", "cache/abc/app.py", "deps/abc/requests/api.py",
                     "auto-dependency-layer/HelloWorld/app.py"] {
            try directory.file("api/.aws-sam/\(part)", bytes: 400_000)
        }
        try directory.file("api/.aws-sam/pipeline/pipelineconfig.toml", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(Set(found.map(\.name)) == [
            ".aws-sam/build", ".aws-sam/cache", ".aws-sam/deps", ".aws-sam/auto-dependency-layer",
        ])
        #expect(found.allSatisfy { $0.isRecommended && $0.tool == "AWS SAM" })
    }

    @Test func findsTheBuildOfALakeProjectAndNotTheDependenciesItCloned() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("proofs/lakefile.toml", bytes: 16)
        try directory.file("proofs/Proofs/Basic.lean", bytes: 16)
        try directory.file("proofs/.lake/build/lib/lean/Proofs.olean", bytes: 400_000)
        try directory.file("proofs/.lake/packages/mathlib/lakefile.lean", bytes: 16)
        try directory.file("proofs/.lake/packages/mathlib/.lake/build/lib/lean/Mathlib.olean", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map { "\($0.project.lastPathComponent)/\($0.name)" } == ["proofs/.lake/build"])
        #expect(found.first?.tool == "Lake")
        #expect(found.first?.isRecommended == true)
    }

    @Test func findsRailsCacheInsideItsTemporaryFolderAndOnlyThere() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("shop/config/application.rb", bytes: 16)
        try directory.file("shop/app/models/order.rb", bytes: 16)
        try directory.file("shop/tmp/cache/bootsnap/load-path", bytes: 400_000)
        try directory.file("shop/tmp/pids/server.pid", bytes: 16)
        try age(directory.url, days: 60)
        try FileManager.default.setAttributes(
            [.modificationDate: Date.now],
            ofItemAtPath: directory.url.appending(path: "shop/tmp/cache/bootsnap/load-path").path(percentEncoded: false)
        )

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map { "\($0.project.lastPathComponent)/\($0.name)" } == ["shop/tmp/cache"])
        #expect(found.first?.tool == "Rails")
        #expect(found.first?.isRecommended == true, "the cache's own new files counted as work in the project")
    }

    @Test func findsAFolderItsToolTaggedAsACacheWhateverItIsCalled() async throws {
        let directory = try TemporaryDirectory()
        let tag = Data("Signature: 8a477f597d28d172789f06886806bc55\n# This file is a cache directory tag.\n".utf8)
        try directory.file("app/main.c", bytes: 16)
        try directory.file("app/scratch-cache/CACHEDIR.TAG", contents: tag)
        try directory.file("app/scratch-cache/objects/blob", bytes: 400_000)
        try directory.file("app/look-alike/CACHEDIR.TAG", contents: Data("not a tag".utf8))
        try directory.file("app/look-alike/notes.txt", bytes: 400_000)
        try directory.file("crate/Cargo.toml", bytes: 16)
        try directory.file("crate/target/CACHEDIR.TAG", contents: tag)
        try directory.file("crate/target/debug/crate", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(Set(found.map { "\($0.project.lastPathComponent)/\($0.name)" }) == ["app/scratch-cache", "crate/target"])
        let tagged = try #require(found.first { $0.name == "scratch-cache" })
        #expect(tagged.tool == nil)
        #expect(!tagged.isRecommended)
        let target = try #require(found.first { $0.name == "target" })
        #expect(target.tool == "Cargo")
        #expect(target.keptBecause == .genericName)
    }

    @Test func aFolderOnlyItsCacheTagMarksIsNeverSuggestedNorLeftOutOfBackups() async throws {
        let directory = try TemporaryDirectory()
        let tag = Data("Signature: 8a477f597d28d172789f06886806bc55\n".utf8)
        try directory.file("ml/pyproject.toml", bytes: 16)
        try directory.file("ml/checkpoints/CACHEDIR.TAG", contents: tag)
        try directory.file("ml/checkpoints/epoch-9.pt", bytes: 400_000)
        try age(directory.url, days: 60)
        try directory.file("ml/checkpoints/epoch-10.pt", bytes: 400_000)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts
        let tagged = try #require(found.first { $0.name == "checkpoints" })

        #expect(tagged.tool == nil)
        #expect(tagged.keptBecause == .heldBack(.markedOnlyByACacheTag))
        #expect(ProjectArtifacts.BackupMarks(found, excluded: [], excludedFromAbove: []).markable.isEmpty)
    }

    @Test func aUnityProjectsObjIsUnitysThoughDotNetsProjectFileSitsBesideIt() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("game/ProjectSettings/ProjectVersion.txt", bytes: 16)
        try directory.file("game/Assembly-CSharp.csproj", bytes: 16)
        try directory.file("game/obj/Debug/Assembly-CSharp.dll", bytes: 400_000)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.tool) == ["Unity"])
    }

    @Test func findsPythonsCompiledFilesOnlyWhereThatIsAllThereIs() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("tool/app.py", bytes: 16)
        try directory.file("tool/__pycache__/app.cpython-313.pyc", bytes: 400_000)
        try directory.file("notes/__pycache__/app.cpython-313.pyc", bytes: 400_000)
        try directory.file("notes/__pycache__/draft.txt", bytes: 16)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map { "\($0.project.lastPathComponent)/\($0.name)" } == ["tool/__pycache__"])
        #expect(found.first?.tool == "Python")
        #expect(found.first?.isRecommended == true)
    }

    @Test func groupsWhatIsFoundWithoutItsToolsFileUnderTheProjectAbove() async throws {
        let directory = try TemporaryDirectory()
        let tag = Data("Signature: 8a477f597d28d172789f06886806bc55\n".utf8)
        try directory.file("qlib/pyproject.toml", bytes: 16)
        try directory.file("qlib/qlib/core/gate.py", bytes: 16)
        try directory.file("qlib/qlib/core/__pycache__/gate.cpython-313.pyc", bytes: 400_000)
        try directory.file("qlib/qlib/util/text.py", bytes: 16)
        try directory.file("qlib/qlib/util/__pycache__/text.cpython-313.pyc", bytes: 400_000)
        try directory.file("qlib/tests/__pycache__/test_gate.cpython-313.pyc", bytes: 400_000)
        try directory.file("qlib/docs/scratch-cache/CACHEDIR.TAG", contents: tag)
        try directory.file("qlib/docs/scratch-cache/objects/blob", bytes: 400_000)
        try directory.file("scripts/tool.py", bytes: 16)
        try directory.file("scripts/__pycache__/tool.cpython-313.pyc", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts
        let inside = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "qlib/qlib")]).artifacts

        #expect(Dictionary(grouping: found, by: \.project.lastPathComponent).mapValues(\.count) == ["qlib": 4, "scripts": 1])
        #expect(Set(inside.map(\.project.lastPathComponent)) == ["core", "util"])
    }

    @Test func takesARepositoryOfEveryKindForTheProjectAboveWhatIsFoundInside() async throws {
        let directory = try TemporaryDirectory()
        for marker in FileSize.repositoryMarkers.sorted() {
            try directory.file("repo\(marker)/\(marker)/state", bytes: 16)
            try directory.file("repo\(marker)/lib/core/__pycache__/model.cpython-313.pyc", bytes: 400_000)
        }
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(Set(found.map(\.project.lastPathComponent)) == Set(FileSize.repositoryMarkers.map { "repo\($0)" }))
    }

    @Test func readsWhetherTheWholeProjectChangedForWhatIsFoundDeepInside() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("app/pyproject.toml", bytes: 16)
        try directory.file("app/app/core/model.py", bytes: 16)
        try directory.file("app/app/core/__pycache__/model.cpython-313.pyc", bytes: 400_000)
        try age(directory.url, days: 60)
        try directory.file("app/app/web/view.py", bytes: 16)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        let cache = try #require(found.first { $0.name == "__pycache__" })
        #expect(cache.project.lastPathComponent == "app")
        #expect(cache.isRecentlyActive)
        #expect(!cache.isRecommended)
    }

    @Test func leavesEveryArtifactInsideOutOfAProjectsLastChange() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("suite/pyproject.toml", bytes: 16)
        try directory.file("suite/core/__pycache__/model.cpython-313.pyc", bytes: 400_000)
        try directory.file("suite/core/model.py", bytes: 16)
        try directory.file("suite/plugin/pyproject.toml", bytes: 16)
        try directory.file("suite/plugin/plugin.py", bytes: 16)
        try directory.file("suite/plugin/__pycache__/plugin.cpython-312.pyc", bytes: 400_000)
        try age(directory.url, days: 60)
        try directory.file("suite/plugin/__pycache__/plugin.cpython-313.pyc", bytes: 400_000)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        let outer = try #require(found.first { $0.project.lastPathComponent == "suite" })
        #expect(!outer.isRecentlyActive)
        #expect(outer.isRecommended)
    }

    @Test func listsWhatEleventyFetchKeepsAndNeverSelectsItsGenericName() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("blog/eleventy.config.mjs", bytes: 16)
        try directory.file("blog/.cache/eleventy-fetch-0123abc", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".cache"])
        #expect(found.first?.tool == "Eleventy Fetch")
        #expect(found.first?.hasGenericName == true && found.first?.isRecommended == false)
    }

    @Test func offersTheIncrementalBuildRollupsTypeScriptPluginKeeps() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("lib/package.json", bytes: 16)
        try directory.file("lib/.rollup.cache/Users/me/lib/dist/index.js", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".rollup.cache"])
        #expect(found.first?.tool == "@rollup/plugin-typescript")
        #expect(found.first?.isRecommended == true)
    }

    @Test func offersTheCacheOlderTypeScriptBuildsForRollupKept() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("lib/package.json", bytes: 16)
        try directory.file("lib/.rpt2_cache/rpt2_9a7c/code/cache/0a1b", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".rpt2_cache"])
        #expect(found.first?.tool == "rollup-plugin-typescript2")
        #expect(found.first?.isRecommended == true)
    }

    @Test func offersWhatAnInterruptedViteSSGBuildLeft() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("site/package.json", bytes: 16)
        try directory.file("site/.vite-ssg-temp/3k2l1j0h9g/main.mjs", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".vite-ssg-temp"])
        #expect(found.first?.tool == "Vite SSG")
        #expect(found.first?.isRecommended == true)
    }

    @Test func offersTheBuildsSolidStartMakes() async throws {
        let directory = try TemporaryDirectory()
        for app in ["old", "new"] {
            try directory.file("\(app)/package.json", bytes: 16)
        }
        try directory.file("old/.solid/server/server.js", bytes: 400_000)
        try directory.file("new/.solid-start/client/.vite/manifest.json", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map { "\($0.project.lastPathComponent)/\($0.name)" }.sorted() == ["new/.solid-start", "old/.solid"])
        #expect(found.allSatisfy { $0.tool == "SolidStart" && $0.isRecommended })
    }

    @Test func offersTheCacheSWCKeepsForItsPlugins() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("web/.swcrc", bytes: 16)
        try directory.file("web/.swc/plugins/v7_macos_aarch64_0.106.0/plugin.wasm", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".swc"])
        #expect(found.first?.tool == "SWC")
        #expect(found.first?.isRecommended == true)
    }

    @Test func offersWhatPantsSaysIsSafeToDeleteInARepository() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("repo/pants.toml", bytes: 16)
        try directory.file("repo/.pants.d/workdir/pantsd/pantsd.log", bytes: 400_000)
        try directory.file("repo/dist/app.pex", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name).sorted() == [".pants.d", "dist"])
        #expect(found.allSatisfy { $0.tool == "Pants" })
        #expect(found.filter(\.isRecommended).map(\.name) == [".pants.d"])
    }

    @Test func findsWhatNextJSBuiltBesideItsSettingsInATypeScriptModule() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("shop/next.config.mts", bytes: 16)
        try directory.file("shop/.next/cache/data", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".next"])
        #expect(found.allSatisfy { $0.tool == "Next.js" })
    }

    @Test func showsWhatGoReleaserBuiltIntoDistOnlyWithItsListOfArtifacts() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("cli/.goreleaser.yaml", bytes: 16)
        try directory.file("cli/dist/artifacts.json", bytes: 16)
        try directory.file("cli/dist/cli_darwin_arm64_v8.0/cli", bytes: 400_000)
        try directory.file("tool/.config/goreleaser.yml", bytes: 16)
        try directory.file("tool/dist/artifacts.json", bytes: 16)
        try directory.file("web/goreleaser.yaml", bytes: 16)
        try directory.file("web/dist/index.html", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map { "\($0.url.deletingLastPathComponent().lastPathComponent)/\($0.name)" }.sorted() == [
            "cli/dist", "tool/dist",
        ])
        #expect(found.allSatisfy { $0.tool == "GoReleaser" && !$0.isRecommended })
    }

    @Test func offersWhatElixirsLanguageServersKeepInAProject() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("api/mix.exs", bytes: 16)
        try directory.file("api/.elixir-tools/_build/dev/lib/api/ebin/api.beam", bytes: 400_000)
        try directory.file("api/.elixir-tools/nextls.db", bytes: 400_000)
        try directory.file("api/.lexical/build/dev/lib/api/ebin/api.beam", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map { "\($0.name) \($0.tool ?? "")" }.sorted() == [".elixir-tools Next LS", ".lexical Lexical"])
        #expect(found.allSatisfy { $0.isRecommended })
    }

    @Test func offersTheBundlesTheShopifyCLIBuildsAndNeverItsCertificates() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("store/shopify.app.toml", bytes: 16)
        try directory.file("store/.shopify/deploy-bundle/manifest.json", bytes: 400_000)
        try directory.file("store/.shopify/dev-bundle/extension/dist/main.js", bytes: 400_000)
        try directory.file("store/.shopify/localhost-key.pem", bytes: 16)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name).sorted() == [".shopify/deploy-bundle", ".shopify/dev-bundle"])
        #expect(found.allSatisfy { $0.tool == "Shopify CLI" && $0.isRecommended })
    }

    @Test func listsWhatRemixAndReactRouterBuildWithoutSelectingIt() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("classic/remix.config.js", bytes: 16)
        try directory.file("classic/.cache/browser-build/meta.json", bytes: 400_000)
        try directory.file("classic/public/build/entry.client.js", bytes: 400_000)
        try directory.file("classic/build/index.js", bytes: 400_000)
        try directory.file("framework/react-router.config.ts", bytes: 16)
        try directory.file("framework/build/server/index.js", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map { "\($0.project.lastPathComponent)/\($0.name)/\($0.tool ?? "")" }.sorted() == [
            "classic/.cache/Remix", "classic/build/Remix", "classic/public/build/Remix", "framework/build/React Router",
        ])
        #expect(found.allSatisfy { $0.hasGenericName && !$0.isRecommended })
    }

    @Test func offersTheTypesReactRouterGenerates() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("web/package.json", bytes: 16)
        try directory.file("web/.react-router/types/app/+types/root.d.ts", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".react-router"])
        #expect(found.first?.tool == "React Router")
        #expect(found.first?.isRecommended == true)
    }

    @Test func offersOnlyTurborepoCacheAndNeverTheLinkToItsRemoteCache() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("mono/turbo.json", bytes: 16)
        try directory.file("mono/.turbo/config.json", contents: Data(#"{"teamId":"team_example"}"#.utf8))
        try directory.file("mono/.turbo/cache/a1b2.tar.zst", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".turbo/cache"])
    }

    @Test func offersThePackageTheServerlessFrameworkBuilds() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("api/serverless.ts", bytes: 16)
        try directory.file("api/.serverless/api.zip", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".serverless"])
        #expect(found.first?.tool == "Serverless Framework")
        #expect(found.first?.isRecommended == true)
    }

    @Test func keepsTheStateServerlessComponentsKeepsOfADeployment() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("shop/serverless.yml", bytes: 16)
        try directory.file("shop/.serverless/Template.myNextApplication.json", bytes: 16)
        try directory.file("api/serverless.yml", bytes: 16)
        try directory.file("api/.serverless/api.zip", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        let rows = Dictionary(uniqueKeysWithValues: found.map { ($0.project.lastPathComponent, $0) })
        #expect(rows["shop"]?.heldBack == .keepsWhatItDeployed)
        #expect(rows["shop"]?.isRecommended == false)
        #expect(rows["api"]?.heldBack == nil)
        #expect(rows["api"]?.isRecommended == true)
    }

    @Test func keepsTheJDKAndroidStudioChoseForAProjectsGradle() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("phone/build.gradle.kts", bytes: 16)
        try directory.file("phone/.gradle/config.properties", bytes: 16)
        try directory.file("phone/.gradle/8.9/fileHashes/fileHashes.bin", bytes: 400_000)
        try directory.file("tool/build.gradle", bytes: 16)
        try directory.file("tool/.gradle/8.9/fileHashes/fileHashes.bin", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        let rows = Dictionary(uniqueKeysWithValues: found.map { ($0.project.lastPathComponent, $0) })
        #expect(rows["phone"]?.heldBack == .keepsItsSetup)
        #expect(rows["phone"]?.isRecommended == false)
        #expect(rows["tool"]?.heldBack == nil)
        #expect(rows["tool"]?.isRecommended == true)
    }

    @Test func offersTheEnvironmentsPixiMakesAgainAndNeverItsSettings() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("science/pixi.toml", bytes: 16)
        try directory.file("science/.pixi/envs/default/conda-meta/pixi", bytes: 400_000)
        try directory.file("science/.pixi/config.toml", bytes: 16)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".pixi/envs"])
        #expect(found.first?.tool == "Pixi")
        #expect(found.first?.isRecommended == true)
    }

    @Test func offersTheClasspathCacheTheClojureCLIKeepsInAProject() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("app/deps.edn", bytes: 16)
        try directory.file("app/.cpcache/1234567890.cp", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".cpcache"])
        #expect(found.first?.tool == "Clojure CLI")
        #expect(found.first?.isRecommended == true)
    }

    @Test func offersTheCacheAutoconfsToolsShare() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("lib/configure.ac", bytes: 16)
        try directory.file("lib/autom4te.cache/output.0", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == ["autom4te.cache"])
        #expect(found.first?.tool == "Autoconf")
        #expect(found.first?.isRecommended == true)
    }

    @Test func offersTheRawCoverageNycWrites() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("app/.nycrc.json", bytes: 16)
        try directory.file("app/.nyc_output/processinfo/index.json", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name) == [".nyc_output"])
        #expect(found.first?.tool == "nyc")
        #expect(found.first?.isRecommended == true)
    }

    @Test func offersWhatDocusaurusClearRemoves() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("site/docusaurus.config.mjs", bytes: 16)
        try directory.file("site/.docusaurus/client-modules.js", bytes: 400_000)
        try directory.file("site/build/index.html", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.name).sorted() == [".docusaurus", "build"])
        #expect(found.allSatisfy { $0.tool == "Docusaurus" })
        #expect(found.filter(\.isRecommended).map(\.name) == [".docusaurus"])
    }

    @Test func offersNxsFolderOnlyWhenItHoldsWhatNxResetRemoves() async throws {
        let directory = try TemporaryDirectory()
        for project in ["reset", "plans", "cacheOnly"] {
            try directory.file("\(project)/nx.json", bytes: 16)
            try directory.file("\(project)/.nx/cache/0123/outputs/main.js", bytes: 400_000)
        }
        try directory.file("reset/.nx/workspace-data/nx.db", bytes: 400_000)
        try directory.file("plans/.nx/workspace-data/nx.db", bytes: 400_000)
        try directory.file("plans/.nx/version-plans/release.md", bytes: 16)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map { "\($0.project.lastPathComponent)/\($0.name)" } == ["reset/.nx"])
        #expect(found.first?.tool == "Nx")
        #expect(found.first?.isRecommended == true)
    }

    @Test func findsAVirtualEnvironmentUnderAGenericNameOnlyByItsOwnFile() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("app/pyproject.toml", bytes: 16)
        try directory.file("app/env/pyvenv.cfg", bytes: 16)
        try directory.file("app/env/lib/site.py", bytes: 400_000)
        try directory.file("other/pyproject.toml", bytes: 16)
        try directory.file("other/env/production.env", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(found.map(\.project.lastPathComponent) == ["app"])
        let environment = try #require(found.first)
        #expect(environment.isEnvironment && environment.hasGenericName && !environment.isRecommended)
    }

    private func age(_ url: URL, days: Int) throws {
        let date = Date.now.addingTimeInterval(-Double(days) * 24 * 60 * 60)
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { return }
        for case let item as URL in enumerator {
            try FileManager.default.setAttributes(
                [.modificationDate: date],
                ofItemAtPath: item.path(percentEncoded: false)
            )
        }
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path(percentEncoded: false))
    }

    /// A `node_modules` folder with no `package.json` beside it is the user's own folder, not an artifact.
    @Test func findsAnArtifactOnlyBesideTheFileThatMakesIt() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Projects/site/package.json", bytes: 16)
        try directory.file("Projects/site/package-lock.json", bytes: 16)
        try directory.file("Projects/site/node_modules/left-pad/index.js", bytes: 400_000)
        try directory.file("Projects/notes/node_modules/photos/holiday.jpg", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")]).artifacts

        #expect(found.map(\.project.lastPathComponent) == ["site"])
        #expect(found.first?.name == "node_modules")
        #expect(found.first?.tool == "npm")
        #expect(try #require(found.first?.size) >= 400_000)
        #expect(found.first?.isRecommended == true)
    }

    @Test func carthageOffersItsBuildAndNeverItsCheckouts() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Projects/app/Cartfile", bytes: 16)
        try directory.file("Projects/app/Carthage/Build/Dep.xcframework/Info.plist", bytes: 16)
        try directory.file("Projects/app/Carthage/Checkouts/Dep/Sources/Dep.swift", bytes: 16)
        try directory.file("Projects/kit/Cartfile", bytes: 16)
        try directory.file("Projects/kit/Carthage/Checkouts/Dep/.git", bytes: 16)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")]).artifacts

        #expect(found.map { "\($0.project.lastPathComponent)/\($0.name)" } == ["app/Carthage/Build"])
        #expect(found.first?.isRecommended == true)
    }

    /// What may exist nowhere else is never selected: a repository, or a wallet. A repository inside a folder its
    /// tool tags as a cache is the tool's own clone, which it makes again, as Swift Package Manager does for `.build`;
    /// a key is never made again, so Cargo's tag on `target` does not cover a Solana program's key inside it.
    @Test func anArtifactHoldingARepositoryOrAWalletIsNotSelected() async throws {
        let directory = try TemporaryDirectory()
        let tag = Data("Signature: 8a477f597d28d172789f06886806bc55\n# a cache directory tag\n".utf8)
        try directory.file("Projects/site/package.json", bytes: 16)
        try directory.file("Projects/site/node_modules/coin/wallet.dat", bytes: 16)
        try directory.file("Projects/tool/Package.swift", bytes: 16)
        try directory.file("Projects/tool/.build/CACHEDIR.TAG", contents: tag)
        try directory.file("Projects/tool/.build/checkouts/dep/.git/HEAD", bytes: 16)
        try directory.file("Projects/old/Package.swift", bytes: 16)
        try directory.file("Projects/old/.build/CACHEDIR.TAG", contents: Data("not a tag".utf8))
        try directory.file("Projects/old/.build/checkouts/dep/.git/HEAD", bytes: 16)
        try directory.file("Projects/program/Cargo.toml", bytes: 16)
        try directory.file("Projects/program/target/CACHEDIR.TAG", contents: tag)
        try directory.file("Projects/program/target/deploy/vault-keypair.json", bytes: 16)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")]).artifacts

        let reasons = found.map { "\($0.project.lastPathComponent): \($0.heldBack.map(\.rawValue) ?? "none")" }.sorted()
        #expect(reasons == ["old: holdsRepository", "program: holdsAWallet", "site: holdsAWallet", "tool: none"])
        #expect(found.filter(\.isRecommended).map(\.project.lastPathComponent) == ["tool"])
    }

    @Test func aTaggedPythonEnvironmentIsAnEnvironmentWhateverItIsCalledAndKeepsItsClones() async throws {
        let directory = try TemporaryDirectory()
        let tag = Data("Signature: 8a477f597d28d172789f06886806bc55\n# created by virtualenv automatically\n".utf8)
        for (project, file, environment) in [
            ("scripts", "main.py", ".venv"), ("api", "requirements.txt", ".env"), ("app", "pyproject.toml", ".venv"),
        ] {
            try directory.file("Projects/\(project)/\(file)", bytes: 16)
            try directory.file("Projects/\(project)/\(environment)/CACHEDIR.TAG", contents: tag)
            try directory.file("Projects/\(project)/\(environment)/pyvenv.cfg", bytes: 16)
        }
        try directory.file("Projects/app/.venv/src/mylib/.git/HEAD", bytes: 16)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")]).artifacts

        let rows = Dictionary(uniqueKeysWithValues: found.map { ("\($0.project.lastPathComponent)/\($0.name)", $0) })
        for row in ["scripts/.venv", "api/.env"] {
            #expect(rows[row]?.isEnvironment == true, "\(row)")
            #expect(rows[row]?.tool == "Python", "\(row)")
            #expect(rows[row]?.isRecommended == false, "\(row)")
        }
        #expect(rows["app/.venv"]?.heldBack == .holdsRepository)
        #expect(ProjectArtifacts.BackupMarks(found, excluded: [], excludedFromAbove: []).markable.isEmpty)
    }

    @Test func aPythonEnvironmentBesideItsProjectIsOneWhateverItIsCalled() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Projects/api/requirements.txt", bytes: 16)
        for environment in ["venv311", ".venv-3.12", "py312"] {
            try directory.file("Projects/api/\(environment)/pyvenv.cfg", bytes: 16)
            try directory.file("Projects/api/\(environment)/lib/python3.12/site-packages/x/__init__.py", bytes: 16)
        }
        try directory.file("Projects/api/data/notes.txt", bytes: 16)
        try directory.file("Projects/notes/py312/pyvenv.cfg", bytes: 16)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")]).artifacts

        let rows = Dictionary(uniqueKeysWithValues: found.map { ("\($0.project.lastPathComponent)/\($0.name)", $0) })
        #expect(Set(rows.keys) == ["api/venv311", "api/.venv-3.12", "api/py312", "notes/py312"])
        for row in rows.values {
            #expect(row.isEnvironment && row.tool == "Python" && !row.isRecommended, "\(row.name)")
        }
    }

    @Test func anEnvironmentWithNoProjectBesideItIsOneRowNotItsPackages() async throws {
        let directory = try TemporaryDirectory()
        for (environment, mark) in [("scripts/env", "pyvenv.cfg"), ("notebooks/env", "conda-meta/history")] {
            try directory.file("Projects/\(environment)/\(mark)", bytes: 16)
            for package in ["pip", "pip/_internal", "setuptools"] {
                try directory.file(
                    "Projects/\(environment)/lib/python3.12/site-packages/\(package)/__pycache__/a.cpython-312.pyc",
                    bytes: 16
                )
            }
        }
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")]).artifacts

        #expect(Set(found.map { "\($0.project.lastPathComponent)/\($0.name)" }) == ["scripts/env", "notebooks/env"])
        #expect(found.allSatisfy { $0.isEnvironment && !$0.isRecommended })
    }

    @Test func aFolderGitTracksIsListedAndNeverSelected() async throws {
        let directory = try TemporaryDirectory()
        let git = try await GitFixture(home: directory.url.appending(path: "home"))
        for name in ["Tracked", "Ignored"] {
            try directory.file("Code/\(name)/Podfile")
            try directory.file("Code/\(name)/Pods/Foo/Foo.m")
            try directory.file("Code/\(name)/src/App.swift")
        }
        try directory.file("Code/Ignored/.gitignore", contents: Data("Pods/\n".utf8))
        for name in ["Tracked", "Ignored"] {
            let project = directory.url.appending(path: "Code/\(name)", directoryHint: .isDirectory)
            try await git.run("init", "-q", in: project)
            try await git.run("add", "-A", in: project)
        }
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Code")]).artifacts

        let reasons = found.map { "\($0.project.lastPathComponent): \($0.heldBack.map(\.rawValue) ?? "none")" }.sorted()
        #expect(reasons == ["Ignored: none", "Tracked: trackedByGit"])
        #expect(found.filter(\.isRecommended).map(\.project.lastPathComponent) == ["Ignored"])
    }

    @Test(.permissionsHold) func whatGitTracksIsNotKnownWhileItsIndexCannotBeRead() async throws {
        let directory = try TemporaryDirectory()
        let git = try await GitFixture(home: directory.url.appending(path: "home"))
        try directory.file("Code/App/Podfile")
        try directory.file("Code/App/Pods/Foo/Foo.m")
        let project = directory.url.appending(path: "Code/App", directoryHint: .isDirectory)
        try await git.run("init", "-q", in: project)
        try await git.run("add", "Podfile", in: project)
        try age(directory.url, days: 60)
        let index = project.appending(path: ".git/index")
        try directory.setPermissions(0, of: index)
        defer { try? directory.setPermissions(0o644, of: index) }

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Code")]).artifacts

        let pods = try #require(found.first)
        #expect(pods.heldBack == .gitTrackingNotKnown)
        #expect(!pods.isRecommended)
    }

    @Test func whatGitTracksIsNotKnownYetWhileItsIndexTakesTooLong() async throws {
        let directory = try TemporaryDirectory()
        let git = try await GitFixture(home: directory.url.appending(path: "home"))
        try directory.file("Code/App/Podfile")
        try directory.file("Code/App/Pods/Foo/Foo.m")
        let project = directory.url.appending(path: "Code/App", directoryHint: .isDirectory)
        try await git.run("init", "-q", in: project)
        try await git.run("add", "Podfile", in: project)
        try age(directory.url, days: 60)
        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Code")]).artifacts
        let pods = try #require(found.first)
        #expect(pods.heldBack == nil)
        let unanswered = DispatchSemaphore(value: 0)
        defer { unanswered.signal() }

        let held = await ProjectArtifacts.holdingBackWhatGitTracks([pods], within: 0.05) { _ in
            unanswered.wait()
            return nil
        }

        #expect(held.first?.heldBack == .gitTrackingNotReadInTime)
        #expect(held.first?.isRecommended == false)
    }

    /// A large `node_modules` is the folder most likely to run out of time. Its size is then unknown, not zero,
    /// so it is listed first and never selected for the user.
    @Test func anArtifactThatDidNotAnswerInTimeIsNotReadAsEmpty() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Projects/site/package.json", bytes: 16)
        try directory.file("Projects/site/node_modules/left-pad/index.js", bytes: 400_000)
        try directory.file("Projects/tool/Package.swift", bytes: 16)
        try directory.file("Projects/tool/.build/debug/tool", bytes: 800_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Projects")], exclusions: .none) { url in
            url.lastPathComponent == "node_modules" ? nil : await FileSize.contents(of: url)
        }.artifacts

        #expect(found.map(\.name) == ["node_modules", ".build"])
        #expect(found.first?.size == nil)
        #expect(found.first?.isRecommended == false, "what Peel could not measure is never selected for the user")
        #expect(found.last?.isRecommended == true)
        #expect(try #require(found.last?.size) >= 800_000)
    }

    @Test func showsGenericNamesButNeverSelectsThem() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("rust/Cargo.toml", bytes: 16)
        try directory.file("rust/target/debug/app", bytes: 400_000)
        try directory.file("swift/Package.swift", bytes: 16)
        try directory.file("swift/.build/debug/app", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts
        let target = try #require(found.first { $0.name == "target" })
        let build = try #require(found.first { $0.name == ".build" })

        #expect(target.hasGenericName)
        #expect(!target.isRecommended)
        #expect(!build.hasGenericName)
        #expect(build.isRecommended)
    }

    @Test func leavesProjectsAloneWhileSomeoneIsWorkingInThem() async throws {
        let directory = try TemporaryDirectory()
        for project in ["live", "old"] {
            try directory.file("\(project)/package.json", bytes: 16)
            try directory.file("\(project)/package-lock.json", bytes: 16)
            try directory.file("\(project)/node_modules/dep/index.js", bytes: 400_000)
        }
        try age(directory.url, days: 60)
        try directory.file("live/src/main.js", bytes: 16)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts
        let live = try #require(found.first { $0.project.lastPathComponent == "live" })
        let old = try #require(found.first { $0.project.lastPathComponent == "old" })

        #expect(live.isRecentlyActive)
        #expect(!live.isRecommended)
        #expect(!old.isRecentlyActive)
        #expect(old.isRecommended)
    }

    /// Walking into `node_modules` would find thousands of nested copies and make the scan very slow.
    @Test func neverWalksIntoAnArtifactItAlreadyFound() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("app/package.json", bytes: 16)
        try directory.file("app/node_modules/dep/package.json", bytes: 16)
        try directory.file("app/node_modules/dep/node_modules/inner/index.js", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts
        #expect(found.count == 1)
        #expect(found.first?.url.path(percentEncoded: false).hasSuffix("/app/node_modules") == true)
    }

    @Test func honorsExclusions() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("app/package.json", bytes: 16)
        let modules = try directory.directory("app/node_modules")
        try directory.file("app/node_modules/dep/index.js", bytes: 400_000)
        try age(directory.url, days: 60)

        #expect(
            await ProjectArtifacts.scan(roots: [directory.url], exclusions: Exclusions(paths: [modules]))
                .artifacts.isEmpty
        )
        #expect(await ProjectArtifacts.scan(roots: [directory.url]).artifacts.count == 1)
    }

    /// A hidden folder is a tool's own store. `~/.npm` alone can hold thousands of `node_modules`, and those
    /// belong to the Developer page.
    @Test func neverLooksInsideAHiddenFolder() async throws {
        let directory = try TemporaryDirectory()
        try directory.file(".npm/_npx/abc/package.json", bytes: 16)
        try directory.file(".npm/_npx/abc/node_modules/dep/index.js", bytes: 400_000)
        try directory.file("work/app/package.json", bytes: 16)
        try directory.file("work/app/node_modules/dep/index.js", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts
        #expect(found.map(\.project.lastPathComponent) == ["app"])
    }

    /// A virtual environment holds installed packages, not build output, so it is never selected for the user.
    @Test func showsVirtualEnvironmentsButNeverSelectsThem() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("py/pyproject.toml", bytes: 16)
        try directory.file("py/.venv/lib/python/site.py", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts
        let venv = try #require(found.first)
        #expect(venv.isEnvironment)
        #expect(!venv.hasGenericName)
        #expect(!venv.isRecommended)
    }

    /// `.terraform` keeps the selected workspace and the last backend configuration, which `terraform init`
    /// does not bring back.
    @Test func showsTerraformsFolderButNeverSelectsIt() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("infra/main.tf", bytes: 16)
        try directory.file("infra/.terraform/providers/registry/plugin", bytes: 400_000)
        try age(directory.url, days: 60)

        let found = try #require(await ProjectArtifacts.scan(roots: [directory.url]).artifacts.first)

        #expect(found.name == ".terraform")
        #expect(found.isEnvironment)
        #expect(!found.isRecommended)
    }

    /// Without a reason, the page would say "Nothing Built Here" about a folder it never searched.
    @Test func saysWhyAFolderCannotBeSearched() throws {
        let directory = try TemporaryDirectory()
        let home = URL(filePath: "/Users/x", directoryHint: .isDirectory)

        #expect(ProjectArtifacts.refusal(for: home, home: home) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/Volumes/Disk"), home: home) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/Code"), home: home) == .inTheCloud(.cloud))
        #expect(ProjectArtifacts.refusal(for: directory.url.appending(path: "nothing-here"), home: home) == .unreachable(.gone))
        #expect(ProjectArtifacts.refusal(for: try directory.directory("Code"), home: home) == nil)

        // The same folders under other spellings that macOS also accepts.
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/users/x"), home: home) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/System/Volumes/Data/Users/x"), home: home) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/System/Volumes/Data"), home: home) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: home.appending(path: "Library/CLOUDSTORAGE/Dropbox"), home: home) == .inTheCloud(.cloud))
    }

    /// A cloud folder is known by its place, never by a name that only begins like one. What is inside an app or
    /// another package belongs to it, as an Electron app keeps `package.json` beside `node_modules` in its bundle.
    @Test func refusesACloudFolderByItsPlaceAndAPackageByWhatItIs() throws {
        let directory = try TemporaryDirectory()
        let home = URL(filePath: "/Users/x", directoryHint: .isDirectory)
        let kit = try directory.directory("Code/Library/CloudStorageKit")
        try directory.file("Sample.app/Contents/Resources/app/package.json")
        let app = directory.url.appending(path: "Sample.app", directoryHint: .isDirectory)

        #expect(ProjectArtifacts.refusal(for: kit, home: home) == .neverSearched(.library))
        #expect(ProjectArtifacts.refusal(for: app, home: home) == .inAPackage)
        #expect(ProjectArtifacts.refusal(for: app.appending(path: "Contents/Resources/app"), home: home) == .inAPackage)
    }

    @Test func namesAFolderThatMacOSOrEveryAccountUsesForWhatItIs() {
        let home = URL(filePath: "/Users/x", directoryHint: .isDirectory)
        let folders = [
            "/Applications", "/Library", "/opt", "/Users", "/Users/Shared", "/users/shared",
            "/System/Volumes/Data/Users/Shared", "/System/Volumes/Data/Applications",
        ]

        for folder in folders {
            #expect(ProjectArtifacts.refusal(for: URL(filePath: folder), home: home) == .systemFolder, "\(folder)")
        }
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/"), home: home) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/Users/someone"), home: home) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/System/Volumes/Data/Users/x"), home: home) == .tooBroad)
    }

    @Test func aProjectALaunchJobRunsFromOrInKeepsItsArtifacts() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Code/tool/Package.swift")
        try directory.file("Code/tool/.build/release/tool", bytes: 16)
        try directory.file("Code/web/package.json")
        try directory.file("Code/web/server.js")
        try directory.file("Code/web/node_modules/left-pad/index.js", bytes: 16)
        try directory.file("Code/free/package.json")
        try directory.file("Code/free/package-lock.json")
        try directory.file("Code/free/node_modules/left-pad/index.js", bytes: 16)
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory)
        let agents = try directory.directory("LaunchAgents")
        func job(_ label: String, _ keys: [String: Any]) throws {
            let plist = keys.merging(["Label": label]) { $1 }
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: agents.appending(path: "\(label).plist"))
        }
        try job("org.example.tool", ["ProgramArguments": [code.appending(path: "tool/.build/release/tool").path]])
        try job("org.example.web", [
            "ProgramArguments": ["/usr/bin/env", "node", "server.js"],
            "WorkingDirectory": code.appending(path: "web").path,
        ])
        try job("org.example.elsewhere", [
            "Program": "/usr/bin/true", "EnvironmentVariables": ["PATH": "/usr/bin:/bin"],
        ])
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(
            roots: [code], exclusions: .none, measure: LeftoverScanner.walk, jobFolders: [(agents, directory.url)]
        ).artifacts

        let held = Dictionary(uniqueKeysWithValues: found.map { ($0.project.lastPathComponent, $0.heldBack) })
        #expect(held == ["tool": .usedByALaunchJob, "web": .usedByALaunchJob, "free": nil])
    }

    @Test func aProjectAProgramRunsFromRightNowKeepsItsArtifacts() async throws {
        let directory = try TemporaryDirectory()
        for name in ["web", "free"] {
            try directory.file("Code/\(name)/package.json")
            try directory.file("Code/\(name)/package-lock.json")
            try directory.file("Code/\(name)/node_modules/left-pad/index.js", bytes: 16)
        }
        let server = try directory.runningProgram("Code/web/scripts/serve")
        defer { server.terminate() }
        try age(directory.url, days: 60)
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory)

        let found = await ProjectArtifacts.scan(
            roots: [code], exclusions: .none, measure: LeftoverScanner.walk, jobFolders: []
        ).artifacts

        let held = Dictionary(uniqueKeysWithValues: found.map { ($0.project.lastPathComponent, $0.heldBack) })
        #expect(held == ["web": .usedByARunningProgram, "free": nil])
    }

    @Test func packagesInstalledWithNoLockfileAreLeftForYou() async throws {
        let directory = try TemporaryDirectory()
        for (project, lockfile) in [("locked", "package-lock.json"), ("loose", nil), ("bunny", "bun.lock")] {
            try directory.file("Code/\(project)/package.json")
            if let lockfile { try directory.file("Code/\(project)/\(lockfile)") }
            try directory.file("Code/\(project)/node_modules/left-pad/index.js", bytes: 16)
        }
        try directory.file("Code/mono/package.json")
        try directory.file("Code/mono/pnpm-workspace.yaml")
        try directory.file("Code/mono/pnpm-lock.yaml")
        try directory.file("Code/mono/packages/app/package.json")
        try directory.file("Code/mono/packages/app/node_modules/left-pad/index.js", bytes: 16)
        try age(directory.url, days: 60)
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory)

        let found = await ProjectArtifacts.scan(
            roots: [code], exclusions: .none, measure: LeftoverScanner.walk, jobFolders: []
        ).artifacts

        let held = Dictionary(uniqueKeysWithValues: found.map { ($0.project.lastPathComponent, $0.heldBack) })
        #expect(held == ["locked": nil, "loose": .installedWithoutALockfile, "bunny": nil, "app": nil])
    }

    @Test func aLockfileAboveCountsOnlyInTheFolderOfADeclaredWorkspace() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Code/package.json", contents: Data(#"{ "name": "code" }"#.utf8))
        try directory.file("Code/package-lock.json")
        try directory.file("Code/node_modules/left-pad/index.js", bytes: 16)
        let roots = [
            "npm": ("package.json", #"{ "workspaces": ["packages/*"] }"#, "package-lock.json"),
            "pnpm": ("pnpm-workspace.yaml", "packages:\n  - packages/*\n", "pnpm-lock.yaml"),
            "deno": ("deno.jsonc", "// members\n{ \"workspace\": [\"./packages/web\"] }", "deno.lock"),
        ]
        for (root, (declaration, text, lockfile)) in roots {
            try directory.file("Code/\(root)/\(declaration)", contents: Data(text.utf8))
            try directory.file("Code/\(root)/\(lockfile)")
            try directory.file("Code/\(root)/packages/web/package.json")
            try directory.file("Code/\(root)/packages/web/node_modules/left-pad/index.js", bytes: 16)
        }
        try directory.file("Code/stray/package.json")
        try directory.file("Code/stray/node_modules/left-pad/index.js", bytes: 16)
        try age(directory.url, days: 60)
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory)

        let found = await ProjectArtifacts.scan(
            roots: [code], exclusions: .none, measure: LeftoverScanner.walk, jobFolders: []
        ).artifacts

        let held = Dictionary(uniqueKeysWithValues: found.map { (ProjectArtifacts.key(of: $0.project), $0.heldBack) })
        let path = { (folder: String) in
            ProjectArtifacts.key(of: code.appending(path: folder, directoryHint: .isDirectory))
        }
        #expect(held[path("stray")] == .some(.installedWithoutALockfile))
        #expect(held[ProjectArtifacts.key(of: code)] == .some(nil))
        for root in roots.keys { #expect(held[path("\(root)/packages/web")] == .some(nil), "\(root)") }
    }

    @Test func aLaunchJobThatStartsItsProjectThroughAShellKeepsItsArtifacts() async throws {
        let directory = try TemporaryDirectory()
        let named = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "juliet", "kilo"]
        let others = ["golf", "hotel", "web"]
        for name in named + others {
            try directory.file("Code/\(name)/package.json")
            try directory.file("Code/\(name)/package-lock.json")
            try directory.file("Code/\(name)/node_modules/left-pad/index.js", bytes: 16)
        }
        try directory.file("Code/kilo/bin/serve")
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory).path(percentEncoded: false)
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "Link"), withDestinationURL: URL(filePath: code)
        )
        let agents = try directory.directory("LaunchAgents")
        let daemons = try directory.directory("LaunchDaemons")
        func job(_ label: String, in folder: URL, _ keys: [String: Any]) throws {
            let plist = keys.merging(["Label": label]) { $1 }
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: folder.appending(path: "\(label).plist"))
        }
        let shells = [
            ("alpha", ["/bin/sh", "-c", "cd \(code)alpha && npm start"]),
            ("bravo", ["/bin/zsh", "-lc", "exec \(code)bravo/run.sh"]),
            ("charlie", ["/bin/bash", "-lc", "cd ~/Code/charlie && npm start"]),
            ("delta", ["/bin/sh", "-c", "cd \"$HOME/Code/delta\" && ./run"]),
            ("echo", ["/bin/sh", "-c", "NODE_ENV=production /usr/local/bin/node \(code)echo/server.js"]),
            ("web2", ["/bin/sh", "-c", "cd \(code)web2 && npm start"]),
        ]
        for (name, arguments) in shells {
            try job("org.example.\(name)", in: agents, ["ProgramArguments": arguments])
        }
        try job("org.example.foxtrot", in: agents, [
            "ProgramArguments": ["/usr/bin/env", "node", "foxtrot/server.js"], "WorkingDirectory": code,
        ])
        try job("org.example.hotel", in: agents, [
            "ProgramArguments": ["/usr/bin/env", "node", "server.js"], "WorkingDirectory": "~/Code/hotel",
        ])
        try job("org.example.name", in: agents, ["ProgramArguments": ["/usr/local/bin/serve", "--name=web"]])
        try job("org.example.kilo", in: agents, [
            "ProgramArguments": [directory.url.appending(path: "Link/kilo/bin/serve").path(percentEncoded: false)],
        ])
        try job("org.example.juliet", in: daemons, ["ProgramArguments": ["/bin/sh", "-c", "exec \(code)juliet/serve"]])
        try job("org.example.golf", in: daemons, ["ProgramArguments": ["/bin/sh", "-c", "cd ~/Code/golf && make"]])
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(
            roots: [URL(filePath: code)], exclusions: .none, measure: LeftoverScanner.walk,
            jobFolders: [(agents, directory.url), (daemons, nil)]
        ).artifacts

        let held = Dictionary(uniqueKeysWithValues: found.map { ($0.project.lastPathComponent, $0.heldBack) })
        let expected = (named + others).map { ($0, named.contains($0) ? HoldBack.usedByALaunchJob : nil) }
        #expect(held == Dictionary(uniqueKeysWithValues: expected))
    }

    @Test func aLaunchJobNamesAProjectByAnArgumentOrItsEnvironment() throws {
        let job = ProjectArtifacts.LaunchJob(try #require(JobDefinition([
            "Label": "org.example.job",
            "ProgramArguments": ["/usr/bin/env", "--config=/Users/x/app/config.json", "relative/path"],
            "EnvironmentVariables": ["NODE_PATH": "/opt/lib:/Users/x/tools/node_modules", "MODE": "production"],
        ])), home: nil)
        func names(_ path: String) -> Bool { job.names(.init(path)) }

        #expect(names("/Users/x/app") && names("/Users/x/tools") && names("/opt/lib"))
        #expect(!names("/Users/x/ap") && !names("/Users/x/relative") && !names("/Users/x/production"))
    }

    @Test func eachArtifactWaitsWhileTheLaunchJobsWereNotReadInTime() {
        func artifact(_ path: String, heldBack: HoldBack? = nil) -> ProjectArtifact {
            let url = URL(filePath: path, directoryHint: .isDirectory)
            return ProjectArtifact(
                url: url, project: url.deletingLastPathComponent(), name: url.lastPathComponent, tool: "npm", size: 20,
                lastActivity: nil, hasGenericName: false, isEnvironment: false, heldBack: heldBack
            )
        }
        let artifacts = [
            artifact("/Users/x/Code/app/node_modules"), artifact("/Users/x/Code/kit/Pods", heldBack: .trackedByGit),
        ]

        let held = ProjectArtifacts.holdingBackWhatLaunchJobsUse(artifacts, jobs: nil).map(\.heldBack)

        #expect(held == [.launchJobsNotReadInTime, .trackedByGit])
    }

    @Test func anArtifactAProgramHoldsIsLeftForYou() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Code/tool/Package.swift")
        try directory.file("Code/tool/.build/release/tool", bytes: 16)
        try directory.file("Code/free/package.json")
        try directory.file("Code/free/package-lock.json")
        try directory.file("Code/free/node_modules/left-pad/index.js", bytes: 16)
        try age(directory.url, days: 60)
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory)
        let tool = code.appending(path: "tool/.build/release/tool")
        let running = PathPattern.canonical(tool).path(percentEncoded: false)

        let found = await ProjectArtifacts.scan(
            roots: [code], exclusions: .none, measure: LeftoverScanner.walk, jobFolders: [],
            readOpenFiles: { OpenFiles(holdingOpen: [running]) }
        ).artifacts

        let held = Dictionary(uniqueKeysWithValues: found.map { ($0.project.lastPathComponent, $0.heldBack) })
        #expect(held == ["tool": .openInAProgram, "free": nil])
    }

    @Test func holdsBackWhatIsInTheFolderEveryAccountShares() {
        func artifact(_ path: String, heldBack: HoldBack? = nil) -> ProjectArtifact {
            let url = URL(filePath: path, directoryHint: .isDirectory)
            return ProjectArtifact(
                url: url, project: url.deletingLastPathComponent(), name: url.lastPathComponent, tool: "npm", size: 20,
                lastActivity: nil, hasGenericName: false, isEnvironment: false, heldBack: heldBack
            )
        }
        let artifacts = [
            artifact("/Users/Shared/Projects/app/node_modules"),
            artifact("/System/Volumes/Data/Users/Shared/Projects/web/node_modules"),
            artifact("/Users/x/Code/app/node_modules"),
            artifact("/Users/Shared/Projects/kit/Pods", heldBack: .trackedByGit),
        ]

        let held = ProjectArtifacts.holdingBackWhatIsShared(artifacts).map(\.heldBack)

        #expect(held == [.sharedWithEveryone, .sharedWithEveryone, nil, .trackedByGit])
    }

    @Test(.everySyncAppOnThisMac) func aChosenFolderThatIsALinkToASyncedFolderIsRefusedHoweverItIsWritten() throws {
        let directory = try TemporaryDirectory()
        let synced = try directory.directory("Synced")
        try directory.directory("Synced/.stfolder")
        let place = directory.url.appending(path: "Link")
        try FileManager.default.createSymbolicLink(at: place, withDestinationURL: synced)
        let home = try directory.directory("home")

        for hint in [URL.DirectoryHint.isDirectory, .notDirectory] {
            let link = directory.url.appending(path: "Link", directoryHint: hint)
            guard case .inTheCloud(.app(.syncthing, _))? = ProjectArtifacts.refusal(for: link, home: home) else {
                Issue.record("\(link.path(percentEncoded: false)) is searched though it leads to a synced folder")
                continue
            }
        }
    }

    @Test func refusesRootsThatAreTooBroadOrNotOurs() {
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/")) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/Users")) == .systemFolder)
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/Users/x/Library/Mobile Documents/com~apple~Pages")) == .inTheCloud(.cloud))
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/Users/x/Library/CloudStorage/Dropbox")) == .inTheCloud(.cloud))
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/Users/x/does-not-exist")) == .unreachable(.gone))
        let disk = "NoSuchDisk-\(UUID().uuidString)"
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/Volumes/\(disk)/Code")) == .unreachable(.diskNotConnected(disk)))
    }


    @Test(.noSyncAppOnThisMac) func searchesWhatASyncAppThatIsGoneLeftItsMarkerIn() async throws {
        let directory = try TemporaryDirectory()
        for project in ["Code/kept", "Code/synced", "Shared/app"] {
            try directory.file("\(project)/package.json")
            try directory.file("\(project)/node_modules/left/index.js")
        }
        try directory.directory("Code/synced/.stfolder")
        try directory.file("Shared/.megaignore")
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory)
        let shared = directory.url.appending(path: "Shared/app", directoryHint: .isDirectory)

        let scan = await ProjectArtifacts.scan(roots: [code, shared])

        #expect(scan.artifacts.map(\.project.lastPathComponent).sorted() == ["app", "kept", "synced"])
        #expect(scan.refusedRoots.isEmpty)
    }

    @Test(.everySyncAppOnThisMac) func leavesWhatASyncAppKeepsInStep() async throws {
        let directory = try TemporaryDirectory()
        for project in ["Code/kept", "Code/synced", "Shared/app"] {
            try directory.file("\(project)/package.json")
            try directory.file("\(project)/node_modules/left/index.js")
        }
        try directory.directory("Code/synced/.stfolder")
        try directory.file("Shared/.megaignore")
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory)
        let shared = directory.url.appending(path: "Shared/app", directoryHint: .isDirectory)

        let scan = await ProjectArtifacts.scan(roots: [code, shared])

        #expect(scan.artifacts.map(\.project.lastPathComponent) == ["kept"])
        // A chosen folder is judged where it leads, so its marker is named as the kernel names it.
        let mega = SyncKeeper.app(
            .mega, marker: PathPattern.canonical(directory.url).appending(path: "Shared/.megaignore")
        )
        #expect(scan.refusedRoots.first?.reason == .inTheCloud(mega))
        #expect(scan.refusedRoots.map(\.url.lastPathComponent) == ["app", "synced"])
        guard case .inTheCloud(.app(let app, let marker))? = scan.refusedRoots.last?.reason else {
            Issue.record("Syncthing's folder is named with its app and its marker")
            return
        }
        #expect(app == .syncthing)
        #expect(marker.path(percentEncoded: false).hasSuffix("Code/synced/.stfolder"))
    }

    @Test func aFolderGoneDuringTheScanIsNamedAsOneThatCouldNotBeSearched() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Disk/app/package.json")
        try directory.file("Disk/app/node_modules/left/index.js")
        try directory.file("Code/app/package.json")
        try directory.file("Code/app/node_modules/left/index.js")
        let disk = directory.url.appending(path: "Disk", directoryHint: .isDirectory)
        let code = directory.url.appending(path: "Code", directoryHint: .isDirectory)

        let scan = await ProjectArtifacts.scan(roots: [disk, code], exclusions: .none) { url in
            let contents = await LeftoverScanner.walk(url)
            if url.path(percentEncoded: false).contains("/Disk/") { try? FileManager.default.removeItem(at: disk) }
            return contents
        }

        #expect(scan.refusedRoots.map(\.url) == [disk])
        #expect(scan.refusedRoots.map(\.reason) == [.unreachable(.gone)])
    }

    @Test func aLastChangeNotReadInTimeIsToldApartFromATooLargeProject() async throws {
        let directory = try TemporaryDirectory()
        let project = try directory.directory("app")
        let never = DispatchSemaphore(value: 0)
        defer { never.signal() }

        let activities = await ProjectArtifacts.lastActivities(of: [project], passingBy: [], within: 0.05) { _, _, _ in
            never.wait()
            return (date: nil, isCertain: false)
        }

        let activity = try #require(activities[ProjectArtifacts.key(of: project)])
        #expect(!activity.wasReadInTime && !activity.isCertain)
        var artifact = ProjectArtifact(
            url: project.appending(path: "node_modules"), project: project, name: "node_modules", tool: "npm",
            size: 1, lastActivity: nil, hasGenericName: false, isEnvironment: false
        )
        artifact.lastActivityIsCertain = false
        #expect(artifact.keptBecause == .lastChangeNotKnown)
        #expect(ProjectArtifacts.lastChange(of: [artifact]) == .notKnown)
        artifact.lastActivityWasReadInTime = false
        #expect(artifact.keptBecause == .lastChangeNotReadInTime)
        #expect(ProjectArtifacts.lastChange(of: [artifact]) == .notReadInTime)
    }

    @Test func aWorktreeOrASubmoduleIsDatedByGitsMarksToo() throws {
        let directory = try TemporaryDirectory()
        try directory.file("main/.git/worktrees/feature/HEAD")
        try directory.file("feature/.git", contents: Data("gitdir: ../main/.git/worktrees/feature\n".utf8))
        try directory.file("feature/source.c")
        try age(directory.url.appending(path: "feature"), days: 60)
        let git = directory.url.appending(path: "main/.git/worktrees/feature/HEAD")
        let anHourAgo = Date.now.addingTimeInterval(-3_600)
        try FileManager.default.setAttributes(
            [.modificationDate: anHourAgo], ofItemAtPath: git.path(percentEncoded: false)
        )

        let activity = ProjectArtifacts.lastActivity(
            in: directory.url.appending(path: "feature", directoryHint: .isDirectory), ignoring: []
        )

        #expect(activity.isCertain)
        #expect(activity.date.map { abs($0.timeIntervalSince(anHourAgo)) < 2 } == true)
    }

    @Test func aFolderOfEnvironmentsKnownOnlyByItsTagIsNoCache() async throws {
        let directory = try TemporaryDirectory()
        let tag = Data("Signature: 8a477f597d28d172789f06886806bc55\n".utf8)
        try directory.file("Code/tool/main.py")
        try directory.file("Code/tool/.tox/CACHEDIR.TAG", contents: tag)
        try directory.file("Code/tool/.tox/py311/pyvenv.cfg")
        try age(directory.url, days: 60)

        let scan = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Code")])

        #expect(scan.artifacts.map(\.name) == [".tox"])
        #expect(scan.artifacts.first?.isEnvironment == true)
        #expect(scan.artifacts.first?.isRecommended == false)
    }

    @Test func oneChosenFolderInsideAnotherNamesTheSameProjectEveryTime() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("root/repo/.git")
        try directory.file("root/repo/pkg/app/main.py")
        try directory.file("root/repo/pkg/app/__pycache__/main.cpython-314.pyc")
        let root = directory.url.appending(path: "root", directoryHint: .isDirectory)
        let inner = directory.url.appending(path: "root/repo/pkg", directoryHint: .isDirectory)

        for roots in [[root, inner], [inner, root]] {
            let scan = await ProjectArtifacts.scan(roots: roots)
            #expect(scan.artifacts.map(\.project.lastPathComponent) == ["repo"])
        }
    }

    @Test func aChosenFolderCannotHoldOrSitInsideOneOnTheList() {
        let code = URL(filePath: "/Users/me/Code", directoryHint: .isDirectory)
        let inner = URL(filePath: "/Users/me/Code/app", directoryHint: .isDirectory)
        let other = URL(filePath: "/Users/me/Codes", directoryHint: .isDirectory)

        #expect(ProjectArtifacts.overlap(of: inner, with: [code]) == .insideAnotherFolder(code))
        #expect(ProjectArtifacts.overlap(of: code, with: [inner]) == .holdsAnotherFolder(inner))
        #expect(ProjectArtifacts.overlap(of: other, with: [code, inner]) == nil)
    }

    @Test func findsEveryKindItKnowsInAProjectOfItsOwn() async throws {
        let directory = try TemporaryDirectory()
        var expected: [String: String] = [:]
        for (index, definition) in ProjectArtifacts.definitions.enumerated() {
            let project = "project-\(index)"
            if let marker = definition.markers.first {
                try directory.file("\(project)/\(marker.hasPrefix("*") ? "App" + marker.dropFirst() : marker)")
            }
            let name = definition.name.hasSuffix("*") ? definition.name.dropLast() + "debug" : definition.name
            let artifact = "\(project)/\(name)"
            switch definition.proof {
            case .holds(let file), .holdsAtOrOneLevelDown(let file): try directory.file("\(artifact)/\(file)")
            case .holdsOnlyFilesEnding(let ending): try directory.file("\(artifact)/module\(ending)")
            case .holdsOnly(_, let including): try directory.file("\(artifact)/\(including)/content")
            case .holdsOnlyFoldersNamedByDigest(let characters):
                try directory.file("\(artifact)/\(String(repeating: "a", count: characters))/content")
            case .holdsAFileNamed(let prefix, let suffix): try directory.file("\(artifact)/\(prefix)example\(suffix)")
            case nil: try directory.file("\(artifact)/content")
            }
            if definition.isFoundOnlyByItsTag {
                try directory.file(
                    "\(artifact)/CACHEDIR.TAG", contents: Data("Signature: 8a477f597d28d172789f06886806bc55\n".utf8)
                )
            }
            expected[artifact] = definition.tool
        }

        let scan = await ProjectArtifacts.scan(roots: [directory.url], exclusions: .none)

        let inside = directory.url.lastPathComponent + "/"
        let found = Dictionary(
            scan.artifacts.map { artifact in
                (artifact.url.path(percentEncoded: false).components(separatedBy: inside).last ?? "", artifact.tool ?? "")
            },
            uniquingKeysWith: { first, _ in first }
        )
        let missed = expected.filter { found[$0.key] != $0.value }.map { "\($0.key) (\($0.value)): \(found[$0.key] ?? "not found")" }
        #expect(missed.isEmpty, "\(missed.sorted().joined(separator: "\n"))")
    }

    @Test func everyDefinitionNamesAMarkerAToolAndItsSource() {
        for definition in ProjectArtifacts.definitions {
            #expect(!definition.name.isEmpty)
            #expect(!definition.markers.isEmpty || definition.proof != nil, "\(definition.name) has no proof")
            #expect(!definition.tool.isEmpty)
            #expect(definition.name.split(separator: "/").count <= 3, "\(definition.name) goes deeper than two folders")
            let isAPage = definition.source.hasPrefix("https://") && URL(string: definition.source)?.host() != nil
            #expect(isAPage || definition.source.hasPrefix("Xcode 27: "), "\(definition.name) names \(definition.source)")
        }
    }

    /// `/Users/someone` and `/Volumes/Disk` have two path components each, like a real project root, so
    /// counting components alone cannot refuse them.
    @Test func refusesAHomeFolderAndAVolumeRoot() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("Users/someone")
        try directory.directory("Users/someone/Projects")

        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/Users/someone"), home: home) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: URL(filePath: "/Volumes/Disk"), home: home) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: home, home: home) == .tooBroad)
        #expect(ProjectArtifacts.refusal(for: home.appending(path: "Projects"), home: home) == nil)
    }

    /// An Electron app ships `package.json` beside `node_modules` inside its own bundle. That matches the marker
    /// rule, but nothing inside an app may be removed.
    @Test func neverLooksInsideAnAppBundle() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Tools/Editor.app/Contents/Resources/app/package.json")
        try directory.file("Tools/Editor.app/Contents/Resources/app/node_modules/left-pad/index.js", bytes: 1_000)

        let found = await ProjectArtifacts.scan(roots: [
            directory.url.appending(path: "Tools", directoryHint: .isDirectory)
        ]).artifacts

        #expect(found.isEmpty, "part of an installed app was offered")
    }

    /// A project too big to read to the end says nothing about when it was last worked on, and what is not
    /// known is never selected for the user.
    @Test(.fillsAFolderPastALimit) func doesNotSelectAProjectItCouldNotReadToTheEnd() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Project/package.json")
        try directory.file("Project/node_modules/left-pad/index.js", bytes: 1_000)
        for index in 0..<(ProjectArtifacts.maximumActivitySamples + 10) {
            try directory.file("Project/src/file\(index).txt", bytes: 1)
        }
        let old = Date(timeIntervalSinceNow: -60 * 24 * 60 * 60)
        var aged = ["Project", "Project/src", "Project/package.json"]
        aged += (0..<(ProjectArtifacts.maximumActivitySamples + 10)).map { "Project/src/file\($0).txt" }
        for path in aged.reversed() {
            try FileManager.default.setAttributes(
                [.modificationDate: old],
                ofItemAtPath: directory.url.appending(path: path).path(percentEncoded: false)
            )
        }

        let artifact = try #require(await ProjectArtifacts.scan(roots: [directory.url]).artifacts.first)

        #expect(!artifact.lastActivityIsCertain)
        #expect(!artifact.isRecommended)
    }

    @Test func anArtifactThatLeftDoesNotDateTheProjectAroundIt() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("acme/package.json", contents: Data(#"{ "workspaces": ["apps/*"] }"#.utf8))
        try directory.file("acme/package-lock.json")
        try directory.file("acme/node_modules/react/index.js", bytes: 16)
        try directory.file("acme/apps/web/package.json")
        try directory.file("acme/apps/web/next.config.ts")
        try directory.file("acme/apps/web/.next/server/page.js", bytes: 16)
        try age(directory.url, days: 60)
        let acme = directory.url.appending(path: "acme", directoryHint: .isDirectory)
        let found = await ProjectArtifacts.scan(roots: [acme]).artifacts
        let root = try #require(found.first { $0.name == "node_modules" })
        let inside = try #require(found.first { $0.name == ".next" })
        #expect(root.isRecommended && inside.isRecommended)

        try FileManager.default.moveItem(at: inside.url, to: directory.url.appending(path: "moved"))

        #expect(await ProjectArtifacts.changedSinceScan([root], among: found).isEmpty)
        let again = await ProjectArtifacts.scan(roots: [acme]).artifacts
        #expect(again.first { $0.name == "node_modules" }?.isRecommended == true)
    }

    @Test func aPackageNamedLikeAKeysFileIsNoWallet() async throws {
        let directory = try TemporaryDirectory()
        for project in ["gulp", "monero"] {
            for name in ["package.json", "package-lock.json", "node_modules/left-pad/index.js"] {
                try directory.file("Code/\(project)/\(name)")
            }
        }
        try directory.file("Code/gulp/node_modules/lodash.keys/index.js")
        try FileManager.default.createSymbolicLink(
            at: directory.directory("Code/gulp/node_modules/.pnpm/node_modules").appending(path: "lodash.keys"),
            withDestinationURL: directory.url.appending(path: "Code/gulp/node_modules/lodash.keys")
        )
        try directory.file("Code/monero/node_modules/tool/wallet.keys")
        try age(directory.url, days: 60)

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Code")]).artifacts

        let held = Dictionary(uniqueKeysWithValues: found.map { ($0.project.lastPathComponent, $0.heldBack) })
        #expect(held == ["gulp": nil, "monero": .holdsAWallet])
    }

    @Test func whatFinderWritesAndAWrongClockDateNoProject() async throws {
        let directory = try TemporaryDirectory()
        let projects = ["finder", "clock", "edited", "document"]
        for project in projects {
            for name in ["package.json", "package-lock.json", "index.js", "node_modules/left-pad/index.js"] {
                try directory.file("Code/\(project)/\(name)")
            }
        }
        try directory.file("Code/document/Notes.rtfd/TXT.rtf")
        try age(directory.url, days: 60)
        try directory.file("Code/finder/.DS_Store")
        for (name, days) in [("clock/index.js", 400.0), ("edited/index.js", 0), ("document/Notes.rtfd", 0)] {
            let path = directory.url.appending(path: "Code/\(name)").path(percentEncoded: false)
            let date = Date.now.addingTimeInterval(days * 24 * 3_600)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
        }

        let found = await ProjectArtifacts.scan(roots: [directory.url.appending(path: "Code")]).artifacts

        let kept = found.filter { !$0.isRecommended }.map(\.project.lastPathComponent)
        #expect(found.count == 4 && Set(kept) == ["edited", "document"])
    }

    @Test func readsTheFolderAfterAGitFile() throws {
        let directory = try TemporaryDirectory()
        try directory.file("Project/package.json", bytes: 16)
        try directory.file("Project/node_modules/dep/index.js", bytes: 16)
        try directory.file("Project/.git", contents: Data("gitdir: ../.git/modules/project\n".utf8))
        for folder in ["app", "lib", "docs", "tests", "src"] {
            try directory.file("Project/\(folder)/file.txt", bytes: 16)
        }
        try age(directory.url, days: 60)
        let edited = directory.url.appending(path: "Project/src/file.txt").path(percentEncoded: false)
        try FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: edited)

        let activity = ProjectArtifacts.lastActivity(
            in: directory.url.appending(path: "Project", directoryHint: .isDirectory), ignoring: ["node_modules"]
        )

        #expect(try #require(activity.date).timeIntervalSinceNow > -60)
        #expect(activity.isCertain)
    }

    @Test func readsAQuietProjectOfThousandsOfFilesToTheEnd() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("lib/pyproject.toml", bytes: 16)
        try directory.file("lib/lib/core/__pycache__/gate.cpython-313.pyc", bytes: 400_000)
        for index in 0..<4_500 {
            try directory.file("lib/lib/core/module\(index).py", bytes: 1)
        }
        try age(directory.url, days: 60)

        // An hour for each read, so only the reading decides what is found, however busy the Mac.
        let cache = try #require(await ProjectArtifacts.scan(
            roots: [directory.url], exclusions: .none, measure: { await FileSize.contents(of: $0, within: 3_600) },
            within: 3_600
        ).artifacts.first)

        #expect(cache.project.lastPathComponent == "lib")
        #expect(cache.lastActivityIsCertain)
        #expect(cache.isRecommended)
    }

    @Test func countsWorkInAFolderNamedLikeAnArtifactOfTheProject() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("app/build.gradle", bytes: 16)
        try directory.file("app/.gradle/8.10/fileHashes/fileHashes.bin", bytes: 400_000)
        try directory.file("app/build/classes/Tool.class", bytes: 400_000)
        try directory.file("app/src/main/java/com/acme/build/Tool.java", bytes: 16)
        try age(directory.url, days: 60)
        let work = directory.url.appending(path: "app/src/main/java/com/acme/build/Tool.java").path(percentEncoded: false)
        try FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: work)

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts

        #expect(try #require(found.first { $0.name == ".gradle" }).isRecentlyActive)
    }

    /// Work in a hidden file, in `.github`, or in a folder of the person's own that a tool's table also names is
    /// work: only the artifacts found and what installed packages bring along are passed by.
    @Test func countsWorkInHiddenFilesAndFoldersNamedLikeArtifacts() async throws {
        let directory = try TemporaryDirectory()
        for project in ["dotenv", "workflow", "notes", "packages"] {
            try directory.file("\(project)/package.json", bytes: 16)
            try directory.file("\(project)/node_modules/dep/index.js", bytes: 400_000)
        }
        try directory.file("dotenv/.env", bytes: 16)
        try directory.file("workflow/.github/workflows/ci.yml", bytes: 16)
        try directory.file("notes/Carthage/notes.md", bytes: 16)
        try directory.file("packages/tools/node_modules/other/index.js", bytes: 16)
        try age(directory.url, days: 60)
        for recent in ["dotenv/.env", "workflow/.github/workflows/ci.yml", "notes/Carthage/notes.md",
                       "packages/tools/node_modules/other/index.js"] {
            let path = directory.url.appending(path: recent).path(percentEncoded: false)
            try FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: path)
        }

        let found = await ProjectArtifacts.scan(roots: [directory.url]).artifacts
        func isActive(_ project: String) throws -> Bool {
            try #require(found.first { $0.project.lastPathComponent == project && $0.name == "node_modules" })
                .isRecentlyActive
        }

        #expect(try isActive("dotenv"))
        #expect(try isActive("workflow"))
        #expect(try isActive("notes"))
        #expect(try !isActive("packages"), "a package install is not work on the project")
    }

    @Test func aFolderHoldingNothingButBuildOutputKnowsItHasNotChanged() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("old/__pycache__/app.cpython-313.pyc", bytes: 400_000)
        try age(directory.url, days: 60)

        let artifact = try #require(await ProjectArtifacts.scan(roots: [directory.url]).artifacts.first)

        #expect(artifact.lastActivityIsCertain)
        #expect(artifact.isRecommended)
    }

    /// Every git command that changes something writes under `.git`, so three files there tell when the whole
    /// repository was last used, without reading a sample of its files.
    @Test func readsWhenTheRepositoryWasLastUsed() throws {
        let directory = try TemporaryDirectory()
        try directory.file("Project/package.json")
        let old = Date(timeIntervalSinceNow: -60 * 24 * 60 * 60)
        try FileManager.default.setAttributes(
            [.modificationDate: old],
            ofItemAtPath: try directory.file("Project/src/main.swift").path(percentEncoded: false)
        )
        try directory.file("Project/.git/index")

        let activity = ProjectArtifacts.lastActivity(
            in: directory.url.appending(path: "Project", directoryHint: .isDirectory),
            ignoring: ["node_modules"]
        )

        #expect(activity.isCertain)
        #expect(try #require(activity.date).timeIntervalSinceNow > -60)
    }

    @Test func aFolderIsAPackageByItsExtensionAndItsBitAloneIsNotAsked() throws {
        let directory = try TemporaryDirectory()
        let marked = try directory.directory("Marked")
        let app = try directory.directory("Tool.app")
        var finderInfo = [UInt8](repeating: 0, count: 32)
        finderInfo[8] = 0x20
        #expect(setxattr(marked.path(percentEncoded: false), "com.apple.FinderInfo", finderInfo, 32, 0, 0) == 0)
        #expect(try marked.resourceValues(forKeys: [.isPackageKey]).isPackage == true, "the bit was not set")

        #expect(ProjectArtifacts.isRealFolder(URL(filePath: marked.path(percentEncoded: false))))
        #expect(!ProjectArtifacts.isRealFolder(URL(filePath: app.path(percentEncoded: false))))
    }
}
