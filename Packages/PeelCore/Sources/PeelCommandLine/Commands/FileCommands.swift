import ArgumentParser
import Foundation
import PeelCore
import Synchronization

struct OrphansCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "orphans",
        abstract: "List files left by apps that are no longer installed, and move a group to the Trash.",
        discussion: "Nothing here is selected for you, so --remove takes the identifier of one group. Three kinds of item stay: what Peel refuses to move, what it leaves for you to choose in the app, and what needs administrator access. What only an administrator can move is listed apart, with how to remove it in Finder."
    )

    @Argument(help: "The group to move, as `peel orphans` names it in its first column.")
    var group: String?

    @Flag(help: "Move the named group to the Trash, leaving out what Peel holds back.")
    var remove = false

    @OptionGroup var removal: RemovalOptions

    @OptionGroup var output: OutputOptions

    /// What `--json` writes.
    struct Report: Encodable {
        let groups: [Group]
        let forAnAdministrator: [ForAnAdministrator]
        let unreadableLocations: [String]
        let keptElsewhere: [String]
        let keptElsewhereLinks: [KeptElsewhereLink]
        /// The folders with more folders than Peel looks through, where an orphaned file may be that isn't listed.
        let cutShortLocations: [String]
        let notLookedInside: [Output.CrowdedRecord]
        let needsFullDiskAccess: Bool
        let closedEvenWithFullDiskAccess: Bool

        struct ForAnAdministrator: Encodable {
            let path: String
            let size: MeasuredSize
            let apps: [String]
            /// How the uninstall that left it found it, in `peel leftovers --json`'s words, or `null` for what the
            /// scan found itself.
            let reason: String?
            let confidence: String?

            private enum CodingKeys: String, CodingKey {
                case path
                case size
                case apps
                case reason
                case confidence
            }

            /// Encodes a missing claim as `null`, for the reason `AppRecord` gives.
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(path, forKey: .path)
                try container.encode(size, forKey: .size)
                try container.encode(apps, forKey: .apps)
                try container.encode(reason, forKey: .reason)
                try container.encode(confidence, forKey: .confidence)
            }
        }

        struct Group: Encodable {
            let identifier: String
            let size: MeasuredSize
            /// What `--remove` would move of the group: its size without the files it leaves where they are.
            let movable: MeasuredSize
            let confidence: String
            let why: String
            let files: [File]
            /// The uninstaller its maker documents for what the app left, or `null`.
            let makersUninstaller: MakersStep?

            private enum CodingKeys: String, CodingKey {
                case identifier
                case size
                case movable
                case confidence
                case why
                case files
                case makersUninstaller
            }

            /// Encodes a missing step as `null`, for the reason `AppRecord` gives.
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(identifier, forKey: .identifier)
                try container.encode(size, forKey: .size)
                try container.encode(movable, forKey: .movable)
                try container.encode(confidence, forKey: .confidence)
                try container.encode(why, forKey: .why)
                try container.encode(files, forKey: .files)
                try container.encode(makersUninstaller, forKey: .makersUninstaller)
            }
        }

        struct MakersStep: Encodable {
            let maker: String
            /// The command to run in Terminal, or `null` when the step is to open something or read the maker's page.
            let command: String?
            /// What to do, as the list says it.
            let step: String
            let instructions: String
            /// The setting of macOS its maker asked to change for the app (`ChangedSetting.name`), or `null`.
            let changedSetting: String?
            /// What the step deletes for good, as its maker warns, or none.
            let deletesForGood: [String]
            /// The command that takes the product off Homebrew's list after the step, or `null`.
            let thenTakingOffHomebrew: String?
            /// True when the step is the uninstall command of Homebrew, which may have installed the product.
            let removedByHomebrew: Bool

            private enum CodingKeys: String, CodingKey {
                case maker
                case command
                case step
                case instructions
                case changedSetting
                case deletesForGood
                case thenTakingOffHomebrew
                case removedByHomebrew
            }

            /// Encodes a missing command, setting, or Homebrew command as `null`, for the reason `AppRecord` gives.
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(maker, forKey: .maker)
                try container.encode(command, forKey: .command)
                try container.encode(step, forKey: .step)
                try container.encode(instructions, forKey: .instructions)
                try container.encode(changedSetting, forKey: .changedSetting)
                try container.encode(deletesForGood, forKey: .deletesForGood)
                try container.encode(thenTakingOffHomebrew, forKey: .thenTakingOffHomebrew)
                try container.encode(removedByHomebrew, forKey: .removedByHomebrew)
            }
        }

        struct File: Encodable {
            let path: String
            let size: MeasuredSize
            /// Why `--remove` leaves the file where it is, or `null` when it would move it.
            let heldBack: String?
            /// Where the file leads when it is a symbolic link, which moving it leaves in place, or `null`.
            var leadsTo: String?
            /// True for a settings file that isn't a property list any app can read.
            var damaged = false

            private enum CodingKeys: String, CodingKey {
                case path
                case size
                case heldBack
                case leadsTo
                case damaged
            }

            /// Encodes a missing `heldBack` as `null`, for the reason `AppRecord` gives.
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(path, forKey: .path)
                try container.encode(size, forKey: .size)
                try container.encode(heldBack, forKey: .heldBack)
                try container.encode(leadsTo, forKey: .leadsTo)
                try container.encode(damaged, forKey: .damaged)
            }
        }
    }

    func validate() throws {
        try removal.validate(removing: remove, with: output)
        guard remove == (group != nil) else {
            throw ValidationError(remove
                ? "Name the group to move. See `peel orphans`."
                : "A group on its own does nothing. Add --remove to move it.")
        }
    }

    func run() async throws {
        let catalog = await AppCatalog.scan()
        if let refusal = Self.refusal(for: catalog) { throw refusal }
        let apps = catalog.apps
        // The same signals the app uses (the apps Peel remembers, the apps running, and what uninstalls left for an
        // administrator), so both judge these files alike. What Peel remembers is only read here, never written.
        let remembered = await AppMemory().load()
        let running = await RunningCopies.current
        let exclusions = await UnreadableExclusions.load()
        let homebrew = Task { await CaskLookup.evidence(for: apps) }
        let homebrewFailed = Mutex(false)
        let scanner = OrphanScanner(exclusions: exclusions) {
            let answer = await homebrew.value
            homebrewFailed.withLock { $0 = answer.failure != nil }
            return answer.casks
        }
        let owners = OrphanOwners().load()
        let tools = await InstalledTools.read()
        let scan = await ProgressLine.counting {
            await scanner.scan(
                installedApps: apps,
                remembered: remembered,
                running: running,
                owners: owners ?? [:],
                tools: tools,
                leftForAnAdministrator: await LeftForAnAdministrator().load()
            )
        }
        let isWithoutCasks = homebrewFailed.withLock { $0 }
        if let group {
            if isWithoutCasks { Output.note(Self.homebrewSilent) }
            return try await clean(
                group,
                in: scan,
                apps: apps,
                remembered: remembered,
                scanner: scanner,
                using: TrashService(exclusions: exclusions)
            )
        }

        if output.json {
            try Output.json(Self.report(for: scan))
        } else if scan.groups.isEmpty, scan.forAnAdministrator.isEmpty {
            Output.line("No orphaned files found.")
        } else {
            for group in Self.listed(scan) {
                Output.line(Self.heading(for: group))
                Output.table(Self.rows(for: group), indent: "  ")
                if let step = Self.makersStep(for: group) {
                    Output.line("  " + step)
                }
            }
            if !scan.forAnAdministrator.isEmpty {
                Output.line(Self.administratorHeading(for: scan))
                Output.table(Self.administratorRows(for: scan), indent: "  ")
            }
        }
        homebrew.cancel()
        for note in Self.notes(for: scan, ownersUnreadable: owners == nil, homebrewFailed: isWithoutCasks) {
            Output.note(note)
        }
    }

    static let homebrewSilent = "Homebrew did not answer, so files that only its casks tie to an installed app may be listed."

    /// What the list could not cover, the groups the person said belong to an app or a tool when that list can't be
    /// read, the folders Peel could not read and the places with more folders inside than Peel looks into, and how to
    /// remove what only an administrator can move, with what a kernel extension needs: a restart, and on Apple silicon
    /// the startup disk's security set back.
    static func notes(
        for scan: OrphanScan, ownersUnreadable: Bool, homebrewFailed: Bool = false,
        onAppleSilicon: Bool = HostArchitecture.isAppleSilicon
    ) -> [String] {
        var notes: [String] = []
        if homebrewFailed {
            notes.append(homebrewSilent)
        }
        if ownersUnreadable {
            notes.append("Peel can't read the list of orphaned files you said belong to an app or a command-line tool, so it lists them too. Start the list over in Peel's Settings > Exclusions.")
        }
        if !scan.unreadableLocations.isEmpty {
            let folders = scan.unreadableLocations.map(\.url)
            notes.append(Output.unreadableNote(for: folders, needsFullDiskAccess: scan.needsFullDiskAccess))
        }
        if !scan.keptElsewhere.isEmpty { notes.append(Output.keptElsewhereNote(for: scan.keptElsewhere)) }
        notes += Output.skippedNotes(
            crowded: scan.crowdedFolders, cutShort: scan.cutShortLocations,
            leftInside: "An orphaned file inside it stays where it is.",
            leftInSkipped: "An orphaned file in the folders Peel skipped stays where it is."
        )
        if scan.otherAccountsMayOwn {
            notes.append("This Mac has other accounts. An app one of them keeps in its own Applications folder is not visible from here, so check what you move from /Library.")
        }
        if !scan.forAnAdministrator.isEmpty {
            notes.append(byHand)
        }
        if scan.forAnAdministrator.contains(where: \.item.url.isKernelExtension) {
            notes.append(kernelExtensions)
            if onAppleSilicon { notes.append(reducedSecurity) }
        }
        return notes
    }

    /// Why nothing is listed when some apps could not be read: their files would look orphaned.
    static func refusal(for catalog: AppScan) -> CommandFailure? {
        guard !catalog.readEverything else { return nil }
        let list = catalog.listOfFoldersUnreadable ? ["its list of app folders"] : []
        let listed = Output.list(list + Output.named(catalog.unreadable))
        let why = Output.whyNotRead(catalog.unreadable).map { " " + $0 } ?? ""
        let access = Output.accessNote(for: catalog.unreadable, needsFullDiskAccess: catalog.needsFullDiskAccess)
            .map { " " + $0 } ?? ""
        let startOver = list.isEmpty
            ? "" : " Start the list over in Settings > General > App Folders." + catalog.whyListOfFoldersUnreadable.sentence
        return CommandFailure("Peel couldn't read \(listed), so it can't tell which apps are installed. Nothing is listed, since the files of an app it can't see would look orphaned.\(why)\(access)\(startOver)")
    }

    static func report(for scan: OrphanScan) -> Report {
        Report(
            groups: scan.groups.map { group in
                Report.Group(
                    identifier: group.identifier,
                    size: MeasuredSize(group.total),
                    movable: MeasuredSize(SizeTotal(moving(group).map(\.size))),
                    confidence: group.confidence.levelName,
                    why: group.confidence.summary,
                    files: group.items.map { item in
                        let size = MeasuredSize(item.size)
                        return Report.File(
                            path: Output.path(item.url), size: size, heldBack: whyItStays(item)?.name,
                            leadsTo: item.leadsTo.map(Output.path), damaged: item.holdsDamagedSettings
                        )
                    },
                    makersUninstaller: group.makersUninstaller.map { uninstaller in
                        let command: String? = if case .command(let command) = uninstaller.step { command } else { nil }
                        return Report.MakersStep(
                            maker: uninstaller.maker, command: command,
                            step: UninstallCommand.step(of: uninstaller, app: Output.plain(group.title)),
                            instructions: uninstaller.instructions.absoluteString,
                            changedSetting: uninstaller.changedSetting?.name,
                            deletesForGood: uninstaller.deletesForGood,
                            thenTakingOffHomebrew: uninstaller.thenTakingOffHomebrew,
                            removedByHomebrew: uninstaller.removedByHomebrew
                        )
                    }
                )
            },
            forAnAdministrator: scan.forAnAdministrator.map { entry in
                Report.ForAnAdministrator(
                    path: Output.path(entry.item.url),
                    size: MeasuredSize(entry.item.size),
                    apps: entry.apps,
                    reason: entry.claim?.reason.rawValue,
                    confidence: entry.claim?.confidence.summary
                )
            },
            unreadableLocations: scan.unreadableLocations.map { Output.path($0.url) },
            keptElsewhere: scan.keptElsewhere.map { Output.path($0.url) },
            keptElsewhereLinks: scan.keptElsewhere.map(KeptElsewhereLink.init),
            cutShortLocations: scan.cutShortLocations.map { Output.path($0.url) },
            notLookedInside: scan.crowdedFolders.map(Output.CrowdedRecord.init),
            needsFullDiskAccess: scan.needsFullDiskAccess,
            closedEvenWithFullDiskAccess: Output.closedEvenWithFullDiskAccess(
                scan.unreadableLocations.map(\.url), needsFullDiskAccess: scan.needsFullDiskAccess
            )
        )
    }

    static let kernelExtensions = "Once you have removed a .kext, run `kmutil rebuild`, confirm the changes it lists, and allow the rebuild when macOS asks. macOS stops loading it after the Mac restarts."

    static let reducedSecurity = "If you set the startup disk's security to Reduced Security to install a .kext, it stays that way until you choose Full Security again: in the Recovery app, choose Utilities > Startup Security Utility."

    /// How to remove what only an administrator can move, from where Peel's helper can't move it.
    static let byHand = "Only an administrator can move what Needs an administrator lists, and the Peel helper cannot move it from there. To remove one, reveal it in Finder with `open -R <path>`, drag it to the Trash, then enter an administrator name and password when macOS asks. " + Output.finderCanDelete

    static func administratorHeading(for scan: OrphanScan) -> String {
        "Needs an administrator  \(Output.size(SizeTotal(scan.forAnAdministrator.map(\.item.size))))"
    }

    static func administratorRows(for scan: OrphanScan) -> [[String]] {
        scan.forAnAdministrator.map { entry in
            var found = "found for \(Output.list(entry.apps.map(Output.plain)))"
            if let claim = entry.claim {
                found += ", \(claim.reason.summary)"
                if claim.confidence == .possible {
                    found += ", review: \(claim.confidence.summary) match"
                }
            }
            return [Output.size(entry.item.size), Output.path(entry.item.url), found]
        }
    }

    /// What `--remove` moves of `group`: every file but those Peel holds back and those only an administrator can
    /// move, which `peel` never does. The list says why each of them stays.
    static func moving(_ group: OrphanGroup) -> [OrphanItem] {
        group.items.filter { whyItStays($0) == nil }
    }

    /// Why `--remove` leaves `item` where it is, as the list and the JSON say it, or nil when it moves it.
    static func whyItStays(_ item: OrphanItem) -> (name: String, summary: String)? {
        if let heldBack = item.heldBack { return (heldBack.rawValue, heldBack.summary) }
        return item.requiresPrivileges ? ("needsAdministrator", "needs an administrator, move it in the Peel app") : nil
    }

    /// Why the app recommends nothing of an unsure group, said in the plan, since a script with -y reads no list first.
    static func unsureNote(for group: OrphanGroup) -> [String] {
        group.confidence.level == .unsure ? ["unsure: \(group.confidence.summary)"] : []
    }

    /// The maker's step for what a gone app left, which its uninstaller takes with what else it kept in the system.
    static func makersStep(
        for group: OrphanGroup, isAdministrator: Bool = PrivilegedHelper.isAdministrator
    ) -> String? {
        guard let uninstaller = group.makersUninstaller else { return nil }
        let step = UninstallCommand.step(of: uninstaller, app: Output.plain(group.title))
        let who = if case .command(let command) = uninstaller.step,
                     AdministratorCommand.needsAnAdministrator(command, isAdministrator: isAdministrator) {
            " " + UninstallCommand.administratorRunsIt
        } else {
            ""
        }
        let homebrew = uninstaller.thenTakingOffHomebrew.map { " " + UninstallCommand.takingOffHomebrew($0) } ?? ""
        let setting = uninstaller.changedSetting.map { " " + UninstallCommand.whatToChooseAgain($0) } ?? ""
        let how = uninstaller.removedByHomebrew
            ? "Homebrew installed the product and removes what the product put on this Mac"
            : "The uninstaller from \(uninstaller.maker) also takes what the app kept in the system"
        return "\(UninstallCommand.whatItDeletesForGood(uninstaller))\(how): \(step).\(homebrew)\(setting) \(UninstallCommand.page(of: uninstaller))\(who)"
    }

    /// The groups in the order the list prints them, by what their headings say `--remove` moves.
    static func listed(_ scan: OrphanScan) -> [OrphanGroup] {
        OrphanGroup.listed(scan.groups) { SizeTotal(moving($0).map(\.size)) }
    }

    static func heading(for group: OrphanGroup) -> String {
        let moving = Output.size(SizeTotal(moving(group).map(\.size)))
        return "\(group.identifier)  \(moving)  \(group.confidence.levelName): \(group.confidence.summary)"
    }

    static func rows(for group: OrphanGroup) -> [[String]] {
        group.items.map { item in
            let notes = [
                whyItStays(item).map { "stays: \($0.summary)" },
                item.leadsTo.map { "a link to \(Output.path($0))" },
                item.holdsDamagedSettings ? "settings file is damaged" : nil,
            ]
            .compactMap(\.self)
            return [Output.size(item.size), Output.path(item.url)] + (notes.isEmpty ? [] : [notes.joined(separator: ", ")])
        }
    }

    func clean(
        _ identifier: String,
        in scan: OrphanScan,
        apps: [InstalledApp],
        remembered: [RememberedApp],
        scanner: OrphanScanner,
        using service: TrashService,
        recordingIn log: RemovalLog = RemovalLog(),
        refusals: RefusalLog = RefusalLog()
    ) async throws {
        let wanted = scan.groups.filter { $0.identifier.caseInsensitiveCompare(identifier) == .orderedSame }
        guard let group = wanted.first else {
            throw CommandFailure("Nothing orphaned is called \(Output.quoted(identifier)). See `peel orphans`.")
        }
        let items = Self.moving(group)
        // Nobody asked for a held back file on its own, so it is said here and never recorded as refused.
        let staying = group.items.compactMap { item in
            Self.whyItStays(item).map { "\(Output.plain(Output.path(item.url))) stays: \($0.summary)" }
        }
        let heldBack = group.items.compactMap { item in
            Self.whyItStays(item).map {
                Cleanup.Report.Item(item.url, size: item.size, stays: $0.name)
            }
        }
        guard !items.isEmpty else {
            if output.json {
                try Output.json(Cleanup.Report.nothingMoves(dryRun: removal.dryRun, items: heldBack))
            } else {
                Output.line("Every file of \(group.identifier) is one Peel leaves alone. See `peel orphans`.")
            }
            staying.forEach(Output.note)
            if removal.dryRun { return }
            throw ExitCode.failure
        }
        let cleanup = Cleanup.of(
            items.map { (url: $0.url, size: $0.size) },
            source: group.title,
            tool: "orphans",
            service: service
        )
        try await cleanup.run(
            question: "Move \(Output.count(cleanup.moving.count, "item", "items")) of \(group.title) to the Trash?",
            notes: Self.unsureNote(for: group) + staying,
            dryRun: removal.dryRun,
            yes: removal.yes,
            json: output.json,
            heldBack: heldBack,
            using: service,
            recordingIn: log,
            refusals: refusals
        ) { service, urls in
            let wanted = Set(urls)
            return await OrphanRemoval.trash(
                items.filter { wanted.contains($0.url) },
                installedApps: apps,
                remembered: remembered,
                tools: await InstalledTools.read(),
                scanner: scanner,
                using: service,
                mayUseHelper: false
            )
        }
    }
}

struct CachesCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "caches",
        abstract: "List caches of developer tools, and move them to the Trash.",
        discussion: "With --remove, only what Peel would suggest goes: never a toolchain, an account, a token, or something it couldn't measure. A tool that is running keeps its caches. Name tools to narrow it down."
    )

    @Argument(help: "Tools to look at, as `peel caches` names them. All of them when none is given.")
    var tools: [String] = []

    @Flag(help: RemovalOptions.movesWhatPeelSuggests)
    var remove = false

    @OptionGroup var removal: RemovalOptions

    @OptionGroup var output: OutputOptions

    struct Record: Encodable {
        let tool: String
        let id: String
        let size: MeasuredSize
        let locations: [Location]
        /// The folders the tool keeps elsewhere through a link, which Peel doesn't follow.
        let keptElsewhere: [String]

        struct Location: Encodable {
            let path: String
            let size: MeasuredSize
            let kind: String
            let source: String
            /// Whether `--remove` would move it.
            let suggested: Bool
            /// What holds it back, as `HoldBack` names it, or `null`.
            let heldBack: String?
            /// Why it stays, as the list says it, or `null` when it is suggested.
            let reason: String?

            private enum CodingKeys: String, CodingKey {
                case path, size, kind, source, suggested, heldBack, reason
            }

            /// Encodes a missing `heldBack` and `reason` as `null`, for the reason `AppRecord` gives.
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(path, forKey: .path)
                try container.encode(size, forKey: .size)
                try container.encode(kind, forKey: .kind)
                try container.encode(source, forKey: .source)
                try container.encode(suggested, forKey: .suggested)
                try container.encode(heldBack, forKey: .heldBack)
                try container.encode(reason, forKey: .reason)
            }
        }
    }

    func validate() throws {
        try removal.validate(removing: remove, with: output)
    }

    func run() async throws {
        let exclusions = await UnreadableExclusions.load()
        let all = await ProgressLine.counting { await DeveloperCaches.scan(exclusions: exclusions) }
        let environments = try Self.chosen(from: all, named: tools)
        guard !remove else {
            return try await clean(environments, using: TrashService(exclusions: exclusions))
        }

        if output.json {
            try Output.json(Self.records(for: environments))
        } else if environments.allSatisfy(\.locations.isEmpty) {
            Output.line("No developer caches found.")
        } else {
            for environment in environments where !environment.locations.isEmpty {
                Output.line("\(Self.title(of: environment, among: environments))  \(Output.size(environment.total))")
                Output.table(Self.rows(for: environment), indent: "  ")
            }
        }
        Self.notes(for: environments).forEach(Output.note)
    }

    /// A tool's name, as `peel caches <tool>` takes it. Electron apps are named for the app, so two can share a name,
    /// and then each gets its identifier beside it.
    static func title(of environment: DeveloperEnvironment, among environments: [DeveloperEnvironment]) -> String {
        let isShared = environments.contains { $0.name == environment.name && $0.id != environment.id }
        return isShared ? "\(environment.name) (\(environment.id))" : environment.name
    }

    static func rows(for environment: DeveloperEnvironment) -> [[String]] {
        environment.locations.map { [Output.size($0.size), Output.path($0.url), $0.kind.summary, note(for: $0)] }
    }

    /// Why `location` stays, in the words the list says it, or nil when `--remove` takes it.
    static func reason(for location: DeveloperEnvironment.Location) -> String? {
        location.keptBecause.map { kept in
            switch kept {
            case .keptByDefault: "kept by default"
            case .heldBack(let heldBack): heldBack.summary(keptInStepBy: location.syncedBy)
            case .notTheTools: "nothing shows the tool made it"
            case .workspaceMayBeInUse(let lastUsed):
                lastUsed == nil ? "Xcode wrote no date for its workspace" : "its workspace was opened in the last 7 days"
            }
        }
    }

    private static func heldBack(of location: DeveloperEnvironment.Location) -> String? {
        if case .heldBack(let heldBack) = location.keptBecause { heldBack.rawValue } else { nil }
    }

    /// The list's last column: "suggested", or why the folder stays.
    static func note(for location: DeveloperEnvironment.Location) -> String {
        guard let reason = reason(for: location) else { return "suggested" }
        return location.keptBecause == .keptByDefault ? reason : "\(reason), kept"
    }

    /// What `--remove` leaves of the tools it moves from, each folder with why.
    static func staying(in environments: [DeveloperEnvironment]) -> [String] {
        environments.flatMap { environment in
            environment.locations.compactMap { location in
                reason(for: location).map { "\(Output.plain(Output.path(location.url))) stays: \($0)" }
            }
        }
    }

    /// The same folders as the JSON report of a removal says them, each with the word for why it stays.
    static func heldBack(in environments: [DeveloperEnvironment]) -> [Cleanup.Report.Item] {
        environments.flatMap(\.locations).compactMap { location in
            location.keptBecause.map { kept in
                let word = switch kept {
                case .keptByDefault: "keptByDefault"
                case .heldBack(let heldBack): heldBack.rawValue
                case .notTheTools: "notTheTools"
                case .workspaceMayBeInUse: "workspaceMayBeInUse"
                }
                return Cleanup.Report.Item(location.url, size: location.size, stays: word)
            }
        }
    }

    /// The folders macOS kept Peel out of, said on standard error whatever the output, so that an unknown size is not
    /// read as an empty folder.
    static func notes(for environments: [DeveloperEnvironment]) -> [String] {
        var notes: [String] = []
        let unread = environments.flatMap(\.locations).filter(\.couldNotBeRead)
        if !unread.isEmpty {
            let mayHelp = unread.contains { !$0.closedByPermissions } && FullDiskAccess.mayBeMissing()
            notes.append(Output.unreadableNote(for: unread.map(\.url), needsFullDiskAccess: mayHelp))
        }
        let elsewhere = environments.flatMap(\.keptElsewhere).map { Output.plain(Output.path($0)) }
        if !elsewhere.isEmpty {
            notes.append("Peel does not follow a link to a folder kept elsewhere, so it leaves out \(elsewhere.joined(separator: ", ")). What is there belongs to the tool, on the disk the link leads to.")
        }
        return notes
    }

    static func records(for environments: [DeveloperEnvironment]) -> [Record] {
        environments.map { environment in
            Record(
                tool: environment.name, id: environment.id, size: MeasuredSize(environment.total),
                locations: environment.locations.map {
                    Record.Location(
                        path: Output.path($0.url),
                        size: MeasuredSize($0.size),
                        kind: $0.kind.rawValue,
                        source: $0.source,
                        suggested: $0.isRecommended,
                        heldBack: heldBack(of: $0),
                        reason: reason(for: $0)
                    )
                },
                keptElsewhere: environment.keptElsewhere.map(Output.path)
            )
        }
    }

    /// Returns the environments named in `tools`, by the name the listing shows or by its identifier, ignoring
    /// case. All of them when `tools` is empty. A name that matches none fails the command, even beside one that
    /// matches: shown the rest, a typo would read as a tool with nothing to show.
    static func chosen(
        from environments: [DeveloperEnvironment],
        named tools: [String]
    ) throws -> [DeveloperEnvironment] {
        guard !tools.isEmpty else { return environments }
        func isNamed(_ environment: DeveloperEnvironment, _ tool: String) -> Bool {
            [environment.name, environment.id].contains { tool.caseInsensitiveCompare($0) == .orderedSame }
        }
        let unmatched = tools.filter { tool in !environments.contains { isNamed($0, tool) } }
        guard unmatched.isEmpty else {
            let names = unmatched.map(Output.quoted).joined(separator: ", ")
            throw CommandFailure("No developer caches of \(names) were found. See `peel caches`.")
        }
        return environments.filter { environment in tools.contains { isNamed(environment, $0) } }
    }

    func clean(
        _ environments: [DeveloperEnvironment],
        using service: TrashService,
        recordingIn log: RemovalLog = RemovalLog(),
        refusals: RefusalLog = RefusalLog()
    ) async throws {
        // Nothing of a tool moves while its app runs, since the app writes in those folders. A tool nothing would move
        // from holds nothing up, whether its app runs or not.
        let moving = environments.filter { $0.locations.contains(where: \.isRecommended) }
        let open = moving.filter { $0.runningApp != nil }
        let closed = environments.filter { environment in !open.contains { $0.id == environment.id } }
        let closedMoving = moving.filter { environment in !open.contains { $0.id == environment.id } }
        let locations = closedMoving.flatMap { environment in environment.locations.filter(\.isRecommended) }
        // With nothing else to move, the first of them is the error below.
        for environment in open.dropFirst(locations.isEmpty ? 1 : 0) {
            Output.note(Self.quitFirst(environment))
        }
        Self.notes(for: environments).forEach(Output.note)
        // Nobody asked for a folder Peel doesn't suggest on its own, so it is said here and never recorded as refused.
        let staying = Self.staying(in: closed)
        guard !locations.isEmpty else {
            if let first = open.first {
                throw CommandFailure(Self.quitFirst(first))
            }
            if output.json {
                try Output.json(Cleanup.Report.nothingMoves(dryRun: removal.dryRun, items: Self.heldBack(in: closed)))
            } else {
                Output.line("Nothing here is safe to suggest. See `peel caches`.")
            }
            staying.forEach(Output.note)
            return
        }
        let cleanup = Cleanup.of(
            locations.map { (url: $0.url, size: $0.size) },
            source: closedMoving.count == 1 ? closedMoving[0].name : "Developer caches",
            sourceKey: closedMoving.count == 1 ? nil : "tool",
            tool: "developer",
            service: service
        )
        try await cleanup.run(
            question: "Move \(Output.count(cleanup.moving.count, "item", "items")) to the Trash?",
            notes: staying,
            dryRun: removal.dryRun,
            yes: removal.yes,
            json: output.json,
            heldBack: Self.heldBack(in: closed),
            using: service,
            recordingIn: log,
            refusals: refusals,
            move: { service, urls in
                await service.trash(urls, refusing: TrashService.refusingWhatChangedSinceTheScan(locations))
            },
            checkingAgain: {
                // The question takes time, and an app may have been opened meanwhile.
                if let reopened = closedMoving.first(where: { $0.runningApp != nil }) {
                    throw CommandFailure(Self.quitFirst(reopened))
                }
            }
        )
    }

    private static func quitFirst(_ environment: DeveloperEnvironment) -> String {
        "Quit \(Output.plain(environment.runningApp ?? environment.name)) first: \(environment.name)'s caches stay while it runs."
    }
}

struct ProjectsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "projects",
        abstract: "List what builds left behind in your projects, and move it to the Trash.",
        discussion: "A folder only counts when the file that makes it sits beside it, its tool tagged it as a cache, or what it holds could only be its tool's, as with Python's __pycache__. --remove moves only what Peel suggests. Listed but never suggested: projects changed in the last 7 days, or whose last change Peel couldn't tell; folders under a name that could mean anything; environments and installed packages; and folders Peel holds back, such as one Git tracks or one with a repository or a key inside."
    )

    @Argument(help: "Folders your projects live in.", completion: .directory)
    var folders: [String]

    @Flag(help: RemovalOptions.movesWhatPeelSuggests)
    var remove = false

    @OptionGroup var removal: RemovalOptions

    @OptionGroup var output: OutputOptions

    struct Record: Encodable {
        let path: String
        let project: String
        /// `null` for a folder known only by the cache directory tag its tool wrote.
        let tool: String?
        let size: MeasuredSize
        let suggested: Bool
        let recentlyActive: Bool
        /// Why measuring the folder left it to be chosen by hand, or `null` when nothing did.
        let heldBack: String?
        /// Why the folder isn't suggested, in the words of the list's last column, or `null` when it is.
        let reason: String?

        private enum CodingKeys: String, CodingKey {
            case path
            case project
            case tool
            case size
            case suggested
            case recentlyActive
            case heldBack
            case reason
        }

        /// Encodes a missing `heldBack` or `reason` as `null`, for the reason `AppRecord` gives.
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(path, forKey: .path)
            try container.encode(project, forKey: .project)
            try container.encode(tool, forKey: .tool)
            try container.encode(size, forKey: .size)
            try container.encode(suggested, forKey: .suggested)
            try container.encode(recentlyActive, forKey: .recentlyActive)
            try container.encode(heldBack, forKey: .heldBack)
            try container.encode(reason, forKey: .reason)
        }
    }

    /// Fails when none of the folders can be searched, giving the reason for each, rather than report that
    /// nothing built was found.
    func validate() throws {
        try refuseEmptyPaths(folders)
        try removal.validate(removing: remove, with: output)
        // Each folder is read on a thread of its own: one on a network volume that stopped answering would hold the
        // command, and it is left to the scan, which sets it aside.
        let refused = folders.compactMap { argument -> String? in
            let (root, refusal) = answeredInTime { () -> (URL, ProjectArtifacts.Refusal?) in
                let root = URL(argument: argument)
                return (root, ProjectArtifacts.refusal(for: root))
            } ?? (URL(filePath: (argument as NSString).expandingTildeInPath), .unreachable(.didNotAnswer))
            return refusal.map { "\(Output.plain(Output.path(root))): \($0.summary)" }
        }
        guard refused.count < folders.count else {
            throw ValidationError(refused.joined(separator: "\n"))
        }
    }

    func run() async throws {
        let roots = folders.map(URL.init(argument:))
        let exclusions = await UnreadableExclusions.load()
        let scan = await ProgressLine.counting { await ProjectArtifacts.scan(roots: roots, exclusions: exclusions) }
        let artifacts = scan.artifacts
        if remove {
            Self.notes(for: scan).forEach(Output.note)
            return try await clean(artifacts, using: TrashService(exclusions: exclusions))
        }

        if output.json {
            try Output.json(Self.report(for: scan))
        } else if artifacts.isEmpty {
            Output.line("Nothing built was found in those folders.")
        } else {
            Output.table(Self.rows(for: artifacts))
        }
        Self.notes(for: scan).forEach(Output.note)
    }

    /// What `--json` writes.
    struct Report: Encodable {
        let artifacts: [Record]
        let unreadableLocations: [String]
        /// Folders holding more than a scan reads, which were counted and not read.
        let notLookedInside: [Output.CrowdedRecord]
        /// Folders the scan didn't search: chosen ones, and ones inside them that another app keeps in step.
        let skippedLocations: [String]
        /// True when there were more folders than Peel looks at in one go, so the list isn't all of them.
        let cutShort: Bool
    }

    /// What the scan couldn't look at, said on standard error whatever the output, so that an empty answer is not
    /// read as nothing being there.
    static func notes(for scan: ProjectArtifacts.Scan) -> [String] {
        var notes = scan.refusedRoots.map { "\(Output.path($0.url)): \($0.reason.summary)" }
        if !scan.unreadableLocations.isEmpty {
            notes.append(
                Output.unreadableNote(for: scan.unreadableLocations, needsFullDiskAccess: scan.needsFullDiskAccess)
            )
        }
        if scan.wasCutShort {
            notes.append("Peel stopped after \(Output.number(ProjectArtifacts.maximumFolders)) folders in one of the folders you gave, so projects deeper inside may be missing. Run `peel projects` on the folder your projects are in to see them.")
        }
        notes += Output.skippedNotes(
            crowded: scan.crowded, cutShort: [], leftInside: "Nothing inside it is listed here.", leftInSkipped: ""
        )
        return notes
    }

    static func report(for scan: ProjectArtifacts.Scan) -> Report {
        Report(
            artifacts: scan.artifacts.map {
                Record(
                    path: Output.path($0.url),
                    project: Output.path($0.project),
                    tool: $0.tool,
                    size: MeasuredSize($0.size),
                    suggested: $0.isRecommended,
                    recentlyActive: $0.isRecentlyActive,
                    heldBack: $0.heldBack?.rawValue,
                    reason: reason(for: $0)
                )
            },
            unreadableLocations: scan.unreadableLocations.map(Output.path),
            notLookedInside: scan.crowded.map(Output.CrowdedRecord.init),
            skippedLocations: scan.refusedRoots.map { Output.path($0.url) },
            cutShort: scan.wasCutShort
        )
    }

    func clean(
        _ artifacts: [ProjectArtifact],
        using service: TrashService,
        recordingIn log: RemovalLog = RemovalLog(),
        refusals: RefusalLog = RefusalLog()
    ) async throws {
        let suggested = artifacts.filter(\.isRecommended)
        let staying = artifacts.compactMap { artifact in
            Self.reason(for: artifact).map { "\(Output.plain(Output.path(artifact.url))) stays: \($0)" }
        }
        let heldBack = artifacts.compactMap { artifact in
            artifact.keptBecause.map { kept in
                let word = switch kept {
                case .heldBack(let heldBack): heldBack.rawValue
                case .installedPackages: "installedPackages"
                case .genericName: "genericName"
                case .changedRecently: "changedRecently"
                case .lastChangeNotKnown: "lastChangeNotKnown"
                case .lastChangeNotReadInTime: "lastChangeNotReadInTime"
                }
                return Cleanup.Report.Item(artifact.url, size: artifact.size, stays: word)
            }
        }
        guard !suggested.isEmpty else {
            if output.json {
                try Output.json(Cleanup.Report.nothingMoves(dryRun: removal.dryRun, items: heldBack))
            } else {
                Output.line("Nothing here is safe to suggest. See `peel projects`.")
            }
            staying.forEach(Output.note)
            return
        }
        let (source, sourceKey) = Self.source(of: suggested)
        let cleanup = Cleanup.of(
            suggested.map { (url: $0.url, size: $0.size) },
            source: source,
            sourceKey: sourceKey,
            tool: "projects",
            service: service
        )
        try await cleanup.run(
            question: "Move \(Output.count(cleanup.moving.count, "folder", "folders")) to the Trash?",
            notes: staying,
            dryRun: removal.dryRun,
            yes: removal.yes,
            json: output.json,
            heldBack: heldBack,
            using: service,
            recordingIn: log,
            refusals: refusals,
            move: { service, urls in
                // The question takes time, and work may have started in a project meanwhile.
                let changed = await ProjectArtifacts.changedSinceScan(suggested, among: artifacts)
                let linked = TrashService.refusingWhatChangedSinceTheScan(suggested)
                return await service.trash(urls, refusing: { linked($0) ?? changed[$0] })
            }
        )
    }

    /// How History names a removal: by its project when it moves from one, otherwise as build artifacts.
    static func source(of artifacts: [ProjectArtifact]) -> (source: String, sourceKey: String?) {
        let projects = Set(artifacts.map { PathPattern.comparablePath(of: $0.project) })
        guard projects.count == 1, let project = artifacts.first?.project else { return ("Build artifacts", "tool") }
        return (project.lastPathComponent, nil)
    }

    static func rows(for artifacts: [ProjectArtifact]) -> [[String]] {
        artifacts.map { [Output.size($0.size), Output.path($0.url), $0.tool ?? "tagged as a cache", note(for: $0)] }
    }

    /// Says in words why `artifact` is kept, or "suggested".
    static func note(for artifact: ProjectArtifact) -> String {
        reason(for: artifact).map { "\($0), kept" } ?? "suggested"
    }

    /// Why `artifact` isn't suggested, or nil when it is.
    static func reason(for artifact: ProjectArtifact) -> String? {
        switch artifact.keptBecause {
        case .heldBack(let heldBack): heldBack.summary
        case .installedPackages: "installed packages"
        case .genericName: "a common folder name"
        case .changedRecently: "changed in the last 7 days"
        case .lastChangeNotKnown: "too large to tell when it last changed"
        case .lastChangeNotReadInTime: "couldn't read in time when it last changed"
        case nil: nil
        }
    }
}

struct DuplicatesCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "duplicates",
        abstract: "Find folders and files with identical contents.",
        discussion: "Without folders, Peel scans Desktop, Documents, Downloads, Pictures, Movies, and Music. The first copy of each group is the one Peel suggests keeping. A copy in a folder that syncs to your other devices, such as iCloud Drive, is listed as one that stays and is never moved, and so is a copy with Finder tags, a Finder comment, or a resource fork the others lack. A copy that stays still holds the same contents, so every other copy in its group can go. A folder is a copy of another only when every file under it matches, so what a folder already speaks for isn't listed again on its own. A copy in a folder given with --keep stays too, and with it every other copy may go; such a folder, and a folder around it, is never offered whole."
    )

    @Argument(help: "Folders to scan.", completion: .directory)
    var folders: [String] = []

    @Option(
        help: ArgumentHelp(
            "A folder whose copies always stay. Peel looks in it too. Repeat it for more folders.", valueName: "folder"
        ),
        completion: .directory
    )
    var keep: [String] = []

    @Option(help: "Only files of this kind.")
    var kind: KindArgument?

    @Option(name: .customLong("min-size"), parsing: .unconditional, help: "Only files at least this large, and folders holding at least this much, like 500KB or 1.5GB, or 0 for every size. Without it, \(DuplicateScanOptions.defaultMinimumSize / 1_000)KB, as in the Peel app.")
    var minimumSize: ByteSize?

    @Flag(help: RemovalOptions.movesWhatPeelSuggests)
    var remove = false

    @OptionGroup var removal: RemovalOptions

    @OptionGroup var output: OutputOptions

    struct Record: Encodable {
        let size: Int64
        let reclaimableSize: Int64
        /// The copies that may move, the kept one first unless a copy in `stays` or `inKeptFolders` keeps the bytes.
        let files: [String]
        /// The copies that sync to other devices, listed and never moved.
        let synced: [String]
        /// The apps that sync those copies, each with its marker.
        let syncedBy: [SyncRecord]
        /// The copies with Finder tags, a Finder comment, or a resource fork the others lack, never moved.
        let stays: [String]
        /// The copies in a folder a developer tool or an app keeps and looks in by name, each with it, never moved.
        let keptByTools: [KeptRecord]
        /// The copies in a folder given with `--keep`, never moved.
        let inKeptFolders: [String]
        let cannotMove: [PathAndReason]
        /// The copies in /Users/Shared, which every account may use, never suggested.
        let shared: [String]
    }

    struct KeptRecord: Encodable {
        let path: String
        let tool: String
    }

    struct FolderRecord: Encodable {
        let size: Int64
        let reclaimableSize: Int64
        let fileCount: Int
        /// The folders that may move, the kept one first unless a copy in `cannotMove` keeps the bytes.
        let folders: [String]
        let cannotMove: [PathAndReason]
        /// The folders in /Users/Shared, which every account may use, never suggested.
        let shared: [String]
    }

    struct LeftOutRecord: Encodable {
        let groups: Int
        let reasons: [String]
        let keptBy: [String]
    }

    struct Found: Encodable {
        let folders: [FolderRecord]
        let files: [Record]
        let leftOut: LeftOutRecord
        let unreadableLocations: [String]
        /// Files the scan found and could not read, which it compared with nothing.
        let unreadFiles: [String]
        /// Chosen folders the scan didn't look in.
        let skippedLocations: [String]
        /// The same folders, each with why it wasn't looked in.
        let setAside: [PathAndReason]
    }

    struct PathAndReason: Encodable {
        let path: String
        let reason: String
    }

    /// Checks the folders here rather than in `run()`: only while it parses does ArgumentParser know which
    /// subcommand's usage to print. The finder needs no exclusions, since they don't decide what can be scanned.
    func validate() throws {
        try refuseEmptyPaths(folders + keep)
        try removal.validate(removing: remove, with: output)
        // One finder for every folder: each new finder resolves the home folder's links again.
        let finder = DuplicateFinder()
        // Each folder is read on a thread of its own: one on a network volume that stopped answering would hold the
        // command.
        let read = (folders + keep).map { argument in
            answeredInTime { () -> (url: URL, isAFolder: Bool, refusal: DuplicateFinder.Refusal?) in
                let url = URL(argument: argument)
                return isAFolder(url) ? (url, true, finder.refusal(of: url)) : (url, false, nil)
            } ?? (URL(filePath: (argument as NSString).expandingTildeInPath), true, .unreachable(.didNotAnswer))
        }
        let missing = read.filter { !$0.isAFolder }.map(\.url)
        guard missing.isEmpty else {
            throw ValidationError("\(missing.map(Output.path).joined(separator: ", ")): no such folder")
        }
        let rejected = read.compactMap { url, _, refusal in refusal.map { "\(Output.path(url)): \($0.summary)" } }
        guard rejected.isEmpty else {
            throw ValidationError(rejected.joined(separator: "\n"))
        }
    }

    /// Comparing reads files, so nothing is compared while the exclusions can't be read.
    static func refusal(for exclusions: Exclusions, savedAt url: URL) -> CommandFailure? {
        guard exclusions.isUnreadable else { return nil }
        return CommandFailure("Peel couldn't read your exclusions at \(Output.plain(url.path(percentEncoded: false))), so it compares nothing, since it would read what you asked it to leave alone. Open Peel and click Start Over in Settings > Exclusions." + exclusions.whyUnreadable.sentence)
    }

    func run() async throws {
        let store = ExclusionStore()
        let exclusions = await store.load()
        if let refusal = Self.refusal(for: exclusions, savedAt: store.url) { throw refusal }
        let finder = DuplicateFinder(exclusions: exclusions, digestMemory: DigestMemory())
        let urls = folders.isEmpty ? finder.defaultFolders : folders.map(URL.init(argument:))
        let scan = try await ProgressLine.reporting { show in
            try await finder.scan(options(for: urls)) { show(Self.progress($0)) }
        }
        if remove {
            Self.notes(for: scan).forEach(Output.note)
            return try await clean(scan, using: TrashService(exclusions: exclusions))
        }

        if output.json {
            try Output.json(Self.found(in: scan))
        } else if scan.groups.isEmpty, scan.folderGroups.isEmpty {
            Output.line(Self.nothingToMove(in: scan))
        } else {
            for group in scan.folderGroups {
                Output.line(Self.heading(for: group))
                Output.table(Self.rows(for: group), indent: "  ")
            }
            for group in scan.groups {
                Output.line(Self.heading(for: group))
                Output.table(Self.rows(for: group), indent: "  ")
            }
            Output.line("Total to free: \(Output.size(scan.reclaimableSize))")
        }
        Self.notes(for: scan).forEach(Output.note)
    }

    func options(for folders: [URL]) -> DuplicateScanOptions {
        var options = DuplicateScanOptions(folders: folders)
        options.keptFolders = keep.map(URL.init(argument:))
        if let kind { options.kind = kind.fileKind }
        if let minimumSize { options.minimumSize = minimumSize.bytes }
        return options
    }

    /// What the scan didn't look at, said on standard error whatever the output, so that an empty answer is not
    /// read as nothing being there.
    static func notes(for scan: DuplicateScan) -> [String] {
        var notes: [String] = []
        if !scan.unreadableLocations.isEmpty {
            notes.append(
                Output.unreadableNote(for: scan.unreadableLocations, needsFullDiskAccess: scan.needsFullDiskAccess)
            )
        }
        notes += scan.skippedLocations.map { "Peel didn't look in \(Output.path($0.url)): \($0.reason.summary)." }
        if !scan.unreadFiles.isEmpty {
            let files = scan.unreadFiles.map(Output.path).joined(separator: ", ")
            notes.append("Peel left out \(Output.count(scan.unreadFiles.count, "file", "files")) it could not read: \(files).")
        }
        let synced = scan.groups.reduce(0) { total, group in total + group.files.count { $0.heldBack == .inTheCloud } }
        if synced > 0 {
            notes.append("\(Output.count(synced, "copy syncs", "copies sync")) to your other devices, so Peel lists \(asCopies(synced)).")
            notes += keepers(of: scan.groups.flatMap(\.files)).compactMap(\.note)
        }
        let staying = scan.groups.reduce(0) { total, group in
            total + group.files.count { $0.heldBack == .keepsWhatTheOthersLack }
        }
        if staying > 0 {
            notes.append("\(Output.count(staying, "copy has", "copies have")) Finder tags, a Finder comment, or a resource fork the others lack, so Peel lists \(asCopies(staying)).")
        }
        let keptByTools = scan.groups.flatMap(\.files).filter { $0.heldBack == .holdsWhatAToolKeeps }
        if !keptByTools.isEmpty {
            let keepers = keptByTools.compactMap(\.keptBy?.name).reduce(into: [String]()) { names, name in
                if !names.contains(name) { names.append(name) }
            }
            notes.append("\(Output.count(keptByTools.count, "copy is", "copies are")) in a folder an app or a tool keeps and looks in by name (\(keepers.joined(separator: ", "))), so Peel lists \(asCopies(keptByTools.count)).")
        }
        let inKeptFolders = scan.groups.reduce(0) { total, group in
            total + group.files.count { $0.heldBack == .inAFolderYouKeep }
        }
        if inKeptFolders > 0 {
            notes.append("\(Output.count(inKeptFolders, "copy is", "copies are")) in a folder you keep, so Peel lists \(asCopies(inKeptFolders)).")
        }
        let copies = scan.folderGroups.flatMap(\.folders).map(\.heldBack) + scan.groups.flatMap(\.files).map(\.heldBack)
        for (reason, one, several) in whereCopiesStay {
            let count = copies.count { $0 == reason }
            guard count > 0 else { continue }
            notes.append("\(Output.count(count, one, several)), so Peel lists \(asCopies(count)).")
        }
        return notes + (scan.leftOut.map { [note(for: $0)] } ?? [])
    }

    private static func note(for leftOut: DuplicateScan.LeftOut) -> String {
        var others = leftOut.reasons
        let reasons: [(HoldBack, String)] = [
            (.holdsWhatAToolKeeps, "A copy stays where an app or a tool looks for it by name (\(leftOut.keepers.joined(separator: ", ")))."),
            (.inAFolderYouKeep, "A copy stays in a folder you keep."),
            (.inTheCloud, "A copy that syncs to your other devices stays."),
            (.keepsWhatTheOthersLack, "A copy with Finder tags, a Finder comment, or a resource fork the others lack stays."),
        ].filter { others.remove($0.0) != nil }
        return (["Left out: \(Output.count(leftOut.groups, "group", "groups")) in which every copy stays."]
            + reasons.map(\.1)
            + (others.isEmpty ? [] : ["A copy that nothing can move stays, such as one that is locked or on a disk that can only be read."]))
            .joined(separator: " ")
    }

    private static let whereCopiesStay: [(HoldBack, String, String)] = [
        (.locked, "copy is locked in Finder", "copies are locked in Finder"),
        (.inALockedFolder, "copy is in a folder locked in Finder", "copies are in a folder locked in Finder"),
        (.beyondTheHelper, "copy is where only an administrator can move it",
         "copies are where only an administrator can move them"),
        (.onAReadOnlyDisk, "copy is on a disk that can only be read", "copies are on a disk that can only be read"),
        (.onADiskWithoutATrash, "copy is on a network disk, where macOS keeps no Trash",
         "copies are on a network disk, where macOS keeps no Trash"),
    ]

    private static func cannotMove(_ copies: [(url: URL, heldBack: HoldBack?)]) -> [PathAndReason] {
        copies.compactMap { copy in
            guard let reason = copy.heldBack, reason.cannotLeaveItsFolder else { return nil }
            return PathAndReason(path: Output.path(copy.url), reason: reason.summary)
        }
    }

    private static func asCopies(_ count: Int) -> String {
        count == 1 ? "it as a copy that stays and never moves it" : "them as copies that stay and never moves them"
    }

    /// The apps that sync the copies held back for syncing through one, each marker once, in the order found.
    static func keepers(of files: [DuplicateFile]) -> [SyncKeeper] {
        files.filter { $0.heldBack == .inTheCloud }.compactMap(\.syncedBy).reduce(into: []) { keepers, keeper in
            if !keepers.contains(keeper) { keepers.append(keeper) }
        }
    }

    static func found(in scan: DuplicateScan) -> Found {
        Found(
            folders: scan.folderGroups.map { group in
                FolderRecord(
                    size: group.size,
                    reclaimableSize: group.reclaimableSize,
                    fileCount: group.fileCount,
                    folders: group.folders.filter { $0.heldBack == nil }.map { Output.path($0.url) },
                    cannotMove: cannotMove(group.folders.map { ($0.url, $0.heldBack) }),
                    shared: group.folders.filter(\.isSharedWithEveryone).map { Output.path($0.url) }
                )
            },
            files: scan.groups.map { group in
                Record(
                    size: group.size,
                    reclaimableSize: group.reclaimableSize,
                    files: group.movableFiles.map { Output.path($0.url) },
                    synced: group.files.filter { $0.heldBack == .inTheCloud }.map { Output.path($0.url) },
                    syncedBy: keepers(of: group.files).compactMap(\.record),
                    stays: group.files.filter { $0.heldBack == .keepsWhatTheOthersLack }.map { Output.path($0.url) },
                    keptByTools: group.files.filter { $0.heldBack == .holdsWhatAToolKeeps }.compactMap { file in
                        file.keptBy.map { KeptRecord(path: Output.path(file.url), tool: $0.name) }
                    },
                    inKeptFolders: group.files.filter { $0.heldBack == .inAFolderYouKeep }.map { Output.path($0.url) },
                    cannotMove: cannotMove(group.files.map { ($0.url, $0.heldBack) }),
                    shared: group.files.filter(\.isSharedWithEveryone).map { Output.path($0.url) }
                )
            },
            leftOut: LeftOutRecord(
                groups: scan.leftOut?.groups ?? 0, reasons: (scan.leftOut?.reasons ?? []).map(\.rawValue).sorted(),
                keptBy: scan.leftOut?.keepers ?? []
            ),
            unreadableLocations: scan.unreadableLocations.map(Output.path),
            unreadFiles: scan.unreadFiles.map(Output.path),
            skippedLocations: scan.skippedLocations.map { Output.path($0.url) },
            setAside: scan.skippedLocations.map { PathAndReason(path: Output.path($0.url), reason: $0.reason.summary) }
        )
    }

    /// The progress line for each step of the scan. The folders are compared by the files inside them, so both
    /// steps compare and read files.
    static func progress(_ report: DuplicateScanProgress) -> String {
        switch report {
        case .listing(let found): "Looking through folders: \(Output.number(found)) found"
        case .collecting(let found, let read):
            "Looking for files: \(Output.number(found)) found, looked at \(Output.count(read, "item", "items"))"
        case .comparing(let compared, let total): "Comparing files: \(Output.number(compared)) of \(Output.number(total))"
        case .verifying(let read, let total): "Reading contents: \(Output.size(read)) of \(Output.size(total))"
        }
    }

    static func heading(for group: DuplicateFolderGroup) -> String {
        "\(Output.count(group.folders.count, "copy", "copies")) of a folder of \(Output.count(group.fileCount, "file", "files")), \(Output.size(group.size)), \(Output.size(group.reclaimableSize)) to free"
    }

    static func heading(for group: DuplicateGroup) -> String {
        "\(Output.count(group.files.count, "copy", "copies")) of \(Output.size(group.size)), \(Output.size(group.reclaimableSize)) to free"
    }

    /// One row per copy of a file: one Peel never moves is marked "stays", the first that may move "keep", unless a
    /// copy that stays keeps the bytes and every other may go, and one in /Users/Shared, never suggested, "shared".
    static func rows(for group: DuplicateGroup) -> [[String]] {
        let kept = group.holdsACopyThatKeepsTheBytes ? nil : group.movableFiles.first?.url
        return group.files.map { file in
            let word = file.heldBack != nil ? "stays"
                : file.url == kept ? "keep" : file.isSharedWithEveryone ? "shared" : ""
            return [word, Output.path(file.url)]
        }
    }

    /// The copies that stay, as the JSON report of a removal says them: the one each group keeps, those held back,
    /// and those in /Users/Shared.
    static func heldBack(in scan: DuplicateScan) -> [Cleanup.Report.Item] {
        let folders = scan.folderGroups.flatMap { group in
            group.folders.enumerated().compactMap { index, folder in
                let word = folder.heldBack?.rawValue
                    ?? (index == 0 ? "keep" : folder.isSharedWithEveryone ? "sharedWithEveryone" : nil)
                return word.map {
                    Cleanup.Report.Item(folder.url, size: folder.reclaimableSize, stays: $0)
                }
            }
        }
        let files = scan.groups.flatMap { group in
            let kept = group.holdsACopyThatKeepsTheBytes ? nil : group.movableFiles.first?.url
            return group.files.compactMap { file in
                let word = file.heldBack?.rawValue
                    ?? (file.url == kept ? "keep" : file.isSharedWithEveryone ? "sharedWithEveryone" : nil)
                return word.map {
                    Cleanup.Report.Item(file.url, size: file.reclaimableSize, stays: $0)
                }
            }
        }
        return folders + files
    }

    /// "stays" for a folder nothing can move, "keep" for the first, "shared" for one in /Users/Shared.
    static func rows(for group: DuplicateFolderGroup) -> [[String]] {
        group.folders.enumerated().map { index, folder in
            let word = folder.heldBack != nil ? "stays"
                : index == 0 ? "keep" : folder.isSharedWithEveryone ? "shared" : ""
            return [word, Output.path(folder.url)]
        }
    }

    /// What `clean` says when there is nothing to move, and why.
    static func nothingToMove(in scan: DuplicateScan) -> String {
        switch scan.whyNothingMoves {
        case nil: scan.leftOut == nil ? "No duplicates found." : "No duplicates listed."
        case .everyOtherCopySyncs: "Nothing to move: every other copy syncs to your other devices."
        case .theOthersAreShared:
            "Nothing to move: the other copies are in /Users/Shared, which every account on this Mac may use, so Peel suggests none of them."
        case .theOthersStay: "Nothing to move: Peel keeps every other copy where it is."
        }
    }

    func clean(
        _ scan: DuplicateScan,
        using service: TrashService,
        recordingIn log: RemovalLog = RemovalLog(),
        refusals: RefusalLog = RefusalLog()
    ) async throws {
        let folders = scan.folderGroups.flatMap(\.suggestedFolders)
        let files = scan.groups.flatMap(\.suggestedFiles)
        let heldBack = Self.heldBack(in: scan)
        guard !folders.isEmpty || !files.isEmpty else {
            if output.json {
                try Output.json(Cleanup.Report.nothingMoves(dryRun: removal.dryRun, items: heldBack))
            } else {
                Output.line(Self.nothingToMove(in: scan))
            }
            return
        }
        // Where each group's kept copy is comes first, and the copies that sync, which stay: it is what the
        // decision rests on.
        let kept = scan.folderGroups.flatMap { group in Self.rows(for: group).filter { $0[0] != "" } }
            + scan.groups.flatMap { group in
                Self.rows(for: group).filter { $0[0] != "" }
            }
        if !output.json {
            Output.table(kept)
        }
        let cleanup = Cleanup.of(
            folders.map { (url: $0.url, size: $0.reclaimableSize) }
                + files.map { (url: $0.url, size: $0.reclaimableSize) },
            source: "Duplicates",
            sourceKey: "tool",
            tool: "duplicates",
            service: service
        )
        let moving = Set(cleanup.moving.map(\.url))
        var reading: DuplicateRemoval.Reading?
        try await cleanup.run(
            question: "Move \(Output.count(cleanup.moving.count, "copy", "copies")) to the Trash? One of each is always kept.",
            dryRun: removal.dryRun,
            yes: removal.yes,
            json: output.json,
            heldBack: heldBack,
            using: service,
            recordingIn: log,
            refusals: refusals,
            move: { service, _ in
                guard let reading else { return TrashResult() }
                return await DuplicateRemoval.trash(reading, using: service, correcting: DigestMemory())
            },
            // Before the move, so Ctrl-C still ends `peel` while it reads.
            checkingAgain: {
                reading = await ProgressLine.readingAgain {
                    await DuplicateRemoval.readAgain(
                        Set(files.map(\.url)).intersection(moving),
                        folders: Set(folders.map(\.url)).intersection(moving), from: scan
                    )
                }
            }
        )
    }
}

struct SearchCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "search",
        abstract: "Search the Spotlight index for files.",
        discussion: "Peel asks Spotlight, so it finds only what Spotlight indexes, and network volumes aren't searched. It lists files alone, not folders, apps, or documents Finder shows as one file but keeps as a folder, such as a GarageBand project or a sparse bundle disk image: yours first, then those an app keeps in a Library folder, each largest first, at most \(Output.number(FileSearch.maximumResults)), and it says how many it left out and why."
    )

    @Option(help: "Words in the file name, in any order.")
    var name: String?

    @Option(help: "The kind of file.")
    var kind: KindArgument?

    // A number is unconditional, or `-1` reads as an option and nothing says what is wrong with it.
    @Option(name: .customLong("min-size"), parsing: .unconditional, help: "Only files at least this large, like 500KB or 1.5GB.")
    var minimumSize: ByteSize?

    @Option(name: .customLong("older-than"), parsing: .unconditional, help: "Only files not modified in this many days.")
    var olderThan: Int?

    @Flag(help: "Search every disk on this Mac, not only your home folder. Network volumes aren't searched.")
    var everywhere = false

    @OptionGroup var output: OutputOptions

    private struct Record: Encodable {
        let path: String
        /// What moving the file would free.
        let size: Int64
        /// Its length, which `--min-size` reads.
        let length: Int64
        let modificationDate: Date
    }

    var criteria: FileSearchCriteria {
        var criteria = FileSearchCriteria()
        criteria.name = name ?? ""
        criteria.kind = kind?.fileKind ?? .any
        criteria.minimumSize = minimumSize?.bytes ?? 0
        criteria.unmodifiedDays = olderThan ?? 0
        criteria.scope = everywhere ? .computer : .home
        return criteria
    }

    func validate() throws {
        guard criteria.isSearchable else {
            throw ValidationError("Add --name, --kind, or --min-size to narrow the search.")
        }
        if let olderThan, olderThan < 0 {
            throw ValidationError("--older-than can't be negative.")
        }
    }

    func run() async throws {
        let results = await FileSearch.run(criteria, exclusions: UnreadableExclusions.load(listsEverything: false))
        guard results.didRun else {
            throw CommandFailure("Spotlight didn't answer, so Peel can't say what is on this Mac. Try the search again.")
        }
        guard !results.isNothingIndexed else {
            let unindexed = Output.list(results.unindexedDisks.map(Output.plain))
            throw CommandFailure("Spotlight isn't indexing \(unindexed), so Peel can't find anything there. To search a disk, remove it from System Settings > Spotlight > Search Privacy if it is listed there, or turn its indexing on with `sudo mdutil -i on` and its path.")
        }
        try report(results)
    }

    func report(_ results: FileSearchResults) throws {
        if output.json {
            try Output.json(
                results.files.map {
                    Record(
                        path: Output.path($0.url), size: $0.size, length: $0.length,
                        modificationDate: $0.modificationDate
                    )
                }
            )
        } else if results.files.isEmpty {
            Output.line(results.leftOut.isEmpty ? "No files found." : "No files listed.")
        } else {
            Output.table(
                results.files.map { [Self.size(of: $0), Output.day($0.modificationDate), Output.path($0.url)] }
            )
            if results.files.contains(where: \.freesLessThanItsLength) {
                Output.note("A size is what moving the file would free, which can be less than its length.")
            }
        }
        if results.isTruncated {
            Output.note("Only the first \(Output.number(FileSearch.maximumResults)) files are shown, yours before those an app keeps in a Library folder, each largest first. Narrow the search to see the rest.")
        }
        for reason in FileSearch.LeftOut.allCases {
            guard let count = results.leftOut[reason] else { continue }
            Output.note(Self.note(for: reason, count: count))
            if reason == .syncs { results.syncedBy.compactMap(\.note).forEach(Output.note) }
        }
        if results.needsFullDiskAccess {
            Output.note("Files in folders such as Documents may be missing here. " + Output.fullDiskAccessAdvice)
        }
        if !results.unindexedDisks.isEmpty {
            let unindexed = Output.list(results.unindexedDisks.map(Output.plain))
            Output.note("Spotlight isn't indexing \(unindexed), so nothing there was searched.")
        }
        if !results.staleDisks.isEmpty {
            let stale = Output.list(results.staleDisks.map(Output.plain))
            Output.note("Spotlight has stopped updating its index of \(stale), as it does when a disk is full, so files added or changed since may be missing.")
        }
    }

    /// What moving `file` would free, with its length beside it when that is more.
    static func size(of file: FoundFile) -> String {
        file.freesLessThanItsLength ? "\(Output.size(file.size)) of \(Output.size(file.length))" : Output.size(file.size)
    }

    private static func note(for reason: FileSearch.LeftOut, count: Int) -> String {
        let files = Output.count(count, "file", "files")
        return switch reason {
        case .syncs:
            "Left out: \(files) in iCloud or another place that syncs to your other devices. Peel never moves what syncs."
        case .excluded: "Left out: \(files) among what you excluded."
        case .exclusionsNotKnown:
            "Left out: \(files), since Peel can't check what it finds against your exclusions until it can read them."
        case .protected:
            "Left out: \(files) in places Peel never moves anything from, such as macOS itself, Mail, Messages, or a photo library."
        case .couldNotBeRead: "Left out: \(files) macOS didn't let Peel look at."
        }
    }
}
