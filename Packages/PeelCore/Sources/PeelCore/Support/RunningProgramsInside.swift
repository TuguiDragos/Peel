import Darwin
import Foundation
internal import PeelPrivileged

extension RunningProgram {
    /// The processes that run a program from inside `bundle`, of any account, each with that program.
    static func running(inside bundle: String) -> [pid_t: String] {
        var pids = [pid_t](repeating: 0, count: 8_192)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(count, 0)).reduce(into: [:]) { programs, pid in
            guard pid > 0, let program = path(of: pid),
                  PathComponents.isPath(PathPattern.comparablePath(of: URL(filePath: program)), inside: bundle)
            else { return }
            programs[pid] = program
        }
    }
}
