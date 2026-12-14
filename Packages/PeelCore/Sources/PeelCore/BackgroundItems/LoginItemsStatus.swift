import Foundation
import ServiceManagement

public enum LoginItemsStatus: Sendable, Hashable {
    case allowed
    /// Turned off by the person, or waiting for their approval (`SMAppService.h`).
    case turnedOff
    case notListedYet
    case notFound
    /// An answer Peel doesn't know, or none within `wait`.
    case unknown

    /// An answer Peel doesn't know is no leave to run the job.
    public var letsItRun: Bool {
        switch self {
        case .allowed, .notListedYet, .notFound: true
        case .turnedOff, .unknown: false
        }
    }

    static let wait: TimeInterval = 2

    /// What one question about many job files read, with when it began: the first file was read then.
    struct Answers: Sendable {
        let began: ContinuousClock.Instant
        let statuses: [String: LoginItemsStatus]
    }

    /// The job file macOS answers for: one in a folder launchd reads by itself.
    static func plist(of item: BackgroundItem) -> URL? {
        guard item.source == .userLibrary || item.source == .systemLibrary else { return nil }
        return item.plistURL
    }

    /// Nil for a job with no file in a folder launchd reads by itself, the only ones macOS answers for.
    static func of(_ item: BackgroundItem) async -> LoginItemsStatus? {
        guard let plist = plist(of: item) else { return nil }
        return await of(plists: [plist])[plist] ?? .unknown
    }

    /// For job files in folders launchd reads by itself. `smd` answers for each and may never answer, so those of this
    /// Mac are asked about together, on a thread of their own within `wait`, and one left unanswered is `.unknown`.
    static func of(plists: [URL]) async -> [URL: LoginItemsStatus] {
        if let standIn { return Dictionary(plists.map { ($0, standIn($0)) }) { first, _ in first } }
        let folders = Set(BackgroundItems.jobFolders(in: .current).map { PathPattern.comparablePath(of: $0.folder) })
        return await of(plists, together: everyJobFile, inFolders: folders, alone: asked)
    }

    /// The files in `folders` take their status from `together`, and any other, or one it lacks, is asked about alone,
    /// unless `together` gave no answer: then `smd` is silent, and asking again would only hold another thread.
    static func of(
        _ plists: [URL], together: SlowQuestion<Answers>?, inFolders folders: Set<String>,
        within budget: TimeInterval = wait, alone: @escaping @Sendable (URL) -> LoginItemsStatus
    ) async -> [URL: LoginItemsStatus] {
        var statuses: [String: LoginItemsStatus] = [:]
        if let together, plists.contains(where: { folders.contains(key($0.deletingLastPathComponent())) }) {
            guard let answers = await fresh(together, within: budget) else { return unknown(plists) }
            statuses = answers.statuses
        }
        let rest = plists.filter { statuses[key($0)] == nil }
        if !rest.isEmpty {
            let question = SlowQuestion { Dictionary(rest.map { (key($0), alone($0)) }) { first, _ in first } }
            statuses.merge(await question.answer(within: budget) ?? [:]) { first, _ in first }
        }
        return Dictionary(plists.map { ($0, statuses[key($0)] ?? .unknown) }) { first, _ in first }
    }

    /// An answer of `together` begun no earlier than `wait` before this asking: what it read first may have changed
    /// since, so an older one is asked again, and the second question begins after this asking.
    static func fresh(_ together: SlowQuestion<Answers>, within budget: TimeInterval) async -> Answers? {
        let asked = ContinuousClock.now
        for _ in 1...2 {
            let left = budget - asked.duration(to: .now) / .seconds(1)
            guard left > 0, let answers = await together.answer(within: left) else { return nil }
            if answers.began.duration(to: asked) <= .seconds(wait) { return answers }
        }
        return nil
    }

    /// The one question about every job file of this Mac on its way at a time.
    private static let everyJobFile = SlowQuestion {
        let began = ContinuousClock.now
        let plists = BackgroundItems.jobFolders(in: .current).flatMap { BackgroundItems.plists(in: $0.folder) }
        return Answers(began: began, statuses: Dictionary(plists.map { (key($0), asked($0)) }) { first, _ in first })
    }

    private static func unknown(_ plists: [URL]) -> [URL: LoginItemsStatus] {
        Dictionary(plists.map { ($0, .unknown) }) { first, _ in first }
    }

    private static func key(_ url: URL) -> String {
        PathPattern.comparablePath(of: url)
    }

    private static func asked(_ plist: URL) -> LoginItemsStatus {
        switch SMAppService.statusForLegacyPlist(at: plist) {
        case .enabled: .allowed
        case .requiresApproval: .turnedOff
        case .notRegistered: .notListedYet
        case .notFound: .notFound
        @unknown default: .unknown
        }
    }

    /// What macOS answers in a test, at once: no test can turn a job off in System Settings or keep `smd` silent.
    @TaskLocal static var standIn: (@Sendable (URL) -> LoginItemsStatus)?
}
