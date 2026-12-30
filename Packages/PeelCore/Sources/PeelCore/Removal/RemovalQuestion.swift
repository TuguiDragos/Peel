public import Foundation
public import Observation

/// A page's removal, from the question that asks about it to its end, held by the page's model.
///
/// What the question asks about is frozen when it appears, and the move takes exactly that. The question stands for
/// what it showed, so a selection that changes under it closes it. One removal runs at a time, and it counts as
/// running from the moment it is confirmed until the page has recorded it and scanned again. A scan the page asks
/// for meanwhile waits: it runs once the question is closed, and the scan that ends a removal covers one asked for
/// during it.
@MainActor
@Observable
public final class RemovalQuestion {
    /// Whether the question is up. The page shows it from this, and closing it sets this back.
    public var isAsking = false
    /// What the question asks about, as it was when it appeared.
    public private(set) var request: RemovalRequest?
    public private(set) var isRemoving = false
    /// The options the question offers.
    public var resetsPrivacy = true
    public var removesFromTheDock = true
    /// False for a question that only warns: its removal does what both options would.
    public private(set) var offersOptions = true
    /// Whether its page is on screen: a press goes with its page, as its question does.
    @ObservationIgnored public var isOnScreen = false
    /// Whether Homebrew is upgrading an app of the page. Its place holds neither version whole meanwhile, so nothing
    /// moves until the upgrade ends, and a question that is up closes.
    public var waitsForHomebrew = false {
        didSet { if waitsForHomebrew, !isRemoving { isAsking = false } }
    }
    /// How many removals have started, so a press can tell whether one started since.
    @ObservationIgnored public private(set) var started = 0
    @ObservationIgnored private var isScanWaiting = false

    public init() {}

    public func ask(_ request: RemovalRequest, offeringOptions: Bool = true) {
        self.request = request
        offersOptions = offeringOptions
        isAsking = true
    }

    /// Closes the question once the selection is no longer what it asks about.
    public func selectionChanged(to selected: Set<URL>) {
        if isAsking, !isRemoving, selected != request?.urls {
            isAsking = false
        }
    }

    /// Starts the removal the question asked about, or answers nil while one is running.
    public func start() -> RemovalRequest? {
        guard !isRemoving, !waitsForHomebrew, var request else { return nil }
        if offersOptions {
            request.resetsPrivacy = resetsPrivacy
            request.removesFromTheDock = removesFromTheDock
        }
        begin()
        return request
    }

    /// Goes on from a press of Move to Trash: asks, only warns, or starts the removal at once and answers true, so the
    /// page moves. `started` is as it was at the press: a removal that started since leaves a page nobody looked at.
    public func goOn(
        with request: RemovalRequest, asking questions: UninstallQuestions, warns: Bool, pressedAt started: Int
    ) -> Bool {
        guard isOnScreen, !waitsForHomebrew else { return false }
        switch questions.moving(warns: warns) {
        case .asks: ask(request)
        case .onlyWarns: ask(request, offeringOptions: false)
        case .movesAtOnce:
            guard !isAsking, !isRemoving, started == self.started, !request.urls.isEmpty else { return false }
            self.request = request
            begin()
            return true
        }
        return false
    }

    private func begin() {
        isRemoving = true
        started += 1
    }

    /// Ends the removal once it has moved, recorded and scanned again.
    public func finish() {
        isRemoving = false
        isScanWaiting = false
    }

    /// True when a scan the page asks for may run now. Otherwise it waits for the question to close.
    public func mayScan() -> Bool {
        guard !isAsking, !isRemoving else {
            isScanWaiting = true
            return false
        }
        isScanWaiting = false
        return true
    }

    /// True when a scan waited for the question, which has closed without starting a removal.
    public var hasWaitingScan: Bool {
        isScanWaiting && !isAsking && !isRemoving
    }
}
