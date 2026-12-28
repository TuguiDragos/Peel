import PeelCore
import SwiftUI

/// What Full Disk Access can do for folders a scan did not read.
enum FullDiskAccessHelp {
    case none
    case onceTurnedOn
    /// It was turned on after the scan.
    case afterARescan
}

extension HomeModel {
    var fullDiskAccessMayBeMissing: Bool {
        fullDiskAccess != .granted
    }

    /// `isNeeded` is what the scan found, `closed` what macOS keeps closed now.
    func fullDiskAccessHelp(isNeeded: Bool, closed: FileAccess.Closed = .init()) -> FullDiskAccessHelp {
        if fullDiskAccessMayBeMissing {
            return isNeeded || closed.mayOpenWithFullDiskAccess ? .onceTurnedOn : .none
        }
        return isNeeded && closed.byPrivacy == 0 ? .afterARescan : .none
    }
}

/// Over a list whose scan couldn't look into some folders: how many, why when that is known, and the folders under
/// Show Folders, since something may be there that isn't listed.
struct UnreadableFoldersNotice: View {
    @Environment(HomeModel.self) private var home
    let folders: [URL]
    var needsFullDiskAccess = false
    @State private var counted = ClosedFolders()

    /// Nil with no folder, so a page never says Peel did not read 0 folders.
    init?(folders: [URL], needsFullDiskAccess: Bool = false) {
        guard !folders.isEmpty else { return nil }
        self.folders = folders
        self.needsFullDiskAccess = needsFullDiskAccess
    }

    var body: some View {
        let question = ClosedFolders.Question(folders: folders, access: home.fullDiskAccess)
        let closed = counted.closed(for: question)
        let help = home.fullDiskAccessHelp(isNeeded: needsFullDiskAccess, closed: closed)
        UnreadFolders(
            folders: folders, needsFullDiskAccess: help == .onceTurnedOn,
            detail: Self.detail(
                count: folders.count, closed: closed, help: help,
                reopens: help == .onceTurnedOn && home.needsRelaunchForFullDiskAccess,
                steps: HomeModel.fullDiskAccessSteps
            )
        )
        .countsClosedFolders(of: question, into: $counted)
    }

    /// Why Peel did not read the folders, when that is known, and what that means for the list.
    static func detail(
        count: Int, closed: FileAccess.Closed = .init(), help: FullDiskAccessHelp, reopens: Bool = false,
        steps: String? = nil
    ) -> String {
        let why: String = switch help {
        case .afterARescan: rescan
        case .onceTurnedOn where closed.byPermissions == 0:
            count == 1
                ? String(localized: "macOS keeps Peel out of it until Peel has Full Disk Access, so something there may not be listed.")
                : String(localized: "macOS keeps Peel out of them until Peel has Full Disk Access, so something there may not be listed.")
        case .none where closed.byPrivacy == 0 && closed.byPermissions > 0:
            closed.byPermissions < count
                ? String(localized: "Some of them have permissions of their own that keep your account out, so something there may not be listed.")
                : count == 1
                ? String(localized: "Its own permissions keep your account out, so something there may not be listed.")
                : String(localized: "Their own permissions keep your account out, so something there may not be listed.")
        case .none, .onceTurnedOn:
            [reason(count: count, closed: closed, help: help), String(localized: "Something there may not be listed.")]
                .compactMap(\.self).joinedAsSentences()
        }
        let toTurnItOn = help == .onceTurnedOn ? [steps].compactMap(\.self) : []
        return ([why] + toTurnItOn + (reopens ? [HomeModel.reopenForFullDiskAccess] : [])).joined(separator: "\n\n")
    }

    static var rescan: String {
        String(localized: "Peel has Full Disk Access now. Rescan to look there too.")
    }

    /// Why Peel did not read the folders, alone, for a page whose own sentence says what that means, or nil when it
    /// read them all or the reason isn't known.
    static func reason(count: Int, closed: FileAccess.Closed, help: FullDiskAccessHelp) -> String? {
        guard count > 0 else { return nil }
        switch help {
        case .onceTurnedOn:
            return String(localized: "macOS keeps Peel out of the folders it protects until Peel has Full Disk Access.")
        case .afterARescan:
            return rescan
        case .none:
            break
        }
        if closed.byPrivacy > 0, closed.byPermissions > 0 {
            return String(localized: "macOS keeps some of them closed to Peel even with Full Disk Access, and the permissions of others keep your account out.")
        }
        if closed.byPrivacy > 0 {
            if closed.byPrivacy < count {
                return String(localized: "macOS keeps some of them closed to Peel even with Full Disk Access.")
            }
            return count == 1
                ? String(localized: "macOS keeps it closed to Peel even with Full Disk Access.")
                : String(localized: "macOS keeps them closed to Peel even with Full Disk Access.")
        }
        if closed.byPermissions == 0 {
            guard closed.onASilentDisk.count == count else { return nil }
            return count == 1
                ? String(localized: "The disk there did not answer.")
                : String(localized: "They are on a disk that did not answer in time.")
        }
        if closed.byPermissions < count {
            return String(localized: "Some of them have permissions of their own that keep your account out.")
        }
        return count == 1
            ? String(localized: "Its own permissions keep your account out.")
            : String(localized: "Their own permissions keep your account out.")
    }
}

/// How many folders Peel did not read, as a page and its skeleton both draw it.
struct UnreadFolders: View {
    let folders: [URL]
    let needsFullDiskAccess: Bool
    var detail = ""

    var body: some View {
        Notice(
            title: Text("Peel did not read ^[\(folders.count) folder](inflect: true)"), detail: Text(verbatim: detail),
            kind: needsFullDiskAccess ? .problem : .note
        ) {
            UnreadableFoldersActions(folders: folders, needsFullDiskAccess: needsFullDiskAccess)
        }
        .padding(.vertical, 6)
        .listRowSeparator(.hidden)
    }
}

/// What a page says when macOS kept Peel out of places it does not name.
struct ClosedPlacesNotice: View {
    @Environment(HomeModel.self) private var home
    private let needsFullDiskAccess: Bool

    init?(needsFullDiskAccess: Bool, staysClosed: Bool) {
        guard needsFullDiskAccess || staysClosed else { return nil }
        self.needsFullDiskAccess = needsFullDiskAccess
    }

    /// The notice of the last scan, for the skeleton, as `shape` kept it.
    init?(shape: [SkeletonRow]) {
        self.init(needsFullDiskAccess: shape.first?.kind == 0, staysClosed: shape.first?.kind == 1)
    }

    static func shape(needsFullDiskAccess: Bool, staysClosed: Bool) -> [Int] {
        needsFullDiskAccess ? [0] : staysClosed ? [1] : []
    }

    var body: some View {
        let help = home.fullDiskAccessHelp(isNeeded: needsFullDiskAccess)
        Notice(
            title: help == .onceTurnedOn
                ? Text("Full Disk Access is off") : Text("Peel did not read some places"),
            detail: Text(verbatim: sentences(help).joined(separator: "\n\n")),
            kind: help == .onceTurnedOn ? .problem : .note
        ) {
            UnreadableFoldersActions(folders: [], needsFullDiskAccess: help == .onceTurnedOn)
        }
        .padding(.vertical, 6)
        .listRowSeparator(.hidden)
    }

    private func sentences(_ help: FullDiskAccessHelp) -> [String] {
        switch help {
        case .onceTurnedOn:
            [String(localized: "Some places stay closed to Peel until you turn it on, so this list may not be complete.")]
                + [HomeModel.fullDiskAccessSteps].compactMap(\.self)
                + (home.needsRelaunchForFullDiskAccess ? [HomeModel.reopenForFullDiskAccess] : [])
        case .afterARescan: [UnreadableFoldersNotice.rescan]
        case .none:
            [String(localized: "macOS keeps them closed even with Full Disk Access, so this list may not be complete.")]
        }
    }
}

/// What Peel did not read, said under a page's own message, with why when that is known.
struct UnreadableFoldersDetail: View {
    @Environment(HomeModel.self) private var home
    let folders: [URL]
    var needsFullDiskAccess = false
    /// The page's own sentence about them, in place of the shared one.
    var saying: Text?
    /// A few words for the page, with the sentence and why in a circled i beside them.
    var title: Text?
    var more: [String] = []
    @State private var counted = ClosedFolders()

    private var question: ClosedFolders.Question {
        ClosedFolders.Question(folders: folders, access: home.fullDiskAccess)
    }

    private var paragraphs: [Text] {
        let more = more.map { Text(verbatim: $0) }
        guard !folders.isEmpty else { return more }
        let closed = counted.closed(for: question)
        let help = home.fullDiskAccessHelp(isNeeded: needsFullDiskAccess, closed: closed)
        guard let saying else {
            let why = UnreadableFoldersNotice.detail(count: folders.count, closed: closed, help: help)
            return [Text("Peel did not read ^[\(folders.count) folder](inflect: true)."), Text(verbatim: why)] + more
        }
        let why = UnreadableFoldersNotice.reason(count: folders.count, closed: closed, help: help)
        return [saying] + [why].compactMap(\.self).map { Text(verbatim: $0) } + more
    }

    private var text: Text {
        let paragraphs = paragraphs
        return paragraphs.dropFirst().reduce(paragraphs.first ?? Text(verbatim: "")) { Text("\($0)\n\n\($1)") }
    }

    var body: some View {
        Group {
            if let title {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    title
                    InfoNote(about: title, detail: text, isAlbum: false)
                }
            } else {
                text
            }
        }
        .countsClosedFolders(of: question, into: $counted)
    }
}

/// A count kept with its question: once the folders or the access change, its reason is no longer theirs.
struct ClosedFolders {
    struct Question: Hashable {
        let folders: [URL]
        let access: AccessState
    }

    private var question: Question?
    private var closed = FileAccess.Closed()

    func closed(for question: Question) -> FileAccess.Closed {
        self.question == question ? closed : FileAccess.Closed()
    }

    static func counting(_ question: Question) async -> ClosedFolders {
        ClosedFolders(question: question, closed: await FileAccess.closed(among: question.folders))
    }
}

extension View {
    /// Counts the closed folders of `question` into `counted`, again whenever the question changes. A count that ends
    /// after that is dropped, or it would take the place of the answer to the newer question.
    func countsClosedFolders(
        of question: ClosedFolders.Question, into counted: Binding<ClosedFolders>,
        counting: @escaping @MainActor (ClosedFolders.Question) async -> ClosedFolders = ClosedFolders.counting
    ) -> some View {
        modifier(ClosedFoldersCount(question: question, counted: counted, counting: counting))
    }
}

private struct ClosedFoldersCount: ViewModifier {
    let question: ClosedFolders.Question
    @Binding var counted: ClosedFolders
    let counting: @MainActor (ClosedFolders.Question) async -> ClosedFolders

    func body(content: Content) -> some View {
        content.task(id: question) {
            let answer = await counting(question)
            if !Task.isCancelled { counted = answer }
        }
    }
}

/// What can be done about folders a scan couldn't read: see them, each with Show in Finder, and turn on Full Disk
/// Access when macOS's privacy protection kept Peel out of one.
struct UnreadableFoldersActions: View {
    @Environment(HomeModel.self) private var home
    let folders: [URL]
    let needsFullDiskAccess: Bool
    @State private var isShowingFolders = false

    var body: some View {
        // It may have been turned on with this page open.
        let asksForAccess = needsFullDiskAccess && home.fullDiskAccessMayBeMissing
        if !folders.isEmpty {
            Button("Show Folders") { isShowingFolders = true }
                .popover(isPresented: $isShowingFolders, arrowEdge: .bottom) {
                    UnreadableFoldersList(folders: folders, needsFullDiskAccess: asksForAccess)
                }
        }
        if asksForAccess {
            Button("Turn On Full Disk Access") { home.openFullDiskAccessSettings() }
            // Full Disk Access applies only to a new process, so once it may have been given, Peel offers to reopen.
            if home.needsRelaunchForFullDiskAccess {
                Button("Reopen Peel") { home.relaunch() }
            }
        }
    }
}

/// The folders a scan couldn't read, each with Show in Finder, and what more there is to know about them.
struct UnreadableFoldersList: View {
    @Environment(HomeModel.self) private var home
    let folders: [URL]
    let needsFullDiskAccess: Bool
    @State private var counted = ClosedFolders()

    private var question: ClosedFolders.Question {
        ClosedFolders.Question(folders: folders, access: home.fullDiskAccess)
    }

    /// The folders macOS lets a person allow one by one, apart from Full Disk Access.
    private static let asksForItsFolderAlone = ["~/Desktop", "~/Documents", "~/Downloads"]

    private var notes: [String] {
        let paths = folders.map(\.abbreviatedPath)
        let alone = needsFullDiskAccess && paths.contains(where: Self.asksForItsFolderAlone.contains)
            ? [String(localized: "For Desktop, Documents, or Downloads alone, allow Peel in System Settings > Privacy & Security > Files & Folders.")]
            : []
        let permissions = needsFullDiskAccess && counted.closed(for: question).byPermissions > 0
            ? [String(localized: "Some of these folders have permissions of their own, which Full Disk Access does not change.")]
            : []
        return alone + permissions
    }

    /// Those the notice over the list does not speak of.
    private var silentAmongOthers: Set<URL> {
        let silent = counted.closed(for: question).onASilentDisk
        return silent.count < folders.count ? silent : []
    }

    var body: some View {
        FolderListPopover(folders: folders, onASilentDisk: silentAmongOthers, notes: notes)
            .countsClosedFolders(of: question, into: $counted)
    }
}
