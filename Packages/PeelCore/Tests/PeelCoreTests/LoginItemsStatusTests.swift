import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct LoginItemsStatusTests {
    private func daemon(
        _ state: BackgroundItem.State, disabled: Bool = false, _ status: LoginItemsStatus?
    ) -> BackgroundItem {
        var job = BackgroundItem(
            label: "org.example.helper", kind: .daemon, source: .systemLibrary,
            plistURL: URL(filePath: "/Library/LaunchDaemons/org.example.helper.plist"),
            program: "/Library/Application Support/Example/helper", runsAtLoad: true, keepsAlive: true,
            ownerBundleIdentifier: nil, ownerName: nil, ownerURL: nil, isOrphan: false, state: state,
            isDisabled: disabled
        )
        job.loginItemsStatus = status
        return job
    }

    @Test func aJobSystemSettingsKeepsFromRunningIsOnlyTakenOutOfLaunchd() {
        for status in [LoginItemsStatus.turnedOff, .unknown] {
            #expect(daemon(.notLoaded, status).controls.isEmpty)
            #expect(!daemon(.notLoaded, status).offersControls)
            #expect(!daemon(.notLoaded, status).offersEnableOrDisable)
            #expect(daemon(.running(pid: 42), status).controls == [.stop])
            #expect(!daemon(.running(pid: 42), status).offersEnableOrDisable)
            #expect(daemon(.loaded, status).controls == [.unload])
            #expect(!daemon(.loaded, status).mayBeDisabled)
            #expect(daemon(.notLoaded, disabled: true, status).controls.isEmpty)
            #expect(daemon(.notLoaded, disabled: true, status).offersEnableOrDisable)
        }
        for status in [nil, .allowed, .notListedYet, .notFound] as [LoginItemsStatus?] {
            #expect(daemon(.notLoaded, status).controls == [.load])
            #expect(daemon(.running(pid: 42), status).controls == [.stop, .restart])
            #expect(daemon(.loaded, status).controls == [.runNow, .unload])
            #expect(daemon(.loaded, status).offersEnableOrDisable)
        }
        let disabled = daemon(.notLoaded, disabled: true, .turnedOff)
        #expect(BackgroundItemActions.refusal(toSwitch: daemon(.loaded, .turnedOff), on: false) != nil)
        #expect(BackgroundItemActions.refusal(toSwitch: disabled, on: true) == nil)
    }

    @Test func startAndRestartAskSystemSettingsAtTheMoment() async throws {
        let directory = try TemporaryDirectory()
        // No file is made, so whatever reached launchctl would find nothing to load.
        let read = BackgroundItem(
            label: "org.example.off", kind: .agent, source: .userLibrary,
            plistURL: directory.url.appending(path: "LaunchAgents/org.example.off.plist"), program: nil,
            runsAtLoad: true, keepsAlive: false, ownerBundleIdentifier: nil, ownerName: nil, ownerURL: nil,
            isOrphan: false, state: .notLoaded, isDisabled: false
        )
        #expect(read.controls == [.load])

        await LoginItemsStatus.$standIn.withValue({ _ in .turnedOff }) {
            await #expect(throws: BackgroundItemActions.Failure.turnedOffInSystemSettings) {
                try await BackgroundItemActions.start(read)
            }
            await #expect(throws: BackgroundItemActions.Failure.turnedOffInSystemSettings) {
                try await BackgroundItemActions.restart(read)
            }
        }
        await LoginItemsStatus.$standIn.withValue({ _ in .allowed }) {
            #expect(await BackgroundItemActions.refusal(toStart: read) == nil)
        }
    }

    @Test func aStartMacOSGivesNoAnswerForIsRefusedSayingSo() async throws {
        let directory = try TemporaryDirectory()
        let read = BackgroundItem(
            label: "org.example.silent", kind: .agent, source: .userLibrary,
            plistURL: directory.url.appending(path: "LaunchAgents/org.example.silent.plist"), program: nil,
            runsAtLoad: true, keepsAlive: false, ownerBundleIdentifier: nil, ownerName: nil, ownerURL: nil,
            isOrphan: false, state: .notLoaded, isDisabled: false
        )

        await LoginItemsStatus.$standIn.withValue({ _ in .unknown }) {
            await #expect(throws: BackgroundItemActions.Failure.notKnownInSystemSettings) {
                try await BackgroundItemActions.start(read)
            }
            await #expect(throws: BackgroundItemActions.Failure.notKnownInSystemSettings) {
                try await BackgroundItemActions.restart(read)
            }
        }
    }

    @Test func onlyAJobTurnedOffThereSaysItsSwitchIsInSystemSettings() {
        #expect(daemon(.notLoaded, .turnedOff).isTurnedOffInSystemSettings)
        for status in [nil, .allowed, .notListedYet, .notFound, .unknown] as [LoginItemsStatus?] {
            #expect(!daemon(.notLoaded, status).isTurnedOffInSystemSettings)
        }
    }

    @Test func aJobMacOSGivesNoAnswerForIsListedAsNotKnownAndNotAsTurnedOff() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/LaunchAgents/org.example.silent.plist", contents: job("org.example.silent"))
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let items = await LoginItemsStatus.$standIn.withValue({ _ in .unknown }) {
            await BackgroundItems.scan(environment: environment).items
        }

        let silent = try #require(items.first { $0.label == "org.example.silent" })
        #expect(silent.loginItemsStatus == .unknown)
        #expect(silent.isKeptOffBySystemSettings)
        #expect(!silent.isTurnedOffInSystemSettings)
    }

    @Test func aJobMacOSGivesNoAnswerForIsNotStartedAgainOnPutBackAndPeelSaysWhy() async throws {
        let directory = try TemporaryDirectory()
        let agent = try directory.file(
            "root/Library/LaunchAgents/org.example.agent.plist", contents: job("org.example.agent")
        )
        let started = Mutex<[String]>([])
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            startJob: { job, _ in started.withLock { $0.append(job.label) }; return .done },
            moveToTrash: { $0 }
        )
        let back = TrashedItem(originalURL: agent, trashedURL: agent, date: .now, stoppedJob: "org.example.agent")
        var helper = TrashService.HelperOfThePutBack()

        let unknown = await LoginItemsStatus.$standIn.withValue({ _ in .unknown }) {
            await service.putBackFinished(back, movedAside: nil, canUseHelper: true, helper: &helper)
        }
        let turnedOff = await LoginItemsStatus.$standIn.withValue({ _ in .turnedOff }) {
            await service.putBackFinished(back, movedAside: nil, canUseHelper: true, helper: &helper)
        }

        #expect(started.withLock { $0 }.isEmpty)
        #expect(unknown.jobNotStarted == JobNotStarted(label: "org.example.agent", reason: .mayRunNotKnown))
        #expect(turnedOff.jobNotStarted == nil, "a job the person turned off stays off without a word")
    }

    @Test func aFileTheCommonAnswerLacksIsAskedAboutAlone() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("LaunchAgents")
        let known = folder.appending(path: "org.example.known.plist")
        let added = folder.appending(path: "org.example.added.plist")
        let together = SlowQuestion {
            LoginItemsStatus.Answers(began: .now, statuses: [PathPattern.comparablePath(of: known): .turnedOff])
        }
        let asked = Mutex<[String]>([])

        let statuses = await LoginItemsStatus.of(
            [known, added], together: together, inFolders: [PathPattern.comparablePath(of: folder)], within: 600
        ) { plist in
            asked.withLock { $0.append(plist.lastPathComponent) }
            return .allowed
        }

        #expect(statuses[known] == .turnedOff)
        #expect(statuses[added] == .allowed)
        #expect(asked.withLock { $0 } == ["org.example.added.plist"])
    }

    @Test func nothingIsAskedAboutAloneWhileTheCommonQuestionGoesUnanswered() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("LaunchAgents")
        let inside = folder.appending(path: "org.example.inside.plist")
        let outside = directory.url.appending(path: "org.example.outside.plist")
        let never = DispatchSemaphore(value: 0)
        defer { never.signal() }
        let together = SlowQuestion {
            _ = never.wait(timeout: .now() + 3_600)
            return LoginItemsStatus.Answers(began: .now, statuses: [:])
        }
        let asked = Mutex(0)

        let statuses = await LoginItemsStatus.of(
            [inside, outside], together: together, inFolders: [PathPattern.comparablePath(of: folder)]
        ) { _ in
            asked.withLock { $0 += 1 }
            return .allowed
        }

        #expect(statuses == [inside: .unknown, outside: .unknown])
        #expect(asked.withLock { $0 } == 0)
    }

    @Test func aCommonAnswerBegunTooLongBeforeTheAskingIsAskedForAgain() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("LaunchAgents")
        let plist = folder.appending(path: "org.example.agent.plist")
        let asked = Mutex(0)
        let together = SlowQuestion {
            let time = asked.withLock {
                $0 += 1
                return $0
            }
            return LoginItemsStatus.Answers(
                began: time == 1 ? ContinuousClock.now.advanced(by: .seconds(-60)) : .now,
                statuses: [PathPattern.comparablePath(of: plist): time == 1 ? .turnedOff : .allowed]
            )
        }

        let statuses = await LoginItemsStatus.of(
            [plist], together: together, inFolders: [PathPattern.comparablePath(of: folder)], within: 600
        ) { _ in .notFound }

        #expect(statuses[plist] == .allowed)
        #expect(asked.withLock { $0 } == 2)
    }

    @Test func aFileMacOSGivesNoAnswerForAloneIsNotKnown() async throws {
        let directory = try TemporaryDirectory()
        let plist = directory.url.appending(path: "org.example.silent.plist")
        let never = DispatchSemaphore(value: 0)
        defer { never.signal() }

        let statuses = await LoginItemsStatus.of([plist], together: nil, inFolders: []) { _ in
            _ = never.wait(timeout: .now() + 3_600)
            return .allowed
        }

        #expect(statuses == [plist: .unknown])
    }

    @Test func theScanReadsWhatSystemSettingsSaysOfEachJobFile() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/LaunchAgents/org.example.off.plist", contents: job("org.example.off"))
        try directory.file("root/Library/LaunchDaemons/org.example.on.plist", contents: job("org.example.on"))
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let status: @Sendable (URL) -> LoginItemsStatus = {
            $0.lastPathComponent == "org.example.off.plist" ? .turnedOff : .allowed
        }
        let items = await LoginItemsStatus.$standIn.withValue(status) {
            await BackgroundItems.scan(environment: environment).items
        }

        #expect(items.first { $0.label == "org.example.off" }?.loginItemsStatus == .turnedOff)
        #expect(items.first { $0.label == "org.example.on" }?.loginItemsStatus == .allowed)
    }

    @Test func aScanThatWasStoppedAsksNothingAboutItsJobFiles() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/LaunchAgents/org.example.agent.plist", contents: job("org.example.agent"))
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let asked = Mutex(0)
        let status: @Sendable (URL) -> LoginItemsStatus = { _ in
            asked.withLock { $0 += 1 }
            return .allowed
        }

        _ = await LoginItemsStatus.$standIn.withValue(status) { await BackgroundItems.scan(environment: environment) }
        let askedByAWholeScan = asked.withLock { $0 }
        #expect(askedByAWholeScan > 0)
        let stopped = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await LoginItemsStatus.$standIn.withValue(status) {
                await BackgroundItems.scan(environment: environment).items.map(\.label)
            }
        }

        #expect(await stopped.value.contains("org.example.agent"))
        #expect(asked.withLock { $0 } == askedByAWholeScan)
    }

    @Test func asksSystemSettingsOnlyAboutAFileInTheFoldersItReads() {
        func job(_ source: BackgroundItem.Source, at path: String?) -> BackgroundItem {
            BackgroundItem(
                label: "org.example.agent", kind: .agent, source: source, plistURL: path.map { URL(filePath: $0) },
                program: "/usr/local/bin/agent", runsAtLoad: true, keepsAlive: false, ownerBundleIdentifier: nil,
                ownerName: nil, ownerURL: nil, isOrphan: false, state: .notLoaded, isDisabled: false
            )
        }
        let agents = URL.homeDirectory.appending(path: "Library/LaunchAgents/org.example.agent.plist")

        #expect(LoginItemsStatus.plist(of: job(.userLibrary, at: agents.path(percentEncoded: false))) != nil)
        #expect(LoginItemsStatus.plist(of: job(.otherFile, at: "/Users/Shared/org.example.agent.plist")) == nil)
        #expect(LoginItemsStatus.plist(of: job(.app, at: nil)) == nil)
    }

    private func job(_ label: String) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>Label</key><string>\(label)</string></dict></plist>
        """.utf8)
    }
}
