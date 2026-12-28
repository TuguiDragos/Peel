import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing
import UserNotifications

struct UnreadableFoldersTests {
    @Test func applicationsNamesTheFoldersItDidNotReadOnceWhenItListsNoApp() {
        let unread = [URL(filePath: "/Applications")]

        #expect(AppList.saysWhatItDidNotReadInsteadOfTheList(listsApps: false, unreadable: unread))
        #expect(!AppList.saysWhatItDidNotReadInsteadOfTheList(listsApps: true, unreadable: unread))
        #expect(!AppList.saysWhatItDidNotReadInsteadOfTheList(listsApps: false, unreadable: []))
    }

    @Test func namesTheFirstFourFoldersAndCountsTheRest() {
        let paths = (1...60).map { "/Volumes/Old/f\($0)x" }

        let sentence = RemovalFailureAlert.listedFolders(paths)

        #expect(sentence.contains("f4x") && !sentence.contains("f5x") && !sentence.contains("f60x"))
        #expect(sentence.contains("56"))
        #expect(RemovalFailureAlert.listedFolders(["/a", "/b"]).contains("/b"))
    }

    @Test func saysWhyInOneSentenceAndLeavesTheFoldersToShowFolders() {
        let sentences = [
            UnreadableFoldersNotice.detail(count: 2, help: .onceTurnedOn),
            UnreadableFoldersNotice.detail(count: 1, help: .onceTurnedOn),
            UnreadableFoldersNotice.detail(count: 2, help: .none),
            UnreadableFoldersNotice.detail(count: 2, closed: .init(byPermissions: 1), help: .none),
            UnreadableFoldersNotice.detail(count: 2, closed: .init(byPermissions: 2), help: .none),
            UnreadableFoldersNotice.detail(count: 1, closed: .init(byPermissions: 1), help: .none),
        ]

        #expect(Set(sentences).count == sentences.count)
        #expect(sentences.allSatisfy { !$0.contains("\n") && !$0.contains("/") && !$0.contains("Home") })
        #expect(sentences.allSatisfy { $0.hasSuffix("may not be listed.") })
    }

    @Test func promisesFullDiskAccessOnlyForTheFoldersItOpens() throws {
        let one = FileAccess.Closed(byPermissions: 1)
        let protected = UnreadableFoldersNotice.detail(count: 3, help: .onceTurnedOn)
        let mixed = UnreadableFoldersNotice.detail(count: 3, closed: one, help: .onceTurnedOn)
        let reason = try #require(UnreadableFoldersNotice.reason(count: 3, closed: one, help: .onceTurnedOn))

        #expect(mixed != protected, "Full Disk Access was said to open folders their own permissions close")
        #expect(mixed.hasPrefix(reason) && mixed.hasSuffix("may not be listed.") && !mixed.contains("\n"))
    }

    @Test func saysThePermissionsKeptPeelOutOnlyWhenTheyDid() throws {
        func reason(_ count: Int, _ closed: Int, _ help: FullDiskAccessHelp = .none) -> String? {
            UnreadableFoldersNotice.reason(count: count, closed: .init(byPermissions: closed), help: help)
        }
        let some = try #require(reason(2, 1))
        let all = try #require(reason(2, 2))
        let one = try #require(reason(1, 1))

        #expect(reason(2, 0) == nil)
        #expect(Set([all, some, one]).count == 3)
        #expect(reason(2, 0, .onceTurnedOn) == String(localized: "macOS keeps Peel out of the folders it protects until Peel has Full Disk Access."))
    }

    @Test(arguments: [FullDiskAccessHelp.none, .onceTurnedOn, .afterARescan])
    func givesNoReasonWhenEverythingWasRead(help: FullDiskAccessHelp) {
        #expect(UnreadableFoldersNotice.reason(count: 0, closed: .init(), help: help) == nil)
        #expect(help == .none || UnreadableFoldersNotice.reason(count: 1, closed: .init(), help: help) != nil)
    }

    @Test func aFolderFullDiskAccessDoesNotOpenIsSaidWhyWithoutAskingForIt() {
        func says(_ why: String.LocalizationValue, _ count: Int, _ closed: FileAccess.Closed) -> Bool {
            let detail = UnreadableFoldersNotice.detail(count: count, closed: closed, help: .none, steps: "Steps.")
            return detail == [String(localized: why), String(localized: "Something there may not be listed.")]
                .joinedAsSentences()
        }

        #expect(says("macOS keeps it closed to Peel even with Full Disk Access.", 1, .init(byPrivacy: 1)))
        #expect(says("macOS keeps them closed to Peel even with Full Disk Access.", 4, .init(byPrivacy: 4)))
        #expect(says("macOS keeps some of them closed to Peel even with Full Disk Access.", 4, .init(byPrivacy: 1)))
        #expect(says("macOS keeps some of them closed to Peel even with Full Disk Access, and the permissions of others keep your account out.", 4, .init(byPermissions: 1, byPrivacy: 3)))
        let (nas, shared) = (URL(filePath: "/Volumes/nas"), URL(filePath: "/Volumes/shared"))
        #expect(says("The disk there did not answer.", 1, .init(onASilentDisk: [nas])))
        #expect(says("They are on a disk that did not answer in time.", 2, .init(onASilentDisk: [nas, shared])))
        #expect(UnreadableFoldersNotice.reason(count: 2, closed: .init(onASilentDisk: [nas]), help: .none) == nil)
        #expect(UnreadableFoldersNotice.detail(count: 2, help: .afterARescan)
            == String(localized: "Peel has Full Disk Access now. Rescan to look there too."))
    }

    @Test func aRowNamesFullDiskAccessOnlyWhilePeelMayNotHaveIt() {
        for reason in [HoldBack.couldNotBeRead, .couldNotLookInside] {
            let hint = " Full Disk Access may let Peel see."
            #expect(!reason.explanation.key.contains("Full Disk Access"))
            #expect(reason.explanation(mayNeedFullDiskAccess: true).key == reason.explanation.key + hint)
        }
    }

    @Test func theCountFromBeforeTheAccessCameIsNoLongerTheirs() async {
        let folders = [URL(filePath: "/nowhere/Closed")]
        let before = ClosedFolders.Question(folders: folders, access: .missing)

        let counted = await FullDiskAccess.$listing.withValue({ _ in .privacy }) {
            await ClosedFolders.counting(before)
        }

        #expect(counted.closed(for: before) == .init(byPrivacy: 1, mayOpenWithFullDiskAccess: true))
        #expect(counted.closed(for: .init(folders: folders, access: .granted)) == .init())
    }

    @Test func anAlertsFirstItemsUnderTheirReasonsAndHowManyMore() {
        let (groups, more) = RemovalFailureAlert.grouped(Array(1...60)) { _ in "Locked" }
        #expect(groups.map(\.reason) == ["Locked"] && groups.first?.items == [1, 2, 3, 4] && more == 56)

        let (all, none) = RemovalFailureAlert.grouped([1, 2, 3], limit: nil) { $0 == 2 ? "Even" : "Odd" }
        #expect(all.map(\.reason) == ["Odd", "Even"] && all.first?.items == [1, 3] && none == 0)
    }
}

@Observable
private final class ShownFolders {
    var folders: [URL] = []
    /// Raised by a test to have the view worked out again.
    var turn = 0
}

@MainActor
struct UnreadableFoldersReasonTests {
    private struct Detail: View {
        let shown: ShownFolders
        let home: HomeModel

        var body: some View {
            UnreadableFoldersDetail(folders: shown.folders)
                .frame(width: 300)
                .environment(home)
        }
    }

    @Test func aReasonIsGivenOnlyForTheFoldersItWasFoundFor() async throws {
        let parent = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let closed = parent.appending(path: "Folder A", directoryHint: .isDirectory)
        let open = parent.appending(path: "Folder B", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: closed, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: open, withIntermediateDirectories: true)
        chmod(closed.path(percentEncoded: false), 0)
        defer {
            chmod(closed.path(percentEncoded: false), 0o755)
            try? FileManager.default.removeItem(at: parent)
        }
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults)
        let shown = ShownFolders()
        shown.folders = [open]
        let host = NSHostingView(rootView: Detail(shown: shown, home: home))
        host.layoutSubtreeIfNeeded()
        let withoutAReason = host.fittingSize.height
        shown.folders = [closed]
        try await until("the reason of the closed folder shows", pause: .milliseconds(5)) {
            host.layoutSubtreeIfNeeded()
            return host.fittingSize.height > withoutAReason
        }

        shown.folders = [open]
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.height == withoutAReason)
    }

    @Test func saysNothingOfFoldersWhenNoneWasLeftUnread() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults)
        func heard(_ folders: [URL]) -> [String] {
            let detail = UnreadableFoldersDetail(folders: folders, needsFullDiskAccess: true).environment(home)
            return VoiceOverHears(in: detail, size: CGSize(width: 300, height: 200)).inOrder
        }

        #expect(heard([]).isEmpty)
        #expect(!heard([URL(filePath: "/nowhere/Closed")]).isEmpty)
    }

    /// Holds the answer to a question until the test lets it go, whatever becomes of the task that waits for it.
    @MainActor
    private final class HeldAnswer {
        private(set) var isHeld = false
        private(set) var isBack = false
        private var waiting: CheckedContinuation<Void, Never>?

        func hold() async {
            isHeld = true
            await withCheckedContinuation { waiting = $0 }
            isBack = true
        }

        func letGo() {
            waiting?.resume()
            waiting = nil
        }
    }

    @MainActor
    private final class Seen {
        var closed = FileAccess.Closed()
        var turn = 0

        func note(_ closed: FileAccess.Closed, at turn: Int) {
            (self.closed, self.turn) = (closed, turn)
        }
    }

    private struct Count: View {
        let asked: ShownFolders
        let seen: Seen
        let counting: @MainActor (ClosedFolders.Question) async -> ClosedFolders
        @State private var counted = ClosedFolders()

        var body: some View {
            let question = ClosedFolders.Question(folders: asked.folders, access: .unknown)
            let _ = seen.note(counted.closed(for: question), at: asked.turn)
            Color.clear
                .frame(width: 10, height: 10)
                .countsClosedFolders(of: question, into: $counted, counting: counting)
        }
    }

    @Test func aCountThatEndsAfterItsQuestionChangedIsDropped() async throws {
        let parent = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let closed = parent.appending(path: "Folder A", directoryHint: .isDirectory)
        let open = parent.appending(path: "Folder B", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: closed, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: open, withIntermediateDirectories: true)
        chmod(closed.path(percentEncoded: false), 0)
        defer {
            chmod(closed.path(percentEncoded: false), 0o755)
            try? FileManager.default.removeItem(at: parent)
        }
        let (asked, seen, first) = (ShownFolders(), Seen(), HeldAnswer())
        defer { first.letGo() }
        asked.folders = [open]
        let host = NSHostingView(rootView: Count(asked: asked, seen: seen) { question in
            let answer = await ClosedFolders.counting(question)
            if question.folders == [open] { await first.hold() }
            return answer
        })
        try await until("the first count is held", pause: .milliseconds(5)) {
            host.layoutSubtreeIfNeeded()
            return first.isHeld
        }

        asked.folders = [closed]
        try await until("the count of the closed folder shows", pause: .milliseconds(5)) {
            host.layoutSubtreeIfNeeded()
            return seen.closed.byPermissions == 1
        }
        first.letGo()
        try await until("the first count comes back") { first.isBack }
        asked.turn += 1
        try await until("the view is worked out again", pause: .milliseconds(5)) {
            host.layoutSubtreeIfNeeded()
            return seen.turn == asked.turn
        }

        #expect(seen.closed.byPermissions == 1, "the count of the folders asked about before took its place")
    }
}

@MainActor
struct NothingUnreadTests {
    private func size(of view: some View, home: HomeModel) -> CGSize {
        let host = NSHostingView(rootView: HStack(spacing: 8) { view }.fixedSize().environment(home))
        host.layoutSubtreeIfNeeded()
        return host.fittingSize
    }

    @Test func aNoticeOfNoFolderIsNeverDrawn() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults)
        let folder = URL(filePath: "/Volumes/Old/Projects", directoryHint: .isDirectory)

        let none = size(of: UnreadableFoldersNotice(folders: [], needsFullDiskAccess: true), home: home)
        let one = size(of: UnreadableFoldersNotice(folders: [folder], needsFullDiskAccess: true), home: home)

        #expect(none.height == 0, "a notice said Peel did not read 0 folders")
        #expect(one.height > 0)
    }

    @Test func showFoldersIsOfferedOnlyWithAFolderToShow() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults)

        let nothing = size(of: UnreadableFoldersActions(folders: [], needsFullDiskAccess: false), home: home)
        let access = size(of: UnreadableFoldersActions(folders: [], needsFullDiskAccess: true), home: home)
        let turnOn = size(of: Button("Turn On Full Disk Access") {}, home: home)

        #expect(nothing.width == 0, "Show Folders opened an empty list")
        #expect(access == turnOn, "Show Folders stood beside Turn On Full Disk Access with no folder to show")
    }

    private func home(_ access: AccessState, _ defaults: UserDefaults) async -> HomeModel {
        let home = HomeModel(
            helper: .notAsking(), defaults: defaults, frontmost: FrontmostApp(observing: false),
            readsFullDiskAccess: { access }, readsModelName: { nil }, readsNotifications: { .notDetermined }
        )
        await home.refresh()
        return home
    }

    @Test func nothingAsksForFullDiskAccessWhileHomeShowsItOn() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let on = await home(.granted, madeUp.defaults)
        let off = await home(.missing, madeUp.defaults)
        let unknown = await home(.unknown, madeUp.defaults)
        let closed = FileAccess.Closed(byPrivacy: 1)
        let closedUntilThen = FileAccess.Closed(byPrivacy: 1, mayOpenWithFullDiskAccess: true)

        #expect(on.fullDiskAccessHelp(isNeeded: false) == .none)
        #expect(on.fullDiskAccessHelp(isNeeded: true) == .afterARescan)
        #expect(on.fullDiskAccessHelp(isNeeded: true, closed: closed) == .none)
        for home in [off, unknown] {
            #expect(home.fullDiskAccessHelp(isNeeded: false) == .none)
            #expect(home.fullDiskAccessHelp(isNeeded: true) == .onceTurnedOn)
            #expect(home.fullDiskAccessHelp(isNeeded: false, closed: closedUntilThen) == .onceTurnedOn)
            #expect(home.fullDiskAccessHelp(isNeeded: false, closed: closed) == .none)
        }
        let button = UnreadableFoldersActions(folders: [], needsFullDiskAccess: true)
        #expect(size(of: button, home: on).width == 0)
        #expect(size(of: button, home: off).width > 0)
        let staysClosed = try #require(ClosedPlacesNotice(needsFullDiskAccess: false, staysClosed: true))
        #expect(size(of: staysClosed, home: off) == size(of: staysClosed, home: on))
    }

    @Test func aPlaceNotNamedIsSaidClosedOnlyWhenTheScanFoundOne() throws {
        #expect(ClosedPlacesNotice(needsFullDiskAccess: false, staysClosed: false) == nil)
        for (needs, stays) in [(true, false), (false, true), (false, false)] {
            let kept = ClosedPlacesNotice.shape(needsFullDiskAccess: needs, staysClosed: stays)
            let drawn = ClosedPlacesNotice(shape: kept.map { SkeletonRow(id: 0, index: 0, kind: $0) })
            #expect((drawn != nil) == (needs || stays))
        }
        #expect(ClosedPlacesNotice.shape(needsFullDiskAccess: true, staysClosed: false)
            != ClosedPlacesNotice.shape(needsFullDiskAccess: false, staysClosed: true))
    }
}

struct CleanUpWarningTests {
    @Test func namesTheFirstFourFormulaeItUninstalls() {
        let formulae = (1...30).map { "formula\($0)x" }

        let sentence = HomebrewList.uninstalls(formulae)

        #expect(sentence.contains("formula4x") && !sentence.contains("formula5x") && !sentence.contains("formula30x"))
        #expect(sentence.contains("26"))
    }
}
