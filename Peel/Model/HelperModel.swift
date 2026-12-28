import Accessibility
import Foundation
import Observation
import PeelCore

@Observable
final class HelperModel {
    enum Action { case install, repair, uninstall }

    /// What macOS said of the helper at the last check, nil until it answers and after a check it left unanswered.
    private(set) var status: PrivilegedHelper.Status?
    private(set) var changing: Action?
    private(set) var isResponding: Bool?
    private var isTooOld = false

    struct Failure {
        let action: Action
        let reason: String
    }

    var isChanging: Bool {
        changing != nil
    }

    /// Whether the helper can move items: macOS said at the last check that it is registered, and it has not failed to
    /// answer. For an account that isn't an administrator each action asks an administrator first.
    var canAct: Bool {
        standing == .ready
    }

    var isStatusKnown: Bool {
        status != nil
    }

    var isRegistered: Bool? {
        status?.isRegistered
    }

    var standing: PrivilegedHelper.Standing? {
        status.map { PrivilegedHelper.Standing(status: $0, isResponding: isResponding, isTooOld: isTooOld) }
    }

    private(set) var isAdministrator = PrivilegedHelper.isAdministrator

    /// True when a Peel helper is registered, but not by a copy this one can use. A copy signed as the one that
    /// registered it reads it as its own; one signed otherwise, as a build from source is, reads it as not found.
    /// This lets it say why.
    private(set) var isRegisteredByAnotherCopy = false
    private(set) var hasChecked = false
    private var waitsForMacOS = false
    /// When the check shown began.
    private(set) var readBegan: Date?
    /// When the first check began that found the helper waiting for approval since one last found it otherwise.
    private(set) var waitingSince: Date?

    private var checks = OverlappingChecks()
    @ObservationIgnored private let performing: (Action) async throws -> Void
    @ObservationIgnored private let announcing: (AttributedString) -> Void
    @ObservationIgnored private let reading: () async -> Reading
    @ObservationIgnored private let whenMacOSAnswers: () async -> Void
    @ObservationIgnored private let approving: () async -> PrivilegedHelper.ChangeApproval
    @ObservationIgnored private let openingLoginItems: () -> Void
    @ObservationIgnored private let asksMacOSFirst: (_ isAdministrator: Bool, _ status: PrivilegedHelper.Status) -> Bool

    /// Whether installing the helper leaves the approval to macOS (`PrivilegedHelper.macOSAsksFirst`).
    var macOSAsksFirst: Bool? {
        status.map { asksMacOSFirst(isAdministrator, $0) }
    }

    /// What a check of the helper reads. `status` is nil when macOS does not answer, `isRegisteredByAnotherCopy` when
    /// it does not say whose the helper is. `isTooOld` means that the helper of a newer Peel has run on this Mac.
    struct Reading {
        var status: PrivilegedHelper.Status?
        var isAdministrator: Bool
        var isResponding: Bool?
        var isRegisteredByAnotherCopy: Bool?
        var isTooOld = false
    }

    init(
        performing: @escaping (Action) async throws -> Void = HelperModel.perform,
        announcing: @escaping (AttributedString) -> Void = { AccessibilityNotification.Announcement($0).post() },
        status: PrivilegedHelper.Status? = nil,
        launchStatus: @escaping () async -> PrivilegedHelper.Status? = PrivilegedHelper.currentStatus,
        reading: @escaping () async -> Reading = HelperModel.read,
        whenMacOSAnswers: @escaping () async -> Void = PrivilegedHelper.whenStatusAnswered,
        approving: @escaping () async -> PrivilegedHelper.ChangeApproval = PrivilegedHelper.approvalToChange,
        openingLoginItems: @escaping () -> Void = { SystemSettings.loginItems.open() },
        asksMacOSFirst: @escaping (Bool, PrivilegedHelper.Status) -> Bool = PrivilegedHelper.macOSAsksFirst
    ) {
        self.performing = performing
        self.announcing = announcing
        self.status = status
        self.reading = reading
        self.whenMacOSAnswers = whenMacOSAnswers
        self.approving = approving
        self.openingLoginItems = openingLoginItems
        self.asksMacOSFirst = asksMacOSFirst
        if status == nil { readStatus(launchStatus) }
    }

    /// Asks at launch, off the main thread, as a check, so a newer check keeps its own answer.
    private func readStatus(_ launchStatus: @escaping () async -> PrivilegedHelper.Status?) {
        let check = checks.start()
        Task {
            let status = await launchStatus()
            guard checks.mayShow(check) else { return }
            guard let status else { return checkAgainWhenMacOSAnswers() }
            self.status = status
        }
    }

    /// Asks macOS and the helper, the helper only once it is registered.
    static func read() async -> Reading {
        let status = await PrivilegedHelper.currentStatus()
        let isAdministrator = await PrivilegedHelper.isAdministratorNow()
        let isTooOld = await PrivilegedHelper.isTooOld()
        let isResponding = status == .enabled && !isTooOld ? await PrivilegedHelper.isResponding() : nil
        let isRegisteredByAnotherCopy = status.map(asksWhetherAnotherCopyRegistered) == true
            ? await PrivilegedHelper.isRegisteredByAnyCopy()
            : false
        return Reading(
            status: status, isAdministrator: isAdministrator, isResponding: isResponding,
            isRegisteredByAnotherCopy: isRegisteredByAnotherCopy, isTooOld: isTooOld
        )
    }

    /// Whether launchd is asked if another copy registered the helper: while macOS says this copy has not, or, for a
    /// copy signed otherwise, that it can't find the helper at all.
    static func asksWhetherAnotherCopyRegistered(_ status: PrivilegedHelper.Status) -> Bool {
        status == .notRegistered || status == .notFound || status == .unavailable
    }

    /// What each change asks of macOS.
    static func perform(_ action: Action) async throws {
        switch action {
        case .install: try await PrivilegedHelper.register()
        case .repair: try await PrivilegedHelper.repair()
        case .uninstall: try await PrivilegedHelper.unregister()
        }
    }

    /// A check macOS leaves without the helper's status, or without whose it is, shows Checking… and keeps the helper
    /// from acting, until the answer comes and the helper is checked again.
    func checkConnection() async {
        let check = checks.start()
        let began = Date.now
        let read = await reading()
        guard checks.mayShow(check) else { return }
        isAdministrator = read.isAdministrator
        guard let status = read.status, let isRegisteredByAnotherCopy = read.isRegisteredByAnotherCopy else {
            self.status = nil
            hasChecked = false
            checkAgainWhenMacOSAnswers()
            return
        }
        self.status = status
        isResponding = read.isResponding
        isTooOld = read.isTooOld
        self.isRegisteredByAnotherCopy = isRegisteredByAnotherCopy
        hasChecked = true
        readBegan = began
        waitingSince = standing == .waitingForApproval ? waitingSince ?? began : nil
    }

    private func checkAgainWhenMacOSAnswers() {
        guard !waitsForMacOS else { return }
        waitsForMacOS = true
        Task {
            await whenMacOSAnswers()
            waitsForMacOS = false
            await checkConnection()
        }
    }

    /// Registers the helper, and opens Login Items settings when it needs the user's approval. Per
    /// `SMAppService.h`, registering a service that is already registered, or not approved by the user,
    /// throws an error. Neither is reported as a failure, since the status says what happened.
    func install() async -> Failure? {
        guard !isChanging, !isRegisteredByAnotherCopy else { return nil }
        let (approval, error, _) = await change(.install)
        if approval == .approved, status == .requiresApproval {
            openingLoginItems()
        }
        // A helper macOS let run without asking, which nobody approved and Peel could not unregister again.
        if approval != .approved, let error {
            return Failure(action: .uninstall, reason: error.localizedDescription)
        }
        guard let error, status != .requiresApproval, status != .enabled else { return told(.install, approval, nil) }
        return Failure(action: .install, reason: error.localizedDescription)
    }

    /// Registering again throws while macOS waits for the approval too, so an error is a failure only when the helper
    /// neither waits for it nor answers afterward.
    func repair() async -> Failure? {
        guard !isChanging else { return nil }
        let (approval, error, _) = await change(.repair)
        if approval == .approved, status == .requiresApproval {
            openingLoginItems()
        }
        let stateSaysWhatHappened = standing == .waitingForApproval || standing == .ready
        let reason = stateSaysWhatHappened ? nil : error?.localizedDescription
        return told(.repair, approval, reason.map { Failure(action: .repair, reason: $0) })
    }

    func uninstall() async -> Failure? {
        await uninstalling().failure
    }

    /// The uninstall Remove Peel asks for. One macOS did not answer is `.notAnswered`, since what macOS says of the
    /// helper right after is not yet what the uninstall left.
    func uninstallForRemovePeel() async -> SelfRemoval.HelperUninstall {
        let (failure, macOSAnswered) = await uninstalling()
        return macOSAnswered ? .answered(failure: failure?.reason) : .notAnswered
    }

    private func uninstalling() async -> (failure: Failure?, macOSAnswered: Bool) {
        guard !isChanging else { return (nil, true) }
        let (approval, error, macOSAnswered) = await change(.uninstall)
        let failure = error.map { Failure(action: .uninstall, reason: $0.localizedDescription) }
        return (told(.uninstall, approval, failure), macOSAnswered)
    }

    /// Changes the helper once it is approved, and answers the approval, the error and whether macOS answered.
    private func change(
        _ action: Action
    ) async -> (approval: PrivilegedHelper.ChangeApproval, error: (any Error)?, macOSAnswered: Bool) {
        changing = action
        defer { changing = nil }
        checks.changeStarts()
        var answer: (approval: PrivilegedHelper.ChangeApproval, error: (any Error)?) = (.approved, nil)
        if action == .install {
            // Who asks is decided from what macOS answers now, never from the last check, and with no answer an
            // administrator is asked first.
            let now = await reading()
            if now.isRegisteredByAnotherCopy == false {
                answer = await PrivilegedHelper.install(
                    { try await performing(.install) }, approval: approving,
                    unregister: { try await performing(.uninstall) }, status: { await reading().status },
                    macOSAsksFirst: now.status.map { asksMacOSFirst(now.isAdministrator, $0) } ?? false
                )
            } else {
                // Another copy registered it since the last check, or macOS does not say. The check below shows it.
                answer.approval = .canceled
            }
        } else {
            do {
                answer.approval = try await PrivilegedHelper.changeAsAnAdministrator(
                    { try await performing(action) }, approval: approving
                )
            } catch let thrown {
                answer.error = thrown
            }
        }
        // A change macOS did not answer is no failure: the check below shows what it left once macOS answers.
        let macOSAnswered = !(answer.error is SlowChange.NotAnswered)
        if !macOSAnswered { answer.error = nil }
        checks.changeEnds()
        await checkConnection()
        return (answer.approval, answer.error, macOSAnswered)
    }

    /// Tells VoiceOver the new state after a change. A failure or a refusal has an alert, a cancel nothing.
    private func told(_ action: Action, _ approval: PrivilegedHelper.ChangeApproval, _ failure: Failure?) -> Failure? {
        switch approval {
        case .canceled:
            return nil
        case .refused:
            let reason = String(localized: "An administrator did not approve the change, so the Peel helper stays as it was.")
            return Failure(action: action, reason: reason)
        case .approved:
            if failure == nil {
                announcing(AttributedString(localized: "\(String(localized: "Helper")): \(String(localized: stateWords))"))
            }
            return failure
        }
    }
}
