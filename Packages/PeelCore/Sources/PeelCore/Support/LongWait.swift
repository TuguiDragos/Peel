public import Observation

/// A wait that is said only once it is long, so a quick answer comes with nothing said before it. All that says it,
/// such as the skeleton of a page and the button that stops its scan, follows this one moment and changes together.
@MainActor
@Observable
public final class LongWait {
    /// True once the wait is long, until it ends.
    public private(set) var isSaid = false
    /// Whether the last wait was said. What it was for then takes the place of what said so.
    public private(set) var wasSaid = false
    @ObservationIgnored private let unsaid: Duration
    @ObservationIgnored private var saying: Task<Void, Never>?

    /// `unsaid` is how long a wait lasts before it is said.
    public init(unsaid: Duration = .milliseconds(500)) {
        self.unsaid = unsaid
    }

    /// The wait begins, or goes on when it already has.
    public func begins() {
        guard saying == nil else { return }
        wasSaid = false
        saying = Task { [weak self, unsaid] in
            try? await Task.sleep(for: unsaid, tolerance: .zero)
            guard !Task.isCancelled else { return }
            self?.isSaid = true
        }
    }

    public func ends() {
        guard let saying else { return }
        saying.cancel()
        self.saying = nil
        wasSaid = isSaid
        isSaid = false
    }
}
