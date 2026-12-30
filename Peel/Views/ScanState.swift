import PeelCore
import SwiftUI

/// What a tool's column shows: a scan in progress, a stopped scan, a message, or its content.
enum ScanPhase: Equatable {
    case scanning(ScanWork)
    /// The first scan was stopped, so nothing is listed and nothing is known about what is on the Mac.
    case stopped
    /// The tool's own message, shown in place of the list.
    case message
    case content
}

/// What a scan is doing, which sets what VoiceOver hears while it runs: walking the disk, running a Spotlight query,
/// or updating Homebrew.
enum ScanWork: Equatable {
    case walk
    case spotlight
    case homebrewUpdate
}

extension View {
    /// Shows the scan state of a column: while a first scan runs, nothing, then `skeleton` once the wait is long. Once
    /// shown, the column fades in when `rows`, as found, change by anything but a scan the person asked for.
    func scanState(
        _ phase: ScanPhase,
        scan: ScanRun? = nil,
        wait: LongWait? = nil,
        rows: [AnyHashable]?,
        @ViewBuilder message: () -> some View,
        @ViewBuilder skeleton: @escaping () -> some View
    ) -> some View {
        modifier(
            ScanStateModifier(
                phase: phase, keepsHeader: false, scan: scan, givenWait: wait, rows: rows, message: message(),
                skeleton: skeleton
            )
        )
    }

    /// The same, for a page whose header stays through its scan: only what `ScanResults` wraps waits, and the
    /// skeleton stands where it will be, under the header.
    func scanState(
        keepingHeader phase: ScanPhase,
        scan: ScanRun? = nil,
        wait: LongWait? = nil,
        rows: [AnyHashable]? = nil,
        @ViewBuilder message: () -> some View,
        @ViewBuilder skeleton: @escaping () -> some View
    ) -> some View {
        modifier(
            ScanStateModifier(
                phase: phase, keepsHeader: true, scan: scan, givenWait: wait, rows: rows, message: message(),
                skeleton: skeleton
            )
        )
    }
}

private struct ScanStateModifier<Message: View, Skeleton: View>: ViewModifier {
    let phase: ScanPhase
    let keepsHeader: Bool
    let scan: ScanRun?
    /// The wait of a page whose work is no scan, when more than its list follows it.
    let givenWait: LongWait?
    let rows: [AnyHashable]?
    let message: Message
    /// Made only while the skeleton shows, since it reads the page's shape as it last was.
    let skeleton: () -> Skeleton
    @State private var ownWait = LongWait()
    /// False in the update that brings what the scan found, and in from the next.
    @State private var isIn = true
    /// Whether the person has scrolled the list since it showed, which brings back a scroll bar that comes and goes.
    @State private var hasScrolled = false
    /// Where the skeleton of a page that keeps its header stands.
    @State private var placement = SkeletonPlacement()
    @Environment(\.skeletonPage) private var skeletonPage
    /// The answer of the scan of the list beside this page.
    @Environment(\.scanAnswer) private var answerAround
    @Environment(\.wordsStandAtTheFoot) private var wordsStandAtTheFoot

    func body(content: Content) -> some View {
        let wait = scan?.wait ?? givenWait ?? ownWait
        let isScanning = phase.work != nil
        // Once said, the wait is said until the page has what it waited for, so the column is never left empty between.
        let says = isScanning && !isIn && (wait.isSaid || wait.wasSaid)
        // What the scan found takes the place of what stood in for it at once, and comes in where nothing stood.
        let comesIn = !isScanning && !isIn && !wait.isSaid && !wait.wasSaid
        let results: ScanResultsState = isScanning ? .awaited(showsSkeleton: says) : comesIn ? .held : .shown
        ZStack {
            // Made with its rows in it: rows inserted all at once into an empty `List` keep the default height of the
            // table.
            if keepsHeader || !isScanning {
                content
                    .scrollIndicators(hasScrolled ? .automatic : .hidden)
                    .onScrollPhaseChange { _, phase in
                        if phase != .idle { hasScrolled = true }
                    }
                    .measuresFirstRows(keepsHeader ? rows?.isEmpty == false : phase == .content)
                    .environment(\.scanResultsState, results)
                    .environment(
                        \.skeletonBeginning, keepsHeader ? SkeletonBeginning(placement: placement, isShown: false) : nil
                    )
                    // The rows under a header come in by themselves. Animated here, the list would slide them in.
                    .animation(nil, value: [isScanning, says])
                    .environment(
                        \.scanAnswer, ScanAnswer(isAwaited: isScanning, asked: scan?.askedAnswers ?? answerAround.asked)
                    )
                    .transition(.opacity)
            }
            if says, let work = phase.work {
                sign(of: work)
            }
            if !isScanning {
                ZStack {
                    switch ScanOverlay(phase: phase) {
                    case .message: message
                    case .stopped: StoppedScan()
                    case .nothing: EmptyView()
                    }
                }
                .motion(.step, value: ScanOverlay(phase: phase))
                .transition(.opacity)
            }
        }
        // With no least height a long message would make the window taller.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .animation(comesIn ? Motion.touch.animation : nil, value: [isScanning, says])
        .fadesInColumn(on: rows, quietly: !isIn, answering: scan?.askedAnswers)
        .onChange(of: isScanning, initial: true) { _, isScanning in
            if let scan {
                scan.pageWaits(isScanning)
            } else if isScanning {
                wait.begins()
            } else {
                wait.ends()
            }
            if isScanning {
                hasScrolled = false
                placement = SkeletonPlacement()
            }
            isIn = !isScanning
        }
    }

    private func sign(of work: ScanWork) -> some View {
        // Where a page has a header and no message of its own, other words of the page stand where the bar would.
        let drawsNothing = (!keepsHeader || Message.self != EmptyView.self)
            && skeletonPage.map { SkeletonShapes.listedNothing($0) } == true
        return ScanSign(
            work: work, scan: scan, drawsNothing: drawsNothing, isPlaced: !keepsHeader || placement.isPlaced
        ) {
            // Under a header the scroll bar of the page stays, and what the page shows past the skeleton shows through
            // it. A list goes under the bars around it, as the one that takes its place does.
            let under: Edge.Set = [keepsHeader ? [] : .top, wordsStandAtTheFoot ? [] : .bottom]
            GeometryReader { place in
                let insets = place.safeAreaInsets
                SkeletonLight(hasScrollBar: !keepsHeader) {
                    skeleton()
                        .scrollIndicators(keepsHeader ? .never : .hidden)
                        .scrollContentBackground(keepsHeader ? .hidden : .automatic)
                        .safeAreaPadding(.top, keepsHeader ? 0 : insets.top)
                        .safeAreaPadding(.bottom, keepsHeader || wordsStandAtTheFoot ? 0 : insets.bottom)
                        .environment(
                            \.skeletonBeginning,
                            keepsHeader ? SkeletonBeginning(placement: placement, isShown: true) : nil
                        )
                }
                .padding(.top, placement.top)
                .padding(.trailing, placement.trailing)
                .ignoresSafeArea(.container, edges: under)
            }
        }
        .accessibilityHidden(true)
        .overlay { ScanVoice(work: work, scan: scan) }
    }
}

/// What stands in for a list once its scan is long: its skeleton, or a bar where the skeleton would draw nothing,
/// while a question of macOS about files waits for an answer, and while Homebrew updates, which reads no list.
struct ScanSign<Skeleton: View>: View {
    @Environment(HomeModel.self) private var home
    let work: ScanWork
    let scan: ScanRun?
    let drawsNothing: Bool
    /// Whether the skeleton stands where the rows will be, which one under a header first has to find.
    let isPlaced: Bool
    @ViewBuilder let skeleton: Skeleton
    @State private var isIn = false

    var body: some View {
        let isAsked = work == .walk && AppDataQuestion.isAsked(
            frontmost: FrontmostApp.shared.bundleIdentifier,
            hasFullDiskAccess: home.states[.fullDiskAccess] == .on
        )
        let showsTheBar = isAsked || drawsNothing || work == .homebrewUpdate
        ZStack {
            if showsTheBar {
                PageProgress {
                    if work == .walk {
                        WalkLabel(scan: scan)
                            .foregroundStyle(.secondary)
                    } else if work == .homebrewUpdate {
                        Text("Updating Homebrew…").font(.headline)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                skeleton
                    .opacity(isPlaced ? 1 : 0)
            }
        }
        .animation(Motion.touch.animation) { $0.opacity(isIn ? 1 : 0) }
        .onChange(of: showsTheBar || isPlaced, initial: true) { _, stands in
            if stands { isIn = true }
        }
    }
}

/// Where the skeleton of a page that keeps its header stands: over the same skeleton laid out, unseen, in the page,
/// where what the scan finds will be, so the list places it under the header and whatever stands there. Both report
/// the frame of their first row in the window, and the one shown moves by what is still between them, until it is
/// within a pixel: rows stand on whole pixels, so a row can't come closer than that to one between two pixels.
@Observable
final class SkeletonPlacement {
    private(set) var top = 0.0
    /// Where the page keeps a scroll bar beside its rows, the room the skeleton shown leaves for it.
    private(set) var trailing = 0.0
    /// True once the skeleton shown stands on the one in the page. It then follows the page without going away.
    private(set) var isPlaced = false
    @ObservationIgnored private var inThePage: CGRect?
    @ObservationIgnored private var shown: CGRect?
    @ObservationIgnored private var pixel = 1.0
    @ObservationIgnored private var willSettle = false

    func place(inThePage frame: CGRect, pixel: Double) {
        inThePage = frame
        settleOnceLaidOut(pixel: pixel)
    }

    func place(shown frame: CGRect, pixel: Double) {
        shown = frame
        settleOnceLaidOut(pixel: pixel)
    }

    /// Not while the window is laid out: a list can tell a place it has just left, and a skeleton moved by it has the
    /// window laid out again. AppKit ends an app whose window never comes to rest.
    private func settleOnceLaidOut(pixel: Double) {
        self.pixel = pixel
        guard !willSettle else { return }
        willSettle = true
        Task {
            willSettle = false
            settle()
        }
    }

    private func settle() {
        guard let inThePage, let shown else { return }
        let down = inThePage.minY - shown.minY
        if abs(down) >= pixel { top = max(0, top + down) }
        let wider = shown.width - inThePage.width
        if abs(wider) >= pixel { trailing = max(0, trailing + wider) }
        if !isPlaced, abs(down) < pixel { isPlaced = true }
    }
}

/// What a column says in place of its list: its own message, that the scan was stopped, or nothing.
enum ScanOverlay: Equatable {
    case nothing
    case message
    case stopped

    init(phase: ScanPhase) {
        switch phase {
        case .stopped: self = .stopped
        case .message: self = .message
        case .scanning, .content: self = .nothing
        }
    }
}

extension ScanPhase {
    /// What the scan does, while it runs.
    var work: ScanWork? {
        if case .scanning(let work) = self { work } else { nil }
    }
}

/// Where what the scan of a page that keeps its header found stands.
enum ScanResultsState: Equatable {
    /// Not found yet. Once the wait is long, the skeleton of the page stands where it will be.
    case awaited(showsSkeleton: Bool)
    /// Found, in the update before it comes in.
    case held
    case shown
}

/// Changes when a scan the page waited for answers, and when one the person asked for does.
struct ScanAnswer: Equatable {
    var isAwaited = false
    var asked: Int?
}

extension EnvironmentValues {
    @Entry var scanResultsState = ScanResultsState.shown
    /// For a figure in a row, which macOS hosts apart, so an animation set around the list never reaches it.
    @Entry var scanAnswer = ScanAnswer()
}

/// What the scan of a page that keeps its header finds. While the skeleton of the page shows, the same one is laid out
/// here, unseen, so the one shown over the page stands where what is found will be.
struct ScanResults<Content: View, Skeleton: View>: View {
    @Environment(\.scanResultsState) private var state
    @ViewBuilder let skeleton: Skeleton
    @ViewBuilder let content: Content

    var body: some View {
        if case .awaited(let showsSkeleton) = state {
            if showsSkeleton {
                skeleton
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } else {
            let comesIn = state == .held
            content
                .animation(comesIn ? nil : Motion.touch.animation) { $0.opacity(comesIn ? 0 : 1) }
        }
    }
}

extension ScanResults where Skeleton == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(skeleton: { EmptyView() }, content: content)
    }
}

/// What VoiceOver hears while a page shows its skeleton, which itself is never read: that the page is busy, and what
/// with. Nothing of it is drawn.
private struct ScanVoice: View {
    let work: ScanWork
    let scan: ScanRun?

    var body: some View {
        Color.clear
            .accessibilityRepresentation {
                ProgressView {
                    switch work {
                    case .walk: WalkLabel(scan: scan)
                    case .spotlight: Text("Searching…")
                    case .homebrewUpdate: Text("Updating Homebrew…")
                    }
                }
            }
    }
}

/// What a walk of the disk is doing: how many items it has read or, while macOS asks the user whether Peel may access
/// files, such as other apps' data or a folder macOS protects, that the scan waits for the answer.
private struct WalkLabel: View {
    @Environment(HomeModel.self) private var home
    let scan: ScanRun?

    var body: some View {
        let isAsked = AppDataQuestion.isAsked(
            frontmost: FrontmostApp.shared.bundleIdentifier,
            hasFullDiskAccess: home.states[.fullDiskAccess] == .on
        )
        if isAsked {
            Text("macOS is asking whether Peel may access some of your files. The scan continues once you answer.")
        } else {
            ReadSoFar(scan: scan)
        }
    }
}

/// How many items a scan has read. It is a view of its own because the count changes ten times a second, and
/// only this view is redrawn for it. It shows nothing until an item is read.
struct ReadSoFar: View {
    let scan: ScanRun?

    var body: some View {
        let read = scan?.itemsRead ?? 0
        Group {
            if read > 0 {
                Text("Looked at ^[\(read) item](inflect: true)")
                    .monospacedDigit()
            }
        }
        .motion(.touch, value: read > 0)
    }
}

struct StoppedScan: View {
    var body: some View {
        ContentUnavailableView {
            Label("Scan Stopped", systemImage: "xmark.circle")
        } description: {
            Text("Peel stopped before it had looked everywhere, so nothing is listed.")
        } actions: {
            ScanAgainButton()
        }
    }
}

/// Runs the toolbar's Rescan command, so the two always do the same thing.
struct ScanAgainButton: View {
    @Environment(\.pageCommands) private var pageCommands

    var body: some View {
        let rescan = pageCommands.rescan
        Button("Scan Again") { rescan?.perform() }
            .disabled(rescan?.isEnabled != true)
    }
}
