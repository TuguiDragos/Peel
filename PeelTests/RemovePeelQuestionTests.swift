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

    @Test func theQuestionPromisesOnlyWhatTheExclusionsLetGo() {
        let library = URL(filePath: "/Users/someone/Library")
        let history = library.appending(path: "Application Support/Peel/removals.json")
        let settings = library.appending(path: "Preferences/com.tuguidragos.Peel.plist")
        let cache = library.appending(path: "Caches/com.tuguidragos.Peel")
        let said = { (kept: SelfRemoval.Kept) in GeneralSettingsView.removePeelFiles(keeping: kept) }
        let all = String(localized: GeneralSettingsView.removePeelQuestion)
        let page = "What you set in Tweaks and on the Terminal page stays as it is."

        #expect(said(SelfRemoval.Kept()) == all)
        #expect(said(SelfRemoval.Kept(inTheFolder: [history], files: [cache]))
            == all + "\n\nYour exclusions keep removals.json and /Users/someone/Library/Caches/com.tuguidragos.Peel where they are.")
        #expect(said(SelfRemoval.Kept(folder: true))
            == "Peel and its own files go to the Trash, and its settings are cleared. Your exclusions keep its folder in Application Support where it is, with History, your exclusions, and your saved settings. \(page)")
        #expect(said(SelfRemoval.Kept(files: [settings], settings: true))
            == "Peel, its own files, and its folder in Application Support go to the Trash, and its settings stay. That folder holds History, your exclusions, and your saved settings. \(page)\n\nYour exclusions keep /Users/someone/Library/Preferences/com.tuguidragos.Peel.plist where it is.")
        #expect(said(SelfRemoval.Kept(folder: true, files: [settings], settings: true))
            == "Peel and its own files go to the Trash, and its settings stay. Your exclusions keep its folder in Application Support where it is, with History, your exclusions, and your saved settings. \(page)\n\nYour exclusions keep /Users/someone/Library/Preferences/com.tuguidragos.Peel.plist where it is.")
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
}

@MainActor
struct RemovePeelRowTests {
    @Test func whilePeelRemovesItselfItsSpinnerStandsBesideTheButton() async throws {
        let pane = try MadeUpGeneralPane()
        defer { pane.forget() }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 2400), styleMask: [.titled], backing: .buffered,
            defer: false
        )
        let host = NSHostingView(rootView: pane.view)
        window.contentView = host
        let (waiting, ends) = AsyncStream<Void>.makeStream()
        let removal = Task {
            await pane.selfUninstall.runAlone(quitGuard: QuitGuard(asksToStop: { false }, answer: { _ in })) {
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
