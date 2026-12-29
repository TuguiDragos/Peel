import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

/// Space empties a folder by listing what is inside it. Each item listed still goes through the guard and the
/// exclusions, and an app that is open keeps what it is using.
struct SpaceRemovalTests {
    @Test func aMoveTakesOnlyWhatIsStillChosenAndSaysWhatStays() {
        let area = URL(filePath: "/Users/example/Library/Caches", directoryHint: .isDirectory)
        let (unchosen, chosen, open, written) = (
            area.appending(path: "org.example.unchosen"), area.appending(path: "org.example.chosen"),
            area.appending(path: "org.example.open"), area.appending(path: "org.example.written")
        )

        let moving = SpaceRemoval.moving(
            [chosen, open, written],
            offeredNow: (removable: [unchosen, chosen, written], inUse: [(url: open, names: ["Example"])]),
            written: [written]
        )

        #expect(moving.removable == [chosen])
        #expect(moving.failures.map(\.url) == [open, written])
        #expect(moving.failures.map(\.reason) == [.heldOpen(by: ["Example"]), .changedSinceScan])
    }

    @Test func whatIsLockedInFinderIsLeftAloneWithTheReason() async throws {
        let directory = try TemporaryDirectory()
        for name in ["org.example.locked", "org.example.free"] {
            try directory.file("home/Library/Caches/\(name)/data.db")
        }
        let path = directory.url.appending(path: "home/Library/Caches/org.example.locked").path(percentEncoded: false)
        #expect(chflags(path, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(path, 0) }

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        let reasons = Dictionary(uniqueKeysWithValues: plan.heldBack.map { ($0.key.lastPathComponent, $0.value) })
        #expect(reasons == ["org.example.locked": .locked])
        #expect(plan.selectableRows(canUseHelper: true).selectable.map(\.lastPathComponent) == ["org.example.free"])
    }

    @Test func whatThePersonChoseGoesUnlessItWasWrittenSinceThePlan() async throws {
        let directory = try TemporaryDirectory()
        var caches = item(directory)
        caches.holdsBackRecentWrites = true
        let hourAgo = Date.now.addingTimeInterval(-3_600)
        for name in ["org.example.quiet", "org.example.written"] {
            let file = try directory.file("home/Library/Caches/\(name)/data.db")
            for path in [file, file.deletingLastPathComponent()].map({ $0.path(percentEncoded: false) }) {
                try FileManager.default.setAttributes([.modificationDate: hourAgo], ofItemAtPath: path)
            }
        }
        try directory.file("home/Library/Caches/com.apple.example/data.db")
        let plan = await SpaceRemoval.plan(for: caches, environment: environment(directory), running: [:])
        #expect(plan.removable.count == 3 && Set(plan.heldBack.values) == [.keptByMacOS])

        try directory.file("home/Library/Caches/org.example.written/more.db")
        let moving = await SpaceRemoval.moving(
            Set(plan.removable), of: plan, in: caches, environment: environment(directory), exclusions: .none,
            running: []
        )

        #expect(moving.removable.map(\.lastPathComponent).sorted() == ["com.apple.example", "org.example.quiet"])
        #expect(moving.failures.map(\.url.lastPathComponent) == ["org.example.written"])
        #expect(moving.failures.map(\.reason) == [.changedSinceScan])
    }

    private func item(_ directory: borrowing TemporaryDirectory) -> SpaceItem {
        SpaceItem(
            id: "caches",
            category: .library,
            urls: [directory.url.appending(path: "home/Library/Caches", directoryHint: .isDirectory)],
            size: SizeTotal(known: 0, isComplete: true),
            handling: .trash
        )
    }

    private func environment(_ directory: borrowing TemporaryDirectory, userCache: URL? = nil) -> SearchEnvironment {
        SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory),
            userCacheDirectory: userCache
        )
    }

    @Test(.permissionsHold) func namesTheFoldersItCannotLookIntoAndNeverReadsThemAsEmpty() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.example.open/cache.db")
        try directory.file("home/Library/Logs/com.example.closed/log.txt")
        let closed = directory.url.appending(path: "home/Library/Logs", directoryHint: .isDirectory)
        let area = SpaceItem(
            id: "caches-and-logs",
            category: .library,
            urls: [
                directory.url.appending(path: "home/Library/Caches", directoryHint: .isDirectory),
                closed,
                directory.url.appending(path: "home/Library/Missing", directoryHint: .isDirectory),
            ],
            size: SizeTotal(known: 0, isComplete: true),
            handling: .trash
        )
        try directory.setPermissions(0o000, of: "home/Library/Logs")
        defer { try? directory.setPermissions(0o755, of: "home/Library/Logs") }

        let plan = await SpaceRemoval.plan(for: area, environment: environment(directory))

        #expect(plan.removable.map(\.lastPathComponent) == ["com.example.open"])
        #expect(plan.unreadable == [closed])
        #expect(!plan.needsFullDiskAccess)
    }

    @Test func holdsBackWhatAProgramListensInOrRunsFrom() async throws {
        let directory = try TemporaryDirectory()
        let socket = try directory.listeningSocket(at: "home/Library/Caches/org.example.daemon/control.sock")
        try directory.file("home/Library/Caches/org.example.idle/cache.db", bytes: 64)
        let tool = try directory.runningProgram("home/Library/Caches/org.example.tool/bin/tool")
        defer { tool.terminate() }

        let plan = await SpaceRemoval.plan(
            for: item(directory), environment: environment(directory), openFiles: OpenFiles(excluding: nil)
        )

        let held = plan.heldBack.filter { $0.value == .openInAProgram }.keys.map(\.lastPathComponent)
        #expect(held.sorted() == ["org.example.daemon", "org.example.tool"])
        #expect(plan.suggested.map(\.lastPathComponent) == ["org.example.idle"])
        #expect(socket.descriptor >= 0)
    }

    @Test func readsNoPlaceThatALinkNowLeadsAway() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("elsewhere/org.example.mine/notes.txt", bytes: 64)
        try directory.directory("home/Library")
        let caches = directory.url.appending(path: "home/Library/Caches", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: caches, withDestinationURL: directory.url.appending(path: "elsewhere"))
        let area = item(directory)

        let plan = await SpaceRemoval.plan(for: area, environment: environment(directory))
        let now = await SpaceRemoval.movableNow(in: area, environment: environment(directory))

        #expect(plan.removable.isEmpty)
        #expect(now.removable.isEmpty)
    }

    /// An area only its own app or tool should empty, such as a virtual machine's disks, is never planned for the
    /// Trash, whoever asks.
    @Test func plansNothingInAnAreaItsOwnToolEmpties() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Containers/org.example.vm/Data/vms/0/disk.img", bytes: 64)
        let machines = SpaceItem(
            id: "virtual-machines",
            category: .virtualMachines,
            urls: [directory.url.appending(path: "home/Library/Containers/org.example.vm/Data/vms", directoryHint: .isDirectory)],
            size: SizeTotal(known: 64, isComplete: true),
            handling: .readOnly
        )

        let plan = await SpaceRemoval.plan(for: machines, environment: environment(directory))
        let now = await SpaceRemoval.movableNow(in: machines, environment: environment(directory))

        #expect(plan.removable.isEmpty)
        #expect(now.removable.isEmpty)
    }

    /// Space moves each folder inside Caches whole, but Coursier's folder holds the JVMs that `JAVA_HOME` points
    /// at, and Poetry's holds its virtual environments. Only Developer knows which part of such a folder is a cache.
    @Test func leavesToDeveloperEveryFolderDeveloperListsSomethingInside() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/Coursier/jvm/adoptium@17/bin/java")
        try directory.file("home/Library/Caches/Coursier/v1/https/repo.jar")
        try directory.file("home/Library/Caches/pypoetry/virtualenvs/project-py3.12/pyvenv.cfg")
        try directory.file("home/Library/Caches/JetBrains/IntelliJIdea2026.2/caches/index.db")
        try directory.file("home/Library/Caches/com.gone.app/old.db")
        let logs = SpaceItem(
            id: "logs",
            category: .library,
            urls: [directory.url.appending(path: "home/Library/Logs", directoryHint: .isDirectory)],
            size: SizeTotal(known: 0, isComplete: true),
            handling: .trash
        )
        try directory.file("home/Library/Logs/JetBrains/idea.log")
        try directory.file("home/Library/Logs/com.gone.app/run.log")

        let caches = await SpaceRemoval.plan(for: item(directory), environment: environment(directory))
        let logged = await SpaceRemoval.plan(for: logs, environment: environment(directory))

        #expect(caches.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(caches.leftToDeveloper.map(\.lastPathComponent).sorted() == ["Coursier", "JetBrains", "pypoetry"])
        #expect(logged.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(logged.leftToDeveloper.map(\.lastPathComponent) == ["JetBrains"])
    }

    @Test func leavesPeelsOwnFoldersAloneRatherThanAskToQuitIt() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.tuguidragos.Peel/Cache.db")
        try directory.file("home/Library/Caches/org.example.editor/Cache.db")
        let extensions = "home/Library/Containers/com.tuguidragos.Peel.FinderExtension/Data/Library/Caches"
        try directory.file("\(extensions)/Cache.db")
        let area = SpaceItem(
            id: "caches", category: .library,
            urls: item(directory).urls + [directory.url.appending(path: extensions, directoryHint: .isDirectory)],
            size: SizeTotal(known: 0, isComplete: true), handling: .trash
        )
        for (planner, peel) in [("the app", getpid()), ("peel", getpid() + 1)] {
            let running = [
                RunningCopies.Process(identifier: peel, bundleIdentifier: "com.tuguidragos.Peel", bundleURL: nil),
                RunningCopies.Process(
                    identifier: getpid() + 2, bundleIdentifier: "com.tuguidragos.Peel.FinderExtension",
                    bundleURL: URL(filePath: "/Applications/Peel.app/Contents/PlugIns/PeelFinder.appex")
                ),
                RunningCopies.Process(identifier: getpid() + 3, bundleIdentifier: "org.example.editor", bundleURL: nil),
            ]

            let plan = await SpaceRemoval.plan(for: area, environment: environment(directory), running: running)

            #expect(plan.appsToQuit == ["org.example.editor"], "\(planner) asked the person to quit Peel")
            #expect(plan.removable.isEmpty)
        }
    }

    @Test(.fillsAFolderPastALimit) func anAreaTooFullToListIsLeftAloneWithItsReason() async throws {
        let directory = try TemporaryDirectory()
        let caches = try directory.directory("home/Library/Caches")
        for number in 0...ScanReads.entryLimit {
            FileManager.default.createFile(atPath: caches.appending(path: "org.example.\(number)").path, contents: nil)
        }

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory))

        #expect(plan.removable.map(\.lastPathComponent) == ["Caches"])
        #expect(plan.heldBack.values.contains(.tooManyToList))
        #expect(plan.selectableRows(canUseHelper: true).selectable.isEmpty)
    }

    @Test(.fillsAFolderPastALimit) func aFolderTooFullThatCanBeSelectedIsStillOfferedAtTheMove() async throws {
        let directory = try TemporaryDirectory()
        let big = try directory.directory("home/Library/Caches/net.example.client/big").path(percentEncoded: false)
        for number in 0...FolderEntries.lookLimit {
            let descriptor = open(big + "/\(number)", O_CREAT | O_WRONLY | O_EXCL, 0o644)
            if descriptor >= 0 { close(descriptor) }
        }

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory))
        #expect(plan.heldBack.values.contains(.tooManyToLookThrough))
        #expect(plan.selectableRows(canUseHelper: true).selectable.map(\.lastPathComponent) == ["net.example.client"])

        let now = await SpaceRemoval.movableNow(in: item(directory), environment: environment(directory))
        #expect(now.removable.map(\.lastPathComponent) == ["net.example.client"])
    }

    @Test func neverAsksToQuitPartOfMacOS() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.apple.AuthenticationServicesCore.AuthenticationServicesAgent/c.db")
        try directory.file("home/Library/Caches/org.example.systemagent/Cache.db")
        try directory.file("home/Library/Caches/org.example.editor/Cache.db")
        let running = [
            RunningCopies.Process(
                identifier: getpid() + 1,
                bundleIdentifier: "com.apple.AuthenticationServicesCore.AuthenticationServicesAgent",
                bundleURL: URL(filePath: "/System/Volumes/Preboot/Cryptexes/App/usr/libexec/AuthenticationServicesAgent")
            ),
            RunningCopies.Process(
                identifier: getpid() + 2, bundleIdentifier: "org.example.systemagent",
                bundleURL: URL(filePath: "/System/Library/CoreServices/SystemAgent.app", directoryHint: .isDirectory)
            ),
            RunningCopies.Process(
                identifier: getpid() + 3, bundleIdentifier: "org.example.editor",
                bundleURL: URL(filePath: "/System/Applications/Editor.app", directoryHint: .isDirectory)
            ),
        ]

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: running)

        #expect(plan.inUse.map(\.names) == [["Editor"]])
        #expect(Set(plan.heldBack.filter { $0.value == .keptByMacOS }.keys.map(\.lastPathComponent)) == [
            "com.apple.AuthenticationServicesCore.AuthenticationServicesAgent", "org.example.systemagent",
        ])
    }

    @Test func measuresWhatItLeavesToDeveloper() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/JetBrains/IntelliJIdea2026.2/caches/index.db", bytes: 8192)
        try directory.file("home/Library/Caches/com.gone.app/old.db")

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory))
        let sizes = await SpaceRemoval.sizesLeftToDeveloper(in: plan)

        let jetBrains = try #require(plan.leftToDeveloper.first)
        #expect(plan.developerSizes == nil)
        #expect(sizes[jetBrains] ?? 0 >= 8192)
        #expect(Set(sizes.keys) == Set(plan.leftToDeveloper))
    }

    @Test func offersTheRestOfAVendorsFolderThatHoldsAToolsOwn() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/Google/Chrome/Default/Cache/Cache_Data/data_0")
        try directory.file("home/Library/Caches/Google/AndroidStudio2026.1.4/caches/index.db")
        try directory.file("home/Library/Caches/Google/AndroidStudio2026.1.4/LocalHistory/changes.storageData")
        try directory.file("home/Library/Caches/Google/AndroidStudio2025.3.1/caches/index.db")
        try directory.file("home/Library/Caches/Coursier/jvm/adoptium@17/bin/java")
        try directory.file("home/Library/Logs/Google/AndroidStudio2026.1.4/idea.log")
        try directory.file("home/Library/Logs/Google/GoogleUpdater/updater.log")
        let logs = SpaceItem(
            id: "logs",
            category: .library,
            urls: [directory.url.appending(path: "home/Library/Logs", directoryHint: .isDirectory)],
            size: SizeTotal(known: 0, isComplete: true),
            handling: .trash
        )
        let named = { (urls: [URL]) in
            urls.map { "\($0.deletingLastPathComponent().lastPathComponent)/\($0.lastPathComponent)" }.sorted()
        }

        let caches = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])
        let logged = await SpaceRemoval.plan(for: logs, environment: environment(directory), running: [:])

        #expect(named(caches.removable) == ["Google/Chrome"])
        #expect(
            named(caches.leftToDeveloper)
                == ["Caches/Coursier", "Google/AndroidStudio2025.3.1", "Google/AndroidStudio2026.1.4"]
        )
        #expect(caches.refused.isEmpty)
        #expect(named(logged.removable) == ["Google/GoogleUpdater"])
        #expect(named(logged.leftToDeveloper) == ["Google/AndroidStudio2026.1.4"])
    }

    @Test func neverGoesThroughALinkIntoAnotherFolder() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Projects/Site/index.html")
        try directory.directory("home/Library/Caches")
        let google = directory.url.appending(path: "home/Library/Caches/Google")
        let projects = directory.url.appending(path: "home/Projects")
        try FileManager.default.createSymbolicLink(at: google, withDestinationURL: projects)

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        #expect(plan.removable.isEmpty, "offered \(plan.removable.map(\.path))")
        #expect(plan.leftToDeveloper.map(\.lastPathComponent) == ["Google"])
    }

    @Test func neverSelectsACacheOrALogMacOSKeepsForItself() async throws {
        let directory = try TemporaryDirectory()
        for name in ["com.apple.Spotlight", "familycircled", "GameStoreKit", "org.example.notes", "com.gone.app"] {
            try directory.file("home/Library/Caches/\(name)/data.db")
        }
        for name in ["com.apple.example", "Assistant", "org.example.notes"] {
            try directory.file("home/Library/Logs/\(name)/run.log")
        }
        let logs = SpaceItem(
            id: "logs",
            category: .library,
            urls: [directory.url.appending(path: "home/Library/Logs", directoryHint: .isDirectory)],
            size: SizeTotal(known: 0, isComplete: true),
            handling: .trash
        )
        let names = { (urls: [URL]) in urls.map(\.lastPathComponent).sorted() }

        let caches = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])
        let logged = await SpaceRemoval.plan(for: logs, environment: environment(directory), running: [:])

        let all = ["GameStoreKit", "com.apple.Spotlight", "com.gone.app", "familycircled", "org.example.notes"]
        #expect(names(caches.removable) == all)
        #expect(names(Array(caches.suggested)) == ["com.gone.app", "org.example.notes"])
        let keptByMacOS = caches.heldBack.filter { $0.value == .keptByMacOS }.map(\.key)
        #expect(names(keptByMacOS) == ["GameStoreKit", "com.apple.Spotlight", "familycircled"])
        #expect(names(Array(logged.suggested)) == ["org.example.notes"])
        let logsKept = logged.heldBack.filter { $0.value == .keptByMacOS }.map(\.key)
        #expect(names(logsKept) == ["Assistant", "com.apple.example"])
    }

    @Test func holdsBackACacheWrittenInTheLastMinutesInTheCacheAreasOnly() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let userCache = directory.url.appending(path: "C", directoryHint: .isDirectory)
        let anHourAgo = Date.now.addingTimeInterval(-3600)
        let container = "home/Library/Containers/org.example.app/Data/Library/Caches"
        for folder in ["home/Library/Caches", "C", "home/Library/Logs", container] {
            try directory.file("\(folder)/org.example.busy/data.db")
            let idle = try directory.file("\(folder)/org.example.idle/data.db")
            for url in [idle, idle.deletingLastPathComponent()] {
                try FileManager.default.setAttributes(
                    [.modificationDate: anHourAgo], ofItemAtPath: url.path(percentEncoded: false)
                )
            }
        }
        let environment = environment(directory, userCache: userCache)
        let report = await SpaceInventory.scan(
            home: home, root: directory.url.appending(path: "root"), userCache: userCache, minimumSize: 1,
            measure: LeftoverScanner.walk
        )

        for id in ["caches", "user-caches", "logs", "container-caches"] {
            let area = try #require(report.items.first { $0.id == id })
            let plan = await SpaceRemoval.plan(for: area, environment: environment, running: [:])
            let busy = try #require(plan.removable.first { $0.lastPathComponent == "org.example.busy" })
            #expect(plan.heldBack[busy] == (id == "logs" ? nil : .writtenRecently), "\(id)")
            #expect(plan.suggested.contains { $0.lastPathComponent == "org.example.idle" }, "\(id)")
        }
    }

    @Test func holdsBackWhatAServiceWroteForAllUsersAndKeepsItsLogFolder() async throws {
        let directory = try TemporaryDirectory()
        let anHourAgo = Date.now.addingTimeInterval(-3600)
        try directory.file("root/Library/Caches/org.example.busy/data.db")
        try directory.file("root/Library/Logs/org.example.service/service.log")
        for path in ["root/Library/Caches/org.example.idle/data.db", "root/Library/Logs/org.example.service/old.log"] {
            let file = try directory.file(path)
            for url in [file, file.deletingLastPathComponent()] where !url.lastPathComponent.hasPrefix("org.example.service") {
                try FileManager.default.setAttributes(
                    [.modificationDate: anHourAgo], ofItemAtPath: url.path(percentEncoded: false)
                )
            }
        }
        let report = await SpaceInventory.scan(
            home: directory.url.appending(path: "home", directoryHint: .isDirectory),
            root: directory.url.appending(path: "root", directoryHint: .isDirectory),
            minimumSize: 1, measure: LeftoverScanner.walk
        )

        let caches = try #require(report.items.first { $0.id == "system-caches" })
        let cachePlan = await SpaceRemoval.plan(for: caches, environment: environment(directory), running: [:])
        let busy = try #require(cachePlan.removable.first { $0.lastPathComponent == "org.example.busy" })
        #expect(cachePlan.heldBack[busy] == .writtenRecently)
        #expect(cachePlan.suggested.contains { $0.lastPathComponent == "org.example.idle" })

        let logs = try #require(report.items.first { $0.id == "system-logs" })
        let logPlan = await SpaceRemoval.plan(for: logs, environment: environment(directory), running: [:])
        #expect(logPlan.removable.map(\.lastPathComponent).sorted() == ["old.log", "service.log"])
        #expect(logPlan.heldBack.filter { $0.value == .writtenRecently }.map(\.key.lastPathComponent) == ["service.log"])
    }

    @Test func theSoundLibraryIsNeverSuggestedAndWaitsForTheAppsThatUseIt() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("root/Library/Application Support/GarageBand/Instrument Library/Sampler/piano.exs")
        try directory.file("root/Library/Application Support/Logic/Alchemy Samples/pad.wav")
        try directory.file("root/Library/Audio/Apple Loops/Apple/01 Hip Hop/beat.caf")
        let report = await SpaceInventory.scan(
            home: directory.url.appending(path: "home", directoryHint: .isDirectory),
            root: directory.url.appending(path: "root", directoryHint: .isDirectory),
            minimumSize: 1, measure: LeftoverScanner.walk
        )
        let library = try #require(report.items.first { $0.id == "sound-library" })

        let closed = await SpaceRemoval.plan(for: library, environment: environment(directory), running: [:])
        #expect(Set(closed.removable.map(\.lastPathComponent)) == ["Sampler", "pad.wav", "01 Hip Hop"])
        #expect(closed.suggested.isEmpty)
        #expect(closed.inUse.isEmpty)
        #expect(closed.heldBack.values.allSatisfy { $0 == .soundLibrary } && closed.heldBack.count == 3)

        let open = await SpaceRemoval.plan(
            for: library, environment: environment(directory),
            running: [Naming.normalized("com.apple.logic10"): ["Logic Pro"]]
        )
        #expect(open.removable.isEmpty)
        #expect(open.appsToQuit == ["Logic Pro"])
        #expect(open.inUse.count == 3)
    }

    @Test func leavesICloudsOwnStateInTheCachesAlone() async throws {
        let directory = try TemporaryDirectory()
        let state = ["CloudKit", "com.apple.bird", "com.apple.FileProviderDaemon.AppStoreService"]
        for name in state + ["com.apple.Spotlight", "org.example.notes"] {
            try directory.file("home/Library/Caches/\(name)/data.db")
        }

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        #expect(plan.removable.map(\.lastPathComponent).sorted() == ["com.apple.Spotlight", "org.example.notes"])
        #expect(plan.refused.keys.map(\.lastPathComponent).sorted() == state.sorted())
        #expect(plan.refused.values.allSatisfy { $0 == .protectedLocation })
    }

    /// macOS's own services keep theirs, Developer's go to Developer, and the folder itself is never offered.
    @Test func plansTheFolderMacOSGivesTheAccountForCachesWithoutMacOSsOwn() async throws {
        let directory = try TemporaryDirectory()
        for name in ["com.apple.dock.iconcache", "assessmentagent", "AudioComponentRegistrar", "org.example.editor"] {
            try directory.file("C/\(name)/data.db")
        }
        try directory.file("C/clang/ModuleCache/index.pcm")
        let userCache = directory.url.appending(path: "C", directoryHint: .isDirectory)
        let environment = environment(directory, userCache: userCache)
        let caches = SpaceItem(
            id: "user-caches", category: .library, urls: [userCache], size: SizeTotal(known: 0, isComplete: true),
            handling: .trash, leavesMacOSsOwn: true
        )

        let plan = await SpaceRemoval.plan(for: caches, environment: environment, running: [:])

        #expect(plan.removable.map(\.lastPathComponent) == ["org.example.editor"])
        #expect(plan.suggested == Set(plan.removable))
        #expect(plan.leftToDeveloper.map(\.lastPathComponent) == ["clang"])
        #expect(RemovalGuard(environment: environment).refusal(of: userCache) == .staysItself)
    }

    @Test func knowsTheCachesMacOSKeepsForItsServicesUnderPlainNames() async throws {
        let directory = try TemporaryDirectory()
        let picture = "AAProfilePicture_F549004B-5FF9-47D0-ACCE-AF5B2A15F59A.png"
        try directory.file("home/Library/Caches/\(picture)")
        for name in ["mbuseragent", "org.example.notes"] {
            try directory.file("home/Library/Caches/\(name)/Cache.db")
        }
        for name in ["CrashHandlerService", "SandboxHelper", "org.example.editor"] {
            try directory.directory("C/\(name)")
        }
        let userCache = directory.url.appending(path: "C", directoryHint: .isDirectory)
        let environment = environment(directory, userCache: userCache)
        let hidden = SpaceItem(
            id: "user-caches", category: .library, urls: [userCache], size: SizeTotal(known: 0, isComplete: true),
            handling: .trash, leavesMacOSsOwn: true
        )

        let caches = await SpaceRemoval.plan(for: item(directory), environment: environment, running: [:])
        let inHidden = await SpaceRemoval.plan(for: hidden, environment: environment, running: [:])

        #expect(caches.suggested.map(\.lastPathComponent) == ["org.example.notes"])
        let kept = caches.heldBack.filter { $0.value == .keptByMacOS }.map(\.key.lastPathComponent)
        #expect(Set(kept) == [picture, "mbuseragent"])
        #expect(inHidden.removable.map(\.lastPathComponent) == ["org.example.editor"])
    }

    /// In the caches every account shares, what macOS keeps is left out of the plan altogether: its services run
    /// as other accounts, whose open files Peel cannot see. What only an administrator can move goes through the
    /// helper.
    @Test func leavesMacOSsOwnOutOfTheCachesEveryAccountShares() async throws {
        let directory = try TemporaryDirectory()
        for name in ["com.apple.iconservices.store", "ColorSync", "Desktop Pictures", "org.example.updater"] {
            try directory.file("root/Library/Caches/\(name)/data.bin")
        }
        let shared = SpaceItem(
            id: "system-caches",
            category: .library,
            urls: [directory.url.appending(path: "root/Library/Caches", directoryHint: .isDirectory)],
            size: SizeTotal(known: 0, isComplete: true),
            handling: .trash,
            leavesMacOSsOwn: true
        )

        let plan = await SpaceRemoval.plan(for: shared, environment: environment(directory), running: [:])

        #expect(plan.removable.map(\.lastPathComponent) == ["org.example.updater"])
        #expect(plan.needsTheHelper.isEmpty, "a folder the person owns moves without the helper")
    }

    @Test func offersTheLogsAndReportsEveryAccountSharesButMacOSsOwn() async throws {
        let directory = try TemporaryDirectory()
        for path in [
            "org.example.tool/run.log", "WindowServer/session.log", "MCXTools.log",
            "DiagnosticReports/Example_2026-09-28.ips", "DiagnosticReports/Retired/panic-full.ips",
        ] {
            try directory.file("root/Library/Logs/\(path)")
        }
        let logs = directory.url.appending(path: "root/Library/Logs", directoryHint: .isDirectory)
        let reports = logs.appending(path: "DiagnosticReports", directoryHint: .isDirectory)
        let shared = SpaceItem(
            id: "system-logs",
            category: .library,
            urls: [logs, reports],
            size: SizeTotal(known: 0, isComplete: true),
            handling: .trash,
            leavesMacOSsOwn: true,
            onlyFilesIn: [reports]
        )

        let plan = await SpaceRemoval.plan(for: shared, environment: environment(directory), running: [:])

        #expect(
            plan.removable.map(\.lastPathComponent).sorted()
                == ["Example_2026-09-28.ips", "org.example.tool", "panic-full.ips"]
        )
        #expect(plan.refused.isEmpty)
    }

    @Test func offersTheAccountsCrashReportsButNeverTheirFolder() async throws {
        let directory = try TemporaryDirectory()
        for path in [
            "org.example.tool/run.log", "DiagnosticReports/Example_2026-09-28.ips",
            "DiagnosticReports/Retired/panic-full.ips",
        ] {
            try directory.file("home/Library/Logs/\(path)", bytes: 4_000)
        }
        let reports = directory.url.appending(path: "home/Library/Logs/DiagnosticReports", directoryHint: .isDirectory)
        let report = await SpaceInventory.scan(
            home: directory.url.appending(path: "home", directoryHint: .isDirectory),
            root: directory.url.appending(path: "root", directoryHint: .isDirectory),
            minimumSize: 1, measure: LeftoverScanner.walk
        )
        let logs = try #require(report.items.first { $0.id == "logs" })

        let plan = await SpaceRemoval.plan(for: logs, environment: environment(directory), running: [:])

        #expect(
            plan.removable.map(\.lastPathComponent).sorted()
                == ["Example_2026-09-28.ips", "org.example.tool", "panic-full.ips"]
        )
        #expect(logs.size.isComplete && logs.size.known >= 12_000 && logs.size.known < 16_000)
        let removalGuard = RemovalGuard(environment: environment(directory), exclusions: .none)
        #expect(removalGuard.refusal(of: reports) == .staysItself)
    }

    @Test func offersTheLogsHomebrewsServicesWriteButNeverTheirFolders() async throws {
        let directory = try TemporaryDirectory()
        let anHourAgo = Date.now.addingTimeInterval(-3600)
        for path in ["redis.log", "nginx/error.log", "nginx/old/archived.log", "postgresql@17.log"] {
            let file = try directory.file("root/opt/homebrew/var/log/\(path)", bytes: 4_000)
            guard path != "postgresql@17.log" else { continue }
            try FileManager.default.setAttributes(
                [.modificationDate: anHourAgo], ofItemAtPath: file.path(percentEncoded: false)
            )
        }
        let report = await SpaceInventory.scan(
            home: directory.url.appending(path: "home", directoryHint: .isDirectory),
            root: directory.url.appending(path: "root", directoryHint: .isDirectory),
            minimumSize: 1, measure: LeftoverScanner.walk
        )
        let logs = try #require(report.items.first { $0.id == "homebrew-logs" })
        let folder = try #require(logs.urls.first)

        let plan = await SpaceRemoval.plan(for: logs, environment: environment(directory), running: [:])

        let offered = plan.removable.map {
            $0.path(percentEncoded: false).components(separatedBy: "/opt/homebrew/var/log/").last ?? ""
        }
        #expect(offered.sorted() == ["nginx/error.log", "postgresql@17.log", "redis.log"])
        #expect(plan.heldBack.filter { $0.value == .writtenRecently }.map(\.key.lastPathComponent) == ["postgresql@17.log"])
        #expect(logs.size.isComplete && logs.size.known >= 12_000 && logs.size.known < 16_000)
        let removalGuard = RemovalGuard(environment: environment(directory), exclusions: .none)
        #expect(removalGuard.refusal(of: folder) == .staysItself)
    }

    @Test func putsBackTheAccountsCrashReportsFolderOnlyAsAFolder() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("home/Library/Logs")
        let trashedFolder = try directory.directory("home/.Trash/DiagnosticReports")
        let trashedFile = try directory.file("home/.Trash/report")
        let reports = directory.url.appending(path: "home/Library/Logs/DiagnosticReports", directoryHint: .isDirectory)
        let removalGuard = RemovalGuard(environment: environment(directory), exclusions: .none)

        #expect(removalGuard.refusal(ofPuttingBack: trashedFolder, at: reports) == nil)
        #expect(removalGuard.refusal(ofPuttingBack: trashedFile, at: reports) != nil)
    }

    @Test(.permissionsHold) func whatOnlyAnAdministratorCanMoveGoesThroughTheHelper() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("root/Library/Caches/org.example.updater/data.bin")
        try directory.setPermissions(0o555, of: "root/Library/Caches")
        defer { try? directory.setPermissions(0o755, of: "root/Library/Caches") }
        let shared = SpaceItem(
            id: "system-caches",
            category: .library,
            urls: [directory.url.appending(path: "root/Library/Caches", directoryHint: .isDirectory)],
            size: SizeTotal(known: 0, isComplete: true),
            handling: .trash,
            leavesMacOSsOwn: true
        )

        let plan = await SpaceRemoval.plan(for: shared, environment: environment(directory), running: [:])

        #expect(plan.needsTheHelper.map(\.lastPathComponent) == ["org.example.updater"])
        #expect(plan.heldBack.isEmpty, "the helper serves the caches every account shares")
    }

    @Test(.permissionsHold) func whatOnlyAnAdministratorCanMoveWaitsForTheHelperToBeSelected() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("root/Library/Caches/org.example.updater/data.bin")
        try directory.setPermissions(0o555, of: "root/Library/Caches")
        defer { try? directory.setPermissions(0o755, of: "root/Library/Caches") }
        let shared = SpaceItem(
            id: "system-caches",
            category: .library,
            urls: [directory.url.appending(path: "root/Library/Caches", directoryHint: .isDirectory)],
            size: SizeTotal(known: 0, isComplete: true),
            handling: .trash,
            leavesMacOSsOwn: true
        )

        let plan = await SpaceRemoval.plan(for: shared, environment: environment(directory), running: [:])
        let updater = try #require(plan.removable.first)

        #expect(plan.needsTheHelper == [updater])
        #expect(plan.selection(keeping: [updater], canUseHelper: false).isEmpty)
        #expect(plan.selection(keeping: [updater], canUseHelper: true) == [updater])
        #expect(plan.selectableRows(canUseHelper: false).recommended.isEmpty)
        #expect(plan.selectableRows(canUseHelper: true).recommended == [updater])
    }

    @Test func emptiesAContainersCachesUnlessItsAppIsOpenOrApples() async throws {
        let directory = try TemporaryDirectory()
        let containers = "home/Library/Containers"
        for container in ["org.example.chat", "org.example.notes", "com.apple.Safari"] {
            try directory.file("\(containers)/\(container)/Data/Library/Caches/Cache.db", bytes: 4_096)
        }
        let item = SpaceItem(
            id: "container-caches",
            category: .library,
            urls: ["org.example.chat", "org.example.notes", "com.apple.Safari"].map {
                directory.url.appending(path: "\(containers)/\($0)/Data/Library/Caches", directoryHint: .isDirectory)
            },
            size: SizeTotal(known: 0, isComplete: true),
            handling: .trash
        )
        let notes = URL(filePath: "/Applications/Notes Example.app")
        let running = [RunningCopies.Process(identifier: 1, bundleIdentifier: "org.example.notes", bundleURL: notes)]
        let owner = { (url: URL) in url.pathComponents.dropLast(4).last ?? "" }

        let names = SpaceRemoval.namesOfRunningApps(running)
        let plan = await SpaceRemoval.plan(for: item, environment: environment(directory), running: names)

        #expect(plan.removable.map(owner).sorted() == ["com.apple.Safari", "org.example.chat"])
        #expect(plan.suggested.map(owner) == ["org.example.chat"])
        #expect(plan.heldBack.filter { $0.value == .keptByMacOS }.map { owner($0.key) } == ["com.apple.Safari"])
        #expect(plan.inUse.map { owner($0.url) } == ["org.example.notes"])
    }

    @Test func leavesAloneWhatAnOpenAppIsStillUsing() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.spotify.client/audio.db")
        try directory.file("home/Library/Caches/com.gone.app/old.db")

        let plan = await SpaceRemoval.plan(
            for: item(directory),
            environment: environment(directory),
            running: ["comspotifyclient": ["Spotify"], "client": ["Spotify"]]
        )

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(plan.appsToQuit == ["Spotify"])
    }

    @Test func leavesTheCachesOfAnOpenChromiumBrowserUnderItsMakersFolder() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/ExampleSoftware/Example-Browser/Default/Cache/data_0")
        try directory.file("home/Library/Caches/com.gone.app/old.db")
        let contents = try directory.directory("Applications/Example Browser.app/Contents")
        let info = ["CFBundleIdentifier": "org.example.browser", "CrProductDirName": "ExampleSoftware/Example-Browser"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        let browser = RunningCopies.Process(
            identifier: 1, bundleIdentifier: "org.example.browser", bundleURL: contents.deletingLastPathComponent()
        )

        let plan = await SpaceRemoval.plan(
            for: item(directory), environment: environment(directory),
            running: SpaceRemoval.namesOfRunningApps([browser])
        )

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(plan.inUse.map(\.url.lastPathComponent) == ["ExampleSoftware"])
    }

    @Test func leavesTheFolderNamedForTheMakerOfAnOpenAppAlone() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/Adobe/Shared/data_0")
        try directory.file("home/Library/Caches/Elsewhere/old.db")
        let photo = RunningCopies.Process(identifier: 1, bundleIdentifier: "com.adobe.examplephoto", bundleURL: nil)

        let plan = await SpaceRemoval.plan(
            for: item(directory), environment: environment(directory),
            running: SpaceRemoval.namesOfRunningApps([photo])
        )

        #expect(plan.removable.map(\.lastPathComponent) == ["Elsewhere"])
        #expect(plan.inUse.map(\.url.lastPathComponent) == ["Adobe"])
    }

    @Test func aGoogleChromeBuildKeepsItsCachesUnderGoogle() throws {
        let directory = try TemporaryDirectory()
        let chrome = try directory.directory("Applications/Chrome Example.app")
        try directory.directory("Applications/Chrome Example.app/Contents/Frameworks/Google Chrome Framework.framework")
        let other = try directory.directory("Applications/Other Example.app/Contents")
        let process = { (url: URL) in RunningCopies.Process(identifier: 1, bundleIdentifier: nil, bundleURL: url) }

        #expect(SpaceRemoval.chromiumCacheFolder(of: process(chrome)) == "Google")
        #expect(SpaceRemoval.chromiumCacheFolder(of: process(other.deletingLastPathComponent())) == nil)
    }

    @Test func leavesAGroupContainersCachesAloneWhileAnAppSharingItIsOpen() async throws {
        let directory = try TemporaryDirectory()
        let groups = "home/Library/Group Containers"
        try directory.file("\(groups)/ABCDE12345.org.example.shared/Library/Caches/blob/data", bytes: 4_096)
        try directory.file("\(groups)/ABCDE12345.org.example.other/Library/Caches/blob/data", bytes: 4_096)
        let item = SpaceItem(
            id: "container-caches",
            category: .library,
            urls: ["shared", "other"].map { name in
                let caches = "\(groups)/ABCDE12345.org.example.\(name)/Library/Caches"
                return directory.url.appending(path: caches, directoryHint: .isDirectory)
            },
            size: SizeTotal(known: 8_192, isComplete: true),
            handling: .trash
        )

        let plan = await SpaceRemoval.plan(
            for: item, environment: environment(directory),
            running: [Naming.normalized("ABCDE12345.org.example.shared"): ["Chat Example"]]
        )

        let group = { (url: URL) in url.pathComponents.dropLast(3).last ?? "" }
        #expect(plan.removable.map(group) == ["ABCDE12345.org.example.other"])
        #expect(plan.appsToQuit == ["Chat Example"])
    }

    @Test func knowsWhichOfTheAppsANoteNamesHaveQuit() async {
        let running = [RunningCopies.Process(identifier: 1, bundleIdentifier: "org.example.editor", bundleURL: nil)]

        let quit = await SpaceRemoval.quit(of: ["org.example.editor", "org.example.player"], running: running)

        #expect(quit == ["org.example.player"])
    }

    @Test func anOpenAppAnswersToTheGroupsItsSignatureClaims() {
        let notes = RunningCopies.Process(
            identifier: 1, bundleIdentifier: "com.apple.Notes",
            bundleURL: URL(filePath: "/System/Applications/Notes.app")
        )

        let names = SpaceRemoval.namesOfRunningApps([notes])

        #expect(names[Naming.normalized("group.com.apple.notes")] != nil)
    }

    @Test func leavesEveryAttachmentMailKeptForThePersonToChoose() async throws {
        let directory = try TemporaryDirectory()
        let downloads = [
            "home/Library/Mail Downloads", "home/Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
        ]
        try directory.file("\(downloads[0])/0C6E/Invoice.pdf", bytes: 4_096)
        try directory.file("\(downloads[1])/5A1F/Plan.pages", bytes: 4_096)
        let item = SpaceItem(
            id: "mail-downloads",
            category: .library,
            urls: downloads.map { directory.url.appending(path: $0, directoryHint: .isDirectory) },
            size: SizeTotal(known: 8_192, isComplete: true),
            handling: .trash,
            heldBack: .openedFromMail
        )
        let mail = RunningCopies.Process(
            identifier: 1, bundleIdentifier: "com.apple.mail", bundleURL: URL(filePath: "/System/Applications/Mail.app")
        )

        let closed = await SpaceRemoval.plan(for: item, environment: environment(directory), running: [:])
        let open = await SpaceRemoval.plan(
            for: item, environment: environment(directory), running: SpaceRemoval.namesOfRunningApps([mail])
        )

        #expect(closed.removable.map(\.lastPathComponent).sorted() == ["0C6E", "5A1F"])
        #expect(closed.suggested.isEmpty)
        #expect(Set(closed.heldBack.values) == [.openedFromMail])
        #expect(closed.heldBack.count == 2)
        #expect(open.removable.map(\.lastPathComponent) == ["0C6E"])
        #expect(open.appsToQuit == ["Mail"])
    }

    @Test func theMovesCheckKeepsWhatWasWrittenSinceThePlan() async throws {
        let directory = try TemporaryDirectory()
        let old = try directory.file("root/Library/Caches/org.example.service/data.db")
        let quiet = try directory.file("root/Library/Caches/org.example.quiet/data.db")
        let twoHoursAgo = Date.now.addingTimeInterval(-7200)
        for url in [old, old.deletingLastPathComponent(), quiet, quiet.deletingLastPathComponent()] {
            try FileManager.default.setAttributes(
                [.modificationDate: twoHoursAgo], ofItemAtPath: url.path(percentEncoded: false)
            )
        }
        let report = await SpaceInventory.scan(
            home: directory.url.appending(path: "home", directoryHint: .isDirectory),
            root: directory.url.appending(path: "root", directoryHint: .isDirectory),
            minimumSize: 1, measure: LeftoverScanner.walk
        )
        let caches = try #require(report.items.first { $0.id == "system-caches" })
        let plan = await SpaceRemoval.plan(for: caches, environment: environment(directory), running: [:])
        let service = old.deletingLastPathComponent()
        #expect(plan.heldBack[service] == nil, "the plan offers what nothing wrote to for two hours")
        try directory.file("root/Library/Caches/org.example.service/written-now.db")

        #expect(await SpaceRemoval.writtenRecently([quiet.deletingLastPathComponent(), service]) == [service])
    }

    /// A move asks again just before it moves anything, since an app opened since the plan may be writing to some
    /// of these folders. It needs to know what may go, not how big it is, and it finds what a plan would.
    @Test func theMovesCheckFindsWhatAPlanWould() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.spotify.client/audio.db")
        try directory.file("home/Library/Caches/com.gone.app/old.db")
        try directory.file("home/Library/Caches/Coursier/v1/https/repo.jar")
        let running: [String: Set<String>] = ["comspotifyclient": ["Spotify"]]

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: running)
        let now = await SpaceRemoval.movableNow(
            in: item(directory), environment: environment(directory), running: running
        )

        #expect(now.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(now.removable == plan.removable)
    }

    @Test func theMovesCheckNamesTheAppOpenedSinceThePlan() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.spotify.client/audio.db")
        try directory.file("home/Library/Caches/com.gone.app/old.db")
        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        let now = await SpaceRemoval.movableNow(
            in: item(directory), environment: environment(directory), running: ["comspotifyclient": ["Spotify"]]
        )

        #expect(plan.removable.map(\.lastPathComponent).sorted() == ["com.gone.app", "com.spotify.client"])
        #expect(now.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(now.inUse.map { "\($0.url.lastPathComponent): \($0.names)" } == [#"com.spotify.client: ["Spotify"]"#])
    }

    /// Many cache and log folders are named after the app rather than its bundle identifier, such as `Firefox`,
    /// `Mozilla`, `JetBrains` and `Zed`. Emptying one while its app writes to it is the risk here.
    @Test func leavesAloneAFolderNamedAfterTheOpenAppRatherThanItsIdentifier() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/Firefox/Profiles/cache.db")
        try directory.file("home/Library/Caches/Tide/data.db")
        try directory.file("home/Library/Caches/com.gone.app/old.db")
        let running = [
            RunningCopies.Process(identifier: 1, bundleIdentifier: "org.mozilla.firefox", bundleURL: URL(filePath: "/Applications/Firefox.app")),
            RunningCopies.Process(identifier: 2, bundleIdentifier: "org.example.tide", bundleURL: URL(filePath: "/Applications/Tide.app")),
        ]

        let plan = await SpaceRemoval.plan(
            for: item(directory),
            environment: environment(directory),
            running: SpaceRemoval.namesOfRunningApps(running)
        )

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(plan.appsToQuit == ["Firefox", "Tide"])
    }

    @Test func leavesAloneTheFoldersAnOpenAppsUpdaterFills() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/org.example.chat.ShipIt/ShipItState.plist")
        try directory.file("home/Library/Caches/example-chat-updater/pending/update-info.json")
        try directory.file("home/Library/Caches/com.gone.app/old.db")
        let configuration = "provider: generic\nurl: https://example.org/updates\nupdaterCacheDirName: example-chat-updater\n"
        try directory.file("Applications/Chat.app/Contents/Resources/app-update.yml", contents: Data(configuration.utf8))
        let chat = directory.url.appending(path: "Applications/Chat.app", directoryHint: .isDirectory)
        let running = [RunningCopies.Process(identifier: 1, bundleIdentifier: "org.example.chat", bundleURL: chat)]

        let plan = await SpaceRemoval.plan(
            for: item(directory),
            environment: environment(directory),
            running: SpaceRemoval.namesOfRunningApps(running)
        )

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(plan.inUse.map(\.url.lastPathComponent).sorted() == ["example-chat-updater", "org.example.chat.ShipIt"])
    }

    /// One open app can write to several folders, by its name and by its identifier. The note names it once.
    @Test func namesAnOpenAppOnceWhateverItsFoldersAreCalled() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/Tide/data.db")
        try directory.file("home/Library/Caches/org.example.tide/index.db")
        let running = [RunningCopies.Process(identifier: 2, bundleIdentifier: "org.example.tide", bundleURL: URL(filePath: "/Applications/Tide.app"))]

        let plan = await SpaceRemoval.plan(
            for: item(directory),
            environment: environment(directory),
            running: SpaceRemoval.namesOfRunningApps(running)
        )

        #expect(plan.inUse.count == 2 && plan.appsToQuit == ["Tide"])
    }

    @Test func namesTheOpenAppAndNeverAHelperInsideIt() {
        let browser = "/Applications/Browser Example.app"
        let process = { (identifier: String, place: String, hasADockIcon: Bool) in
            RunningCopies.Process(
                identifier: 1, bundleIdentifier: identifier, bundleURL: URL(filePath: place), isRegularApp: hasADockIcon
            )
        }
        let content = process("org.example.content", "\(browser)/Contents/MacOS/Content.app", false)
        let names = SpaceRemoval.namesOfRunningApps([
            process("org.example.browser", browser, true), content,
            process("org.example.simulator", "\(browser)/Contents/Applications/Simulator.app", true),
        ])

        #expect(names["orgexamplecontent"] == ["Browser Example"])
        #expect(names["orgexamplesimulator"] == ["Simulator"], "an app of its own, which stays open without the other")
        #expect(names["example"] == ["Browser Example", "Simulator"])
        #expect(SpaceRemoval.namesOfRunningApps([content])["orgexamplecontent"] == ["Content"])
    }

    @Test func listsWhatAnExtensionUsesAndAsksToQuitNothing() async throws {
        let directory = try TemporaryDirectory()
        for name in ["org.example.browser", "org.example.browser.share", "org.example.service"] {
            try directory.file("home/Library/Caches/\(name)/Cache.db")
        }
        let process = { (identifier: String, place: String) in
            RunningCopies.Process(
                identifier: 1, bundleIdentifier: identifier, bundleURL: URL(filePath: place), isRegularApp: false
            )
        }
        let extensions = [
            process("org.example.browser.share", "/Applications/Browser.app/Contents/PlugIns/Share.appex"),
            process("org.example.service", "/Library/Example/XPCServices/Service.xpc"),
        ]

        let plan = await SpaceRemoval.plan(
            for: item(directory), environment: environment(directory), running: extensions
        )

        #expect(plan.appsToQuit.isEmpty)
        #expect(plan.suggested.map(\.lastPathComponent) == ["org.example.browser"])
        #expect(Set(plan.heldBack.filter { $0.value == .usedByAnExtension }.keys.map(\.lastPathComponent)) == [
            "org.example.browser.share", "org.example.service",
        ])
        #expect(plan.selectableRows(canUseHelper: false).selectable.count == 3)
    }

    @Test func asksToQuitNoAppForAFolderDeveloperKeeps() async throws {
        let directory = try TemporaryDirectory()
        for name in ["com.apple.dt.Xcode", "JetBrains", "org.example.notes"] {
            try directory.file("home/Library/Caches/\(name)/data.db")
        }
        let running: [String: Set<String>] = [
            "comappledtxcode": ["Xcode"], "jetbrains": ["IntelliJ IDEA"], "orgexamplenotes": ["Notes"],
        ]

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: running)

        #expect(plan.appsToQuit == ["Notes"])
        #expect(plan.leftToDeveloper.map(\.lastPathComponent).sorted() == ["JetBrains", "com.apple.dt.Xcode"])
    }

    @Test func namesEveryOpenAppThatSharesAFolder() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/Adobe/Shared/data_0")
        let open = ["photo", "video"].map {
            RunningCopies.Process(identifier: 1, bundleIdentifier: "com.adobe.example\($0)", bundleURL: nil)
        }

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: open)

        #expect(plan.appsToQuit == ["com.adobe.examplephoto", "com.adobe.examplevideo"])
    }

    /// A cache folder is not always only a cache. A JetBrains IDE and Android Studio keep `LocalHistory` (the
    /// edits they recorded, which are in no repository) beside their caches, under a folder named after the
    /// vendor and not after the app, so the open app check never sees it. Deno keeps `location_data` there.
    @Test func leavesACacheFolderThatHoldsSomebodysWork() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/Google/AndroidStudio2026.1.4/LocalHistory/changes.storageData")
        try directory.file("home/Library/Caches/Google/AndroidStudio2026.1.4/caches/index.db")
        try directory.file("home/Library/Caches/JetBrains/IntelliJIdea2026.2/LocalHistory/changes.storageData")
        try directory.file("home/Library/Caches/deno/location_data/abc/kv.sqlite3")
        try directory.file("home/Library/Caches/org.Zellij-Contributors.Zellij/0.43.1/session_info/work/session-layout.kdl")
        try directory.file("home/Library/Caches/com.gone.app/old.db")

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
    }

    @Test func takesTheCacheOfRcloneOnlyOnceEverythingInItIsUploaded() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/rclone/vfs/drive/notes.txt", bytes: 4_096)
        for hasToUpload in [true, false] {
            try directory.rcloneKnows("home/Library/Caches/rclone/vfsMeta/drive/notes.txt", hasToUpload: hasToUpload)
            let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

            #expect(plan.removable.map(\.lastPathComponent) == (hasToUpload ? [] : ["rclone"]))
            #expect(Array(plan.refused.values) == (hasToUpload ? [.holdsWorkKeptInACache] : []))
        }
    }

    @Test func leavesTheModelsBuzzKeepsInCachesToDeveloper() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/Buzz/models/whisper/base.pt")
        try directory.file("home/Library/Caches/com.gone.app/old.db")

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(plan.leftToDeveloper.map(\.lastPathComponent) == ["Buzz"])
    }

    @Test func leavesTheBrowserCamoufoxDownloadedToDeveloper() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/camoufox/Camoufox.app/Contents/Info.plist")
        try directory.file("home/Library/Caches/com.gone.app/old.db")

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(plan.leftToDeveloper.map(\.lastPathComponent) == ["camoufox"])
    }

    @Test func leavesTheBuildCacheOfArduinoToDeveloper() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/arduino/cores/abc/core.a")
        try directory.file("home/Library/Caches/com.gone.app/old.db")

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(plan.leftToDeveloper.map(\.lastPathComponent) == ["arduino"])
    }

    @Test func leavesTheBrowserProfilesOfPlaywrightMCPToDeveloper() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/ms-playwright-mcp/mcp-chrome-1a2b3c4/Default/Cookies")
        try directory.file("home/Library/Caches/com.gone.app/old.db")

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(plan.leftToDeveloper.map(\.lastPathComponent) == ["ms-playwright-mcp"])
    }

    @Test func holdsBackTheHomesOfRustupAndCargoMovedIntoCaches() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/rustup/settings.toml")
        try directory.file("home/Library/Caches/rustup/toolchains/stable-aarch64-apple-darwin/bin/rustc")
        try directory.file("home/Library/Caches/cargo/bin/cargo")
        try directory.file("home/Library/Caches/cargo-installs/.crates2.json")
        try directory.file("home/Library/Caches/org.example.tool/settings.toml")

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        let held = Dictionary(uniqueKeysWithValues: plan.removable.map { ($0.lastPathComponent, plan.heldBack[$0]) })
        #expect(held["rustup"] == .some(.holdsWhatAToolKeeps))
        #expect(held["cargo"] == .some(.holdsWhatAToolKeeps))
        #expect(held["cargo-installs"] == .some(.holdsWhatAToolKeeps))
        #expect(held["org.example.tool"] == .some(nil))
    }

    @Test func saysWhyItLeavesAloneWhatTheGuardRefuses() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/org.example.Editor/LocalHistory/changes.storageData")
        try directory.file("home/Library/Caches/org.example.Kept/LocalHistory/changes.storageData")
        try directory.file("home/Library/Caches/JetBrains/IntelliJIdea2026.2/LocalHistory/changes.storageData")
        try directory.file("home/Library/Caches/JetBrains/IntelliJIdea2026.2/caches/index.db")
        try directory.file("home/Library/Caches/com.gone.app/old.db")
        let kept = directory.url.appending(path: "home/Library/Caches/org.example.Kept", directoryHint: .isDirectory)

        let plan = await SpaceRemoval.plan(
            for: item(directory), environment: environment(directory), exclusions: Exclusions(paths: [kept]),
            running: [:]
        )

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(plan.leftToDeveloper.map(\.lastPathComponent) == ["JetBrains"])
        let refused = plan.refused.map { "\($0.key.lastPathComponent): \($0.value)" }
        #expect(refused == ["org.example.Editor: holdsWorkKeptInACache"])
    }

    @Test func neverOffersTheFolderItself() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.gone.app/old.db")

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        #expect(!plan.removable.contains { $0.lastPathComponent == "Caches" })
    }

    @Test func appliesTheUsersExclusions() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.keep.app/keep.db")
        try directory.file("home/Library/Caches/com.gone.app/old.db")
        let kept = directory.url.appending(path: "home/Library/Caches/com.keep.app", directoryHint: .isDirectory)

        let plan = await SpaceRemoval.plan(
            for: item(directory),
            environment: environment(directory),
            exclusions: Exclusions(paths: [kept]),
            running: [:]
        )

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
    }

    @Test func leavesAnExcludedAppsOwnFolderAlone() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/org.example.Notes/keep.db")
        try directory.file("home/Library/Caches/com.gone.app/old.db")

        let plan = await SpaceRemoval.plan(
            for: item(directory),
            environment: environment(directory),
            exclusions: Exclusions(bundleIdentifiers: ["org.example.Notes"]),
            running: [:]
        )

        #expect(plan.removable.map(\.lastPathComponent) == ["com.gone.app"])
    }

    /// The figure on the screen is what emptying will free, not what the folder holds.
    @Test func sizeCountsOnlyWhatWillActuallyGo() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.open.app/big.db", bytes: 40_000)
        try directory.file("home/Library/Caches/com.gone.app/small.db", bytes: 4_000)

        let plan = await SpaceRemoval.plan(
            for: item(directory),
            environment: environment(directory),
            running: ["comopenapp": ["Open"]]
        )

        #expect(plan.sizes.keys.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(try #require(plan.sizes.values.first) >= 4_000)
    }

    /// What may exist nowhere else is never selected for the person: a child with a wallet or a repository inside
    /// is left for them to choose, with its reason.
    @Test func aChildHoldingAWalletOrARepositoryIsLeftToChoose() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.coin.app/wallets/default", bytes: 100)
        try directory.file("home/Library/Caches/com.tool.app/mirror/.git/HEAD", bytes: 100)
        try directory.file("home/Library/Caches/com.gone.app/old.db", bytes: 100)

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        let reasons = plan.removable.map { "\($0.lastPathComponent): \(plan.heldBack[$0].map(\.rawValue) ?? "none")" }.sorted()
        #expect(reasons == ["com.coin.app: holdsAWallet", "com.gone.app: none", "com.tool.app: holdsRepository"])
        #expect(plan.suggested.map(\.lastPathComponent) == ["com.gone.app"])
    }

    /// Each removed item is recorded with its size, so History shows what a cleanup freed. A child that did not
    /// answer in time still goes, and only its size is unknown.
    @Test func aChildThatDidNotAnswerStillGoesAndHasNoSize() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/com.slow.app/blob", bytes: 40_000)
        try directory.file("home/Library/Caches/com.gone.app/small.db", bytes: 4_000)

        let plan = await SpaceRemoval.plan(
            for: item(directory),
            environment: environment(directory),
            exclusions: .none,
            running: [:]
        ) { url in
            url.lastPathComponent == "com.slow.app" ? nil : await FileSize.contents(of: url)
        }

        #expect(Set(plan.removable.map(\.lastPathComponent)) == ["com.slow.app", "com.gone.app"])
        #expect(plan.sizes.keys.map(\.lastPathComponent) == ["com.gone.app"])
        #expect(plan.heldBack.map { "\($0.key.lastPathComponent): \($0.value.rawValue)" } == ["com.slow.app: notMeasured"])
    }

    @Test func leavesWhatFinderLeavesInAFolderAlone() async throws {
        let directory = try TemporaryDirectory()
        for path in [".DS_Store", ".localized", "org.example.app/blob"] {
            try directory.file("home/Library/Caches/\(path)", bytes: 4_000)
        }

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        #expect(plan.removable.map(\.lastPathComponent) == ["org.example.app"])
    }

    @Test func measuresAFewChildrenAtATime() async throws {
        let directory = try TemporaryDirectory()
        for index in 0..<8 {
            try directory.file("home/Library/Caches/org.example.app\(index)/blob", bytes: 4_000)
        }
        let running = Mutex((now: 0, most: 0))

        let plan = await SpaceRemoval.plan(
            for: item(directory),
            environment: environment(directory),
            exclusions: .none,
            running: [:]
        ) { _ in
            running.withLock { $0.now += 1; $0.most = max($0.most, $0.now) }
            try? await Task.sleep(for: .milliseconds(500))
            running.withLock { $0.now -= 1 }
            return FolderContents(size: 4_000, holdsRepository: false)
        }

        #expect(plan.sizes.count == 8)
        #expect(running.withLock { $0.most } == LeftoverScanner.concurrentMeasurements)
    }

    /// A plan made again as the disk changes keeps what the person chose and is still there, but for a child Peel
    /// recommended and no longer does, and selects nothing for them, in the first plan or among the new children.
    @Test func aPlanMadeAgainKeepsWhatThePersonChose() {
        let caches = URL(filePath: "/Users/x/Library/Caches", directoryHint: .isDirectory)
        let (kept, deselected, chosenByHand, unmeasured, new, gone, noLongerMeasured) = (
            caches.appending(path: "com.a"), caches.appending(path: "com.b"), caches.appending(path: "com.c"),
            caches.appending(path: "com.d"), caches.appending(path: "com.e"), caches.appending(path: "com.f"),
            caches.appending(path: "com.g")
        )
        let first = SpaceRemoval.Plan(
            removable: [kept, deselected, chosenByHand, unmeasured, gone, noLongerMeasured],
            inUse: [],
            leftToDeveloper: [],
            sizes: [kept: 1, deselected: 2, gone: 5, noLongerMeasured: 7]
        )
        #expect(first.selection(keeping: [], canUseHelper: true).isEmpty)

        let again = SpaceRemoval.Plan(
            removable: [kept, deselected, chosenByHand, unmeasured, new, noLongerMeasured],
            inUse: [],
            leftToDeveloper: [],
            sizes: [kept: 1, deselected: 2, chosenByHand: 3, unmeasured: 4, new: 6]
        )
        let selected: Set = [kept, chosenByHand, gone, noLongerMeasured]
        #expect(again.selection(keeping: selected, after: first, canUseHelper: true) == [kept, chosenByHand])
    }

    @Test func thePageOfAnAreaListsUnknownSizesFirstThenTheLargest() {
        let items = ["small", "unknown", "large"].map { URL(filePath: "/org.example/\($0)") }
        let plan = SpaceRemoval.Plan(
            removable: items, inUse: [], leftToDeveloper: [], sizes: [items[0]: 1, items[2]: 9]
        )
        #expect(plan.rows == [items[1], items[2], items[0]])
    }

    @Test func anAreaSelectsNothingUntilThePersonDoes() {
        let caches = URL(filePath: "/Users/x/Library/Caches", directoryHint: .isDirectory)
        let (measured, chosen) = (caches.appending(path: "com.a"), caches.appending(path: "com.b"))
        let plan = SpaceRemoval.Plan(
            removable: [measured, chosen], inUse: [], leftToDeveloper: [], sizes: [measured: 1, chosen: 2]
        )
        #expect(plan.selection(keeping: [], canUseHelper: true).isEmpty)
        #expect(plan.selection(keeping: [chosen], canUseHelper: true) == [chosen])
        #expect(Set(plan.selectableRows(canUseHelper: true).recommended) == [measured, chosen])
    }

    @Test func aChildThatWaitsForTheHelperCanBeSelectedOnlyOnceTheHelperCanAct() {
        let caches = URL(filePath: "/Library/Caches", directoryHint: .isDirectory)
        let vendor = caches.appending(path: "org.example.Vendor")
        let system = caches.appending(path: "org.example.System")
        let plan = SpaceRemoval.Plan(
            removable: [vendor, system], inUse: [], leftToDeveloper: [], sizes: [vendor: 1, system: 2],
            needsTheHelper: [system]
        )
        #expect(plan.selection(keeping: [vendor, system], canUseHelper: false) == [vendor])
        #expect(plan.selection(keeping: [vendor, system], canUseHelper: true) == [vendor, system])
    }

    @Test func aLinkToASilentDiskIsListedAsLeftAloneUnlessItIsExcluded() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/org.example.app/blob")
        let caches = directory.url.appending(path: "home/Library/Caches")
        for name in ["org.example.silent", "org.example.excluded"] {
            try FileManager.default.createSymbolicLink(
                at: caches.appending(path: name), withDestinationURL: URL(filePath: "/Volumes/org.example.Silent")
            )
        }
        let exclusions = Exclusions(paths: [caches.appending(path: "org.example.excluded")])
        let mounted = try directory.directory("home/Library/Caches/org.example.mounted")

        let plan = await UnansweringDisk.mounted(at: [mounted, URL(filePath: "/Volumes/org.example.Silent")]) {
            await SpaceRemoval.plan(
                for: item(directory), environment: environment(directory), exclusions: exclusions, running: [:]
            )
        }

        #expect(Set(plan.removable.map(\.lastPathComponent)) == [
            "org.example.app", "org.example.silent", "org.example.mounted",
        ])
        #expect(Dictionary(uniqueKeysWithValues: plan.heldBack.map { ($0.key.lastPathComponent, $0.value) }) == [
            "org.example.silent": .diskDidNotAnswer, "org.example.mounted": .diskDidNotAnswer,
        ])
    }

    @Test(.permissionsHold) func whatMacOSKeepsClosedDoesNotWaitForTheHelper() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/org.example.app/blob")
        let closed = try directory.directory("home/Library/Caches/org.example.app")
        try directory.setPermissions(0, of: "home/Library/Caches/org.example.app")
        defer { try? directory.setPermissions(0o755, of: "home/Library/Caches/org.example.app") }
        func plan() async -> SpaceRemoval.Plan {
            await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])
        }

        #expect(await plan().needsTheHelper.map(\.lastPathComponent) == ["org.example.app"])
        await FullDiskAccess.$listing.withValue(FullDiskAccess.keeping([closed], closedWith: .missing)) {
            let plan = await plan()
            #expect(plan.needsTheHelper.isEmpty)
            #expect(plan.heldBack.map { [$0.key.lastPathComponent: $0.value] } == [["org.example.app": .couldNotLookInside]])
        }
    }

    @Test(.permissionsHold) func listsAFolderItCannotLookIntoAsLeftAlone() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Caches/org.example.app/closed/blob")
        try directory.setPermissions(0, of: "home/Library/Caches/org.example.app/closed")
        defer { try? directory.setPermissions(0o755, of: "home/Library/Caches/org.example.app/closed") }

        let plan = await SpaceRemoval.plan(for: item(directory), environment: environment(directory), running: [:])

        #expect(plan.removable.map(\.lastPathComponent) == ["org.example.app"])
        #expect(plan.heldBack.map { [$0.key.lastPathComponent: $0.value] } == [["org.example.app": .couldNotLookInside]])
        #expect(plan.refused.isEmpty)
        #expect(plan.selectableRows(canUseHelper: true).selectable.isEmpty)
        #expect(plan.movable(canUseHelper: true).reading == .exactly(0))
    }

    @Test func countsOnlyWhatCanBeMovedNow() {
        let caches = URL(filePath: "/Library/Caches", directoryHint: .isDirectory)
        let (open, system, beyond) = (caches.appending(path: "a"), caches.appending(path: "b"), caches.appending(path: "c"))
        let plan = SpaceRemoval.Plan(
            removable: [open, system, beyond], inUse: [], leftToDeveloper: [],
            sizes: [open: 20, system: 10, beyond: 5], heldBack: [beyond: .beyondTheHelper], needsTheHelper: [system]
        )

        #expect(plan.movable(canUseHelper: false) == SizeTotal(known: 20, isComplete: true))
        #expect(plan.movable(canUseHelper: true) == SizeTotal(known: 30, isComplete: true))
        var unread = plan
        unread.unreadable = [caches.appending(path: "d")]
        #expect(unread.movable(canUseHelper: true) == SizeTotal(known: 30, isComplete: false))
    }
}
