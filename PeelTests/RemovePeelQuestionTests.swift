import Foundation
@testable import Peel
@testable import PeelCore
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
