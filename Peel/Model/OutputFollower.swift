import Foundation
import PeelCore

/// Shows the last lines a running command wrote, at most ten times a second: a long upgrade writes thousands of lines,
/// and showing all of it on every piece would cost more with each piece. The end of a burst shows a tenth of a second
/// after the piece shown before it, since a command that then goes quiet brings no other piece to show it with.
final class OutputFollower {
    private var written = Data()
    private var shownAt = ContinuousClock.now - pause
    private var showing: Task<Void, Never>?
    private let show: (String) -> Void
    private static let pause = Duration.milliseconds(100)

    init(show: @escaping (String) -> Void) {
        self.show = show
    }

    func add(_ piece: Data) {
        written.append(piece)
        guard showing == nil else { return }
        let due = shownAt + Self.pause
        showing = Task {
            try? await Task.sleep(until: due, clock: .continuous)
            guard !Task.isCancelled else { return }
            showWhatIsWritten()
        }
    }

    /// Shows what is left and returns all that was written.
    func finish() -> String {
        showing?.cancel()
        showWhatIsWritten()
        return String(decoding: written, as: UTF8.self)
    }

    private func showWhatIsWritten() {
        (showing, shownAt) = (nil, .now)
        show(OutputTail.lastLines(of: written, count: 400))
    }
}
