import Darwin
import Foundation
internal import PeelPrivileged

/// This account's app extensions still running from apps in the Trash, where nobody can quit them: moving an app
/// leaves them running.
enum ExtensionsLeftRunning {
    /// Ends those running from `apps`, in one pass over the processes, and returns once each has ended or `limit`
    /// has passed, with their identifiers.
    @discardableResult
    static func end(runningFrom apps: [URL], within limit: TimeInterval = 2) async -> [pid_t] {
        let ended = signal(runningFrom: apps)
        await withTaskGroup(of: Void.self) { group in
            for identifier in ended {
                group.addTask { _ = await ProcessEnds.ends(identifier, within: limit) }
            }
        }
        return ended
    }

    private static func signal(runningFrom apps: [URL]) -> [pid_t] {
        let bundles = apps.map { PathComponents.of(PathPattern.comparablePath(of: PathPattern.canonical($0))) }
        guard !bundles.isEmpty, let programs = RunningProgram.ofEveryProcess() else { return [] }
        return programs.compactMap { pid, program in
            guard pid != getpid(), RunningProgram.isThisAccounts(pid) else { return nil }
            let names = PathComponents.of(PathPattern.comparablePath(of: URL(filePath: program)))
            let isAnExtension = bundles.contains { bundle in
                names.count > bundle.count && names.starts(with: bundle)
                    && names.dropFirst(bundle.count).contains(where: { $0.hasSuffix(".appex") })
            }
            // Asked again: with a silent disk the first answer can be seconds old, and the process another one by now.
            guard isAnExtension, RunningProgram.paths(of: [pid])[pid] == program else { return nil }
            return kill(pid, SIGTERM) == 0 ? pid : nil
        }
    }
}
