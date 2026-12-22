import Foundation
import PeelPrivileged

enum Launchctl {
    struct JobDetails: Equatable {
        var path: String?
        var program: String?
        var managedBy: String?
        var parentBundleIdentifier: String?
        var pid: pid_t?
    }

    /// Whether launchd says a job's path is `(submitted by …)`: the job was given to it without a file.
    static func isSubmitted(_ path: String) -> Bool {
        path.hasPrefix("(submitted by")
    }

    /// Runs `launchctl` and returns its exit status and its output, error text included. `kickstart -k` waits for
    /// the job's process to exit and for launchd to start it again, which a job that ignores the signal, or one
    /// started moments before, makes take seconds. A removal waits on this call, so each call gets 30 seconds at most.
    @concurrent
    static func run(_ arguments: [String]) async -> (status: Int32, output: String) {
        switch await Subprocess.run("/bin/launchctl", arguments, timeout: 30) {
        case .success(let output): (output.status, output.text + output.errorText)
        case .failure(let failure): (-1, failure.explanation)
        }
    }

    /// `output` without the line `launchctl` adds after an error, telling whoever typed the command to run it as root
    /// for richer errors: the person didn't type it, and can't follow it.
    static func withoutAdviceToRunAsRoot(_ output: String) -> String {
        output.split(whereSeparator: \.isNewline)
            .filter { line in !(line.hasPrefix("Try ") && line.hasSuffix(" as root for richer errors.")) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Parses `launchctl list`: "PID\tStatus\tLabel", where PID is "-" for jobs that aren't running. Nil when the
    /// output does not start with that header, since another form says nothing.
    static func parseList(_ output: String) -> [String: Int32?]? {
        let lines = output.split(whereSeparator: \.isNewline)
        guard lines.first == "PID\tStatus\tLabel" else { return nil }
        var jobs: [String: Int32?] = [:]
        for line in lines.dropFirst() {
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard columns.count == 3 else { continue }
            jobs[String(columns[2])] = Int32(columns[0])
        }
        return jobs
    }

    /// The processes of `list` (`parseList`) that run as jobs, neither an open app, which launchd lists under
    /// `application.`, nor one of macOS's own.
    static func runningJobs(in list: [String: Int32?]) -> Set<pid_t> {
        Set(list.compactMap { label, pid in
            label.hasPrefix("application.") || label.hasPrefix("com.apple.") ? nil : pid
        })
    }

    /// The processes launchd runs as jobs of this account right now, none when `launchctl` can't say.
    static func runningJobs() async -> Set<pid_t> {
        await parseList(run(["list"]).output).map(runningJobs(in:)) ?? []
    }

    /// Parses the "services = { … }" block `launchctl print` gives for a domain, the system's or a user's: "pid
    /// exit-status label". Nil when there is no such block.
    static func parseSystemServices(_ output: String) -> [String: Int32?]? {
        var jobs: [String: Int32?]?
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "services = {" {
                jobs = [:]
                continue
            }
            guard jobs != nil else { continue }
            if trimmed == "}" { break }
            let columns = trimmed.split(whereSeparator: \.isWhitespace)
            guard columns.count >= 3 else { continue }
            jobs?[columns[2...].joined(separator: " ")] = Int32(columns[0]).flatMap { $0 > 0 ? $0 : nil }
        }
        return jobs
    }

    /// Parses the `"label" => disabled|enabled` lines of a "disabled services = { … }" block. Nil when there is no
    /// such block.
    static func parseDisabled(_ output: String) -> [String: Bool]? {
        var overrides: [String: Bool]?
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "disabled services = {" {
                overrides = [:]
                continue
            }
            guard overrides != nil else { continue }
            if trimmed == "}" { break }
            // Finds the last arrow after the opening quote, because a label can contain an arrow of its own. The
            // quote is checked first: a label can hold a line break, which leaves a line with nothing after the tabs.
            guard trimmed.hasPrefix("\"") else { continue }
            let afterQuote = trimmed.index(after: trimmed.startIndex)..<trimmed.endIndex
            guard let arrow = trimmed.range(of: "\" => ", options: .backwards, range: afterQuote) else { continue }
            let label = String(trimmed[trimmed.index(after: trimmed.startIndex)..<arrow.lowerBound])
            overrides?[label] = trimmed[arrow.upperBound...].hasPrefix("disabled")
        }
        return overrides
    }

    /// The resource coalition `launchctl print` names for a job, or for one process (`pid/<pid>`). Every program a job
    /// starts stays in it, one that left its parent and an XPC service included. Nil when the answer names none.
    static func parseCoalition(_ output: String) -> Int? {
        let lines = output.split(whereSeparator: \.isNewline)
        guard let start = lines.firstIndex(of: "\tresource coalition = {") else { return nil }
        return lines[start...].dropFirst().prefix { $0.hasPrefix("\t\t") }.lazy.compactMap { line in
            line.hasPrefix("\t\tID = ") ? Int(line.dropFirst(7)) : nil
        }.first
    }

    /// What `launchctl print <domain>/<label>` said of one job.
    enum Answer: Equatable {
        case details(JobDetails)
        /// The job is no longer loaded: it left between the list and the question.
        case gone
        /// An answer in a form Peel cannot read.
        case unreadable
    }

    /// `launchctl error 113` reads "Could not find specified service" (`man launchctl`, EXIT STATUS).
    private static let serviceNotFound: Int32 = 113

    static func answer(status: Int32, output: String) -> Answer {
        if status == serviceNotFound { return .gone }
        guard status == 0, let details = parseDetails(output) else { return .unreadable }
        return .details(details)
    }

    /// Parses the top-level "key = value" lines of `launchctl print <domain>/<label>`. Nil when there is no `path`
    /// line, which every job's answer has, since another form says nothing.
    static func parseDetails(_ output: String) -> JobDetails? {
        var details = JobDetails()
        for line in output.split(whereSeparator: \.isNewline) where line.hasPrefix("\t") && !line.hasPrefix("\t\t") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let separator = trimmed.range(of: " = ") else { continue }
            let key = trimmed[..<separator.lowerBound]
            let value = String(trimmed[separator.upperBound...])
            switch key {
            case "path": details.path = value
            case "program": details.program = value
            case "managed_by": details.managedBy = value
            case "parent bundle identifier": details.parentBundleIdentifier = value
            case "pid": details.pid = pid_t(value)
            default: break
            }
        }
        return details.path == nil ? nil : details
    }
}
