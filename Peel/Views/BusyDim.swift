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

/// Passes `content` the stage of busy work on the `Busy` timing, and how many times work ended and what it found
/// showed. `fade` is how long saying it is busy takes to go.
struct BusyStage<Content: View>: View {
    let isBusy: Bool
    let content: (BusyTimeline.Stage, Int) -> Content
    @State private var timeline: BusyTimeline

    init(
        isBusy: Bool,
        fade: Duration = .zero,
        settle: Duration = .zero,
        @ViewBuilder content: @escaping (BusyTimeline.Stage, Int) -> Content
    ) {
        self.isBusy = isBusy
        self.content = content
        _timeline = State(
            initialValue: BusyTimeline(wait: Busy.beforeShowing, least: Busy.leastVisible, fade: fade, settle: settle)
        )
    }

    var body: some View {
        content(timeline.stage(whileBusy: isBusy), timeline.reveals(whileBusy: isBusy))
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
        BusyStage(isBusy: isBusy) { stage, _ in content(stage.saysBusy) }
    }
}

extension View {
    /// Dims this and takes its clicks while `isBusy` holds, on the `Busy` timing. The removal bar refuses to move
    /// anything during a scan, so the first 150 ms need no lock.
    func dimmedWhileBusy(_ isBusy: Bool) -> some View {
        BusyShown(isBusy: isBusy) { isShown in
            self
                .opacity(isShown ? Busy.dimmed : 1)
                .disabled(isShown)
                .motion(value: isShown)
        }
    }
}
