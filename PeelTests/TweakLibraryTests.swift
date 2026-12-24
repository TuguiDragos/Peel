import Foundation
@testable import Peel
import PeelCore
import Synchronization
import Testing

final class FakeTweakStore: TweakStoring {
    var values: [String: Any] = [:]
    var refuses: Set<Tweak.ID> = []

    func beginReading() {}

    func state(of tweak: Tweak) -> TweakState {
        let value = values[tweak.id]
        switch tweak.kind {
        case .aSwitch(let wanted), .aSwitchForThisAppAlone(let wanted):
            let isOn = switch wanted {
            case .boolean(let flag): value as? Bool == flag
            case .number(let number): value as? Double == number
            case .text(let text): value as? String == text
            }
            return TweakState(isOn: isOn, isManaged: false, text: nil)
        case .folder, .name:
            let text = value as? String
            return TweakState(isOn: text?.isEmpty == false, isManaged: false, text: text)
        }
    }

    func storedValue(of tweak: Tweak) -> Any? { values[tweak.id] }

    func turnOn(_ tweak: Tweak, text: String?) -> Bool {
        guard !refuses.contains(tweak.id) else { return false }
        switch tweak.kind {
        case .aSwitch(let wanted), .aSwitchForThisAppAlone(let wanted):
            values[tweak.id] = switch wanted {
            case .boolean(let flag): flag
            case .number(let number): number
            case .text(let text): text
            }
        case .folder, .name:
            values[tweak.id] = text
        }
        return true
    }

    func restore(_ value: Any?, for tweak: Tweak) -> Bool {
        guard !refuses.contains(tweak.id) else { return false }
        values[tweak.id] = value
        return true
    }
}

struct TweakLibraryTests {
    /// Tweaks that restart nothing, so a test never ends a process of the Mac it runs on.
    private static let quiet = TweakCatalog.all.filter { $0.restart == .none && $0.group == .screenshots }

    /// The restarts a library asked for, in order, instead of a `killall` of this Mac's own processes.
    private final class Restarts {
        var asked: [Tweak.Restart] = []
    }

    private final class Said {
        var lines: [String] = []
    }

    private func makeLibrary(
        store: FakeTweakStore, restarts: Restarts = Restarts()
    ) throws -> (TweakLibrary, MadeUpDefaults) {
        let made = try MadeUpDefaults()
        let library = TweakLibrary.overStandIns(store: store, keepingIn: made) { needed in
            await MainActor.run { restarts.asked.append(needed) }
        }
        return (library, made)
    }

    @Test func turnAllOffPutsBackOnlyWhatPeelChangedAndRestartsEachProcessOnce() async throws {
        let store = FakeTweakStore()
        let restarts = Restarts()
        let (library, made) = try makeLibrary(store: store, restarts: restarts)
        defer { made.forget() }
        let docks = TweakCatalog.all.filter { $0.restart == .dock && $0.empties.isEmpty }
        let byPeel = docks.prefix(2)
        let byHand = try #require(docks.dropFirst(2).first)
        #expect(store.turnOn(byHand, text: nil))
        for tweak in byPeel { await library.set(tweak, on: true).value }
        #expect(library.peelsChanges == Set(byPeel.map(\.id)))
        #expect(restarts.asked == [.dock, .dock])

        await library.turnAllOff()

        #expect(byPeel.allSatisfy { store.values[$0.id] == nil })
        #expect(store.state(of: byHand).isOn, "a setting the person made is theirs")
        #expect(library.peelsChanges.isEmpty)
        #expect(restarts.asked == [.dock, .dock, .dock])
    }

    private static let keptInTheDock: [DockList: [String]] = [.persistent: ["Calculator", "Chess"], .others: ["Shared"]]

    @Test func whatIsKeptInTheDockComesBackHoweverSoonTheSwitchGoesOff() async throws {
        let onlyRunning = try #require(TweakCatalog.all.first { !$0.empties.isEmpty })
        for turnsAllOff in [false, true] {
            let (store, made, dock) = (FakeTweakStore(), try MadeUpDefaults(), StandInDock(Self.keptInTheDock))
            defer { made.forget() }
            let library = TweakLibrary.overStandIns(store: store, keepingIn: made, dock: dock)

            dock.showsOnlyRunningApps.store(true, ordering: .relaxed)
            await library.set(onlyRunning, on: true).value
            dock.showsOnlyRunningApps.store(false, ordering: .relaxed)
            if turnsAllOff { await library.turnAllOff() } else { await library.set(onlyRunning, on: false).value }

            #expect(dock.names(in: .persistent) == ["Calculator", "Chess"], "Turn All Off: \(turnsAllOff)")
            #expect(dock.names(in: .others) == ["Shared"], "Turn All Off: \(turnsAllOff)")
        }
    }

    @Test func whatIsKeptInTheDockComesBackWhenTheSwitchWentOffElsewhere() async throws {
        let onlyRunning = try #require(TweakCatalog.all.first { !$0.empties.isEmpty })
        let (store, made, dock) = (FakeTweakStore(), try MadeUpDefaults(), StandInDock(Self.keptInTheDock))
        defer { made.forget() }
        dock.showsOnlyRunningApps.store(true, ordering: .relaxed)
        await TweakLibrary.overStandIns(store: store, keepingIn: made, dock: dock).set(onlyRunning, on: true).value
        store.values[onlyRunning.id] = nil
        dock.showsOnlyRunningApps.store(false, ordering: .relaxed)
        await dock.endTheDock(withoutSaving: false)
        #expect(dock.names(in: .persistent).isEmpty)

        let reopened = TweakLibrary.overStandIns(store: store, keepingIn: made, dock: dock)
        await reopened.putBackWhatTheDockEmptied()?.value

        #expect(dock.names(in: .persistent) == ["Calculator", "Chess"])
        #expect(dock.names(in: .others) == ["Shared"])
        #expect(reopened.putBackWhatTheDockEmptied() == nil, "nothing is kept once it is back")
    }

    @Test func theNotePromisesTheDockBackOnlyWhilePeelCanGiveItBack() async throws {
        let onlyRunning = try #require(TweakCatalog.all.first { !$0.empties.isEmpty })
        let (store, made, dock) = (FakeTweakStore(), try MadeUpDefaults(), StandInDock(Self.keptInTheDock))
        defer { made.forget() }
        let library = TweakLibrary.overStandIns(store: store, keepingIn: made, dock: dock)
        let promise = String(localized: try #require(onlyRunning.words.aside))
        let note = { TweakRow(tweak: onlyRunning).note(for: library.state(of: onlyRunning), in: library) }
        #expect(note().contains(promise))

        store.values[onlyRunning.id] = true
        library.refresh()
        #expect(!note().contains(promise), "it was turned on outside Peel")

        store.values[onlyRunning.id] = nil
        await library.set(onlyRunning, on: true).value
        #expect(note().contains(promise))
    }

    @Test func aSwitchThatIsStillOnOrWasRefusedRestartsNothing() async throws {
        let onlyRunning = try #require(TweakCatalog.all.first { !$0.empties.isEmpty })
        let (store, made, dock) = (FakeTweakStore(), try MadeUpDefaults(), StandInDock(Self.keptInTheDock))
        defer { made.forget() }
        let library = TweakLibrary.overStandIns(store: store, keepingIn: made, dock: dock)
        store.refuses = [onlyRunning.id]
        await library.set(onlyRunning, on: true).value
        #expect(library.putBackWhatTheDockEmptied() == nil, "a refused switch keeps nothing")

        store.refuses = []
        dock.showsOnlyRunningApps.store(true, ordering: .relaxed)
        await library.set(onlyRunning, on: true).value
        let restarts = dock.restarts.load(ordering: .relaxed)
        await library.putBackWhatTheDockEmptied()?.value

        #expect(dock.restarts.load(ordering: .relaxed) == restarts)
    }

    @Test func putBackHandsTheScreenshotFolderToMacOSWhenTheFolderFromBeforeIsGone() async throws {
        let store = FakeTweakStore()
        let (library, made) = try makeLibrary(store: store)
        defer { made.forget() }
        let folder = try #require(TweakCatalog.all.first { $0.kind == .folder })
        let gone = FileManager.default.temporaryDirectory.appending(path: "TweakLibraryTests-\(UUID().uuidString)")
        store.values[folder.id] = gone.path(percentEncoded: false)
        await library.turnOn(folder, text: "/Users/Shared")

        await library.reset(folder)

        #expect(store.values[folder.id] == nil)
        #expect(library.foldersLeftToMacOS == [folder.id])
        #expect(!library.isChangedByPeel(folder))
        await library.turnOn(folder, text: "/Users/Shared")
        #expect(library.foldersLeftToMacOS.isEmpty)
    }

    @Test func aChosenFolderThatCanNoLongerTakeScreenshotsIsSaidOnItsRow() async throws {
        let store = FakeTweakStore()
        let (library, made) = try makeLibrary(store: store)
        defer { made.forget() }
        let folder = try #require(TweakCatalog.all.first { $0.kind == .folder })
        let gone = FileManager.default.temporaryDirectory.appending(path: "TweakLibraryTests-\(UUID().uuidString)")

        await library.takeScreenshotFolder(gone, for: folder)

        #expect(library.foldersNotTaken == [folder.id])
        #expect(store.values[folder.id] == nil)
        library.forgetNotices()
        #expect(library.foldersNotTaken.isEmpty)
    }

    @Test func putBackReturnsAScreenshotFolderThatIsStillThere() async throws {
        let store = FakeTweakStore()
        let (library, made) = try makeLibrary(store: store)
        defer { made.forget() }
        let folder = try #require(TweakCatalog.all.first { $0.kind == .folder })
        let before = FileManager.default.temporaryDirectory.appending(
            path: "TweakLibraryTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: before, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: before) }
        store.values[folder.id] = ScreenshotFolder.setting(for: before)
        await library.turnOn(folder, text: "/Users/Shared")

        await library.reset(folder)

        #expect(store.values[folder.id] as? String == ScreenshotFolder.setting(for: before))
        #expect(library.foldersLeftToMacOS.isEmpty)
    }

    @Test func putBackReturnsAScreenshotFolderOnADiskThatIsNotConnected() async throws {
        let store = FakeTweakStore()
        let (library, made) = try makeLibrary(store: store)
        defer { made.forget() }
        let folder = try #require(TweakCatalog.all.first { $0.kind == .folder })
        let away = "/Volumes/PeelTests-\(UUID().uuidString)/Screenshots"
        store.values[folder.id] = away
        await library.turnOn(folder, text: "/Users/Shared")

        await library.reset(folder)

        #expect(store.values[folder.id] as? String == away)
        #expect(library.foldersLeftToMacOS.isEmpty)
    }

    @Test func aSecondPutBackWhileTheFirstAsksAboutTheFolderLeavesWhatItPutBack() async throws {
        let store = FakeTweakStore()
        let (library, made) = try makeLibrary(store: store)
        defer { made.forget() }
        let folder = try #require(TweakCatalog.all.first { $0.kind == .folder })
        let away = "/Volumes/PeelTests-\(UUID().uuidString)/Screenshots"
        store.values[folder.id] = away
        await library.turnOn(folder, text: "/Users/Shared")

        let first = Task { await library.reset(folder) }
        let second = Task { await library.reset(folder) }
        await first.value
        await second.value

        #expect(store.values[folder.id] as? String == away)
        #expect(!library.isChangedByPeel(folder))
    }

    @Test func turnAllOffLeavesWhatARowPutBackWhileItAskedAboutTheFolder() async throws {
        let store = FakeTweakStore()
        let (library, made) = try makeLibrary(store: store)
        defer { made.forget() }
        let folder = try #require(TweakCatalog.all.first { $0.kind == .folder })
        let away = "/Volumes/PeelTests-\(UUID().uuidString)/Screenshots"
        store.values[folder.id] = away
        await library.turnOn(folder, text: "/Users/Shared")

        let row = Task { await library.reset(folder) }
        let all = Task { await library.turnAllOff() }
        await row.value
        await all.value

        #expect(store.values[folder.id] as? String == away)
        #expect(library.peelsChanges.isEmpty)
    }

    @Test func aChangeOfPeelsTheKeyNoLongerHoldsIsForgottenAsSoonAsItIsSeen() async throws {
        let store = FakeTweakStore()
        let tweak = try #require(Self.quiet.first { if case .aSwitch = $0.kind { true } else { false } })
        let (library, made) = try makeLibrary(store: store)
        defer { made.forget() }
        await library.set(tweak, on: true).value
        #expect(library.isChangedByPeel(tweak))
        let peelsValue = store.values[tweak.id]

        store.values[tweak.id] = nil
        library.refresh()
        store.values[tweak.id] = peelsValue
        library.refresh()

        #expect(!library.isChangedByPeel(tweak), "the last hand on the key was the person's")
        let reopened = TweakLibrary.overStandIns(store: store, keepingIn: made)
        #expect(!reopened.isChangedByPeel(tweak))
    }

    @Test func tellsVoiceOverWhatTurnAllOffDid() async throws {
        let store = FakeTweakStore()
        let quiet = try #require(Self.quiet.first { if case .aSwitch = $0.kind { true } else { false } })
        let said = Said()
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = TweakLibrary.overStandIns(
            store: store, keepingIn: made, announcing: { said.lines.append(String($0.characters)) }
        )
        await library.turnOn(quiet)

        await library.turnAllOff()

        let words = AttributedString(localized: "Put back ^[\(1) setting](inflect: true).")
        #expect(said.lines.last == String(words.characters))
    }

    @Test func tellsVoiceOverWhichChangeMacOSRefused() async throws {
        let store = FakeTweakStore()
        let quiet = try #require(Self.quiet.first { if case .aSwitch = $0.kind { true } else { false } })
        store.refuses = [quiet.id]
        let said = Said()
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = TweakLibrary.overStandIns(
            store: store, keepingIn: made, announcing: { said.lines.append(String($0.characters)) }
        )

        await library.set(quiet, on: true).value

        let title = String(localized: quiet.words.title)
        #expect(said.lines == [String(localized: "macOS refused the change to \(title).")])
    }

    @Test func twoRefusedSwitchesBothSaySo() async throws {
        let store = FakeTweakStore()
        let (library, made) = try makeLibrary(store: store)
        defer { made.forget() }
        let first = try #require(Self.quiet.first { $0.kind != .folder && $0.kind != .name })
        let second = try #require(Self.quiet.last { $0.kind != .folder && $0.kind != .name })
        store.refuses = [first.id, second.id]

        await library.set(first, on: true).value
        await library.set(second, on: true).value

        #expect(library.refused == [first.id, second.id])
    }

    @Test func aRefusalStaysWhileAnotherSwitchSucceeds() async throws {
        let store = FakeTweakStore()
        let (library, made) = try makeLibrary(store: store)
        defer { made.forget() }
        let first = try #require(Self.quiet.first { $0.kind != .folder && $0.kind != .name })
        let second = try #require(Self.quiet.last { $0.kind != .folder && $0.kind != .name })
        store.refuses = [first.id]

        await library.set(first, on: true).value
        await library.set(second, on: true).value
        #expect(library.refused == [first.id])

        store.refuses = []
        await library.set(first, on: true).value
        #expect(library.refused.isEmpty)
    }
}
