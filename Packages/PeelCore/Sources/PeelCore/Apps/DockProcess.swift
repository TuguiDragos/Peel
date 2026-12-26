import Darwin
import Foundation
internal import PeelPrivileged

/// The Dock of this account, which launchd starts again as soon as it ends (`com.apple.Dock.agent`).
enum DockProcess {
    private static let bundle = "/System/Library/CoreServices/Dock.app"
    private static let program = bundle + "/Contents/MacOS/Dock"

    static var identifier: pid_t? {
        RunningProgram.running(inside: bundle)
            .first { $0.value == program && RunningProgram.isThisAccounts($0.key) }?.key
    }

    static func end(withoutSaving: Bool, within limit: TimeInterval = 5) async {
        guard let dock = identifier else { return }
        if !withoutSaving {
            kill(dock, SIGTERM)
            if await ProcessEnds.ends(dock, within: limit) { return }
            guard RunningProgram.path(of: dock) == program else { return }
        }
        kill(dock, SIGKILL)
        _ = await ProcessEnds.ends(dock, within: limit)
    }
}
