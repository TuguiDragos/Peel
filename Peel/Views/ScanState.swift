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
    /// Shows a column's scan state. While a first scan runs, the column shows `skeleton`, its list drawn as a
    /// placeholder of itself, on the `Busy` timing, and the list takes its place when the scan ends. A rescan dims the
    /// list. Once shown, the column fades in when `rows`, the page's rows as found, change. `scan` gives VoiceOver how
    /// many items the scan has read.
    func scanState(
        _ phase: ScanPhase,
        isRescanning: Bool = false,
        scan: ScanRun? = nil,
        rows: [AnyHashable]?,
        @ViewBuilder message: () -> some View,
        @ViewBuilder skeleton: @escaping () -> some View
    ) -> some View {
        modifier(
            ScanStateModifier(
                phase: phase, isRescanning: isRescanning, keepsHeader: false, scan: scan, rows: rows,
                message: message(), skeleton: skeleton
            )
        )
    }

    /// The same, for a page whose header stays through its scan: only what `ScanResults` wraps waits, and the
    /// skeleton stands where it will be, under the header.
    func scanState(
        keepingHeader phase: ScanPhase,
        isRescanning: Bool = false,
        scan: ScanRun? = nil,
        rows: [AnyHashable]? = nil,
        @ViewBuilder message: () -> some View,
        @ViewBuilder skeleton: @escaping () -> some View
    ) -> some View {
        modifier(
            ScanStateModifier(
                phase: phase, isRescanning: isRescanning, keepsHeader: true, scan: scan, rows: rows,
                message: message(), skeleton: skeleton
            )
        )
    }
}

private struct ScanStateModifier<Message: View, Skeleton: View>: ViewModifier {
    let phase: ScanPhase
    let isRescanning: Bool
    let keepsHeader: Bool
    let scan: ScanRun?
    let rows: [AnyHashable]?
    let message: Message
    /// Made only while the skeleton shows, since it reads the page's shape as it last was.
    let skeleton: () -> Skeleton
    /// What the scan does, for VoiceOver while its skeleton stays on once the scan has ended.
    @State private var work = ScanWork.walk
    /// What the column showed before the scan began, kept while the skeleton waits to show.
    @State private var before = ScanPhase.content

    func body(content: Content) -> some View {
        BusyStage(isBusy: phase.work != nil, fade: .seconds(Motion.settle.duration), settle: .milliseconds(30)) {
            stage, reveals in
            ScanStateLayers(
                stage: stage, reveals: reveals, phase: phase, before: before, work: phase.work ?? work,
                isRescanning: isRescanning, keepsHeader: keepsHeader, scan: scan, rows: rows, message: message,
                skeleton: skeleton
            ) {
                content
            }
        }
        .onChange(of: phase, initial: true) { _, phase in
            if let work = phase.work {
                self.work = work
            } else {
                before = phase
            }
        }
    }
}

/// A column at a stage of its scan: the page, held back until the scan has ended, over it the page's skeleton while
/// the scan runs, and what the page says in place of its list: its own message, or that the scan was stopped.
struct ScanStateLayers<Page: View, Message: View, Skeleton: View>: View {
    let stage: BusyTimeline.Stage
    /// How many times what a scan found showed.
    let reveals: Int
    let phase: ScanPhase
    let before: ScanPhase
    let work: ScanWork
    let isRescanning: Bool
    let keepsHeader: Bool
    let scan: ScanRun?
    let rows: [AnyHashable]?
    let message: Message
    let skeleton: () -> Skeleton
    @ViewBuilder let page: Page
    /// Whether the person has scrolled the list since it showed, which brings back a scroll bar that comes and goes.
    @State private var hasScrolled = false
    /// Where the skeleton of a page that keeps its header stands.
    @State private var placement = SkeletonPlacement()
    @Environment(\.skeletonPage) private var skeletonPage

    var body: some View {
        let isRevealed = stage == .idle || stage == .leaving || stage == .arriving
        let isHeld = !keepsHeader && !isRevealed
        let showsSkeleton = stage == .shown || stage == .holding || stage == .leaving
        let hasEnded = stage == .holding || stage == .leaving || stage == .settling || stage == .arriving
        // While the scan may still end at once, the column keeps saying what it said before it began.
        let says = stage == .waiting ? ScanOverlay(phase: before) : ScanOverlay(phase: phase)
        let isSaid = stage == .waiting || isRevealed
        let results: ScanResultsState = stage == .waiting || stage == .shown ? .awaited : isRevealed ? .shown : .held
        let isPlaced = !keepsHeader || placement.isPlaced
        page
            // Made again once what the scan found is in it, still hidden: rows inserted all at once into an empty
            // `List` keep the table's default height. A page that keeps its header is never made again under it.
            .id(keepsHeader ? 0 : hasEnded ? reveals + 1 : reveals)
            .allowsHitTesting(!isHeld)
            .accessibilityHidden(isHeld)
            // The list and its skeleton cross in place, each a little soft on the way, so the eye sees one change.
            .animation(isRevealed ? Motion.settle.animation : nil) {
                $0.opacity(isHeld ? 0 : 1).blur(radius: isHeld ? ScanResultsSoftening.points : 0)
            }
            .environment(\.scanResultsState, keepsHeader ? results : .shown)
            .environment(
                \.skeletonBeginning, keepsHeader ? SkeletonBeginning(placement: placement, isShown: false) : nil
            )
            .scrollIndicators(stage == .idle && hasScrolled ? .automatic : .hidden)
            .onScrollPhaseChange { _, phase in
                if phase != .idle { hasScrolled = true }
            }
            .animation(Motion.step.animation) { $0.opacity(isRescanning ? Busy.dimmed : 1) }
            .overlay {
                ZStack {
                    if showsSkeleton {
                        // Under a page's header the bar would have no place of its own when the skeleton is empty.
                        let drawsNothing = !keepsHeader && skeletonPage.map { SkeletonShapes.listedNothing($0) } == true
                        SkeletonOrBar(work: work, drawsNothing: drawsNothing) {
                            // Under a page's header the page's own scroll bar stays, beside the skeleton laid out in
                            // it, and what the page shows past the skeleton shows through it.
                            SkeletonLight(hasScrollBar: !keepsHeader) {
                                skeleton()
                                    .scrollIndicators(keepsHeader ? .never : .hidden)
                                    .scrollContentBackground(keepsHeader ? .hidden : .automatic)
                                    .environment(
                                        \.skeletonBeginning,
                                        keepsHeader ? SkeletonBeginning(placement: placement, isShown: true) : nil
                                    )
                            }
                            // It comes in once it stands in place, as fast as a skeleton that needs no placing.
                            .animation(Motion.step.animation) { $0.opacity(isPlaced ? 1 : 0) }
                        }
                        .accessibilityHidden(true)
                        .overlay { ScanVoice(work: work, scan: scan) }
                        .animation(Motion.settle.animation) {
                            $0.opacity(stage == .leaving ? 0 : 1)
                                .blur(radius: stage == .leaving ? ScanResultsSoftening.points : 0)
                        }
                        .padding(.top, placement.top)
                        .padding(.trailing, placement.trailing)
                        .transition(.opacity)
                    }
                    Group {
                        switch says {
                        case .message: message
                        case .stopped: StoppedScan()
                        case .nothing: EmptyView()
                        }
                    }
                    .motion(.step, value: says)
                    // Waits with the page while the skeleton stands, and comes in with it.
                    .allowsHitTesting(isSaid)
                    .accessibilityHidden(!isSaid)
                    .animation(Motion.settle.animation) {
                        $0.opacity(isSaid ? 1 : 0).blur(radius: isSaid ? 0 : ScanResultsSoftening.points)
                    }
                }
                .motion(.step, value: showsSkeleton)
            }
            .fadesInColumn(on: rows, quietly: stage != .idle)
            .onChange(of: stage == .waiting) { _, isWaiting in
                if isWaiting { hasScrolled = false }
            }
    }
}

/// The skeleton, or the page's bar where the skeleton would draw nothing, and while macOS asks the person whether Peel
/// may access some of their files, which the bar then says, as on Duplicates: the scan stands still until the answer.
private struct SkeletonOrBar<Skeleton: View>: View {
    @Environment(HomeModel.self) private var home
    let work: ScanWork
    let drawsNothing: Bool
    @ViewBuilder let skeleton: Skeleton

    var body: some View {
        let isAsked = work == .walk && AppDataQuestion.isAsked(
            frontmost: FrontmostApp.shared.bundleIdentifier,
            hasFullDiskAccess: home.states[.fullDiskAccess] == .on
        )
        let showsTheBar = isAsked || drawsNothing
        ZStack {
            if showsTheBar {
                PageProgress {
                    if isAsked {
                        Text("macOS is asking whether Peel may access some of your files. The scan continues once you answer.")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                skeleton
            }
        }
        .motion(.step, value: showsTheBar)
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

    func place(inThePage frame: CGRect, pixel: Double) {
        inThePage = frame
        settle(pixel: pixel)
    }

    func place(shown frame: CGRect, pixel: Double) {
        shown = frame
        settle(pixel: pixel)
    }

    private func settle(pixel: Double) {
        guard let inThePage, let shown else { return }
        let down = inThePage.minY - shown.minY
        if abs(down) >= pixel { top = max(0, top + down) }
        let wider = shown.width - inThePage.width
        if abs(wider) >= pixel { trailing = max(0, trailing + wider) }
        if !isPlaced, abs(down) < pixel { isPlaced = true }
    }
}

/// How soft what a scan found and its skeleton are while they cross, in points.
enum ScanResultsSoftening {
    static let points = 2.0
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
    /// Not found yet: the page's skeleton stands where it will be.
    case awaited
    /// Found, and waiting, hidden, for the skeleton to go.
    case held
    case shown
}

extension EnvironmentValues {
    @Entry var scanResultsState = ScanResultsState.shown
}

/// What the scan of a page that keeps its header finds. While it isn't found yet, the page's skeleton is laid out in
/// its place, unseen, so the skeleton shown over the page stands where it will be and nothing after it moves. Then
/// what was found waits, hidden, and takes that place as the skeleton goes.
struct ScanResults<Content: View, Skeleton: View>: View {
    @Environment(\.scanResultsState) private var state
    @ViewBuilder let skeleton: Skeleton
    @ViewBuilder let content: Content

    var body: some View {
        if state == .awaited {
            skeleton
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            let waits = state == .held
            content
                .allowsHitTesting(!waits)
                .accessibilityHidden(waits)
                .animation(waits ? nil : Motion.settle.animation) {
                    $0.opacity(waits ? 0 : 1).blur(radius: waits ? ScanResultsSoftening.points : 0)
                }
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
        .motion(.step, value: read > 0)
    }
}

/// What a page shows when its first scan was stopped. Scan Again runs the toolbar's Rescan command, so the two
/// always do the same thing.
struct StoppedScan: View {
    var body: some View {
        ContentUnavailableView {
            Label("Scan Stopped", systemImage: "xmark.circle")
        } description: {
            Text("Peel stopped before it had looked everywhere, so nothing is listed.")
        } actions: {
            let rescan = PageCommands.shared.rescan
            Button("Scan Again") { rescan?.perform() }
                .disabled(rescan?.isEnabled != true)
        }
    }
}
