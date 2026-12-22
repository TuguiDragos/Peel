import Foundation

/// One pass of the main run loop, which ends by sending what changed in it to the screen.
enum MainLoopPass {
    /// Returns once the pass has ended, so long work that starts then holds back nothing a click has already changed.
    static func ends() async {
        await withCheckedContinuation { continuation in
            onceItEnds { continuation.resume() }
        }
    }

    /// Core Animation commits as the loop is about to wait or to return. The observer with the highest order runs last.
    nonisolated static func onceItEnds(in loop: CFRunLoop = CFRunLoopGetMain(), _ act: @escaping () -> Void) {
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities, false, .max) { _, _ in act() }
        CFRunLoopAddObserver(loop, observer, .commonModes)
        // Added while the loop goes through its observers, this one waits for the next pass, so the loop makes one.
        CFRunLoopWakeUp(loop)
    }
}
