import Darwin
public import Foundation
internal import PeelPrivileged

/// Intel-only software, which needs Rosetta on Apple silicon. macOS 27 is the last release to offer Rosetta for most
/// Intel software.
public struct IntelFinding: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case app
        case insideApp
        case plugin
        case driver
        case backgroundItem
        case commandLineTool
        case javaRuntime
    }

    public let url: URL
    public let kind: Kind
    public let name: String
    /// What it belongs to: the app it sits inside, or the launchd property list that starts it.
    public let owner: String?
    /// Nil when the size is not known because measuring it timed out or was refused. Unknown is not zero.
    public var size: Int64?
    /// For a plug-in, its kind, which says where its Intel code can load (`Plugin.Category.intelHost`).
    public var pluginCategory: Plugin.Category?
    /// The labels of the launchd jobs that run a program at it or inside it.
    public var backgroundItems: [String] = []
    /// For a background item, its row on the Background Items page (`BackgroundItem.id`).
    public var job: BackgroundItem.ID?
    /// For an app, that it has a version for Apple silicon and asks macOS to open it as Intel (`prefersIntel`).
    public var prefersIntel = false
    /// For a plug-in or a part inside an app, the kind nothing on macOS loads anymore (`Plugins.noLongerLoaded`).
    public var noLongerLoaded: Plugin.NoLongerLoaded?
    public var commandFolder: CommandFolder?
    /// The Homebrew formula whose folder in the Cellar holds it, read from where it is (`IntelInspector.formula`).
    public var formula: Formula?
    /// The Homebrew cask whose folder in the Caskroom holds it, read from where it is (`IntelInspector.cask`).
    public var cask: Cask?
    /// For a command, the folder it was found in, which tells several commands of one name apart.
    public var foundIn: URL?

    public var id: URL { url }

    public struct Formula: Sendable, Hashable {
        public let name: String
        /// Where the Homebrew that installed it lives.
        public let prefix: URL
        public var uninstallCommand: String?
    }

    public struct Cask: Sendable, Hashable {
        public let token: String
        /// Where the Homebrew that installed it lives.
        public let prefix: URL
        public var uninstallCommand: String?
    }

    public enum CommandFolder: Sendable, Hashable {
        case usrLocal
        /// A Homebrew in `/usr/local`, which installed it with one of its formulae (`formula`) or casks (`cask`).
        case homebrew
        /// Homebrew's `/opt/homebrew` on Apple silicon, where it links its formulae's commands and a cask's `binary`.
        case optHomebrew
        /// MacPorts' `/opt/local`, whose ports `sudo port migrate` reinstalls after a move to another kind of Mac
        /// (MacPorts' Migration guide).
        case macPorts
        /// The home's `bin` and `.local/bin`.
        case home
    }
}

public struct IntelScan: Sendable {
    public let findings: [IntelFinding]
    /// What the scan couldn't read, each named once: folders it couldn't look into and programs it couldn't open.
    /// Something there may need Rosetta.
    public var unreadable: [URL] = []
    public var needsFullDiskAccess = false
    /// The jobs whose files Peel can't read and that macOS hasn't loaded, so nothing says what each runs.
    public var closedJobs: [BackgroundItem] = []
    /// The kinds of launchd jobs `launchctl` didn't describe in a form Peel can read, whose programs it never saw.
    public var unansweredJobs: Set<BackgroundItem.Kind> = []

    public func findings(of kind: IntelFinding.Kind) -> [IntelFinding] {
        findings.filter { $0.kind == kind }
    }
}

public enum IntelInspector {
    /// The folders of drivers, which serve a device, searched in both the user's Library and the system's, because a
    /// driver can be installed for one user or for everyone.
    static let driverFolders = ["Image Capture/Devices", "Image Capture/TWAIN Data Sources", printers]

    /// The other folders the macOS 27 release notes point to for Intel plug-ins that may not appear in System
    /// Settings, `~/Library/Audio/Plug-Ins/*` and `~/Library/ColorPickers/`, in both Libraries. What the Plug-ins page
    /// doesn't list there, such as an ARA plug-in, is a plug-in all the same.
    static let plugInFolders = ["Audio/Plug-Ins", "ColorPickers"]

    /// A printer driver keeps programs of its own beside its bundles: the filters and the tools its PPD names, as
    /// CUPS's PPD specification shows with `/Library/Printers/vendor/Tools/lowinktool`.
    static let printers = "Printers"

    /// Where Java runtimes are installed: Oracle's "Installing the JDK on macOS" names
    /// `/Library/Java/JavaVirtualMachines/jdk-<feature>.jdk`, and `java_home` lists the home's folder as well.
    static let javaRuntimes = "Java/JavaVirtualMachines"

    static func libraryDirectories(_ environment: SearchEnvironment, folders: [String]) -> [String] {
        [environment.homeDirectory.appending(path: "Library", directoryHint: .isDirectory),
         environment.rootDirectory.appending(path: "Library", directoryHint: .isDirectory)]
            .flatMap { library in folders.map { library.appending(path: $0).path(percentEncoded: false) } }
    }

    static func toolDirectories(
        _ environment: SearchEnvironment
    ) -> [(folders: [String], place: IntelFinding.CommandFolder)] {
        func under(_ base: URL, _ paths: [String]) -> [String] {
            paths.map { base.appending(path: $0).path(percentEncoded: false) }
        }
        return [
            (under(environment.rootDirectory, CommandFolders.usrLocal + ["usr/local/libexec"]), .usrLocal),
            (under(environment.rootDirectory, CommandFolders.homebrew), .optHomebrew),
            (under(environment.rootDirectory, CommandFolders.macPorts + ["opt/local/libexec"]), .macPorts),
            (under(environment.homeDirectory, CommandFolders.home), .home),
        ]
    }

    /// The tool folders but Homebrew's `/opt/homebrew`, whose commands are its formulae's and casks', and `libexec`,
    /// whose helpers nobody runs by name.
    static func commandDirectories(_ environment: SearchEnvironment) -> [String] {
        toolDirectories(environment).filter { $0.place != .optHomebrew }.flatMap(\.folders)
            .filter { !$0.hasSuffix("/libexec") }
    }

    /// Folders inside an app that hold code of its own, as processes or as plug-ins the app loads, so an Intel-only one
    /// there needs Rosetta even when the app doesn't.
    ///
    /// `Contents/Frameworks` is not one of them: a library there is loaded into the app's own process, so an
    /// Intel-only one matters only when the app itself runs as Intel code. The bundles beside the libraries are
    /// processes, and `frameworkProcesses` finds those.
    /// `Contents/MacOS` holds helper tools beside the main executable, whose own architectures decide whether the
    /// app is listed as a whole. A Quick Look generator, a Spotlight importer and a system extension run in a
    /// process of their own as well.
    static let embeddedDirectories = [
        "Contents/MacOS", "Contents/Library/LoginItems", "Contents/PlugIns", "Contents/Extensions",
        "Contents/XPCServices", "Contents/Helpers", "Contents/Library/LaunchServices",
        "Contents/Library/SystemExtensions", "Contents/Library/QuickLook", "Contents/Library/Spotlight",
    ]

    /// The extensions of bundles that run as a process of their own.
    static let processExtensions: Set<String> = ["app", "xpc"]

    /// Folders of an app made for resources, where some apps still keep a process of their own, an updater above all.
    static let resourceDirectories = ["Contents/Resources", "Contents/SharedSupport"]

    @concurrent
    public static func scan(
        installedApps: [InstalledApp],
        knownSizes: [URL: Int64] = [:],
        backgroundItems: BackgroundItems.Scan = BackgroundItems.Scan(),
        exclusions: Exclusions = .none,
        environment: SearchEnvironment = .current
    ) async -> IntelScan {
        let apps = Dictionary(installedApps.map { ($0.url, $0) }) { first, _ in first }
        return await scan(
            installedApps: installedApps,
            knownSizes: knownSizes,
            backgroundItems: backgroundItems,
            exclusions: exclusions,
            environment: environment,
            measure: { url in
                guard let app = apps[url] else { return await FileSize.measure(url) }
                return await AppSize.measure(app, in: environment)?.freed
            }
        )
    }

    @concurrent
    static func scan(
        installedApps: [InstalledApp],
        knownSizes: [URL: Int64] = [:],
        backgroundItems: BackgroundItems.Scan = BackgroundItems.Scan(),
        exclusions: Exclusions,
        environment: SearchEnvironment = .current,
        onAppleSilicon: Bool = HostArchitecture.isAppleSilicon,
        measure: @escaping FileSize.Measure
    ) async -> IntelScan {
        // A path can be found twice: `/Library/Audio/Plug-Ins/HAL` is a plug-in folder and sits inside a driver
        // folder, and two launchd jobs often run the same program. The first kind to find a path keeps it.
        var findings: [IntelFinding] = []
        var seen: Set<String> = []
        func isNew(_ url: URL) -> Bool { seen.insert(PathPattern.comparablePath(of: url)).inserted }
        var unreadable: [URL] = []

        for app in installedApps where !exclusions.excludes(app) {
            guard !Task.isCancelled else { break }
            // An app whose own program Peel couldn't read may be Intel only, so what it carries can't be told apart.
            let refusedBefore = unreadable.count
            let intelOnly = app.isIntelOnly
                || app.architectures.isEmpty && isIntelOnly(bundle: app.url, unreadable: &unreadable)
            guard unreadable.count == refusedBefore else { continue }
            let prefersIntel = onAppleSilicon && app.prefersIntel
            if intelOnly || prefersIntel, isNew(app.url) {
                findings.append(IntelFinding(
                    url: app.url,
                    kind: .app,
                    name: app.name,
                    owner: nil,
                    size: nil,
                    prefersIntel: !intelOnly && prefersIntel,
                ))
                continue
            }
            for url in intelOnlyBundles(inside: app.url, unreadable: &unreadable)
            where !Task.isCancelled && !exclusions.excludes(url) && isNew(url) {
                findings.append(IntelFinding(
                    url: url,
                    kind: .insideApp,
                    name: url.lastPathComponent,
                    owner: app.name,
                    size: nil,
                    noLongerLoaded: url.pathExtension.caseInsensitiveCompare("qlgenerator") == .orderedSame
                        ? .quickLookGenerator : nil
                ))
            }
        }

        // Read here rather than taken from the Plug-ins page, whose list is as old as its last scan. Apple's own are
        // left out, as that page leaves them out.
        for plugin in await Plugins.installed(in: environment, unreadable: &unreadable)
        where !Task.isCancelled && !exclusions.excludes(plugin.url) {
            guard isIntelOnly(bundle: plugin.url, unreadable: &unreadable), !AppleCode.isApples(plugin.url),
                  isNew(plugin.url)
            else { continue }
            let info = AppInspector.infoDictionary(in: plugin.url.appending(path: "Contents", directoryHint: .isDirectory))
            findings.append(IntelFinding(
                url: plugin.url,
                kind: .plugin,
                name: Plugins.name(of: plugin.url, info: info),
                owner: nil,
                size: nil,
                pluginCategory: plugin.category,
                noLongerLoaded: Plugins.noLongerLoaded(plugin.url, category: plugin.category)
            ))
        }

        for (folders, kind) in [(driverFolders, IntelFinding.Kind.driver), (plugInFolders, .plugin)] {
            for url in bundles(in: libraryDirectories(environment, folders: folders), unreadable: &unreadable)
            where !Task.isCancelled && !exclusions.excludes(url) {
                guard isIntelOnly(bundle: url, unreadable: &unreadable), isNew(url) else { continue }
                findings.append(IntelFinding(
                    url: url,
                    kind: kind,
                    name: url.lastPathComponent,
                    owner: nil,
                    size: nil,
                ))
            }
        }

        let printerDirectories = libraryDirectories(environment, folders: [printers])
        for url in programs(in: printerDirectories, unreadable: &unreadable)
        where !Task.isCancelled && !exclusions.excludes(url) {
            guard isIntelOnly(executable: url, unreadable: &unreadable), isNew(url) else { continue }
            findings.append(IntelFinding(
                url: url,
                kind: .driver,
                name: url.lastPathComponent,
                owner: nil,
                size: nil,
            ))
        }

        for found in intelOnlyJavaRuntimes(
            in: libraryDirectories(environment, folders: [javaRuntimes]), unreadable: &unreadable
        ) where !Task.isCancelled && !exclusions.excludes(found) {
            // Homebrew's `openjdk` asks for a link here, and a link says neither where a runtime is nor what it takes.
            let runtime = found.isSymbolicLink ? PathPattern.canonicalWithoutOpening(found) : found
            guard !exclusions.excludes(runtime), isNew(runtime) else { continue }
            let info = AppInspector.infoDictionary(in: runtime.appending(path: "Contents", directoryHint: .isDirectory))
            findings.append(IntelFinding(
                url: runtime,
                kind: .javaRuntime,
                name: Plugins.name(of: runtime, info: info),
                owner: nil,
                size: nil,
                formula: Self.formula(holding: runtime, environment: environment)
            ))
        }

        // A job or a command that runs what is listed already, or something inside it, is that code's, and a job is
        // named on its row.
        var listed = findings.map { PathPattern.comparablePath(of: $0.url) }
        var closedJobs: [BackgroundItem] = []
        unreadable += backgroundItems.unreadableFolders
        for item in backgroundItems.items where !Task.isCancelled && !item.isExcluded {
            // Peel can't tell what a job file it can't read runs, which may be Intel only.
            if item.isClosedToPeel, item.program == nil, item.plistURL != nil {
                closedJobs.append(item)
                continue
            }
            guard let named = item.program.map({ URL(filePath: $0) }), !exclusions.excludes(named) else { continue }
            // A job may name its program through a link, as `brew services` does through `opt`, and the commands below
            // are compared by the program a link leads to. A program that is itself a link is listed as what it runs.
            let runs = PathPattern.canonicalWithoutOpening(named)
            let program = named.isSymbolicLink ? runs : named
            guard !exclusions.excludes(program) else { continue }
            let path = PathPattern.comparablePath(of: runs)
            if let index = listed.firstIndex(where: { PathComponents.isPath(path, atOrInside: $0) }) {
                findings[index].backgroundItems.append(item.label)
                continue
            }
            guard isIntelOnly(executable: program, unreadable: &unreadable), isNew(runs) else { continue }
            var finding = IntelFinding(
                url: program,
                kind: .backgroundItem,
                name: item.label,
                owner: item.plistURL?.lastPathComponent,
                size: nil,
            )
            finding.job = item.id
            findings.append(finding)
            listed.append(path)
        }

        for (folders, place) in toolDirectories(environment) {
            for tool in tools(in: folders, unreadable: &unreadable)
            where !Task.isCancelled && !exclusions.excludes(tool.program) {
                let path = PathPattern.comparablePath(of: tool.program)
                guard !listed.contains(where: { PathComponents.isPath(path, atOrInside: $0) }) else { continue }
                guard isIntelOnly(executable: tool.program, unreadable: &unreadable), isNew(tool.program) else {
                    continue
                }
                let formula = Self.formula(holding: tool.program, environment: environment)
                let cask = formula == nil ? Self.cask(holding: tool.program, environment: environment) : nil
                let homebrew = formula?.prefix ?? cask?.prefix
                findings.append(IntelFinding(
                    url: tool.program,
                    kind: .commandLineTool,
                    name: tool.name,
                    owner: nil,
                    size: nil,
                    commandFolder: Self.homebrewPrefixes(environment).first { $0.prefix == homebrew }?.place ?? place,
                    formula: formula,
                    cask: cask,
                    foundIn: tool.command.deletingLastPathComponent()
                ))
            }
        }

        // Measured once everything is found, a few at a time, as the other scans measure. The Applications list has
        // measured the apps already, the same way.
        let measured = await findings.concurrentMap(width: LeftoverScanner.concurrentMeasurements) { finding in
            var finding = finding
            if let known = knownSizes[finding.url] {
                finding.size = known
            } else {
                finding.size = await measure(finding.url)
            }
            return finding
        }

        var named: Set<String> = []
        let unread = unreadable.filter {
            !exclusions.excludes($0) && named.insert(PathPattern.comparablePath(of: $0)).inserted
        }
        return IntelScan(
            findings: measured.sorted {
                $0.size != $1.size ? SizeTotal([$0.size]) > SizeTotal([$1.size]) : $0.name < $1.name
            },
            unreadable: unread,
            needsFullDiskAccess: await FullDiskAccess.wouldOpen(anyThatAnswersAmong: unread),
            closedJobs: closedJobs,
            unansweredJobs: backgroundItems.unanswered.kinds
        )
    }

    /// Helpers, plug-ins, and plain binaries inside an app that only have Intel code.
    static func intelOnlyBundles(inside bundle: URL, unreadable: inout [URL]) -> [URL] {
        var candidates = frameworkProcesses(inside: bundle, unreadable: &unreadable)
        for directory in resourceDirectories {
            let folder = bundle.appending(path: directory, directoryHint: .isDirectory)
            candidates += processes(in: folder, unreadable: &unreadable)
        }
        var found = candidates.filter { isIntelOnlyProcess($0, unreadable: &unreadable) }
        for directory in embeddedDirectories {
            let folder = bundle.appending(path: directory, directoryHint: .isDirectory)
            for url in entries(of: folder, unreadable: &unreadable) {
                var info = stat()
                guard lstat(url.path(percentEncoded: false), &info) == 0 else { continue }
                if info.st_mode & S_IFMT == S_IFDIR {
                    if !url.pathExtension.isEmpty, isIntelOnly(bundle: url, unreadable: &unreadable) {
                        found.append(url)
                    }
                } else if isRunnable(info), isIntelOnly(executable: url, unreadable: &unreadable),
                          MachOHeader.isProgram(at: url) == true {
                    // A library or a bundle kept beside the programs runs in the process that loads it.
                    found.append(url)
                }
            }
        }
        return found
    }

    /// Returns the processes under `Contents/Frameworks`: apps and XPC services kept there directly, as every
    /// Electron app keeps its helpers, and those in each framework's `XPCServices` and `Helpers` folders, at the top
    /// of each version, as Sparkle keeps its updater, and in its `Resources`, as Squirrel does. `Versions/Current` is
    /// skipped: it is a link to one of the versions beside it, so following it would report the same bundle twice.
    /// `bundlesOnly` leaves out the files that run, which carry no identifier, and looks at no file to tell.
    static func frameworkProcesses(inside bundle: URL, bundlesOnly: Bool = false, unreadable: inout [URL]) -> [URL] {
        let frameworks = bundle.appending(path: "Contents/Frameworks", directoryHint: .isDirectory)
        var found: [URL] = []
        for url in entries(of: frameworks, unreadable: &unreadable) {
            if processExtensions.contains(url.pathExtension.lowercased()) {
                found.append(url)
                continue
            }
            guard url.pathExtension.lowercased() == "framework" else { continue }
            let versions = entries(of: url.appending(path: "Versions", directoryHint: .isDirectory), unreadable: &unreadable)
                .filter { $0.lastPathComponent != "Current" }
            for version in versions + [url] {
                for name in ["XPCServices", "Helpers"] {
                    // At the top of a versioned framework these are links into `Versions/Current`, already read.
                    let folder = version.appending(path: name, directoryHint: .isDirectory)
                    guard version != url || folder.isRealFolder else { continue }
                    found += entries(of: folder, unreadable: &unreadable)
                        .filter { processExtensions.contains($0.pathExtension.lowercased()) }
                }
                found += processes(in: version, bundlesOnly: bundlesOnly, unreadable: &unreadable)
                let resources = version.appending(path: "Resources", directoryHint: .isDirectory)
                if version != url || resources.isRealFolder {
                    found += processes(in: resources, bundlesOnly: bundlesOnly, unreadable: &unreadable)
                }
            }
        }
        return found
    }

    /// What in `folder` can run as a process of its own: a bundle that runs as one, or, unless `bundlesOnly`, a file
    /// that can be run. Links are passed over, since at the top of a framework they lead into a version read on its
    /// own.
    private static func processes(in folder: URL, bundlesOnly: Bool = false, unreadable: inout [URL]) -> [URL] {
        entries(of: folder, unreadable: &unreadable).filter { url in
            let isABundle = processExtensions.contains(url.pathExtension.lowercased())
            guard isABundle || !bundlesOnly else { return false }
            var info = stat()
            guard lstat(url.path(percentEncoded: false), &info) == 0 else { return false }
            switch info.st_mode & S_IFMT {
            case S_IFDIR: return isABundle
            case S_IFREG: return !bundlesOnly && info.st_mode & 0o111 != 0
            default: return false
            }
        }
    }

    /// Whether `url`, a bundle that runs as a process or a file that can be run, has only Intel code, and a file is a
    /// program rather than a library another program loads.
    private static func isIntelOnlyProcess(_ url: URL, unreadable: inout [URL]) -> Bool {
        url.hasDirectoryPath || url.isRealFolder
            ? isIntelOnly(bundle: url, unreadable: &unreadable)
            : isIntelOnly(executable: url, unreadable: &unreadable) && MachOHeader.isProgram(at: url) == true
    }

    /// The entries of `directory`. One Peel can't list adds the folder that kept it out to `unreadable`.
    private static func entries(of directory: URL, unreadable: inout [URL]) -> [URL] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
        else {
            if let folder = FileAccess.refusedFolder(directory) { unreadable.append(folder) }
            return []
        }
        ScanCount.current?.add(names.count)
        return names.map { directory.appending(path: $0) }
    }

    /// Notes `program`, which macOS wouldn't let Peel read, or the folder around it Peel can't look into.
    private static func noteRefused(_ program: URL, in unreadable: inout [URL]) {
        unreadable.append(
            program.isThere ? program : FileAccess.refusedFolder(program.deletingLastPathComponent()) ?? program
        )
    }

    /// Whether a file can be run by anyone: one that only root may run still runs, though Peel can't read it.
    private static func isRunnable(_ info: stat) -> Bool {
        info.st_mode & S_IFMT == S_IFREG && info.st_mode & 0o111 != 0
    }

    static func isIntelOnly(bundle url: URL, unreadable: inout [URL]) -> Bool {
        guard let executable = executable(of: url, unreadable: &unreadable) else { return false }
        return isIntelOnly(executable: executable, unreadable: &unreadable)
    }

    static func isIntelOnly(executable url: URL, unreadable: inout [URL]) -> Bool {
        guard let architectures = MachOHeader.architectures(ofExecutableAt: url) else {
            noteRefused(url, in: &unreadable)
            return false
        }
        return architectures == [.x86_64]
    }

    /// The binary a bundle runs, from its Info.plist or, failing that, the name of the bundle.
    static func executable(of bundle: URL, unreadable: inout [URL]) -> URL? {
        let contents = bundle.appending(path: "Contents", directoryHint: .isDirectory)
        let info = BoundedRead.propertyList(at: contents.appending(path: "Info.plist"))
        let name = (info?["CFBundleExecutable"] as? String) ?? bundle.deletingPathExtension().lastPathComponent
        // The second place is for a flat bundle, which keeps its binary at its top level.
        for candidate in [contents.appending(path: "MacOS/\(name)"), bundle.appending(path: name)] {
            switch isRunnableFile(candidate, unreadable: &unreadable) {
            case true?: return candidate
            case false?: continue
            case nil: return nil
            }
        }
        return nil
    }

    /// Whether `url` is a file anyone can run, or nil when Peel can't look at it, which adds the folder that kept it
    /// out to `unreadable`. What isn't there is no program.
    private static func isRunnableFile(_ url: URL, unreadable: inout [URL]) -> Bool? {
        var status = stat()
        if stat(url.path(percentEncoded: false), &status) == 0 { return isRunnable(status) }
        guard ![ENOENT, ENOTDIR, ELOOP].contains(errno) else { return false }
        if let folder = FileAccess.refusedFolder(url.deletingLastPathComponent()) {
            unreadable.append(folder)
        }
        return nil
    }

    /// The formula whose folder in the Cellar of the Homebrew in `/usr/local` holds `url`, read from where it is
    /// alone, `<prefix>/Cellar/<formula>/`, without asking Homebrew. Only that Homebrew can install Intel code.
    static func formula(holding url: URL, environment: SearchEnvironment) -> IntelFinding.Formula? {
        package(holding: url, in: "Cellar", environment: environment).map { name, prefix in
            let versions = Homebrew.versions(in: prefix.appending(path: "Cellar/\(name)", directoryHint: .isDirectory))
            let package = HomebrewPackage(name: name, kind: .formula).noting(versions: versions.count)
            return IntelFinding.Formula(
                name: name, prefix: prefix, uninstallCommand: uninstallCommand(for: package, with: prefix)
            )
        }
    }

    static func cask(holding url: URL, environment: SearchEnvironment) -> IntelFinding.Cask? {
        package(holding: url, in: "Caskroom", environment: environment).map { name, prefix in
            IntelFinding.Cask(
                token: name, prefix: prefix,
                uninstallCommand: uninstallCommand(for: HomebrewPackage(name: name, kind: .cask), with: prefix)
            )
        }
    }

    private static func uninstallCommand(for package: HomebrewPackage, with prefix: URL) -> String? {
        let brew = prefix.appending(path: "bin/brew")
        guard FileManager.default.isExecutableFile(atPath: brew.path(percentEncoded: false)) else { return nil }
        let words = [Homebrew.wordForTerminal(running: brew)] + Homebrew.uninstallWords(for: package)
        return (words + [Homebrew.lastWord(naming: package.name)]).joined(separator: " ")
    }

    /// Homebrew's two prefixes, `/usr/local` on an Intel Mac and `/opt/homebrew` on Apple silicon, with the place a
    /// command one of them installed is said to come from.
    static func homebrewPrefixes(
        _ environment: SearchEnvironment
    ) -> [(prefix: URL, place: IntelFinding.CommandFolder)] {
        [
            (environment.rootDirectory.appending(path: "usr/local", directoryHint: .isDirectory), .homebrew),
            (environment.rootDirectory.appending(path: "opt/homebrew", directoryHint: .isDirectory), .optHomebrew),
        ]
    }

    /// The package whose folder in `folder` (Homebrew's `Cellar` or `Caskroom`) under either prefix holds `url`.
    private static func package(
        holding url: URL, in folder: String, environment: SearchEnvironment
    ) -> (name: String, prefix: URL)? {
        let names = PathComponents.of(PathPattern.comparablePath(of: url))
        for (prefix, _) in homebrewPrefixes(environment) {
            let packages = PathComponents.of(PathPattern.comparablePath(of: prefix.appending(path: folder)))
            if names.count > packages.count + 1, names.starts(with: packages) {
                return (names[packages.count], prefix)
            }
        }
        return nil
    }

    /// The runtimes in each Library's Java folder that run only on Intel. A runtime's executable, `libjli.dylib`, is a
    /// library no one runs, so its `java` decides.
    static func intelOnlyJavaRuntimes(in directories: [String], unreadable: inout [URL]) -> [URL] {
        directories.flatMap { directory in
            entries(of: URL(filePath: directory, directoryHint: .isDirectory), unreadable: &unreadable)
        }.filter { runtime in
            let java = runtime.appending(path: "Contents/Home/bin/java")
            return isRunnableFile(java, unreadable: &unreadable) == true
                && isIntelOnly(executable: java, unreadable: &unreadable)
        }
    }

    /// `ds` is a TWAIN data source, which Apple's Technical Note TN2088 puts in `Image Capture/TWAIN Data Sources`.
    static let driverExtensions: Set<String> = ["app", "plugin", "bundle", "driver", "qlgenerator", "mdimporter", "ds"]

    static func bundles(in directories: [String], unreadable: inout [URL]) -> [URL] {
        var bundles: [URL] = []
        for directory in directories {
            let url = URL(filePath: directory, directoryHint: .isDirectory)
            var refused: [URL] = []
            guard let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { folder, _ in
                    refused.append(folder)
                    return true
                }
            ) else {
                if let folder = FileAccess.refusedFolder(url) { unreadable.append(folder) }
                continue
            }
            for case let item as URL in enumerator {
                guard !Task.isCancelled else { break }
                ScanCount.current?.add(1)
                if driverExtensions.contains(item.pathExtension.lowercased()) { bundles.append(item) }
            }
            unreadable += refused.compactMap(FileAccess.refusedFolder)
        }
        return bundles
    }

    /// The programs in `directories` that sit outside every bundle: one inside a bundle is the bundle's.
    static func programs(in directories: [String], unreadable: inout [URL]) -> [URL] {
        var programs: [URL] = []
        for directory in directories {
            let url = URL(filePath: directory, directoryHint: .isDirectory)
            var refused: [URL] = []
            guard let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { folder, _ in
                    refused.append(folder)
                    return true
                }
            ) else {
                if let folder = FileAccess.refusedFolder(url) { unreadable.append(folder) }
                continue
            }
            for case let item as URL in enumerator {
                guard !Task.isCancelled else { break }
                ScanCount.current?.add(1)
                if driverExtensions.contains(item.pathExtension.lowercased()) {
                    // `skipDescendants()` after a file would skip the next folder.
                    if (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                var info = stat()
                guard lstat(item.path(percentEncoded: false), &info) == 0, isRunnable(info) else { continue }
                switch MachOHeader.isProgram(at: item) {
                case true?: programs.append(item)
                case nil: noteRefused(item, in: &unreadable)
                case false?: break
                }
            }
            unreadable += refused.compactMap(FileAccess.refusedFolder)
        }
        return programs
    }

    /// The commands in `directories`, each with the program it runs. A command is often a link, as every one a
    /// Homebrew in `/usr/local` makes into its `Cellar`, and the program it leads to is what runs. `isDataless` stands
    /// in for a program a file provider keeps only in the cloud, which no test can make. Such a program is left
    /// unread, since reading its header would download it.
    static func tools(
        in directories: [String],
        unreadable: inout [URL],
        isDataless: (URL) -> Bool = FileSize.isDataless(_:)
    ) -> [(name: String, command: URL, program: URL)] {
        var tools: [(name: String, command: URL, program: URL)] = []
        for directory in directories {
            let folder = URL(filePath: directory, directoryHint: .isDirectory)
            for command in entries(of: folder, unreadable: &unreadable) {
                let program = command.resolvingSymlinksInPath()
                var info = stat()
                if stat(program.path(percentEncoded: false), &info) == 0 {
                    if isRunnable(info), !isDataless(program) {
                        tools.append((command.lastPathComponent, command, program))
                    }
                } else if ![ENOENT, ENOTDIR, ELOOP].contains(errno),
                          let place = FileAccess.refusedFolder(program.deletingLastPathComponent()) {
                    unreadable.append(place)
                }
            }
        }
        return tools
    }
}

extension IntelFinding {
    /// Whether `query` matches what the row shows, the name or what the finding belongs to, or a job that runs it.
    public func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return SearchText.matches(name, query) || owner.map { SearchText.matches($0, query) } == true
            || backgroundItems.contains { SearchText.matches($0, query) }
    }
}
