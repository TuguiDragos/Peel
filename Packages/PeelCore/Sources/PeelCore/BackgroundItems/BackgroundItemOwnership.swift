public import Foundation
import PeelPrivileged
import Synchronization

/// Finds the app a launchd job belongs to. Every clue is tried before a job is called orphaned, because
/// one key that does not match is not enough reason to remove a job that an app may still need.
public struct BackgroundItemOwnership: Sendable {
    public struct Owner: Sendable, Hashable {
        public let bundleIdentifier: String?
        public let name: String?
        /// Where the app is, or nil when it is gone.
        public let url: URL?
        /// True when macOS registered the job for the app, or its program is signed by the app's team or sits
        /// inside the app (outside the scanned folders, an app signed by the program's team). False when only a name
        /// points to the app: a label, or a bundle anyone can make.
        public var isConfirmed = true
        /// True when only the program's team ties the job to this app.
        public var isOnlyItsMaker = false

        public var isInstalled: Bool { url != nil }
    }

    /// The team each program is signed by, read once while its file stays the same: a page scans every job's program
    /// each time Peel comes forward, and checking a signature takes milliseconds.
    final class ProgramTeams: Sendable {
        static let shared = ProgramTeams { CodeSignature.teamIdentifier(at: URL(filePath: $0)) }

        private let known = Mutex<[String: (file: FileIdentity, team: String?)]>([:])
        private let read: @Sendable (String) -> String?

        init(read: @escaping @Sendable (String) -> String?) {
            self.read = read
        }

        func team(of program: String) -> String? {
            guard let file = FileIdentity.of(URL(filePath: program)) else { return read(program) }
            let last = known.withLock { $0[program] }
            if let last, last.file == file { return last.team }
            let team = read(program)
            known.withLock { $0[program] = (file, team) }
            return team
        }
    }

    private let byIdentifier: [String: InstalledApp]
    private let byTeam: [String: [InstalledApp]]
    private let teamOfProgram: @Sendable (String) -> String?
    private var liveLabels: Set<String> = []
    /// Each job's program, and what is listed with it for an app that left.
    private var livePrograms: [(program: String, offeredAs: String?)] = []
    private let declared: DeclaredJobs
    private let remembered: [RememberedApp]
    /// What was read of each program a job names, once (`knowing(programs:reading:)`). A program not in it is read
    /// where it is asked about.
    private var places: [String: ProgramPlace] = [:]
    /// The teams the helper read as root, by program, for programs this account can't open.
    var teamsReadAsRoot: [String: String] = [:]

    public init(installedApps: [InstalledApp], remembered: [RememberedApp] = []) {
        self.init(installedApps: installedApps, remembered: remembered, teamOfProgram: ProgramTeams.shared.team(of:))
    }

    /// `teamOfProgram` names the team that signed each program, read from its code signature unless the helper read it
    /// as root, or stands in for both in a test. `remembered` holds the apps that left (`RememberedApp.split`).
    init(
        installedApps: [InstalledApp], remembered: [RememberedApp] = [],
        teamOfProgram: @escaping @Sendable (String) -> String?
    ) {
        self.teamOfProgram = teamOfProgram
        self.remembered = remembered
        byIdentifier = Dictionary(
            installedApps.compactMap { app in app.bundleIdentifier.map { ($0.lowercased(), app) } },
            uniquingKeysWith: { first, _ in first }
        )
        byTeam = Dictionary(grouping: installedApps.compactMap { app in app.teamIdentifier.map { ($0, app) } }, by: \.0)
            .mapValues { $0.map(\.1) }
        declared = DeclaredJobs(installedApps)
    }

    /// Returns the app that owns a job, trying each clue in turn, or nil when no clue names an app.
    ///
    /// `registeredBy` comes from macOS and is trusted. `associated` is the plist's `AssociatedBundleIdentifiers`,
    /// which anyone writing the plist can fill in: like macOS, this trusts an entry only when the program is
    /// signed by the same team as the app it names. Otherwise the next clue is tried. `running` is the program the
    /// job's process runs now: when the program the plist names has no team, as a script that starts the maker's
    /// program, its team names at most the app of the same maker, since a script can start any signed program.
    public func owner(
        label: String,
        registeredBy: String? = nil,
        associated: [String],
        program: String?,
        running: String? = nil
    ) -> Owner? {
        if let registeredBy, !registeredBy.isEmpty {
            return owner(forIdentifier: registeredBy)
        }
        let team = program.flatMap(team(of:))
        if let team,
           let app = associated.lazy.compactMap({ byIdentifier[$0.lowercased()] })
               .first(where: { $0.teamIdentifier == team }) {
            return Owner(bundleIdentifier: app.bundleIdentifier, name: app.name, url: app.url)
        }
        if let program, let bundle = appHolding(program, readingItsTeam: team != nil) {
            if let app = byIdentifier[bundle.identifier.lowercased()] {
                return Owner(
                    bundleIdentifier: app.bundleIdentifier,
                    name: app.name,
                    url: app.url,
                    isConfirmed: proves(program, app, team: team)
                )
            }
            let url = URL(filePath: bundle.path, directoryHint: .isDirectory)
            return Owner(
                bundleIdentifier: bundle.identifier,
                name: bundle.name,
                url: AppInspector.isInATrash(url) ? nil : url,
                isConfirmed: team != nil && bundle.team == team
            )
        }
        if let app = appMatching(label: label) {
            return Owner(
                bundleIdentifier: app.bundleIdentifier,
                name: app.name,
                url: app.url,
                isConfirmed: proves(program, app, team: team)
            )
        }
        if let maker = team ?? running.flatMap(team(of:)), let candidates = byTeam[maker], candidates.count == 1 {
            return Owner(
                bundleIdentifier: candidates[0].bundleIdentifier,
                name: candidates[0].name,
                url: candidates[0].url,
                isConfirmed: team != nil,
                isOnlyItsMaker: true
            )
        }
        // No installed app claims the job. An app the plist names that is gone is still returned, so the user
        // can see which app it was. That app is not installed, so it keeps nothing from being called orphaned.
        let gone = associated.first {
            byIdentifier[$0.lowercased()] == nil && AppInspector.applicationURL(forBundleIdentifier: $0) == nil
        }
        return gone.map { Owner(bundleIdentifier: $0, name: nil, url: nil, isConfirmed: false) }
    }

    /// The installed app whose own bundle declares the job `label`: a label launchd still keeps after a restart, when
    /// the job is no longer loaded and nothing else points to its app.
    func owner(declaring label: String, kind: BackgroundItem.Kind) -> Owner? {
        declared.app(declaring: label, kind: kind)
            .map { Owner(bundleIdentifier: $0.bundleIdentifier, name: $0.name, url: $0.url) }
    }

    /// Whether a job is orphaned: no installed app claims it, and its program is gone from disk or it names
    /// none of its own. Labels that start with `com.apple.` or `application.` are never orphaned.
    public func isOrphan(label: String, program: String?, runs: [String] = [], owner: Owner?) -> Bool {
        guard !label.hasPrefix("com.apple."), !label.hasPrefix("application.") else { return false }
        if let owner, owner.isInstalled { return false }
        guard let program, !program.isEmpty else { return true }
        // A NUL ends the path where the kernel reads it, so what launchd would run is not known.
        guard !program.utf8.contains(0) else { return false }
        return !exists(program) || runs.contains { !$0.utf8.contains(0) && !exists($0) }
    }

    /// What a job's `arguments` run as code besides its `program`, each named by a whole path: the app `open` opens,
    /// the script an interpreter runs, the program a shell's command starts. The job lives only while they are there.
    public static func runs(of arguments: [String], besides program: String?) -> [String] {
        UnusualCommand.runsAsCode(arguments).filter { $0 != program && $0.hasPrefix("/") }
    }

    /// The app Peel saw leave whose team signed `job`'s program, while no installed app has that team or the label.
    /// Of several, the one the job names, else the last to leave.
    func appThatLeft(running job: JobDefinition) -> AppThatLeft? {
        guard !remembered.isEmpty, !job.label.hasPrefix("com.apple."), !job.label.hasPrefix("application."),
              let program = job.program, program.hasPrefix("/"), !program.utf8.contains(0),
              appMatching(label: job.label) == nil
        else { return nil }
        if let bundle = PathComponents.outermostApp(of: program) {
            guard !AppInspector.isInATrash(URL(filePath: bundle, directoryHint: .isDirectory)),
                  identifierOfTheApp(holding: program).map({ byIdentifier[$0.lowercased()] == nil }) ?? true
            else { return nil }
        }
        guard isOnDisk(program), let team = team(of: program), byTeam[team] == nil else { return nil }
        let gone = remembered.filter {
            $0.teamIdentifier == team && byIdentifier[$0.bundleIdentifier.lowercased()] == nil
        }
        guard !gone.isEmpty else { return nil }
        if let named = AppMemory.app(for: job.label, in: gone) { return AppThatLeft(app: named, isOnlyItsMaker: false) }
        let associated = Set(job.associated.map { $0.lowercased() })
        if let named = gone.first(where: { associated.contains($0.bundleIdentifier.lowercased()) }) {
            return AppThatLeft(app: named, isOnlyItsMaker: false)
        }
        return gone.max { one, other in
            let (left, otherLeft) = (one.goneSince ?? one.lastSeen, other.goneSince ?? other.lastSeen)
            return left == otherLeft ? one.bundleIdentifier > other.bundleIdentifier : left < otherLeft
        }.map { AppThatLeft(app: $0, isOnlyItsMaker: true) }
    }

    /// True when a team signed `job`'s program and no installed app has that team: a gone app's, or a driver's.
    func noAppOfItsMakerIsInstalled(running job: JobDefinition) -> Bool {
        guard !job.label.hasPrefix("com.apple."), !job.label.hasPrefix("application."),
              let program = job.program, program.hasPrefix("/"), !program.utf8.contains(0),
              appMatching(label: job.label) == nil
        else { return false }
        if let bundle = PathComponents.outermostApp(of: program),
           AppInspector.isInATrash(URL(filePath: bundle, directoryHint: .isDirectory)) {
            return false
        }
        guard isOnDisk(program), let team = team(of: program) else { return false }
        return byTeam[team] == nil
    }

    func team(ofProgram program: String) -> String? {
        team(of: program)
    }

    func isListed(_ owner: Owner) -> Bool {
        owner.bundleIdentifier.map { byIdentifier[$0.lowercased()] != nil } ?? false
    }

    func installedApps(signedBy team: String) -> [InstalledApp] {
        byTeam[team] ?? []
    }

    /// The agent an organization manages the Mac with that a job is part of: its owner, when the job is surely that
    /// app's, or the team that signed its program with its label or its owner. The signature is read only for a name
    /// an agent's family holds.
    func managedAgent(label: String, program: String?, owner: Owner?) -> ManagedAgent? {
        if let owner, owner.isConfirmed, let app = owner.bundleIdentifier.flatMap({ byIdentifier[$0.lowercased()] }),
           let agent = ManagedAgent.of(
               team: app.teamIdentifier, identifier: app.bundleIdentifier,
               installed: app.teamIdentifier.map(installedApps(signedBy:))
           ) {
            return agent
        }
        let named = [label, owner?.bundleIdentifier].compactMap(\.self).filter(ManagedAgent.isInAFamily)
        guard !named.isEmpty, let team = program.flatMap(team(of:)) else { return nil }
        let installed = installedApps(signedBy: team)
        return named.lazy.compactMap { ManagedAgent.of(team: team, identifier: $0, installed: installed) }.first
    }

    /// Runs the same check on a job read from its property list. Orphaned Files uses this one.
    func isOrphan(_ job: JobDefinition) -> Bool {
        let runs = Self.runs(of: job.arguments, besides: job.program)
        // A program still on disk, with what it runs, keeps its job whoever owns it, so the owner, which reads
        // signatures, is not needed.
        if let program = job.program, !program.isEmpty, exists(program), runs.allSatisfy(exists) {
            return false
        }
        let owner = owner(label: job.label, associated: job.associated, program: job.program)
        return isOrphan(label: job.label, program: job.program, runs: runs, owner: owner)
    }

    struct JobOfAnAppThatLeft: Sendable {
        let plist: URL
        let folder: SearchLocation
        /// The program, or the app bundle it is in.
        let runs: URL
        let label: String
        let left: AppThatLeft
    }

    /// An app Peel saw leave whose team signed a job's program, and whether only that team ties the two: then the job
    /// is its maker's, not shown as the app's own.
    public struct AppThatLeft: Sendable {
        public let app: RememberedApp
        public let isOnlyItsMaker: Bool
    }

    private(set) var ofAppsThatLeft: [JobOfAnAppThatLeft] = []

    /// This ownership, also knowing the jobs defined in `folders` that are not orphans: a helper keeps its settings
    /// beside its job, named for the job's label, while the app behind it may have another identifier.
    func knowingJobs(in folders: [SearchLocation]) -> BackgroundItemOwnership {
        var knowing = self
        for folder in folders {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: nil))
            for plist in files ?? [] where plist.pathExtension == "plist" {
                guard let job = JobDefinition(contentsOf: plist), !isOrphan(job) else { continue }
                knowing.liveLabels.insert(job.label.lowercased())
                // A launcher or an interpreter is the program, and what it runs is what the job needs.
                for run in UnusualCommand.runs(job.arguments)
                where run != job.program && run.hasPrefix("/") && exists(run) {
                    knowing.livePrograms.append((PathPattern.comparablePath(of: URL(filePath: run)), offeredAs: nil))
                }
                guard let program = job.program, program.hasPrefix("/"), exists(program) else { continue }
                let path = PathPattern.comparablePath(of: URL(filePath: program))
                guard let left = appThatLeft(running: job) else {
                    knowing.livePrograms.append((path, offeredAs: nil))
                    continue
                }
                let runs = PathComponents.outermostApp(of: program).map {
                    URL(filePath: $0, directoryHint: .isDirectory)
                } ?? URL(filePath: program)
                knowing.livePrograms.append((path, offeredAs: PathPattern.comparablePath(of: runs)))
                knowing.ofAppsThatLeft.append(
                    JobOfAnAppThatLeft(plist: plist, folder: folder, runs: runs, label: job.label, left: left)
                )
            }
        }
        return knowing
    }

    func ownsItem(named identifier: String) -> Bool {
        let name = identifier.lowercased()
        return liveLabels.contains { name == $0 || name.hasPrefix($0 + ".") }
    }

    /// Whether `url` is or holds a program a job still runs, unless it is listed with a job of an app that left.
    func needs(_ url: URL) -> Bool {
        let path = PathPattern.comparablePath(of: url)
        return livePrograms.contains { program, offeredAs in
            offeredAs != path && PathComponents.isPath(program, atOrInside: path)
        }
    }

    /// The folders launchd searches when the first item of `ProgramArguments` is a relative path.
    /// `man launchd.plist` says such a path "is resolved using _PATH_STDPATH", which `paths.h` defines as these four.
    private static let standardPath = ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]

    /// This ownership, knowing what each of `programs` is, each place read once on a thread of its own within the
    /// budget: one that does not answer in time is not known, never gone, and the others on its disk are not asked.
    func knowing(
        programs: some Sequence<String>, reading: ProgramReading = ProgramReading()
    ) async -> BackgroundItemOwnership {
        var known = self
        let asked = Set(programs).filter { $0.hasPrefix("/") && !$0.utf8.contains(0) && places[$0] == nil }.sorted()
        guard !asked.isEmpty else { return known }
        let mounts = reading.mounts()
        let read = reading.read ?? { [self] program in self.read(program, mounts: mounts) }
        let budget = reading.budget
        var stalled: Set<[String]> = []
        await withTaskGroup(of: (program: String, place: ProgramPlace?).self) { group in
            var pending = asked.makeIterator()
            func askNext() {
                while let program = pending.next() {
                    guard !stalled.contains(mounts.place(holding: program)), !Task.isCancelled else {
                        known.places[program] = .notKnown
                        continue
                    }
                    group.addTask { (program, await SlowRead.answer(within: budget) { _ in read(program) }) }
                    return
                }
            }
            for _ in 0..<max(ProcessInfo.processInfo.activeProcessorCount, 2) {
                askNext()
            }
            while let result = await group.next() {
                if result.place == nil { stalled.insert(mounts.place(holding: result.program)) }
                known.places[result.program] = result.place ?? .notKnown
                askNext()
            }
        }
        return known
    }

    /// What a scan asks about a job: its program and what it runs besides.
    static func programs(of job: JobDefinition) -> [String] {
        [job.program].compactMap(\.self) + UnusualCommand.runs(job.arguments)
            + runs(of: job.arguments, besides: job.program)
    }

    /// What `program` is, read from its place. Nothing is read past a disk that is not connected.
    private func read(_ program: String, mounts: MountTable) -> ProgramPlace {
        let url = URL(filePath: program)
        guard !url.isOnADiskNotConnected(in: mounts) else { return .notKnown }
        var info = stat()
        let isOnDisk = stat(program, &info) == 0
        let failure = isOnDisk ? 0 : errno
        return ProgramPlace(
            answered: true,
            isGone: [ENOENT, ENOTDIR, ELOOP].contains(failure),
            isOnDisk: isOnDisk,
            isClosedByItsPermissions: FileAccess.isClosedByItsPermissions(url),
            team: teamOfProgram(program),
            app: appHolding(program, readingItsTeam: true)
        )
    }

    /// The team that signed `program`, as the helper read it as root, as it was read once, or read now.
    private func team(of program: String) -> String? {
        if let team = teamsReadAsRoot[program] { return team }
        if let place = places[program] { return place.team }
        return teamOfProgram(program)
    }

    /// The outermost app `program` sits in, as read once, or read now.
    private func appHolding(_ program: String, readingItsTeam: Bool) -> ProgramPlace.App? {
        if let place = places[program] { return place.app }
        guard let bundle = Self.bundle(holding: program) else { return nil }
        guard byIdentifier[bundle.identifier.lowercased()] == nil else {
            return ProgramPlace.App(path: bundle.path, identifier: bundle.identifier, name: nil, team: nil)
        }
        let url = URL(filePath: bundle.path, directoryHint: .isDirectory)
        return ProgramPlace.App(
            path: bundle.path,
            identifier: bundle.identifier,
            name: AppInspector.displayName(of: url, identifier: bundle.identifier),
            team: readingItsTeam ? teamOfProgram(bundle.path) : nil
        )
    }

    private func identifierOfTheApp(holding program: String) -> String? {
        if let place = places[program] { return place.app?.identifier }
        return Self.bundle(holding: program)?.identifier
    }

    func isOnDisk(_ program: String) -> Bool {
        if let place = places[program] { return place.isOnDisk }
        var info = stat()
        return stat(program, &info) == 0
    }

    func isClosedByItsPermissions(_ program: String) -> Bool {
        places[program]?.isClosedByItsPermissions ?? FileAccess.isClosedByItsPermissions(URL(filePath: program))
    }

    /// Whether `program` is still there for launchd to run, as read once, or read now.
    private func exists(_ program: String) -> Bool {
        if let place = places[program] { return !place.isGone }
        return Self.existsNow(program)
    }

    private static func existsNow(_ program: String) -> Bool {
        guard !program.contains("/") else {
            // Gone only when nothing is there, on a disk that is connected: launchd runs a daemon as root, which
            // reaches a folder this account can't search, and a program on a disk that is away comes back with it.
            var info = stat()
            return stat(program, &info) == 0 || ![ENOENT, ENOTDIR, ELOOP].contains(errno)
                || URL(filePath: program).isOnADiskNotConnected
        }
        return standardPath.contains { FileManager.default.isExecutableFile(atPath: $0 + "/" + program) }
    }

    /// Returns the owner with this bundle identifier. An app can live outside the folders Peel scans, so macOS
    /// is asked where it is before the owner is called not installed.
    private func owner(forIdentifier identifier: String) -> Owner {
        if let app = byIdentifier[identifier.lowercased()] {
            return Owner(bundleIdentifier: app.bundleIdentifier, name: app.name, url: app.url)
        }
        let elsewhere = AppInspector.applicationURL(forBundleIdentifier: identifier)
        return Owner(
            bundleIdentifier: identifier,
            name: elsewhere?.deletingPathExtension().lastPathComponent,
            url: elsewhere
        )
    }

    /// Whether `program` is `app`'s own: signed by its team, or inside its bundle.
    private func proves(_ program: String?, _ app: InstalledApp, team: String?) -> Bool {
        if let team, team == app.teamIdentifier { return true }
        guard let program else { return false }
        return PathComponents.isPath(
            PathPattern.comparablePath(of: URL(filePath: program)),
            inside: PathPattern.comparablePath(of: app.url)
        )
    }

    /// Returns the installed app whose bundle identifier is the label, or else the longest one the label
    /// starts with. Labels usually begin with the app's bundle identifier, as in `com.example.app.updater`.
    private func appMatching(label: String) -> InstalledApp? {
        let lowercased = label.lowercased()
        if let exact = byIdentifier[lowercased] { return exact }
        return byIdentifier
            .filter { lowercased.hasPrefix($0.key + ".") }
            .max { $0.key.count < $1.key.count }?.value
    }

    /// The outermost app bundle `program` sits in, with the identifier its Info.plist declares.
    static func bundle(holding program: String?) -> (path: String, identifier: String)? {
        guard let program, let path = PathComponents.outermostApp(of: program) else { return nil }
        let contents = URL(filePath: path, directoryHint: .isDirectory)
            .appending(path: "Contents", directoryHint: .isDirectory)
        guard let identifier = AppInspector.infoDictionary(in: contents)?["CFBundleIdentifier"] as? String else {
            return nil
        }
        return (path, identifier)
    }
}

/// The jobs the installed apps' bundles declare, read once when first asked about: a scan asks about many labels.
private final class DeclaredJobs: Sendable {
    private let apps: [InstalledApp]
    private let byJob = Mutex<[String: InstalledApp]?>(nil)

    init(_ apps: [InstalledApp]) {
        self.apps = apps
    }

    func app(declaring label: String, kind: BackgroundItem.Kind) -> InstalledApp? {
        byJob.withLock { byJob in
            if byJob == nil {
                var read: [String: InstalledApp] = [:]
                for app in apps {
                    for job in StartsAtLogin.declarations(in: app.url) where read["\(job.kind)/\(job.label)"] == nil {
                        read["\(job.kind)/\(job.label)"] = app
                    }
                }
                byJob = read
            }
            return byJob?["\(kind)/\(label)"]
        }
    }
}
