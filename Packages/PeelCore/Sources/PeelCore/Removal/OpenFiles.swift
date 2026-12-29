import AppKit
import Darwin
import Foundation
internal import PeelPrivileged

/// The files other processes hold open, read from every process this account may look at (`proc_pidinfo(2)`): an
/// app's agent, a tool's daemon, a server. Of another account's processes, root's included, only the program each
/// runs is seen, never the files it holds open.
struct OpenFiles {
    private enum Hold { case reads, writes, runs }

    /// Whose a process is: this account's, another user's of this Mac, or the system's, root's and the services'.
    enum Owner { case thisAccount, anotherUser, system }

    private typealias File = (
        names: [String], process: String, pid: pid_t, hold: Hold, owner: Owner, daemon: BuildDaemon?
    )

    /// Sorted by their names, so the files under a folder lie together.
    private let files: [File]
    /// The program each process that holds something runs, by its identifier.
    private let programs: [pid_t: String]
    /// The program the excluded process runs. Its open files are no hold, but where it runs from is.
    private let excludedProgram: [String]?
    /// Nil when which disk images are attached isn't known: `hdiutil` didn't answer.
    private let attachedImages: [[String]]?
    /// The processes launchd runs as jobs, which Background Items can stop.
    private let jobs: Set<pid_t>

    /// Each regular file or named pipe held open for reading or writing, each UNIX socket a process listens at, and the
    /// program each process runs, which it holds as long as it runs. A watch (`O_EVTONLY`, as Finder keeps on what it
    /// shows) and a folder are no hold on what is inside.
    init(excluding excluded: pid_t? = getpid(), attachedImages: [String]? = [], jobs: Set<pid_t> = []) {
        self.jobs = jobs
        excludedProgram = excluded.flatMap(RunningProgram.path(of:)).map(PathComponents.of)
        self.attachedImages = attachedImages?.map {
            PathComponents.of(PathPattern.canonicalWithoutOpening(URL(filePath: $0)).path(percentEncoded: false))
        }
        var listed = [pid_t](repeating: 0, count: 8_192)
        let count = Int(proc_listallpids(&listed, Int32(listed.count * MemoryLayout<pid_t>.size)))
        let pids = listed.prefix(max(count, 0)).filter { $0 > 0 && $0 != excluded && !Self.isACopyOfThisProcess($0) }
        let named = Self.filesNamed(toProgramsAmong: pids)
        let questions = pids.flatMap(Self.questions) + named.keys
        let answers = ProcessQuestion.answers(to: questions) { Self.held(asking: $0, named[$0] ?? []) }
        var held: [pid_t: Held] = [:]
        for (question, answer) in zip(questions, answers) {
            guard let answer else { continue }
            held[question.pid, default: Held()].add(answer)
        }
        var files: [File] = []
        var programs: [pid_t: String] = [:]
        for pid in pids {
            guard let held = held[pid], !held.paths.isEmpty else { continue }
            programs[pid] = held.program
            let process = Self.name(of: pid, program: held.program), owner = Self.owner(of: pid)
            files += held.paths.map { (PathComponents.of($0.path), process, pid, $0.hold, owner, held.daemon) }
        }
        self.files = Self.sorted(files)
        self.programs = programs
    }

    private struct Held: Sendable {
        var program: String?
        var daemon: BuildDaemon?
        var paths: [(path: String, hold: Hold)] = []

        mutating func add(_ other: Held) {
            program = program ?? other.program
            daemon = daemon ?? other.daemon
            paths += other.paths
        }
    }

    private static func questions(about pid: pid_t) -> [ProcessQuestion] {
        [ProcessQuestion(pid: pid, subject: .program)] + descriptors(of: pid).compactMap { descriptor in
            switch Int32(descriptor.proc_fdtype) {
            case PROX_FDTYPE_VNODE: ProcessQuestion(pid: pid, subject: .file(descriptor.proc_fd))
            case PROX_FDTYPE_SOCKET: ProcessQuestion(pid: pid, subject: .socket(descriptor.proc_fd))
            default: nil
            }
        }
    }

    private static func held(asking question: ProcessQuestion, _ named: [Named]) -> Held {
        switch question.subject {
        case .program: whatRuns(in: question.pid)
        case .named: Held(paths: paths(of: named, in: question.pid).map { ($0, .runs) })
        case .file(let descriptor): Held(paths: [file(descriptor, of: question.pid)].compactMap(\.self))
        case .socket(let descriptor):
            Held(paths: [listeningSocket(descriptor, of: question.pid)].compactMap(\.self).map { ($0, .writes) })
        case .region: Held()
        }
    }

    private static func whatRuns(in pid: pid_t) -> Held {
        var held = Held(program: RunningProgram.path(of: pid))
        held.paths = [held.program.flatMap(program(at:))].compactMap(\.self).map { ($0, .runs) }
        if held.program.map({ URL(filePath: $0).lastPathComponent }) == "java", owner(of: pid) == .thisAccount {
            held.daemon = start(of: pid).flatMap { BuildDaemon.running(with: $0.arguments) }
        }
        return held
    }

    /// `paths` held open for reading by one process of this account, for what no Mac holds open on demand.
    init(holdingOpen paths: [String], by pid: pid_t = 1) {
        jobs = []
        excludedProgram = nil
        attachedImages = []
        programs = [pid: "/org.example/Probe"]
        files = Self.sorted(paths.map { (PathComponents.of($0), "Probe", pid, .reads, .thisAccount, nil) })
    }

    private static func sorted(_ files: [File]) -> [File] {
        files.sorted { $0.names.lexicographicallyPrecedes($1.names) }
    }

    /// How long a reading is trusted: a removal of many items takes seconds, and a program can start meanwhile.
    static let lifetime: Duration = .seconds(1)

    /// A reading of the open files that is made again once it is older than `lifetime`.
    struct Fresh {
        private let attachedImages: [String]?
        private let jobs: Set<pid_t>
        private var reading: OpenFiles
        private var read = ContinuousClock.now

        init(attachedImages: [String]? = [], jobs: Set<pid_t> = []) {
            self.attachedImages = attachedImages
            self.jobs = jobs
            reading = OpenFiles(attachedImages: attachedImages, jobs: jobs)
        }

        mutating func refusal(of url: URL, lettingItsProgramsRun: Bool) -> TrashFailure.Reason? {
            if ContinuousClock.now - read > OpenFiles.lifetime {
                reading = OpenFiles(attachedImages: attachedImages, jobs: jobs)
                read = .now
            }
            return reading.refusal(of: url, lettingItsProgramsRun: lettingItsProgramsRun)
        }
    }

    /// The programs that hold `url`. An app is code, which loses nothing when it moves, so a program that only reads
    /// inside it, as Safari reads an app's Safari extension, holds nothing: what runs from it or writes in it does.
    func holders(of url: URL, lettingItsProgramsRun: Bool = false) -> [String] {
        Set(holding(url, lettingItsProgramsRun: lettingItsProgramsRun).map(\.process)).sorted()
    }

    /// Whether a program runs from inside `folder`, or runs a script there.
    func runsSomething(inside folder: URL) -> Bool {
        let names = PathComponents.of(PathPattern.canonical(folder).path(percentEncoded: false))
        return holding(names, isAnApp: false, lettingItsProgramsRun: false).contains { $0.hold == .runs }
    }

    func namesOfWhatRuns(inside places: [URL], besides quitting: Set<pid_t>) -> [String] {
        let app = { (pid: pid_t) in programs[pid].flatMap(PathComponents.outermostApp) }
        let quit = Set(quitting.compactMap(app))
        let left = places.flatMap { holding($0, lettingItsProgramsRun: false) }.filter { file in
            file.hold == .runs && file.owner == .thisAccount && !quitting.contains(file.pid)
                && app(file.pid).map(quit.contains) != true
        }.map(holder)
        return Set(left.filter { one in !left.contains(where: one.goesWith) }.map(\.process)).sorted()
    }

    /// Whether a process of this account runs a program called `name`, wherever it is.
    func runsAProgram(named name: String) -> Bool {
        programs.values.contains { URL(filePath: $0).lastPathComponent == name }
    }

    /// The app bundles programs run from, the outermost of each, wherever they are.
    func runningApps() -> Set<URL> {
        Set(programs.values.compactMap { program in
            PathComponents.outermostApp(of: program).map { URL(filePath: $0, directoryHint: .isDirectory) }
        })
    }

    func isAttachedDiskImage(_ url: URL) -> Bool {
        guard let attachedImages, !attachedImages.isEmpty else { return false }
        return attachedImages.contains(PathComponents.of(PathPattern.canonical(url).path(percentEncoded: false)))
    }

    /// Whether `url` is a disk image while which ones are attached isn't known, so it may be open.
    func mayBeAnAttachedDiskImage(_ url: URL) -> Bool {
        attachedImages == nil && AttachedDiskImages.mayBeAttached(url)
    }

    func heldBack(_ url: URL) -> HoldBack? {
        if isAttachedDiskImage(url) { return .attachedDiskImage }
        if mayBeAnAttachedDiskImage(url) { return .attachedImagesNotKnown }
        return holders(of: url).isEmpty ? nil : .openInAProgram
    }

    func processes(holding url: URL, lettingItsProgramsRun: Bool = false) -> Set<pid_t> {
        Set(holding(url, lettingItsProgramsRun: lettingItsProgramsRun).map(\.pid))
    }

    /// Why `url` can't move while it is held, or nil when nothing holds it.
    func refusal(of url: URL, lettingItsProgramsRun: Bool) -> TrashFailure.Reason? {
        let names = PathComponents.of(PathPattern.canonical(url).path(percentEncoded: false))
        if !lettingItsProgramsRun, let excludedProgram, excludedProgram.starts(with: names) { return .peelRunsFromIt }
        if attachedImages?.contains(where: { $0.starts(with: names) }) == true { return .attachedDiskImage }
        if mayBeAnAttachedDiskImage(url) { return .attachedImagesNotKnown }
        let isAnApp = AppBundleLayout.isAnApp(url)
        let holding = holding(names, isAnApp: isAnApp, lettingItsProgramsRun: lettingItsProgramsRun)
        let own = Self.own(holding)
        if Self.isAnInputMethod(url), !own.isSubset(of: jobs), holding.allSatisfy({ own.contains($0.pid) }) {
            return .inUseAsAnInputSource
        }
        return Self.refusal(heldBy: holding.map(holder))
    }

    func refusal(of url: URL, heldBy processes: Set<pid_t>) -> TrashFailure.Reason? {
        Self.refusal(
            heldBy: holding(url, lettingItsProgramsRun: false).filter { processes.contains($0.pid) }.map(holder)
        )
    }

    func ownPrograms(of url: URL) -> Set<pid_t> {
        Self.own(holding(url, lettingItsProgramsRun: false))
    }

    private static func own(_ holding: [File]) -> Set<pid_t> {
        Set(holding.filter { $0.hold == .runs && $0.owner == .thisAccount }.map(\.pid))
    }

    private func holder(of file: File) -> Holder {
        let app = file.owner == .thisAccount ? NSRunningApplication(processIdentifier: file.pid) : nil
        let program = programs[file.pid]
        let hasNoDockIcon = app.map { $0.activationPolicy != .regular } ?? false
        let name = app.flatMap {
            Self.name(ofAppAt: $0.bundleURL, calledByItself: $0.localizedName, hasNoDockIcon: hasNoDockIcon)
        }
        return Holder(
            process: name ?? file.process, owner: file.owner,
            isMacOSsOwn: program.map(Self.isMacOSsOwn) ?? false, daemon: file.daemon,
            isAJob: jobs.contains(file.pid), hasNoDockIcon: hasNoDockIcon,
            app: app?.bundleURL.map(PathPattern.comparablePath),
            outermostApp: program.flatMap(PathComponents.outermostApp)
        )
    }

    /// What a refusal calls an app that holds an item: as Finder and the Dock name it, where the person quits it, or,
    /// with no icon in the Dock, the name it gives itself, which Activity Monitor lists.
    static func name(ofAppAt bundle: URL?, calledByItself ownName: String?, hasNoDockIcon: Bool) -> String? {
        hasNoDockIcon ? ownName : AppInspector.name(ofRunningAppAt: bundle, calledByItself: ownName)
    }

    /// Whether `url` is an input method installed for the Mac or for this account: an item right in the Input Methods
    /// folder of a Library.
    static func isAnInputMethod(_ url: URL) -> Bool {
        let folder = url.deletingLastPathComponent()
        return folder.lastPathComponent == LibraryFolder.inputMethods.rawValue
            && folder.deletingLastPathComponent().lastPathComponent == "Library"
    }

    struct Holder {
        let process: String
        let owner: Owner
        let isMacOSsOwn: Bool
        var daemon: BuildDaemon? = nil
        var isAJob = false
        var hasNoDockIcon = false
        /// The bundle of the app it is, nil for a plain program.
        var app: String? = nil
        /// The outermost app its program runs from.
        var outermostApp: String? = nil

        /// Whether it ends once `other` quits: a helper app inside that app, or a plain program of the same one, as a
        /// crash handler is.
        func goesWith(_ other: Holder) -> Bool {
            guard !isAJob, daemon == nil, owner == other.owner, let quits = other.app else { return false }
            guard let app else { return outermostApp != nil && outermostApp == other.outermostApp }
            return PathComponents.isPath(app, inside: quits)
        }
    }

    /// Why an item held by `holders` can't move, each kind of holder with the step that lets it go.
    static func refusal(heldBy holders: [Holder]) -> TrashFailure.Reason? {
        guard !holders.isEmpty else { return nil }
        // macOS's own programs are named only when nothing else holds the item, since nobody quits them.
        let others = holders.filter { !$0.isMacOSsOwn }
        let named = others.filter { holder in !others.contains(where: holder.goesWith) }
        guard !named.isEmpty else { return .inUseByMacOS(by: Set(holders.map(\.process)).sorted()) }
        let processes = { (owner: Owner) in Set(named.filter { $0.owner == owner }.map(\.process)).sorted() }
        if case let users = processes(.anotherUser), !users.isEmpty { return .openForAnotherUser(by: users) }
        if case let system = processes(.system), !system.isEmpty { return .heldByAnotherAccount(by: system) }
        let daemons = named.compactMap(\.daemon)
        if daemons.count == named.count { return .heldByABuildTool(by: Set(daemons.map(\.rawValue)).sorted()) }
        let programs = Set(named.map(\.process)).sorted()
        if named.contains(where: \.isAJob) { return .heldOpenByAJob(by: programs) }
        return named.allSatisfy(\.hasNoDockIcon) ? .heldOpenWithoutADockIcon(by: programs) : .heldOpen(by: programs)
    }

    private struct Named: Sendable {
        let path: String
        let isTheCommand: Bool

        var isRelative: Bool { !path.hasPrefix("/") }
    }

    /// The scripts named to each program that runs them (Node.js, Deno, Bun, Python, Ruby or Perl), and the command it
    /// was started by: it loads from beside each as long as it runs, as a program runs from its own file.
    private static func filesNamed(toProgramsAmong pids: [pid_t]) -> [ProcessQuestion: [Named]] {
        var named: [ProcessQuestion: [Named]] = [:]
        for pid in pids {
            guard runsScripts(pid), let start = start(of: pid) else { continue }
            let arguments = start.arguments.dropFirst().map { Named(path: $0, isTheCommand: false) }
            for name in arguments + [Named(path: start.command, isTheCommand: true)] {
                let disk = name.isRelative ? nil : OwnDisks.held.mountPoint(of: name.path)
                named[ProcessQuestion(pid: pid, subject: .named(on: disk)), default: []].append(name)
            }
        }
        return named
    }

    private static func runsScripts(_ pid: pid_t) -> Bool {
        // The Python that Xcode, Homebrew and python.org install runs as `Python`.
        guard let program = kernelName(of: pid)?.lowercased(),
              ["node", "deno", "bun", "ruby", "perl"].contains(program) || program.hasPrefix("python")
        else { return false }
        return owner(of: pid) == .thisAccount
    }

    /// For a program that runs a script, its title, which the script can change, and the script as it was named.
    static func script(runBy pid: pid_t) -> [String] {
        guard runsScripts(pid), let arguments = start(of: pid)?.arguments else { return [] }
        return [arguments.first, arguments.dropFirst().first { !$0.hasPrefix("-") }].compactMap(\.self)
    }

    /// A relative name counts when it names a file in the folder the process works in.
    private static func paths(of named: [Named], in pid: pid_t) -> [String] {
        let folder = named.contains(where: \.isRelative) ? currentFolder(of: pid) : nil
        return named.compactMap { name in
            var info = stat()
            guard let path = name.isRelative ? folder.map({ "\($0)/\(name.path)" }) : name.path else { return nil }
            let file = URL(filePath: path)
            if name.isTheCommand {
                let folder = PathPattern.canonicalWithoutOpening(file.deletingLastPathComponent())
                return folder.appending(path: file.lastPathComponent).path(percentEncoded: false)
            }
            guard !name.isRelative || lstat(path, &info) == 0 else { return nil }
            return PathPattern.canonicalWithoutOpening(file).path(percentEncoded: false)
        }
    }

    /// `KERN_PROCARGS2` gives the count of the arguments, the path of the program as it was named and the zero bytes
    /// after it, then each argument and each variable of the environment, ended by a zero byte.
    static func start(of pid: pid_t) -> (command: String, arguments: [String])? {
        var maximum: Int32 = 0
        var size = MemoryLayout<Int32>.size
        var name = [CTL_KERN, KERN_ARGMAX]
        guard sysctl(&name, u_int(name.count), &maximum, &size, nil, 0) == 0, maximum > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: Int(maximum))
        size = buffer.count
        name = [CTL_KERN, KERN_PROCARGS2, pid]
        guard sysctl(&name, u_int(name.count), &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size
        else { return nil }
        let count = Int(max(buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }, 0))
        let named = buffer[MemoryLayout<Int32>.size..<size].prefix { $0 != 0 }
        let strings = buffer[named.endIndex..<size].drop { $0 == 0 }
            .split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        // A Python built as a framework runs again as its own `Python.app`, and keeps here the command it was given.
        let launcher = "__PYVENV_LAUNCHER__="
        let command = strings.dropFirst(count).first { $0.hasPrefix(launcher) }?.dropFirst(launcher.count)
        return (command.map(String.init) ?? String(decoding: named, as: UTF8.self), Array(strings.prefix(count)))
    }

    private static func owner(of pid: pid_t) -> Owner {
        kill(pid, 0) != 0 && errno == EPERM ? owner(ofAccount: uid(of: pid)) : .thisAccount
    }

    /// A user account starts at 501 on macOS, and the accounts below it are the system's services; `nobody` is -2.
    static func owner(ofAccount uid: uid_t?) -> Owner {
        guard let uid, uid >= 501, uid != uid_t(bitPattern: -2) else { return .system }
        return .anotherUser
    }

    /// The account a process runs as, which `sysctl` tells of any process, root's included.
    static func uid(of pid: pid_t) -> uid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ucred.cr_uid
    }

    private func holding(_ url: URL, lettingItsProgramsRun: Bool) -> [File] {
        let names = PathComponents.of(PathPattern.canonical(url).path(percentEncoded: false))
        return holding(names, isAnApp: AppBundleLayout.isAnApp(url), lettingItsProgramsRun: lettingItsProgramsRun)
    }

    /// The files at or under `names` that hold it: in `files`, sorted, they start at the first that doesn't come before
    /// `names`, and end at the first that isn't under it.
    private func holding(_ names: [String], isAnApp: Bool, lettingItsProgramsRun: Bool) -> [File] {
        var low = 0
        var high = files.count
        while low < high {
            let middle = (low + high) / 2
            if files[middle].names.lexicographicallyPrecedes(names) { low = middle + 1 } else { high = middle }
        }
        return files[low...].prefix { $0.names.starts(with: names) }.filter { file in
            switch file.hold {
            case .reads: return !isAnApp
            case .writes: return true
            case .runs: return !lettingItsProgramsRun
            }
        }
    }

    private static func descriptors(of pid: pid_t) -> [proc_fdinfo] {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.size)
        let filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &descriptors, size)
        return Array(descriptors.prefix(max(0, Int(filled)) / MemoryLayout<proc_fdinfo>.size))
    }

    private static func file(_ descriptor: Int32, of pid: pid_t) -> (path: String, hold: Hold)? {
        var info = vnode_fdinfowithpath()
        let expected = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
        guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDVNODEPATHINFO, &info, expected) == expected,
              info.pfi.fi_openflags & UInt32(O_EVTONLY) == 0,
              [S_IFREG, S_IFIFO].contains(mode_t(info.pvip.vip_vi.vi_stat.vst_mode) & S_IFMT)
        else { return nil }
        let path = withUnsafeBytes(of: info.pvip.vip_path) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return (path, info.pfi.fi_openflags & UInt32(FWRITE) != 0 ? .writes : .reads)
    }

    /// The file a UNIX socket of `pid` is bound to, where clients find the program by name: its address as the program
    /// gave it, a name relative to the process's folder read against that folder, made canonical without opening it. A
    /// socket only connected to another names none of its own.
    private static func listeningSocket(_ descriptor: Int32, of pid: pid_t) -> String? {
        var info = socket_fdinfo()
        let expected = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDSOCKETINFO, &info, expected) == expected,
              info.psi.soi_kind == SOCKINFO_UN
        else { return nil }
        // The address is as long as its first byte says, up to `SOCK_MAXADDRLEN`, the path after its first two bytes.
        let name = withUnsafeBytes(of: info.psi.soi_proto.pri_un.unsi_addr) { bytes in
            String(decoding: bytes.prefix(Int(bytes[0])).dropFirst(2).prefix { $0 != 0 }, as: UTF8.self)
        }
        guard !name.isEmpty,
              let path = name.hasPrefix("/") ? name : currentFolder(of: pid).map({ "\($0)/\(name)" })
        else { return nil }
        return PathPattern.canonicalWithoutOpening(URL(filePath: path)).path(percentEncoded: false)
    }

    /// The folder `pid` works in, which a relative name it gives is read against.
    private static func currentFolder(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let expected = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, expected) == expected else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    /// A process this one starts is a copy of it until the program it starts takes its place, and meanwhile holds
    /// only this process's files.
    private static func isACopyOfThisProcess(_ pid: pid_t) -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_ppid == UInt32(getpid()) else {
            return false
        }
        return RunningProgram.path(of: pid) == RunningProgram.path(of: getpid())
    }

    /// Whether the program at `path` is one of macOS's own, which nobody quits: on the sealed system volume or in its
    /// cryptexes, in `/usr/libexec`, `/usr/sbin`, `/sbin` or `/Library/Apple`. An app in the system's Applications
    /// folders and a command in `/bin` or `/usr/bin` are the person's to quit.
    static func isMacOSsOwn(_ path: String) -> Bool {
        let isInside = { (folder: String) in PathComponents.isPath(path, inside: folder) }
        let cryptexes = "/System/Volumes/Preboot/Cryptexes"
        let apps = [
            "/System/Applications", "/System/Library/CoreServices/Applications",
            "/System/Cryptexes/App/System/Applications", "\(cryptexes)/App/System/Applications",
        ]
        guard !apps.contains(where: isInside) else { return false }
        if isInside("/System/Volumes") { return isInside(cryptexes) }
        return ["/System", "/usr/libexec", "/usr/sbin", "/sbin", "/Library/Apple"].contains(where: isInside)
    }

    /// The program at `path`, which a process runs, unless it is an app extension: macOS starts those on their app's
    /// behalf, so the person could not quit one to let its app go.
    private static func program(at path: String) -> String? {
        PathComponents.of(path).contains { $0.hasSuffix(".appex") } ? nil : path
    }

    /// The name of the program the process runs. The process's own name is the fallback: the kernel keeps only its
    /// first 32 bytes (`2 * MAXCOMLEN`).
    static func name(of pid: pid_t) -> String {
        name(of: pid, program: RunningProgram.path(of: pid))
    }

    private static func name(of pid: pid_t, program path: String?) -> String {
        path.map { URL(filePath: $0).lastPathComponent } ?? kernelName(of: pid) ?? "process \(pid)"
    }

    private static func kernelName(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 2 * Int(MAXCOMLEN) + 1)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
