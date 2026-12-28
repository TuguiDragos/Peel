import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI

/// Settings > General over models that read and ask nothing of the Mac.
@MainActor
struct MadeUpGeneralPane {
    let selfUninstall: SelfUninstall
    let exclusions: ExclusionsStore
    let view: AnyView
    private let madeUp: MadeUpDefaults

    init(findingTheWay: @escaping () async -> SelfUninstall.Way = { .removePeel }) throws {
        selfUninstall = SelfUninstall(tell: { _, _ in }, findingTheWay: findingTheWay)
        madeUp = try MadeUpDefaults()
        let folder = madeUp.folder
        exclusions = ExclusionsStore(store: ExclusionStore(url: folder.appending(path: "exclusions.json")))
        let helper = HelperModel.notAsking()
        let history = RemovalHistoryStore(
            log: RemovalLog(url: folder.appending(path: "removals.json")),
            refusals: RefusalLog(url: folder.appending(path: "refusals.json")),
            knowsTheExclusions: { true }
        )
        let library = AppLibrary(
            defaults: madeUp.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "notes.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json")), home: folder
        )
        view = AnyView(
            GeneralSettingsView()
                .environment(TrashMonitor { _ in }).environment(library)
                .environment(HomebrewLibrary(exclusions: { Exclusions() }))
                .environment(helper).environment(history).environment(exclusions).environment(StandingWork())
                .environment(HomeModel(helper: helper, defaults: madeUp.defaults)).environment(selfUninstall)
                .environment(TweakLibrary.overStandIns(keepingIn: madeUp))
        )
    }

    func forget() {
        madeUp.forget()
    }
}
