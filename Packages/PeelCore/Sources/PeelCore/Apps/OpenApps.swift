import AppKit
internal import PeelPrivileged

/// The apps a person has open, which Peel asks to quit before it ends them, so each can save what is open.
struct OpenApps: Sendable {
    var isOpen: @Sendable (pid_t) -> Bool = Self.isOpen
    var askToQuit: @Sendable (pid_t) -> Void = { NSRunningApplication(processIdentifier: $0)?.terminate() }
    /// How long an app gets to quit, in seconds: one that asks the person something first can stay open.
    var patience: TimeInterval = 10

    /// Asks the app `process` runs to quit, and answers whether it has.
    func quits(_ process: pid_t) async -> Bool {
        askToQuit(process)
        return await ProcessEnds.ends(process, within: patience)
    }

    func stillRunning(afterAsking processes: Set<pid_t>) async -> Set<pid_t> {
        await withTaskGroup(of: pid_t?.self) { group in
            for process in processes {
                group.addTask { await quits(process) ? nil : process }
            }
            return await group.reduce(into: []) { left, process in
                if let process { left.insert(process) }
            }
        }
    }

    /// Whether the person sees `process` as an open app: one with its icon in the Dock, or one that can be in the menu
    /// bar alone, as no helper inside another app or a Library is.
    static func isOpen(_ process: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: process) else { return false }
        return switch app.activationPolicy {
        case .regular: true
        case .accessory: app.bundleURL.map(PathPattern.comparablePath).map(standsAlone) ?? false
        default: false
        }
    }

    static func standsAlone(_ app: String) -> Bool {
        PathComponents.outermostApp(of: app) == app && SearchEnvironment.current.keepsOnItsOwn(appAt: app)
    }

    static func name(of process: pid_t) -> String? {
        NSRunningApplication(processIdentifier: process).flatMap {
            AppInspector.name(ofRunningAppAt: $0.bundleURL, calledByItself: $0.localizedName)
        }
    }

    /// Why nothing was done to an app that did not quit, with the step a removal gives for one in its way.
    static func whyItStays(_ process: pid_t) -> TrashFailure.Reason {
        let names = [name(of: process)].compactMap(\.self)
        let isInTheDock = NSRunningApplication(processIdentifier: process)?.activationPolicy == .regular
        return isInTheDock ? .heldOpen(by: names) : .heldOpenWithoutADockIcon(by: names)
    }
}
