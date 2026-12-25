import PeelCore
import SwiftUI

struct RescanButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pageStanding) private var standing
    @Environment(\.pageCommands) private var pageCommands
    var isDisabled = false
    var title: LocalizedStringResource = "Rescan"
    /// The page's scan: while it runs, the button turns into Stop, as Safari's Reload does. Nil where the work can't
    /// be stopped halfway. A disabled button offers no Stop: stopping the scan after a move to the Trash would leave
    /// the moved rows listed.
    var scan: (any StoppableWork)?
    let action: () async -> Void

    /// Set as soon as the work starts, so the button is never pressed twice.
    @State private var isWorking = false
    @State private var id = UUID()

    /// A scan the person asked for here can be stopped from the press on. One the page began by itself says so once it
    /// is long, so a quick one never flashes the button into Stop and back.
    static func offersStop(of scan: (any StoppableWork)?, askedHere: Bool, isDisabled: Bool) -> Bool {
        guard let scan, scan.isRunning, !isDisabled else { return false }
        return askedHere || scan.saysItRuns
    }

    private var isStoppable: Bool {
        Self.offersStop(of: scan, askedHere: isWorking, isDisabled: isDisabled)
    }

    /// What the button does, and the View menu with it.
    private var rescan: MenuCommand {
        MenuCommand(title: title, isEnabled: !isWorking && !isDisabled && !isStoppable) {
            Task { await run() }
        }.from(standing)
    }

    private var stop: MenuCommand? {
        scan.map { scan in
            MenuCommand(title: "Stop", isEnabled: scan.isRunning && !isDisabled) { scan.stop() }.from(standing)
        }
    }

    var body: some View {
        StopInPlace(stop: isStoppable ? stop : nil) {
            // On the shared busy timing, so quick work never sets the symbol turning.
            BusyShown(isBusy: isWorking) { isTurning in
                Button(String(localized: title), systemImage: "arrow.clockwise", action: rescan.perform)
                    .symbolEffect(
                        .rotate.clockwise, options: .repeat(.continuous), isActive: isTurning && !reduceMotion
                    )
                    .help(Text(title))
                    .disabled(!rescan.isEnabled)
            }
        }
        .onAppear(perform: offer)
        .onChange(of: isWorking) { offer() }
        .onChange(of: isDisabled) { offer() }
        .onChange(of: scan?.isRunning) { offer() }
        .onChange(of: isStoppable) { offer() }
        .onDisappear { pageCommands.withdraw(from: id) }
    }

    private func offer() {
        pageCommands.offer(rescan: rescan, stop: stop, from: id)
    }

    private func run() async {
        isWorking = true
        await ScanRun.$isAskedFor.withValue(true) { await action() }
        isWorking = false
    }
}

/// `stop` while the scan can be stopped, and `button` otherwise. A view of its own, so what `RescanButton` offers the
/// menu bar stays offered as one turns into the other.
private struct StopInPlace<Content: View>: View {
    let stop: MenuCommand?
    @ViewBuilder let button: Content

    var body: some View {
        if let stop {
            Button("Stop", systemImage: "xmark", action: stop.perform)
                .help(Text("Stop the scan"))
        } else {
            button
        }
    }
}

/// Work a page can stop from its toolbar and from View > Stop: a page's scan, or Duplicates' own.
protocol StoppableWork: AnyObject {
    var isRunning: Bool { get }
    /// Whether the work says it runs, whoever asked for it: a scan does once it is long.
    var saysItRuns: Bool { get }
    func stop()
}

extension ScanRun: StoppableWork {
    var saysItRuns: Bool { isRunning && wait.isSaid }
}
