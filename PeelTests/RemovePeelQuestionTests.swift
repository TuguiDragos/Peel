import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

struct RemovePeelQuestionTests {
    /// The helper serves every account, so the question says it goes whenever it is registered.
    @Test func theQuestionSaysTheHelperAndTheLoginItemGoOnlyWhileThereAreSome() throws {
        let both = try #require(SelfUninstall.whatGoesFirst(helperIsRegistered: true, opensAtLogin: true))
        let helper = try #require(SelfUninstall.whatGoesFirst(helperIsRegistered: true, opensAtLogin: false))
        let login = try #require(SelfUninstall.whatGoesFirst(helperIsRegistered: false, opensAtLogin: true))

        #expect(Set([both, helper, login]).count == 3)
        #expect(SelfUninstall.whatGoesFirst(helperIsRegistered: false, opensAtLogin: false) == nil)
    }

    @Test func whileMacOSHasNotSaidHowTheHelperStandsTheQuestionNamesItAndNoStepIsGuessed() throws {
        let notKnown = try #require(SelfUninstall.whatGoesFirst(helperIsRegistered: nil, opensAtLogin: false))
        #expect(notKnown == SelfUninstall.whatGoesFirst(helperIsRegistered: true, opensAtLogin: false))
        #expect(SelfUninstall.explanation(of: .leftToFinder, isAdministrator: false, helperIsRegistered: nil)
            == SelfUninstall.helperNotKnownYet)
    }

    @Test func theQuestionSaysWhatTheExclusionsKeepOfItsFolder() {
        let folder = URL(filePath: "/Users/someone/Library/Application Support/Peel")
        #expect(GeneralSettingsView.removePeelFiles(keeping: Exclusions(), folder: folder)
            == String(localized: GeneralSettingsView.removePeelQuestion))
        #expect(GeneralSettingsView.removePeelFiles(keeping: Exclusions(paths: [folder]), folder: folder)
            == "Peel and its own files go to the Trash, and its settings are cleared. Your exclusions keep its folder in Application Support where it is, with History, your exclusions, and your saved settings. What you set in Tweaks and on the Terminal page stays as it is.")
        let history = folder.appending(path: "removals.json")
        #expect(GeneralSettingsView.removePeelFiles(keeping: Exclusions(paths: [history]), folder: folder)
            == String(localized: GeneralSettingsView.removePeelQuestion) + " Your exclusions keep removals.json where it is.")
    }

    @Test func theQuestionSaysToTurnOnlyRunningAppsOffFirstWhilePeelHoldsTheDocksLists() {
        let dock = String(localized: GeneralSettingsView.turnOnlyRunningAppsOffFirst)
        let message = { (first: String?, holds: Bool) in
            GeneralSettingsView.removePeelMessage(first: first, files: "Files.", holdsWhatIsKeptInTheDock: holds)
        }

        #expect(message("First.", true) == "First.\n\nFiles.\n\n\(dock)")
        #expect(message(nil, true) == "Files.\n\n\(dock)")
        #expect(message("First.", false) == "First.\n\nFiles.")
        #expect(message(nil, false) == "Files.")
    }

    @Test func theCommandOfHomebrewSaysItTooWhilePeelHoldsTheDocksLists() async throws {
        let height = { (holds: Bool) in
            try await OwnSize.of(VStack(alignment: .leading, spacing: 0) {
                RemovedWithHomebrew(command: "brew uninstall --zap --cask peel", holdsWhatIsKeptInTheDock: holds)
            }).height
        }
        let sentence = try await OwnSize.of(Text(GeneralSettingsView.turnOnlyRunningAppsOffFirst).font(.callout))
        #expect(abs(try await height(true) - height(false) - sentence.height) < 0.5)
    }

    @Test func whatAnExcludedFolderKeptIsNamedOnceByThatFolder() {
        let folder = URL(filePath: "/Users/someone/Library/Application Support/Peel")
        let cache = URL(filePath: "/Users/someone/Library/Caches/com.tuguidragos.Peel")
        let stayed = [
            TrashFailure(url: folder.appending(path: "removals.json"), reason: .guarded(.excluded)),
            TrashFailure(url: folder.appending(path: "exclusions.json.lock"), reason: .guarded(.excluded)),
            TrashFailure(url: cache, reason: .locked),
        ]
        let shown = SelfUninstall.underTheirExclusions(stayed, exclusions: Exclusions(paths: [folder]))
        #expect(shown == [
            TrashFailure(url: folder, reason: .guarded(.excluded)), TrashFailure(url: cache, reason: .locked),
        ])
    }
}

@MainActor
struct RemovePeelRowTests {
    @Test func whilePeelRemovesItselfItsSpinnerStandsBesideTheButton() async throws {
        let scratch = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let helper = HelperModel.notAsking()
        let exclusions = ExclusionsStore(store: ExclusionStore(url: scratch.appending(path: "exclusions.json")))
        await exclusions.load()
        let history = RemovalHistoryStore(
            log: RemovalLog(url: scratch.appending(path: "removals.json")),
            refusals: RefusalLog(url: scratch.appending(path: "refusals.json")),
            knowsTheExclusions: { true }
        )
        let library = AppLibrary(
            defaults: madeUp.defaults,
            releaseNotesStore: ReleaseNotesStore(url: scratch.appending(path: "notes.json")),
            appMemory: AppMemory(url: scratch.appending(path: "apps.json")), home: scratch
        )
        let selfUninstall = SelfUninstall(tell: { _, _ in })
        let pane = GeneralSettingsView()
            .environment(TrashMonitor { _ in }).environment(library)
            .environment(HomebrewLibrary(exclusions: { Exclusions() }))
            .environment(helper).environment(history).environment(exclusions).environment(StandingWork())
            .environment(HomeModel(helper: helper, defaults: madeUp.defaults)).environment(selfUninstall)
            .environment(TweakLibrary.overStandIns(keepingIn: madeUp))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 2400), styleMask: [.titled], backing: .buffered,
            defer: false
        )
        let host = NSHostingView(rootView: pane)
        window.contentView = host
        let (waiting, ends) = AsyncStream<Void>.makeStream()
        let removal = Task {
            await selfUninstall.runAlone(quitGuard: QuitGuard(asksToStop: { false }, answer: { _ in })) {
                for await _ in waiting {}
            }
        }
        try await until("the spinner shows", pause: .milliseconds(10)) {
            host.layoutSubtreeIfNeeded()
            return Self.spinner(in: host) != nil
        }
        let shown = try #require(Self.spinner(in: host))
        let frame = shown.convert(shown.bounds, to: host)
        ends.finish()
        await removal.value

        #expect(frame.minX > host.bounds.width / 2, "the spinner stands at \(frame.minX), under the row")
    }

    private static func spinner(in view: NSView) -> NSProgressIndicator? {
        if let spinner = view as? NSProgressIndicator { return spinner }
        return view.subviews.lazy.compactMap(spinner(in:)).first
    }
}
