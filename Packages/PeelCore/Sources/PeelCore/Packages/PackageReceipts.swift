public import Foundation
internal import PeelPrivileged
import Synchronization

public enum PackageReceipts {
    static let concurrentReceipts = 4

    /// Directories many packages install into; they never belong to a single package. The folders Peel searches in
    /// `/Library` come from `LibraryFolder` and `SearchEnvironment.systemCodeFolders`, so the two can't drift apart,
    /// with every folder on the way to one.
    static let sharedDirectories: Set<String> = {
        let searched = (LibraryFolder.local + LibraryFolder.plugIns).map { "/Library/" + $0.rawValue }
            + SearchEnvironment.systemCodeFolders.map { "/Library/" + $0 }
        return Set(searched + searched.flatMap(ProtectedObjects.ancestors(of:))).union(otherSharedDirectories)
    }()

    private static let otherSharedDirectories: Set<String> = [
        "/", "/Applications", "/Applications/Utilities", "/Library/ColorSync", "/Library/ColorSync/Profiles",
        "/Library/Extensions", "/Library/Fonts", "/Library/Frameworks", "/Library/Printers",
        "/Library/SystemExtensions", "/System", "/Users", "/Users/Shared", "/etc", "/opt", "/private", "/private/etc",
        "/private/tmp", "/private/var", "/tmp", "/usr", "/usr/local", "/usr/local/bin", "/usr/local/etc",
        "/usr/local/include", "/usr/local/lib", "/usr/local/libexec", "/usr/local/sbin", "/usr/local/share",
        "/usr/local/share/doc", "/usr/local/share/man", "/usr/local/share/man/man1", "/var",
    ]

    /// The same in a home folder, where a package installed for one account writes, each named from that folder.
    static let sharedInTheHome: Set<String> = {
        let searched = LibraryFolder.inTheUsersLibrary.map { "/Library/" + $0.rawValue }
        let alsoInAHome = otherSharedDirectories.filter { $0.hasPrefix("/Library/") || $0.hasPrefix("/Applications") }
        let own = ProtectedData.accountFolders.map { "/" + $0 }
        return Set(searched + searched.flatMap(ProtectedObjects.ancestors(of:)) + alsoInAHome + own + ["/"])
    }()

    /// The folders macOS makes on every Mac, which no package owns whatever its receipt lists, in lowercase.
    struct FoldersMacOSMakes: Sendable {
        /// From the root of the startup disk: those macOS's own receipt of the disk's data lists, each written as
        /// `installedPath(of:at:)` writes a receipt's path.
        let onTheDisk: Set<String>
        /// From a home folder: those a new home starts with, and the disk's Library folders, which a home's Library
        /// has too.
        let inAHome: Set<String>

        static let none = FoldersMacOSMakes(onTheDisk: [], inAHome: [])
    }

    static let dataTemplate = "com.apple.files.data-template"

    /// The folders macOS puts in a new home.
    static let homeTemplate = URL(filePath: "/System/Library/User Template/Non_localized", directoryHint: .isDirectory)

    /// Reads `FoldersMacOSMakes`, believing `pkgutil` only about the receipt macOS keeps of its own folders, as macOS
    /// writes it: on the startup disk, from its root. With no such answer, only the folders Peel names itself count.
    static func foldersMacOSMakes(pkgutil: Pkgutil, homeTemplate: URL = homeTemplate) async -> FoldersMacOSMakes {
        var onTheDisk: Set<String> = []
        if let (info, volume, _) = await description(of: dataTemplate, pkgutil: pkgutil),
           info["pkgid"] as? String == dataTemplate, volume.path(percentEncoded: false) == "/",
           info["install-location"] as? String == "/" {
            for folder in lines(of: await pkgutil(["--files", dataTemplate, "--only-dirs"])) {
                onTheDisk.insert(installedPath(of: folder, at: "/").lowercased())
            }
        }
        var inAHome = Set(onTheDisk.filter { PathComponents.isPath($0, atOrInside: "/library") })
        // By path, which names each entry from the template: by URL, the walk names it with the links resolved.
        let walk = FileManager.default.enumerator(atPath: homeTemplate.path(percentEncoded: false))
        while let relative = walk?.nextObject() as? String {
            guard walk?.fileAttributes?[.type] as? FileAttributeType == .typeDirectory else { continue }
            inAHome.insert(("/" + relative).lowercased())
        }
        return FoldersMacOSMakes(onTheDisk: onTheDisk, inAHome: inAHome)
    }

    /// Returns whether `receipt` is the installer receipt of the app whose bundle identifier is `identifier`:
    /// the identifier itself, or the identifier followed by `.`, `-`, or `_`. A shared prefix is not enough,
    /// so `com.adguard.mac.vpn-pkg` (AdGuard VPN) never proves `com.adguard.mac.adguard` (AdGuard), and
    /// `com.example.app2.pkg` never proves `com.example.app`. As in matching files, the identifier has to be a valid
    /// one, and three components long for a receipt that only begins with it: `com.microsoft` begins every Microsoft
    /// package's. Both arguments must be in lowercase.
    public static func proves(_ receipt: String, isThe identifier: String) -> Bool {
        guard Identifier.isValid(identifier) else { return false }
        guard receipt != identifier else { return true }
        return Identifier.componentCount(of: identifier) >= 3
            && [".", "-", "_"].contains { receipt.hasPrefix(identifier + $0) }
    }

    /// The identifier among `identifiers` whose app `receipt` belongs to: the longest that proves it, since a receipt
    /// named for one identifier and a separator can carry on into another app's (`…synth-fx.app.pkg` is Synth FX's,
    /// not Synth's). All in lowercase.
    public static func owner(of receipt: String, among identifiers: some Sequence<String>) -> String? {
        identifiers.filter { proves(receipt, isThe: $0) }.max { $0.count < $1.count }
    }

    /// Returns the identifiers of all installed packages, in lowercase, without reading each receipt. That is
    /// enough to find an app's own receipt and to tell whether a cask really belongs to an app.
    @concurrent
    public static func identifiers() async -> Set<String> {
        await identifiers(pkgutil: pkgutil)
    }

    static func identifiers(pkgutil: Pkgutil) async -> Set<String> {
        Set((packageList(in: await pkgutil(["--pkgs-plist"])) ?? []).map { $0.lowercased() })
    }

    /// Reads what `pkgutil --pkgs-plist` prints: an array of package identifiers. Nil for no answer, or an answer
    /// in any other form, which says nothing about what is installed.
    static func packageList(in answer: String?) -> [String]? {
        guard let answer else { return nil }
        return (try? PropertyListSerialization.propertyList(from: Data(answer.utf8), format: nil)) as? [String]
    }

    /// Nil when the tool could not be run, failed, or timed out: no answer is not "nothing installed".
    typealias Pkgutil = @Sendable ([String]) async -> String?

    /// What `pkgutil` answered during one preparation, each question asked once: an app's page asks about the app's
    /// receipts for its uninstall and for itself, and apps chosen together ask the same about what is inside a bundle.
    /// No answer is not kept.
    public final class Answers: Sendable {
        private let asking: Pkgutil
        private let known = Mutex<[[String]: String]>([:])

        public convenience init() {
            self.init(asking: PackageReceipts.pkgutil)
        }

        init(asking: @escaping Pkgutil) {
            self.asking = asking
        }

        func answer(_ arguments: [String]) async -> String? {
            if let answer = known.withLock({ $0[arguments] }) { return answer }
            let answer = await asking(arguments)
            if let answer { known.withLock { $0[arguments] = answer } }
            return answer
        }
    }

    /// `pkgutil` asked about what was installed for one account alone, which it knows by that account's home folder as
    /// the volume, and of which plain `pkgutil` says nothing.
    static func forAccount(home: URL, _ pkgutil: @escaping Pkgutil) -> Pkgutil {
        let volume = home.path(percentEncoded: false)
        return { await pkgutil(["--volume", volume] + $0) }
    }

    public static func list(exclusions: Exclusions = .none) async -> PackageScan {
        await list(exclusions: exclusions, pkgutil: pkgutil)
    }

    /// Lists every installed package except Apple's, sorted by identifier. `pkgutil` is a parameter so a test
    /// can say what is installed instead of asking the real tool.
    @concurrent
    static func list(
        exclusions: Exclusions,
        pkgutil: @escaping Pkgutil,
        environment: SearchEnvironment = .current,
        systemExtensions: @escaping AppExtensions.SystemExtensionsAnswer = AppExtensions.askingMacOS,
        teamOf: @escaping @Sendable (URL) -> String? = CodeSignature.teamIdentifier(at:),
        installedApps: (@Sendable () async -> [InstalledApp])? = nil
    ) async -> PackageScan {
        let removalGuard = RemovalGuard(environment: environment, exclusions: exclusions)
        let reach = HelperReach(environment: environment)
        let shared = sharedFolders(in: environment)
        let installed = AskedOnce(systemExtensions)
        let apps = AskedOnce {
            if let installedApps { return await installedApps() }
            return await AppCatalog.installedApps(in: await AppCatalog.directories(in: environment))
        }
        guard let packages = packageList(in: await pkgutil(["--pkgs-plist"])) else {
            return PackageScan(receipts: [], couldNotAsk: true)
        }
        let account = forAccount(home: environment.homeDirectory, pkgutil)
        let forTheAccount = packageList(in: await account(["--pkgs-plist"])) ?? []
        let macOS = await foldersMacOSMakes(pkgutil: pkgutil)
        let asked: [(identifier: String, volume: URL?, pkgutil: Pkgutil)] =
            packages.map { ($0, nil, pkgutil) } + forTheAccount.map { ($0, environment.homeDirectory, account) }

        typealias Read = (found: Found, signed: [SignedPart])
        let read: @Sendable ((identifier: String, volume: URL?, pkgutil: Pkgutil)) async -> Read = { package in
            let found = await Self.receipt(
                package.identifier,
                volume: package.volume,
                exclusions: exclusions,
                pkgutil: package.pkgutil,
                removalGuard: removalGuard,
                reach: reach,
                shared: shared,
                macOS: macOS,
                installed: installed,
                environment: environment,
                apps: { await apps.answer().map(\.url) }
            )
            return (found, Self.signedParts(of: found, teamOf: teamOf))
        }
        let found = await withTaskGroup(of: Read.self) { group in
            var pending = asked.filter { !$0.identifier.hasPrefix("com.apple.") }.makeIterator()
            var results: [Read] = []
            for _ in 0..<concurrentReceipts where !Task.isCancelled {
                guard let package = pending.next() else { break }
                group.addTask { await read(package) }
            }
            while let result = await group.next() {
                results.append(result)
                // A stopped scan starts no other package: each would ask `pkgutil` for nothing.
                if !Task.isCancelled, let package = pending.next() {
                    group.addTask { await read(package) }
                }
            }
            return results
        }
        let settled = await withMakersSteps(found, environment: environment, installedApps: apps)
        let history = InstallHistory.entries(onVolume: environment.rootDirectory)
        return PackageScan(
            receipts: heldBackWhereShared(settled)
                .map { receipt in
                    var named = receipt
                    named.name = history[receipt.identifier]?.name
                    named.productVersion = history[receipt.identifier]?.version
                    return named
                }
                .sorted { $0.identifier.localizedStandardCompare($1.identifier) == .orderedAscending }
        )
    }

    /// The receipts `found`, each naming the maker's step when its product left: the installed apps are read to tell.
    /// Every item of a product with no app is left to that step, since moving one would leave the rest behind, and so
    /// is each part of an agent or of an app that Peel never moves, whichever package put it there.
    private static func withMakersSteps(
        _ packages: [(found: Found, signed: [SignedPart])], environment: SearchEnvironment,
        installedApps: AskedOnce<[InstalledApp]>
    ) async -> [Found] {
        guard packages.contains(where: { !$0.signed.isEmpty }), !Task.isCancelled else { return packages.map(\.found) }
        let apps = await installedApps.answer()
        return packages.map { package in
            var found = package.found, receipt = found.receipt
            for part in package.signed {
                var rule = RemovedElsewhere.of(part: part.name, signedBy: part.team, installed: apps)
                if part.item == nil {
                    receipt.makersUninstaller = MakersUninstaller.ofWhatIsLeft(
                        team: part.team, part: part.name, installed: apps, home: environment.homeDirectory
                    )
                    if let step = receipt.makersUninstaller, step.productHasNoApp { rule = .byItsMaker(step) }
                }
                guard let rule else { continue }
                for index in receipt.items.indices where receipt.items[index].removedElsewhere == nil
                    && (part.item == nil || part.item == receipt.items[index].url) {
                    receipt.items[index].removedElsewhere = rule
                }
            }
            found.receipt = receipt
            return found
        }
    }

    /// A name a maker or an agent gives its parts, the package's own or the label of a job it wrote (`item`), with the
    /// team that signed what bears it, since a name is only what the package says.
    private struct SignedPart {
        let name: String
        let team: String
        var item: URL?
    }

    private static func signedParts(of found: Found, teamOf: (URL) -> String?) -> [SignedPart] {
        let jobs = found.receipt.items.compactMap { item -> (item: URL, label: String, program: URL)? in
            guard ["LaunchAgents", "LaunchDaemons"].contains(item.url.deletingLastPathComponent().lastPathComponent),
                  let job = JobDefinition(contentsOf: item.url), let program = job.program, program.hasPrefix("/")
            else { return nil }
            return (item.url, job.label, URL(filePath: program))
        }
        var parts: [SignedPart] = []
        let name = found.receipt.identifier, teams = RemovedElsewhere.teams(naming: name)
        if !teams.isEmpty {
            let programs = found.files.lazy.compactMap { file in found.installLocation.map { path(of: file, in: $0) } }
                .filter(isAProgram).prefix(programsReadForTheirTeam)
            // A package can hold only the files of its jobs, whose programs another one put there.
            let team = found.receipt.apps.lazy.compactMap(\.teamIdentifier).first(where: teams.contains)
                ?? programs.compactMap(teamOf).first(where: teams.contains)
                ?? jobs.lazy.map(\.program).compactMap(teamOf).first(where: teams.contains)
            if let team { parts.append(SignedPart(name: name, team: team)) }
        }
        for job in jobs {
            let teams = RemovedElsewhere.teams(naming: job.label)
            guard !teams.isEmpty, let team = teamOf(job.program), teams.contains(team) else { continue }
            parts.append(SignedPart(name: job.label, team: team, item: job.item))
        }
        return parts
    }

    private static let programsReadForTheirTeam = 16

    private static func isAProgram(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { return false }
        return info.st_mode & S_IFMT == S_IFREG && info.st_mode & 0o111 != 0 && info.st_size > 0
    }

    /// The receipts `found`, each item another package lists too held back in both. What a package adds inside a bundle
    /// another made, as the documentation of Python in its framework, is its own.
    private static func heldBackWhereShared(_ found: [Found]) -> [PackageReceipt] {
        var receipts = found.map(\.receipt)
        var places: [String: [(package: Int, item: Int)]] = [:]
        for (package, receipt) in receipts.enumerated() {
            for (index, item) in receipt.items.enumerated() {
                places[PathPattern.comparablePath(of: item.url).lowercased(), default: []].append((package, index))
            }
        }
        var listed: [Int: Set<String>] = [:]
        for (path, items) in places {
            for place in PathComponents.andTheFoldersAround(path) {
                for around in places[place, default: []] {
                    for item in items where item.package != around.package {
                        if place != path {
                            let lists = listed[around.package] ?? found[around.package].listed
                            listed[around.package] = lists
                            guard lists.contains(path) else { continue }
                        }
                        receipts[item.package].items[item.item].holdBack(.listedByAnotherPackage)
                        receipts[around.package].items[around.item].holdBack(.listedByAnotherPackage)
                    }
                }
            }
        }
        return receipts
    }

    /// Returns the receipts of the packages that installed `url`, asking `pkgutil` about that one path instead
    /// of listing every package.
    @concurrent
    public static func receipts(
        installing url: URL, exclusions: Exclusions = .none, answers: Answers = Answers()
    ) async -> [PackageReceipt] {
        await receipts(installing: url, exclusions: exclusions, pkgutil: answers.answer)
    }

    /// `pkgutil --file-info-plist` matches a path against the receipt's file list, which is relative to the
    /// package's install location: with the install location `Applications`, an app is found as `/Example.app`. So
    /// the leading folders are dropped one at a time until a package answers, and the answer counts only if that
    /// package really installed this path.
    @concurrent
    static func receipts(
        installing url: URL,
        exclusions: Exclusions,
        pkgutil: @escaping Pkgutil,
        environment: SearchEnvironment = .current,
        systemExtensions: @escaping AppExtensions.SystemExtensionsAnswer = AppExtensions.askingMacOS
    ) async -> [PackageReceipt] {
        let wanted = PathPattern.comparablePath(of: PathPattern.canonical(url))
        let home = environment.homeDirectory
        // A package installed for one account alone writes only in that account's home folder, and an account with
        // no package of its own has nothing to find.
        var asked: [(volume: URL?, pkgutil: Pkgutil)] = [(nil, pkgutil)]
        if PathComponents.isPath(wanted, inside: PathPattern.comparablePath(of: home)) {
            let account = forAccount(home: home, pkgutil)
            if !(await identifiers(pkgutil: account)).isEmpty { asked.append((home, account)) }
        }

        var receipts: [PackageReceipt] = []
        let removalGuard = RemovalGuard(environment: environment, exclusions: exclusions)
        let reach = HelperReach(environment: environment)
        let shared = sharedFolders(in: environment)
        let installed = AskedOnce(systemExtensions)
        var macOS: FoldersMacOSMakes?
        for domain in asked {
            let identifiers = await packages(listing: wanted, pkgutil: domain.pkgutil)
            for identifier in identifiers.sorted() where !Task.isCancelled {
                if macOS == nil { macOS = await foldersMacOSMakes(pkgutil: pkgutil) }
                let found = await receipt(
                    identifier,
                    volume: domain.volume,
                    exclusions: exclusions,
                    pkgutil: domain.pkgutil,
                    removalGuard: removalGuard,
                    reach: reach,
                    shared: shared,
                    macOS: macOS ?? .none,
                    installed: installed,
                    environment: environment,
                    apps: { [url] }
                )
                guard found.installs(wanted) else { continue }
                receipts.append(found.receipt)
            }
        }
        return receipts
    }

    /// The packages that wrote `app` and nothing outside it, the folders on the way to it aside. Once the app is gone,
    /// such a receipt describes nothing on the disk. A receipt lists its files relative to its install location, and
    /// they are compared name by name in that form, since most of them need not exist.
    static func receipts(writingOnly app: URL, pkgutil: Pkgutil) async -> [String] {
        let bundle = PathPattern.canonical(app)
        let identifiers = await packages(listing: PathPattern.comparablePath(of: bundle), pkgutil: pkgutil)
        let names = PathComponents.of(bundle.path(percentEncoded: false))
        var found: [String] = []
        for identifier in identifiers.sorted() where !Task.isCancelled {
            guard let listing = await listing(of: identifier, pkgutil: pkgutil, apps: { [app] }),
                  let files = listing.files
            else { continue }
            let location = PathComponents.of(PathPattern.canonical(listing.place).path(percentEncoded: false))
            guard names.starts(with: location) else { continue }
            let wanted = Array(names.dropFirst(location.count))
            let entries = files.map { PathComponents.of($0).filter { $0 != "." } }
            let isTheAppOrOnTheWay = { (entry: [String]) in entry.starts(with: wanted) || wanted.starts(with: entry) }
            // A package installed into the app itself lists only what is inside it, so it wrote the app and no more.
            if wanted.isEmpty || entries.contains(wanted), entries.allSatisfy(isTheAppOrOnTheWay) {
                found.append(identifier)
            }
        }
        return found
    }

    /// Whether the package left anything outside `app` that is still on the disk, of which the receipt is the only
    /// record. A package `pkgutil` doesn't describe counts as having left something, so its receipt stays.
    static func leftSomethingOutside(
        _ identifier: String, app: URL, accountHome: URL? = nil, macOS: FoldersMacOSMakes, pkgutil: Pkgutil
    ) async -> Bool {
        guard let listing = await listing(of: identifier, pkgutil: pkgutil, apps: { [app] }), listing.files != nil
        else { return true }
        let bundle = PathPattern.comparablePath(of: PathPattern.canonical(app))
        return topLevel(of: listing, accountHome: accountHome, macOS: macOS).onDisk
            .contains { !PathComponents.isPath(PathPattern.comparablePath(of: URL(filePath: $0)), atOrInside: bundle) }
    }

    /// Whether nothing the receipt of `identifier` lists is on the disk now, judged as a scan judges it. Nil when
    /// `pkgutil` can't describe or list the package.
    static func nothingLeftOnDisk(
        _ identifier: String, accountHome: URL?, macOS: FoldersMacOSMakes, pkgutil: Pkgutil
    ) async -> Bool? {
        guard let listing = await listing(of: identifier, pkgutil: pkgutil, apps: { [] }), listing.files != nil
        else { return nil }
        let found = topLevel(of: listing, accountHome: accountHome, macOS: macOS)
        return !isInstalledThroughScripts(listing, listsOnlySharedFolders: found.listsOnlySharedFolders)
            && found.onDisk.isEmpty
    }

    /// Whether a package's own files went where its scripts put them, so its receipt says nothing of where: it lists
    /// nothing, only folders every package shares, or a place they only passed through.
    private static func isInstalledThroughScripts(_ listing: Listing, listsOnlySharedFolders: Bool) -> Bool {
        listing.files?.isEmpty == true || !listing.isPlaceKnown || listsOnlySharedFolders
    }

    /// The packages whose receipts list the bundle at `path`, as `pkgutil` names them: it matches a path literally
    /// against each receipt's file list, which is relative to the package's install location.
    private static func packages(listing path: String, pkgutil: Pkgutil) async -> Set<String> {
        for asked in spellings(of: path) where !Task.isCancelled {
            let identifiers = Set(packageIdentifiers(in: await pkgutil(["--file-info-plist", asked])))
            if !identifiers.isEmpty { return identifiers }
        }
        // A package installed into a bundle lists only what is inside it, as `Contents/...`, like every package
        // installed that way, so only the one whose install location is this bundle counts.
        var inside: Set<String> = []
        for identifier in packageIdentifiers(in: await pkgutil(["--file-info-plist", "/Contents/Info.plist"]))
        where !Task.isCancelled {
            guard let location = await description(of: identifier, pkgutil: pkgutil)?.installLocation else { continue }
            if PathPattern.comparablePath(of: PathPattern.canonical(location)) == path { inside.insert(identifier) }
        }
        return inside
    }

    /// Returns `path`, then the same path with its leading folders dropped one at a time (`/a/b/c`, `/b/c`,
    /// `/c`), since a receipt lists what it installed relative to its install location. An app that was moved is
    /// also looked for in `/Applications`. Any of these can also match another package's file, so each answer is
    /// checked against what that package really installed.
    static func spellings(of path: String) -> [String] {
        let components = PathComponents.of(path)
        let suffixes = (0..<max(1, components.count)).map { "/" + components.dropFirst($0).joined(separator: "/") }
        guard let name = components.last, PathComponents.isNamedAsAnApp(name) else { return suffixes }
        let installed = "/Applications/" + name
        return suffixes.contains(installed) ? suffixes : suffixes + [installed]
    }

    /// Reads what `pkgutil --file-info-plist` prints: a `path-info` array with the `pkgid` of each package that
    /// lists the path. Apple's own packages are left out.
    static func packageIdentifiers(in answer: String?) -> [String] {
        installers(in: answer).filter { !$0.hasPrefix("com.apple.") }
    }

    private static func installers(in answer: String?) -> [String] {
        guard let answer,
              let plist = try? PropertyListSerialization.propertyList(from: Data(answer.utf8), format: nil),
              let packages = (plist as? [String: Any])?["path-info"] as? [[String: Any]] else { return [] }
        return packages.compactMap { $0["pkgid"] as? String }
    }

    /// Whether one of Apple's packages installed `url`: a receipt of macOS or of one of Apple's tools lists it, and
    /// that package installs at the root, the only place where the path a receipt lists is the path asked about.
    @concurrent
    public static func isInstalledByApple(_ url: URL) async -> Bool {
        await isInstalledByApple(url, pkgutil: pkgutil)
    }

    static func isInstalledByApple(_ url: URL, pkgutil: Pkgutil) async -> Bool {
        let path = PathPattern.comparablePath(of: PathPattern.canonical(url))
        let apples = installers(in: await pkgutil(["--file-info-plist", path])).filter { $0.hasPrefix("com.apple.") }
        for identifier in apples.sorted() where !Task.isCancelled {
            guard let installLocation = await description(of: identifier, pkgutil: pkgutil)?.installLocation else {
                continue
            }
            if PathPattern.comparablePath(of: installLocation) == "/" { return true }
        }
        return false
    }

    /// A receipt and everything it lists, so `installs(_:)` can tell whether it installed a path.
    struct Found {
        var receipt: PackageReceipt
        let files: [String]
        /// Where the package put what it lists. One installed into a bundle, an app's own folder, made that bundle.
        var installLocation: URL?

        /// Where everything it lists is, in lowercase.
        var listed: Set<String> {
            guard let root = installLocation?.path(percentEncoded: false) else { return [] }
            return Set(files.map { installedPath(of: $0, at: root).lowercased() })
        }

        func installs(_ path: String) -> Bool {
            guard let installLocation, !files.isEmpty else { return false }
            let comparable = { PathPattern.comparablePath(of: PathPattern.canonical(URL(filePath: $0))) }
            let name = (path as NSString).lastPathComponent.lowercased()
            // The kernel names a line otherwise only when it is a link or one of a file's several names.
            let lists = files.contains { file in
                let full = PackageReceipts.path(of: file, in: installLocation).path(percentEncoded: false)
                guard (full as NSString).lastPathComponent.lowercased() == name || mayBeNamedOtherwise(full) else {
                    return false
                }
                return comparable(full) == path
            }
            return lists || comparable(installLocation.path(percentEncoded: false)) == path
        }

        private func mayBeNamedOtherwise(_ path: String) -> Bool {
            var info = stat()
            guard lstat(path, &info) == 0 else { return false }
            let kind = info.st_mode & S_IFMT
            return kind == S_IFLNK || kind == S_IFREG && info.st_nlink > 1
        }
    }

    private static func receipt(
        _ identifier: String,
        volume askedVolume: URL? = nil,
        exclusions: Exclusions = .none,
        pkgutil: Pkgutil,
        removalGuard: RemovalGuard,
        reach: HelperReach,
        shared: [String],
        macOS: FoldersMacOSMakes,
        installed: AskedOnce<[AppExtension]?>,
        environment: SearchEnvironment,
        apps installedApps: () async -> [URL]
    ) async -> Found {
        guard let listing = await listing(of: identifier, pkgutil: pkgutil, apps: installedApps) else {
            // `pkgutil` named the package but did not describe it. It stays listed, with what it installed unknown,
            // rather than vanishing from the page.
            let unknown = PackageReceipt(
                identifier: identifier,
                version: nil,
                installDate: nil,
                volume: askedVolume ?? URL(filePath: "/", directoryHint: .isDirectory),
                items: [], nothingLeftOnDisk: false, isFileListKnown: false
            )
            return Found(receipt: unknown, files: [])
        }

        let info = listing.info, volume = listing.volume, files = listing.files ?? []
        let installLocation = listing.place
        let found = topLevel(of: listing, accountHome: askedVolume, macOS: macOS)
        let throughScripts = isInstalledThroughScripts(listing, listsOnlySharedFolders: found.listsOnlySharedFolders)
        // An app's own rules reach the rest of its package, as they reach its files on its page, and a folder an app
        // sits in moves that app too. What else a folder holds isn't this package's, even when the folder is.
        let listedApps = appsListed(in: files, at: installLocation.path(percentEncoded: false))
        let inspected = { (offered: [String]) in
            offered.flatMap { appPaths(in: $0, listed: listedApps) }
                .compactMap { AppInspector.inspect(URL(filePath: PathPattern.located($0) ?? $0)) }
        }
        let apps = inspected(found.offered)
        let ownApps = found.othersFilled.isEmpty
            ? apps : inspected(found.offered.filter { !found.othersFilled.contains($0) })
        var removedApps: [String: RemovedElsewhere] = [:]
        for app in apps {
            let carried = await AppExtensions.installed(carriedBy: app) { await installed.answer() }
            let removed = RemovedElsewhere.of(app, installedSystemExtensions: carried)
            removedApps[PathPattern.comparablePath(of: app.url)] = removed
        }
        let rule = { (app: InstalledApp) in removedApps[PathPattern.comparablePath(of: app.url)] }
        let removedWithItsApp = ownApps.lazy.compactMap(rule).first
        var uninstallers: [UninstallsItself] = []
        for app in apps {
            if let uninstaller = await UninstallsItself.of(app, environment: environment) {
                uninstallers.append(uninstaller)
            }
        }
        let uninstaller = uninstallers.first
        let homebrews = MakersUninstaller.ofHomebrew(
            installedBy: identifier, in: installLocation, environment: environment
        )
        var items: [PackageReceipt.Item] = []
        var seen: Set<String> = []
        for path in found.offered {
            // `located` resolves the folders on the way but not the last component: when a receipt lists a
            // link, the item is the link itself, not what it leads to.
            let url = URL(filePath: PathPattern.located(path) ?? path)
            guard !exclusions.excludes(url), seen.insert(PathPattern.comparablePath(of: url)).inserted else { continue }
            let parent = ParentAccess(url.deletingLastPathComponent())
            let requiresPrivileges = parent.requiresPrivileges(toRemove: url)
            let contents = await FileSize.contents(of: url)
            let place = PathPattern.comparablePath(of: url)
            let isShared = shared.contains { PathComponents.isPath(place, atOrInside: $0) }
            let isFilledByOthers = found.othersFilled.contains(path)
            let app = apps.first { PathComponents.isPath(PathPattern.comparablePath(of: $0.url), atOrInside: place) }
            let seen = uninstaller?.holdBack(for: url)
                ?? KeptOnlyHere.reason(
                    for: url.path(percentEncoded: false), home: environment.homeDirectory.path(percentEncoded: false),
                    root: volume.path(percentEncoded: false)
                ) ?? HoldBack.seen(in: contents) ?? contents.flatMap(KeptOnlyHere.reason(seenIn:))
                ?? (isShared ? .sharedWithEveryone : nil) ?? (isFilledByOthers ? .holdsWhatOthersPut : nil)
            let heldBack: HoldBack? = if SignInPlugIns.isOne(url, root: volume) {
                .signInPlugIn
            } else if parent.isOnAReadOnlyDisk {
                .onAReadOnlyDisk
            } else if requiresPrivileges && reach.isBeyond(url) {
                .beyondTheHelper
            } else {
                seen
            }
            items.append(PackageReceipt.Item(
                url: url,
                size: contents.flatMap { $0.couldNotBeRead ? nil : $0.size },
                requiresPrivileges: requiresPrivileges,
                refusal: removalGuard.refusal(of: url),
                heldBack: heldBack,
                alsoHeldBack: heldBack == .beyondTheHelper ? seen : nil,
                removedElsewhere: url.isNamedAsAnApp
                    ? removedApps[place]
                    : apps.lazy.filter { PathComponents.isPath(PathPattern.comparablePath(of: $0.url), inside: place) }
                        .compactMap(rule).first ?? removedWithItsApp ?? homebrews.map(RemovedElsewhere.byItsMaker),
                uninstallsItself: uninstallers.first {
                    PathComponents.isPath(PathPattern.comparablePath(of: $0.app.url), atOrInside: place)
                },
                app: app,
                leftInTheSystem: app.flatMap { LeftInTheSystem.of($0, environment: environment) },
                commandToRunFirst: app.flatMap { CommandToRunFirst.of($0, environment: environment) }
            ))
        }

        return Found(
            receipt: PackageReceipt(
                identifier: identifier,
                version: info["pkg-version"] as? String,
                installDate: (info["install-time"] as? Int).map { Date(timeIntervalSince1970: TimeInterval($0)) },
                volume: volume,
                items: items,
                // Judged from the disk: `items` leaves out what is excluded or protected, even while it is there.
                nothingLeftOnDisk: listing.files != nil && !throughScripts && found.onDisk.isEmpty,
                isFileListKnown: listing.files != nil,
                installedThroughItsScripts: throughScripts,
                apps: ownApps,
                makersUninstaller: homebrews
            ),
            files: files,
            installLocation: installLocation
        )
    }

    /// What `pkgutil --pkg-info-plist` says of a package, with the volume and the folder its file list is relative to.
    private static func description(
        of identifier: String,
        pkgutil: Pkgutil
    ) async -> (info: [String: Any], volume: URL, installLocation: URL)? {
        guard
            let data = await pkgutil(["--pkg-info-plist", identifier])?.data(using: .utf8),
            let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        let volume = URL(filePath: info["volume"] as? String ?? "/", directoryHint: .isDirectory)
        let location = info["install-location"] as? String ?? ""
        return (info, volume, volume.appending(path: location, directoryHint: .isDirectory))
    }

    /// What a package lists, and the folder its lines are relative to.
    private struct Listing {
        let info: [String: Any]
        let volume: URL
        /// Nil when `pkgutil` doesn't list them.
        let files: [String]?
        let place: URL
        /// False when the files only passed through `place`, and nothing says where they went from there.
        let isPlaceKnown: Bool
    }

    /// What `identifier` lists and where that is. `apps` are the ones it may have installed, asked for only when the
    /// app it lists isn't where its receipt says, or only passed through there.
    private static func listing(
        of identifier: String, onlyFolders: Bool = false, pkgutil: Pkgutil, apps: () async -> [URL]
    ) async -> Listing? {
        guard let (info, volume, place) = await description(of: identifier, pkgutil: pkgutil) else { return nil }
        let files = await pkgutil(["--files", identifier] + (onlyFolders ? ["--only-dirs"] : [])).map(lines)
        let location = PathComponents.of(info["install-location"] as? String ?? "").filter { $0 != "." }
        let isPassedThrough = isTemporary(location) || isInACache(location)
        if let listed = files.flatMap(ListedApp.init),
           isPassedThrough || path(of: listed.path, in: place).isMissing,
           let app = await apps().first(where: listed.isAt) {
            return Listing(
                info: info, volume: volume, files: listed.files, place: app.deletingLastPathComponent(),
                isPlaceKnown: true
            )
        }
        let isStillThere = { isInACache(location) && files?.contains { path(of: $0, in: place).isThere } == true }
        return Listing(
            info: info, volume: volume, files: files, place: place, isPlaceKnown: !isPassedThrough || isStillThere()
        )
    }

    /// The app a package lists when it lists nothing outside it but the folders on the way.
    private struct ListedApp {
        /// Where the list has it.
        let path: String
        /// What the list has of it, from the folder it is in.
        let files: [String]
        private let name: String

        init?(_ files: [String]) {
            let entries = files.map { PathComponents.of($0).filter { $0 != "." } }.filter { !$0.isEmpty }
            guard let app = entries.filter({ $0.last.map(PathComponents.isNamedAsAnApp) == true })
                .min(by: { $0.count < $1.count }), let name = app.last,
                entries.allSatisfy({ $0.starts(with: app) || app.starts(with: $0) })
            else { return nil }
            self.name = name
            path = app.joined(separator: "/")
            self.files = entries.filter { $0.starts(with: app) }
                .map { $0.dropFirst(app.count - 1).joined(separator: "/") }
        }

        /// Whether `app` is the one listed: it has its name and holds every folder of the list. The files prove less,
        /// since an update also lists patches its scripts use and never put in the app.
        func isAt(_ app: URL) -> Bool {
            let folders = Set(files.map { ($0 as NSString).deletingLastPathComponent }).subtracting([""])
            return app.lastPathComponent.caseInsensitiveCompare(name) == .orderedSame && folders.count > 1
                && folders.allSatisfy { app.deletingLastPathComponent().appending(path: $0).isRealFolder }
        }
    }

    /// Whether an install location, relative to its volume, is one of the temporary folders an installer's scripts move
    /// files out of.
    private static func isTemporary(_ location: [String]) -> Bool {
        let place = location.first == "private" ? Array(location.dropFirst()) : location
        return place.first == "tmp" || (place.first == "var" && ["tmp", "folders"].contains(place.dropFirst().first))
    }

    /// Whether it is in a cache, where Microsoft AutoUpdate installs into a copy of an app that it then puts back.
    private static func isInACache(_ location: [String]) -> Bool {
        zip(location, location.dropFirst()).contains { $0 == ("Library", "Caches") }
    }

    private static func path(of file: String, in installLocation: URL) -> URL {
        installLocation.appending(path: file.hasPrefix("./") ? String(file.dropFirst(2)) : file)
    }

    /// The installed packages `patterns` name, found as Homebrew finds them for the `pkgutil` entries of a cask:
    /// `pkgutil --pkgs=` matches each pattern against whole identifiers.
    static func packages(matching patterns: [String], pkgutil: Pkgutil) async -> Set<String> {
        var identifiers: Set<String> = []
        for pattern in patterns {
            identifiers.formUnion(lines(of: await pkgutil(["--pkgs=\(pattern)"])))
        }
        return identifiers
    }

    /// Where the packages of `identifiers` put apps, of which `installedApps` are on this Mac.
    static func apps(
        installedBy identifiers: Set<String>, pkgutil: Pkgutil, installedApps: () async -> [URL]
    ) async -> [String] {
        var apps: Set<String> = []
        for identifier in identifiers where !Task.isCancelled {
            guard let listing = await listing(
                of: identifier, onlyFolders: true, pkgutil: pkgutil, apps: installedApps
            ) else { continue }
            for folder in listing.files ?? [] {
                let app = path(of: folder, in: listing.place)
                if app.isNamedAsAnApp { apps.insert(PathPattern.comparablePath(of: app)) }
            }
        }
        return apps.sorted()
    }

    private static func lines(of answer: String?) -> [String] {
        (answer ?? "").split(whereSeparator: \.isNewline).map(String.init)
    }

    /// The folders every account on the Mac uses, `/Users/Shared`, spelled to be compared.
    private static func sharedFolders(in environment: SearchEnvironment) -> [String] {
        environment.locations.filter { $0.kind == .sharedFolder }.map { PathPattern.comparablePath(of: $0.url) }
    }

    /// How many levels deep the search goes into a folder that also holds files this package did not install.
    private static let deepestDescent = 6

    /// How many parts of a folder are listed on their own. A folder with more stays one item: nobody reads through
    /// hundreds of rows, and each is measured.
    private static let mostParts = 50

    /// Where `file`, as a receipt lists it, is for a package installed at `root`. `standardizingPath` writes `/etc` for
    /// `/private/etc` while that path is on the disk, so whatever a receipt's path is compared with is written so too.
    static func installedPath(of file: String, at root: String) -> String {
        let relative = file.hasPrefix("./") ? String(file.dropFirst(2)) : file
        return ((root as NSString).appendingPathComponent(relative) as NSString).standardizingPath
    }

    /// The part of `listing` that is on the disk. In a place its files passed through, only what can be seen is there.
    private static func topLevel(
        of listing: Listing, accountHome: URL?, macOS: FoldersMacOSMakes
    ) -> (onDisk: [String], offered: [String], othersFilled: Set<String>, listsOnlySharedFolders: Bool) {
        topLevel(
            files: listing.files ?? [], installLocation: listing.place.path(percentEncoded: false),
            volume: listing.volume.path(percentEncoded: false),
            accountHome: accountHome?.path(percentEncoded: false), macOS: macOS,
            exists: { listing.isPlaceKnown ? !URL(filePath: $0).isMissing : URL(filePath: $0).isThere }
        )
    }

    /// Returns the outermost existing paths that are this package's own, never a shared directory such as
    /// `/Library`. `onDisk` holds all of them, and a path this account can't reach is not gone. `offered` leaves out
    /// protected data (`ProtectedData.refuses`), which Peel never lists at all. `othersFilled` holds the folders
    /// offered whole that hold what something besides this package put there. `accountHome` is the home folder of the
    /// account a package was installed for alone, where the folders every package shares are those of a home.
    /// `listsOnlySharedFolders` is true when every line names the install location or such a folder.
    static func topLevel(
        files: [String],
        installLocation: String,
        volume: String = "/",
        accountHome: String? = nil,
        macOS: FoldersMacOSMakes = .none,
        home: String = URL.homeDirectory.path(percentEncoded: false),
        namesInside: (String) -> [String]? = PackageReceipts.namesInside,
        exists: (String) -> Bool = { !URL(filePath: $0).isMissing }
    ) -> (onDisk: [String], offered: [String], othersFilled: Set<String>, listsOnlySharedFolders: Bool) {
        let root = (installLocation as NSString).standardizingPath
        let paths = files.map { installedPath(of: $0, at: root) }
        let listed = Set(paths)
        // A Mac disk is case-insensitive unless formatted otherwise, so `library/...` in a receipt is `/Library`.
        let shared = Set(sharedDirectories.map { $0.lowercased() }).union(macOS.onTheDisk)
        let sharedAtHome = Set(sharedInTheHome.map { $0.lowercased() }).union(macOS.inAHome)
        let accountFolder = accountHome.map { ($0 as NSString).standardizingPath.lowercased() }
        let disk = (volume as NSString).standardizingPath.lowercased()
        let isSharedWhenLowered = { (path: String) in
            guard let accountFolder, path == accountFolder || path.hasPrefix(accountFolder + "/") else {
                return path == disk || shared.contains(path)
            }
            return sharedAtHome.contains(path == accountFolder ? "/" : String(path.dropFirst(accountFolder.count)))
        }
        let isShared = { (path: String) in isSharedWhenLowered(path.lowercased()) }
        let lowered = paths.map { $0.lowercased() }
        let folded = Set(lowered)
        // A package can be built with a bundle as its install location, an app's own folder, and lists only what is
        // inside it. The bundle is one item when the package made it.
        if !isShared(root), isBundle(root, exists: exists), made(root, listed: folded, namesInside: namesInside) {
            return ([root], ProtectedData.refuses(root, home: home) ? [] : [root], [], false)
        }

        let outermost = Set(zip(paths, lowered).filter { path, lowered in
            guard !isSharedWhenLowered(lowered), path != root else { return false }
            let parent = (path as NSString).deletingLastPathComponent
            return parent == root || isSharedWhenLowered((lowered as NSString).deletingLastPathComponent)
                || !listed.contains(parent)
        }.map(\.0))
        .filter(exists)

        var othersFilled: Set<String> = []
        func parts(of path: String) -> [String] {
            onlyWhatThisPackageWrote(
                path, listed: folded, namesInside: namesInside, exists: exists, othersFilled: &othersFilled
            )
        }
        var onDisk = outermost.flatMap(parts).sorted()
        // A receipt never lists the folder its package was installed into, which is one item for the same reasons.
        if !onDisk.isEmpty, !isShared(root), onDisk.count > mostParts || isARepository(namesInside(root) ?? []) {
            if parts(of: root) != [root] { othersFilled.insert(root) }
            onDisk = [root]
        }
        let onlyShared = !paths.isEmpty
            && zip(paths, lowered).allSatisfy { path, lowered in path == root || isSharedWhenLowered(lowered) }
        return (onDisk, onDisk.filter { !ProtectedData.refuses($0, home: home) }, othersFilled, onlyShared)
    }

    private static func isARepository(_ names: [String]) -> Bool {
        !FileSize.repositoryMarkers.isDisjoint(with: names)
    }

    /// Returns `path` when this package installed everything inside it, at any depth, and otherwise the parts
    /// inside it that the package did install, so a vendor folder that two of its products share is never offered
    /// whole. A repository, whose tool changes its files without a receipt, and a folder that would fall into too many
    /// parts stay one item, in `othersFilled`. A bundle the package made is one item: an app that updated itself does
    /// not match its receipt file by file. In a bundle something else made, only what the package wrote there is.
    /// `listed` holds the package's paths in lowercase.
    static func onlyWhatThisPackageWrote(
        _ path: String,
        listed: Set<String>,
        namesInside: (String) -> [String]?,
        exists: (String) -> Bool,
        depth: Int = 0,
        othersFilled: inout Set<String>
    ) -> [String] {
        guard let names = namesInside(path),
              !isBundle(path, exists: exists) || !made(path, listed: listed, namesInside: namesInside)
        else { return [path] }
        let inside = names.map { (path as NSString).appendingPathComponent($0) }
        let own = inside.filter { listed.contains($0.lowercased()) }
        let isAllOwn = own.count == inside.count, isARepository = isARepository(names)
        var parts: [String] = []
        if isAllOwn || !isARepository && own.count <= mostParts && depth < deepestDescent {
            parts = own.flatMap {
                onlyWhatThisPackageWrote(
                    $0, listed: listed, namesInside: namesInside, exists: exists,
                    depth: isAllOwn ? depth : depth + 1, othersFilled: &othersFilled
                )
            }
            if isAllOwn, parts == own, !own.contains(where: othersFilled.contains) { return [path] }
        }
        // The folder is still the only thing this receipt can name, and what else is in it is not this package's.
        guard !parts.isEmpty, parts.count <= mostParts, !isARepository else {
            othersFilled.insert(path)
            return [path]
        }
        return parts
    }

    /// `path` when it is an app, or else the apps a level or two inside it, as far as the guard looks for an excluded
    /// one, and those the receipt lists deeper. An app inside another bundle is that bundle's own.
    static func appPaths(in path: String, listed: [String] = []) -> [String] {
        let exists = { (path: String) in URL(filePath: path).isThere }
        guard !PathComponents.isNamedAsAnApp(path) else { return [path] }
        guard !isBundle(path, exists: exists), let names = namesInside(path) else { return [] }
        let near = names.sorted().flatMap { name -> [String] in
            let inside = (path as NSString).appendingPathComponent(name)
            if PathComponents.isNamedAsAnApp(inside) { return URL(filePath: inside).isRealFolder ? [inside] : [] }
            guard !isBundle(inside, exists: exists) else { return [] }
            return (namesInside(inside) ?? []).sorted().map { (inside as NSString).appendingPathComponent($0) }
                .filter { PathComponents.isNamedAsAnApp($0) && URL(filePath: $0).isRealFolder }
        }
        return near + listed.filter { app in
            guard PathComponents.isPath(app, inside: path), URL(filePath: app).isRealFolder,
                  !near.contains(where: { $0.caseInsensitiveCompare(app) == .orderedSame })
            else {
                return false
            }
            var folder = (app as NSString).deletingLastPathComponent
            while folder.count > path.count {
                if isBundle(folder, exists: exists) { return false }
                folder = (folder as NSString).deletingLastPathComponent
            }
            return true
        }
    }

    /// The outermost apps whose `Info.plist` a receipt lists, for a package installed at `root`.
    private static func appsListed(in files: [String], at root: String) -> [String] {
        Set(files.lazy.filter { $0.hasSuffix(".app/Contents/Info.plist") }.compactMap { file in
            PathComponents.outermostApp(of: installedPath(of: file, at: root))
        }).sorted()
    }

    /// What is inside a folder, or nil for a file or a link, which is one item whatever it leads to.
    static func namesInside(_ path: String) -> [String]? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        return try? FileManager.default.contentsOfDirectory(atPath: path)
    }

    /// Whether the package made `bundle`, rather than writing only inside it: its receipt lists the bundle's own
    /// `Info.plist`, or a framework's `Resources` link, which `pkgutil` lists as one line with nothing through it, and
    /// every version a framework holds.
    private static func made(_ bundle: String, listed: Set<String>, namesInside: (String) -> [String]?) -> Bool {
        let inside = { (bundle as NSString).appendingPathComponent($0) }
        let lists = { listed.contains(inside($0).lowercased()) }
        guard lists("Contents/Info.plist") || lists("Resources/Info.plist")
            || lists("Resources") && namesInside(inside("Resources")) == nil
        else { return false }
        return (namesInside(inside("Versions")) ?? []).map { "Versions/\($0)" }
            .allSatisfy { lists($0) || namesInside(inside($0)) == nil }
    }

    /// A folder with an extension and an `Info.plist` in `Contents`, or in `Resources` for a framework or for one of
    /// its versions. A dot alone is no bundle: `Logitech.localized` is a plain folder.
    private static func isBundle(_ path: String, exists: (String) -> Bool) -> Bool {
        let versions = (path as NSString).deletingLastPathComponent as NSString
        let isAVersion = versions.lastPathComponent == "Versions"
            && (versions.deletingLastPathComponent as NSString).pathExtension == "framework"
        guard !(path as NSString).pathExtension.isEmpty || isAVersion else { return false }
        return ["Contents/Info.plist", "Resources/Info.plist"].contains {
            exists((path as NSString).appendingPathComponent($0))
        }
    }

    /// A tool that could not be run, or that failed, says nothing about what is installed.
    static func pkgutil(_ arguments: [String]) async -> String? {
        guard case .success(let output) = await Subprocess.run("/usr/sbin/pkgutil", arguments, timeout: 30) else { return nil }
        return output.status == 0 ? output.text : nil
    }
}

/// What a scan asks at most once, and only when it needs it, such as which system extensions macOS has installed.
/// Stopping the scan stops the question.
actor AskedOnce<Answer: Sendable> {
    private let asking: @Sendable () async -> Answer
    private var asked: Task<Answer, Never>?

    init(_ asking: @escaping @Sendable () async -> Answer) {
        self.asking = asking
    }

    func answer() async -> Answer {
        let task = asked ?? Task { [asking] in await asking() }
        asked = task
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }
}
