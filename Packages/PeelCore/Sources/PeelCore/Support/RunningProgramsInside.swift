import Darwin
import Foundation
internal import PeelPrivileged

extension RunningProgram {
    /// The program each of `pids` runs, without one that runs from a disk that does not answer.
    static func paths(of pids: [pid_t]) -> [pid_t: String] {
        let questions = pids.map { ProcessQuestion(pid: $0, subject: .program) }
        let paths = ProcessQuestion.answers(to: questions) { path(of: $0.pid) }
        return zip(pids, paths).reduce(into: [:]) { programs, found in programs[found.0] = found.1 ?? nil }
    }

    static func ofEveryProcess() -> [pid_t: String]? {
        var pids = [pid_t](repeating: 0, count: 8_192)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return count > 0 ? paths(of: pids.prefix(count).filter { $0 > 0 }) : nil
    }

    /// The processes that run a program from inside `bundle`, of any account, each with that program.
    static func running(inside bundle: String) -> [pid_t: String] {
        (ofEveryProcess() ?? [:]).filter {
            PathComponents.isPath(PathPattern.comparablePath(of: URL(filePath: $0.value)), inside: bundle)
        }
    }

    static func isThisAccounts(_ pid: pid_t) -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size && info.pbi_uid == getuid()
    }
}
