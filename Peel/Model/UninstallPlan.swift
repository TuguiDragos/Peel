import AppKit
import PeelCore

/// What the page of one app and the page of several both plan: the removal a press of Move to Trash asks for.
protocol UninstallPlan: AnyObject {
    var question: RemovalQuestion { get }
    var scanRun: ScanRun { get }
    var request: RemovalRequest { get }
    func warns(moving urls: Set<URL>) -> Bool
    func processesToQuit() async -> [NSRunningApplication]
}

extension UninstallPlan {
    /// Goes from a press of Move to Trash to the question, or to `move` when Peel asks nothing. After an app quit, the
    /// page scans again for what it wrote until then. `again` says that a removal found an app open after all.
    func requestRemoval(
        quitting: QuitBeforeRemoving,
        again: Bool = false,
        asking questions: UninstallQuestions = .chosen,
        rescan: @escaping () async -> Void,
        move: @escaping (RemovalRequest) async -> Void
    ) {
        let started = question.started
        Task {
            let open = await processesToQuit()
            guard question.isOnScreen else { return }
            quitting.check(open, asking: questions.beforeQuitting, again: again) { [self] in
                Task {
                    if !open.isEmpty {
                        await rescan()
                        // Another scan took the place of that one, and its answer is still on its way.
                        if scanRun.isRunning { await rescan() }
                        guard !scanRun.wasStopped else { return }
                    }
                    let request = self.request
                    let warns = warns(moving: request.urls)
                    if question.goOn(with: request, asking: questions, warns: warns, pressedAt: started) {
                        await move(request)
                    }
                }
            }
        }
    }
}

extension UninstallPlan where Self: RowSelection {
    /// Space on the row the keyboard stands on. Nothing on a page that rests takes a press, and neither does this.
    func takesSpace(on row: URL?, among selectable: Set<URL>) -> Bool {
        !question.isRemoving && !scanRun.saysItRuns && toggle(row, among: selectable)
    }
}
