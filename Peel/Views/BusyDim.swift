import PeelCore
import SwiftUI

/// When busy work shows: not in its first 150 ms, and once shown, for at least 400 ms, so quick work never
/// flickers.
enum Busy {
    static let beforeShowing = Duration.milliseconds(150)
    static let leastVisible = Duration.milliseconds(400)
    /// How far a page fades while it is at work, whichever work it is.
    static let dimmed = 0.4
    /// The moment Peel's busy timelines count from.
    static let origin = ContinuousClock.now
}

/// Passes `content` the stage of busy work on the `Busy` timing. `fade` is how long saying it is busy takes to go.
struct BusyStage<Content: View>: View {
    let isBusy: Bool
    let content: (BusyTimeline.Stage) -> Content
    @State private var timeline: BusyTimeline

    init(
        isBusy: Bool,
        fade: Duration = .zero,
        @ViewBuilder content: @escaping (BusyTimeline.Stage) -> Content
    ) {
        self.isBusy = isBusy
        self.content = content
        _timeline = State(
            initialValue: BusyTimeline(wait: Busy.beforeShowing, least: Busy.leastVisible, fade: fade)
        )
    }

    var body: some View {
        content(timeline.stage(whileBusy: isBusy))
            .task(id: isBusy) {
                timeline.busy(isBusy, at: ContinuousClock.now - Busy.origin)
                while let due = timeline.nextChange {
                    try? await Task.sleep(until: Busy.origin + due, clock: .continuous)
                    guard !Task.isCancelled else { return }
                    timeline.advance(to: ContinuousClock.now - Busy.origin)
                }
            }
    }
}

/// Passes `content` whether the busy state shows, following `isBusy` on the `Busy` timing.
struct BusyShown<Content: View>: View {
    let isBusy: Bool
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        BusyStage(isBusy: isBusy) { stage in content(stage.saysBusy) }
    }
}

extension View {
    /// Dims this and takes its clicks once `scan` says it runs, and until it answers. The removal bar refuses to move
    /// anything from the moment a scan starts, so the time before needs no lock.
    func dimmed(whileRescanning scan: ScanRun) -> some View {
        modifier(DimmedWhileRescanning(scan: scan))
    }

    /// Dims this and takes its clicks while `isBusy` holds, on the `Busy` timing.
    func dimmedWhileBusy(_ isBusy: Bool) -> some View {
        BusyShown(isBusy: isBusy) { isShown in
            self
                .buttonStyle(keptAtRest: .automatic)
                .opacity(isShown ? Busy.dimmed : 1)
                .rests(while: isShown)
                .motion(value: isShown)
        }
    }
}

/// A view of its own, so a page is not worked out again when its scan says it runs.
private struct DimmedWhileRescanning: ViewModifier {
    let scan: ScanRun

    func body(content: Content) -> some View {
        content
            .environment(\.scanAnswer, ScanAnswer(asked: scan.askedAnswers))
            .buttonStyle(keptAtRest: .automatic)
            .opacity(scan.saysItRuns ? Busy.dimmed : 1)
            .rests(while: scan.saysItRuns)
            // It goes at once, with what the scan found.
            .animation(scan.saysItRuns ? Motion.touch.animation : nil, value: scan.saysItRuns)
    }
}
