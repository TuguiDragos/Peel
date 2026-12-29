public import Foundation
internal import PeelPrivileged
import Synchronization

public struct HomebrewPackage: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, Hashable {
        case formula
        case cask

        /// Whether upgrading or uninstalling a package of this kind replaces or removes an app, which needs Peel's App
        /// Management. A formula stays in Homebrew's own folders.
        public var changesApps: Bool {
            self == .cask
        }

        public var option: String {
            self == .cask ? "--cask" : "--formula"
        }
    }

    public let name: String
    /// The name with its tap in front (`hashicorp/tap/terraform`) for a package that is not Homebrew's own,
    /// which is the only name that installs it again. The short name otherwise.
    public let fullName: String
    public let kind: Kind
    public let summary: String?
    public let homepage: URL?
    public let installedVersion: String?
    public let latestVersion: String?
    public let isOutdated: Bool
    public let isPinned: Bool
    public let isInstalledOnRequest: Bool
    public let dependencies: [String]
    /// Apps a cask installs, like "Example.app".
    public let appNames: [String]
    /// Where Homebrew put them, for a cask that is installed: "/Applications/Example.app".
    public let appTargets: [String]
    /// How many `app` stanzas the cask has. One installs an app, while a cask that installs a package has none.
    public let appStanzas: Int
    /// Where Homebrew linked the commands an installed cask puts on the path: "/opt/homebrew/bin/example".
    /// `brew uninstall` removes these links.
    public let commandLinks: [String]
    /// Where Homebrew put what else an installed cask places, such as a font or a manual page. `brew uninstall` removes
    /// these too.
    public let otherTargets: [String]
    /// Folders of apps, which Homebrew replaces and deletes whole.
    private(set) var suites: [String] = []
    /// Paths the cask's `uninstall` stanza removes, as written, which `brew uninstall` and an upgrade run. `zap` is
    /// left out: Peel never runs it.
    public let uninstallPatterns: [String]
    /// Those of them it deletes for good (`delete`), not to the Trash (`trash`) or only while empty (`rmdir`).
    public let uninstallDeletes: [String]
    /// Bundle identifiers the cask tells macOS to quit, which help prove a cask really is a given app. One may hold a
    /// `*`, which `quits(_:)` reads.
    public let quitIdentifiers: [String]
    /// Installer receipts the cask forgets, which can prove the cask for an app installed from a `.pkg`.
    public let packageIdentifiers: [String]
    /// Paths a cask's `uninstall` and `zap` stanzas remove, as written, with `~` and globs.
    public let leftoverPatterns: [String]
    /// Folders the same stanzas remove only when they are empty (`rmdir`).
    public let emptyFolderPatterns: [String]
    /// Set when Homebrew has deprecated or disabled the package.
    public let retirement: HomebrewRetirement?
    /// True for a cask whose upgrade runs a step as root with `sudo`, which asks for a password that only a
    /// terminal can give.
    public private(set) var upgradeNeedsAnAdministrator: Bool
    public private(set) var uninstallNeedsAnAdministrator: Bool
    private(set) var removals: [CaskLinkRemoval] = []
    /// True for a cask that comes as an installer the person opens, which `brew upgrade` refuses (`cask/upgrade.rb`).
    public let isInstalledByHand: Bool
    /// The login items a cask's `uninstall` stanza removes, which Homebrew asks System Events to do: from Peel, which
    /// may not send Apple Events, that step fails and the login item stays.
    public let uninstallLoginItems: [String]
    /// True for a cask whose app updates itself (`auto_updates`). Homebrew counts such a cask outdated only when it
    /// installs one app and its settings let it upgrade one, and then by the version in the app's own bundle.
    public let appUpdatesItself: Bool
    /// The short version in the bundle of a cask's app, as Homebrew reads it (`bundle_short_version`).
    public let bundleVersion: String?

    /// The version a package is outdated from: for a cask whose app updates itself, the one in its bundle, which
    /// Homebrew compares and which such an app may leave behind when it updates itself.
    public var outdatedFrom: String? {
        guard appUpdatesItself, isOutdated, let bundleVersion, !bundleVersion.isEmpty else { return installedVersion }
        return bundleVersion
    }
    /// True for a cask whose app updates itself while Homebrew's settings leave such casks to their apps, so that
    /// Homebrew never counts it outdated. Set by `noting(_:)`.
    public private(set) var isLeftToItsApp = false
    /// The tap of a package whose definition Homebrew could not read, so it knows no newer version.
    public private(set) var tapWithoutDefinition: String?
    /// The tap Homebrew does not trust, when that is why it could not read the definition.
    public private(set) var untrustedTap: String?
    /// True for an installed formula that Homebrew leaves out of its list, since it could not load it.
    public private(set) var isUnread = false
    private(set) var hasOlderVersions = false
    /// The entries of `packageIdentifiers` whose receipts are installed, lowercased. `noting(receipts:)` sets
    /// them, so the cask carries this proof to every place that checks it.
    public private(set) var receiptsOnThisMac: [String] = []
    /// The packages on this Mac that `packageIdentifiers` match, as `pkgutil` answers, for an installed cask.
    public private(set) var packagesOnThisMac: Set<String> = []
    /// Where the packages named by `packageIdentifiers` wrote apps, as their receipts list them, for an installed cask
    /// that installs from a `.pkg` and so may name no app. An installer's script can move an app once its package
    /// wrote it, so an app found at one of these is the cask's, and one found elsewhere may still be.
    public private(set) var packagedApps: [String] = []
    /// An installed cask's folder in Homebrew's Caskroom (`brew --caskroom <token>`), set by `kept(inCaskroom:)`.
    public private(set) var caskroomFolder: URL?
    /// True for an installed cask that left nothing on this Mac: every app gone from where Homebrew put it, or, for a
    /// cask with no app, every package it installed, as their receipts say. Set by `checkingWhatItInstalled`.
    public private(set) var isMissingWhatItInstalled = false
    /// True for an installed cask whose uninstall runs a script that is no longer on this Mac, as after the uninstaller
    /// of its maker. Homebrew stops there, in an upgrade too, unless forced. Set by `checkingWhatItInstalled`.
    public private(set) var isMissingItsUninstallScript = false
    /// True for an installed cask whose upgrade was stopped once Homebrew had moved its app into the cask's folder,
    /// renamed `<version>.upgrading`: Homebrew puts it back only when the upgrade fails with an error, not when it is
    /// stopped. Set by `checkingWhatItInstalled`.
    public private(set) var isStoppedMidUpgrade = false
    /// When Homebrew last checked for new versions, read before this package was (`Homebrew.lastUpdateCheck()`), or
    /// nil when Peel couldn't tell. What `isOutdated` says is no more recent than that check.
    public private(set) var lastUpdateCheck: Date?

    public var id: String { "\(kind.rawValue)/\(name)" }

    /// Why Homebrew's `outdated` says nothing of whether this cask's app is behind, or nil when Homebrew compares its
    /// version: a cask written `version :latest` installs whatever is newest each time.
    public var whyHomebrewCannotCompare: HomebrewCannotTell.Reason? {
        if !isStillUpgraded { return .disabled }
        if latestVersion == "latest" { return .installsTheNewest }
        // Homebrew compares a cask whose app updates itself only by its one app (`Cask#auto_updates_app?`).
        return isLeftToItsApp || appUpdatesItself && appStanzas != 1 ? .leftToTheApp : nil
    }

    /// Returns a copy that notes what Homebrew's own settings, when it said them, make of this cask.
    public func noting(_ settings: Homebrew.Overrides?) -> HomebrewPackage {
        var noted = self
        noted.isLeftToItsApp = appUpdatesItself && settings?.contains(.leavesAppsThatUpdateThemselves) == true
        return noted
    }

    /// Whether Upgrade All takes it along when it is out of date: a pinned package is held at its version on purpose,
    /// a cask whose upgrade needs Terminal is upgraded there, and Peel's own updates itself.
    public var joinsUpgradeAll: Bool {
        isStillUpgraded && !isPinned && !upgradeNeedsTerminal && !hasNothingLeft
            && !isStoppedMidUpgrade && !isPeelItself
    }

    public var upgradeNeedsTerminal: Bool {
        upgradeNeedsAnAdministrator || isInstalledByHand
    }

    /// True for a cask whose apps are all gone from where Homebrew put them.
    public var isMissingItsApps: Bool {
        isMissingWhatItInstalled && !(appTargets + suites).isEmpty
    }

    /// A cask with no app whose receipts alone are gone is still upgraded, and the upgrade writes them again.
    private var hasNothingLeft: Bool {
        isMissingItsApps || isMissingWhatItInstalled && isMissingItsUninstallScript
    }

    /// Whether this cask installed the package `identifier` names, as its `pkgutil` entries say.
    public func installs(package identifier: String) -> Bool {
        kind == .cask && packagesOnThisMac.union(packageIdentifiers).contains {
            $0.lowercased() == identifier.lowercased()
        }
    }

    /// Whether Homebrew quits the app of `identifier` with this cask.
    func quits(_ identifier: String) -> Bool {
        quitIdentifiers.contains { Self.quitting($0, quits: identifier) }
    }

    /// As `expand_bundle_id` of Homebrew does (`abstract_uninstall.rb`, brew at 32a8866f): the whole identifier,
    /// whatever its case, with only a `*` in the name standing for other characters.
    static func quitting(_ name: String, quits identifier: String) -> Bool {
        // `fnmatch` alone reads more in a `?`, a `[` or a backslash, which no identifier holds.
        guard holdsAWildcard(name), !name.utf8.contains(where: "?[\\".utf8.contains) else {
            return name.lowercased() == identifier.lowercased()
        }
        return fnmatch(name, identifier, FNM_CASEFOLD) == 0
    }

    static func holdsAWildcard(_ name: String) -> Bool {
        name.utf8.contains(UInt8(ascii: "*"))
    }

    /// True for Peel's own cask: its definition quits Peel or one of its parts, or the code that runs is in one of its
    /// apps. Peel never runs Homebrew on it, since Homebrew would have to quit Peel first.
    public var isPeelItself: Bool {
        quitIdentifiers.contains(where: Identifier.isPeels) || quits(HelperIdentity.appIdentifier)
            || appTargets.contains { target in
                let app = PathPattern.comparablePath(of: URL(filePath: target, directoryHint: .isDirectory))
                return PathComponents.isPath(InstalledApp.runningBundle, atOrInside: app)
            }
    }

    /// Whether Homebrew offers a newer version that it can install. It upgrades a cask's app where it put it, so it
    /// can't upgrade a cask whose apps are gone.
    public var waitsForAnUpgrade: Bool {
        isOutdated && isStillUpgraded && !hasNothingLeft && !isStoppedMidUpgrade
    }

    /// Whether Homebrew still upgrades it: one it has disabled gets no more upgrades, though `outdated` may say it is.
    public var isStillUpgraded: Bool {
        retirement?.stage != .disabled
    }

    /// What the cask's `uninstall` stanza deletes for good that may be the person's own work, as it is on the disk now.
    public struct DeletedForGood: Sendable, Equatable {
        public var places: [URL] = []
        public var environments: [URL] = []

        public init(places: [URL] = [], environments: [URL] = []) {
            self.places = places
            self.environments = environments
        }

        public var isEmpty: Bool { places.isEmpty && environments.isEmpty }
    }

    /// Of a place that keeps environments, only their folder is named: the rest is what Homebrew installed.
    public func deletesForGood(
        home: URL = .homeDirectory, root: URL = URL(filePath: "/", directoryHint: .isDirectory)
    ) -> DeletedForGood {
        var deleted = DeletedForGood()
        for place in uninstallDeletes.flatMap({ CaskEvidence.expand($0, home: home) }) {
            let environments = place.appending(path: "envs", directoryHint: .isDirectory)
            if ProjectArtifacts.holdsPythonEnvironments(environments) {
                deleted.environments.append(environments)
            } else if KeptOnlyHere.reason(
                for: place.path(percentEncoded: false), home: home.path(percentEncoded: false),
                root: root.path(percentEncoded: false)
            ) != nil {
                deleted.places.append(place)
            }
        }
        return deleted
    }

    /// Returns a copy that notes what the disk says now of what the installed cask put on the Mac: whether an upgrade
    /// stopped midway, whether it is all gone, which with no app the receipts in `receipts` tell, and whether changing
    /// it takes an administrator. An app on a disk that is not connected is not gone.
    public func checkingWhatItInstalled(
        receipts: URL = URL(filePath: "/private/var/db/receipts", directoryHint: .isDirectory)
    ) -> HomebrewPackage {
        var checked = self
        let connected = { (paths: [String]) in
            paths.map { URL(filePath: $0, directoryHint: .isDirectory) }.filter { !$0.isOnADiskNotConnected }
        }
        let apps = connected(appTargets)
        let folders = connected(suites)
        let missing = (apps + folders).filter(\.isMissing)
        // Stopped while Homebrew moves the app, an upgrade can leave an empty folder in its place.
        let withoutTheApp = apps.filter { !AppBundleLayout.isAnApp($0) }
            + folders.filter { $0.isMissing || CaskEvidence.holdsNothing($0) }
        checked.isStoppedMidUpgrade = caskroomFolder.map {
            Self.holdsMidUpgrade(withoutTheApp.map(\.lastPathComponent), in: $0)
        } ?? false
        let placed = appTargets.count + suites.count
        checked.isMissingWhatItInstalled = caskroomFolder != nil && !checked.isStoppedMidUpgrade && (placed == 0
            ? Self.packagesAreGone(packageIdentifiers, receipts: receipts)
            : missing.count == placed)
        checked.isMissingItsUninstallScript = caskroomFolder.map(Self.lacksAnUninstallScript) ?? false
        let targets = (appTargets + otherTargets + commandLinks).map { URL(filePath: $0, directoryHint: .notDirectory) }
            .filter { !$0.isOnADiskNotConnected }
        let removesWithSudo = removals.contains(where: \.needsSudo)
        checked.upgradeNeedsAnAdministrator = upgradeNeedsAnAdministrator || removesWithSudo
            || targets.contains(where: CaskPermissions.upgradeNeedsSudo)
        checked.uninstallNeedsAnAdministrator = uninstallNeedsAnAdministrator || removesWithSudo
            || targets.contains(where: CaskPermissions.uninstallNeedsSudo)
        return checked
    }

    /// Homebrew goes by what it wrote in `folder` when it installed the cask, not by the newest definition. A script
    /// written there without its whole path sits in `folder` itself.
    private static func lacksAnUninstallScript(in folder: URL) -> Bool {
        struct Written: Decodable {
            let uninstall_artifacts: [CaskArtifact]
        }
        // Few casks run one, and only their receipts are read whole.
        guard let data = BoundedRead.data(at: folder.appending(path: ".metadata/INSTALL_RECEIPT.json")),
              data.range(of: Data("script\"".utf8)) != nil,
              let written = try? JSONDecoder().decode(Written.self, from: data) else { return false }
        return written.uninstall_artifacts.flatMap(\.uninstallScripts).filter { $0.hasPrefix("/") }.contains { script in
            !FileManager.default.fileExists(atPath: script)
                && !URL(filePath: script, directoryHint: .notDirectory).isOnADiskNotConnected
        }
    }

    /// Whether one of `apps` sits in a `<version>.upgrading` folder inside the cask's folder.
    private static func holdsMidUpgrade(_ apps: [String], in folder: URL) -> Bool {
        guard !apps.isEmpty, let versions = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else {
            return false
        }
        return versions.filter { $0.hasSuffix(".upgrading") }.contains { version in
            apps.contains { !folder.appending(path: version).appending(path: $0).isMissing }
        }
    }

    /// True when `identifiers` name packages exactly and none of them has a receipt left. Homebrew reads each as a
    /// pattern (`pkgutil --pkgs=`), and one with more than letters, digits, dots, hyphens and underscores could match
    /// a package by another name, so it proves nothing.
    private static func packagesAreGone(_ identifiers: [String], receipts: URL) -> Bool {
        let isExact = { (identifier: String) in
            !identifier.hasPrefix(".")
                && identifier.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
        }
        return !identifiers.isEmpty && identifiers.allSatisfy { identifier in
            isExact(identifier) && receipts.appending(path: "\(identifier).plist").isMissing
        }
    }

    /// Returns a copy that notes which `packageIdentifiers` are among `receipts`, the lowercased identifiers of
    /// the installed receipts. A pattern such as `com.adobe.acrobat.DC.*` matches none and proves nothing,
    /// which errs on the safe side.
    public func noting(receipts: Set<String>) -> HomebrewPackage {
        var noted = self
        noted.receiptsOnThisMac = packageIdentifiers.map { $0.lowercased() }.filter(receipts.contains)
        return noted
    }

    func noting(packages: Set<String>) -> HomebrewPackage {
        var noted = self
        noted.packagesOnThisMac = packages
        return noted
    }

    func noting(packagedApps: [String]) -> HomebrewPackage {
        var noted = self
        noted.packagedApps = packagedApps
        return noted
    }

    public func noting(lastUpdateCheck: Date?) -> HomebrewPackage {
        var noted = self
        noted.lastUpdateCheck = lastUpdateCheck
        return noted
    }

    func placing(suites: [String], takingAway removals: [CaskLinkRemoval]) -> HomebrewPackage {
        var noted = self
        noted.suites = suites
        noted.removals = removals
        return noted
    }

    func listedWithoutDefinition(from tap: String) -> HomebrewPackage {
        var listed = self
        listed.tapWithoutDefinition = tap
        return listed
    }

    func noting(versions: Int) -> HomebrewPackage {
        var noted = self
        noted.hasOlderVersions = versions > 1
        return noted
    }

    func leftOut(from tap: String?) -> HomebrewPackage {
        var listed = self
        listed.isUnread = true
        listed.tapWithoutDefinition = tap
        return listed
    }

    /// Returns a copy that names its tap when the tap is among `untrustedTaps` and kept Homebrew from reading it.
    public func noting(untrustedTaps: Set<String>) -> HomebrewPackage {
        var noted = self
        noted.untrustedTap = tapWithoutDefinition.flatMap { untrustedTaps.contains($0) ? $0 : nil }
        return noted
    }

    public func kept(inCaskroom caskroom: URL) -> HomebrewPackage {
        var kept = self
        kept.caskroomFolder = caskroom.appending(path: name, directoryHint: .isDirectory)
        return kept
    }

    public init(
        name: String,
        kind: Kind,
        fullName: String? = nil,
        summary: String? = nil,
        homepage: URL? = nil,
        installedVersion: String? = nil,
        latestVersion: String? = nil,
        isOutdated: Bool = false,
        isPinned: Bool = false,
        isInstalledOnRequest: Bool = true,
        dependencies: [String] = [],
        appNames: [String] = [],
        appTargets: [String] = [],
        appStanzas: Int = 0,
        commandLinks: [String] = [],
        otherTargets: [String] = [],
        uninstallPatterns: [String] = [],
        uninstallDeletes: [String] = [],
        leftoverPatterns: [String] = [],
        emptyFolderPatterns: [String] = [],
        quitIdentifiers: [String] = [],
        packageIdentifiers: [String] = [],
        retirement: HomebrewRetirement? = nil,
        upgradeNeedsAnAdministrator: Bool = false,
        uninstallNeedsAnAdministrator: Bool = false,
        isInstalledByHand: Bool = false,
        uninstallLoginItems: [String] = [],
        appUpdatesItself: Bool = false,
        bundleVersion: String? = nil
    ) {
        self.name = name
        self.kind = kind
        self.fullName = fullName ?? name
        self.summary = summary
        self.homepage = homepage
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
        self.isOutdated = isOutdated
        self.isPinned = isPinned
        self.isInstalledOnRequest = isInstalledOnRequest
        self.dependencies = dependencies
        self.appNames = appNames
        self.appTargets = appTargets
        self.appStanzas = appStanzas
        self.commandLinks = commandLinks
        self.otherTargets = otherTargets
        self.uninstallPatterns = uninstallPatterns
        self.uninstallDeletes = uninstallDeletes
        self.leftoverPatterns = leftoverPatterns
        self.emptyFolderPatterns = emptyFolderPatterns
        self.quitIdentifiers = quitIdentifiers
        self.packageIdentifiers = packageIdentifiers
        self.retirement = retirement
        self.upgradeNeedsAnAdministrator = upgradeNeedsAnAdministrator
        self.uninstallNeedsAnAdministrator = uninstallNeedsAnAdministrator
        self.isInstalledByHand = isInstalledByHand
        self.uninstallLoginItems = uninstallLoginItems
        self.appUpdatesItself = appUpdatesItself
        self.bundleVersion = bundleVersion
    }
}

extension [HomebrewPackage] {
    /// Whether `other` has the same packages installed, at the same versions, whatever else Homebrew now says of
    /// them, such as a newer version it offers.
    public func installsTheSame(as other: [HomebrewPackage]) -> Bool {
        installed == other.installed
    }

    private var installed: [String: String?] {
        Dictionary(map { ($0.id, $0.installedVersion) }, uniquingKeysWith: { first, _ in first })
    }
}

public struct HomebrewInstallation: Sendable, Hashable {
    public let version: String
    public let prefix: URL
    /// Where Homebrew keeps its formulae, as it says: in its repository when it has one there, else under the prefix.
    public let cellar: URL
    /// Where Homebrew itself is, as it says: the prefix on a Mac with Apple silicon, `/usr/local/Homebrew` on Intel.
    public let repository: URL
    /// The folder that stops this account changing Homebrew (`Homebrew.unwritableFolder`), judged when it was read.
    public private(set) var unwritable: Unwritable?

    /// A folder of Homebrew's this account can't write, and whose it is.
    public struct Unwritable: Sendable, Hashable {
        public enum Owner: Sendable, Hashable {
            case thisAccount
            case root
            /// Another account of this Mac, by its name where it has one.
            case another(String?)
        }

        public let folder: URL
        public let owner: Owner

        /// What gives this account the folder back in Terminal: Homebrew's own advice (`cmd/update.sh`) with this
        /// account named, since an administrator may run it after `su`, as whom `$(whoami)` would answer, or the
        /// permission it lacks when it is already this account's. Nil for another account's, which is theirs to give.
        public var command: String? {
            let quoted = { (text: String) in text.replacingOccurrences(of: "'", with: "'\\''") }
            let path = quoted(PathPattern.comparablePath(of: folder))
            return switch owner {
            case .thisAccount: "chmod u+w '\(path)'"
            case .root: "sudo chown -R '\(quoted(NSUserName()))' '\(path)'"
            case .another: nil
            }
        }
    }

    public var mayBeChangedByThisAccount: Bool { unwritable == nil }

    /// Whether this is an Intel Homebrew on a Mac with Apple silicon, as Homebrew judges it (`cmd/vendor-install.sh`).
    public var isIntelOnAppleSilicon: Bool {
        HostArchitecture.isAppleSilicon && PathPattern.comparablePath(of: prefix) == "/usr/local"
    }

    public var caskroom: URL {
        prefix.appending(path: "Caskroom", directoryHint: .isDirectory)
    }

    /// The numbers of the version, or of its floor when Homebrew can't tell its own version: with no Git repository it
    /// says `>=4.3.0 (shallow or no git repository)` (`brew.sh`).
    private let numbers: [Int]
    /// Whether the version is only a floor, so what Homebrew can do is read from the commands it holds.
    private let isOnlyAFloor: Bool
    private let holdsBundle: Bool
    private let holdsVulns: Bool

    /// Asked again in prose when its answer can't be read, so a Homebrew whose version is only a floor is asked too.
    public var reportsHealthAsJSON: Bool { isAtLeast(6, 0, 13) || isOnlyAFloor }

    public var checksVulnerabilities: Bool { isAtLeast(6, 0, 11) || holdsVulns }

    /// Homebrew has written sizes in powers of 1000 since 5.0.0 (`utils/formatter.rb`), and of 1024 before.
    var countsInThousands: Bool { isAtLeast(5, 0, 0) || isOnlyAFloor }

    /// `brew bundle` is part of Homebrew since 4.4.25; before, it lived in a tap that asking for it would download.
    public var writesABrewfile: Bool { isAtLeast(4, 4, 25) || holdsBundle }

    /// Homebrew keeps its definitions as one file for formulae and one for casks only before 6.0.0, and a version
    /// that is only a floor may be any of them.
    var keepsTheDefinitionsAsAPair: Bool { !isOnlyAFloor && !numbers.isEmpty && !isAtLeast(6, 0, 0) }

    public init(version: String, prefix: URL, cellar: URL? = nil, repository: URL? = nil) {
        self.version = version
        self.prefix = prefix
        self.cellar = cellar ?? prefix.appending(path: "Cellar", directoryHint: .isDirectory)
        let repository = repository ?? prefix
        let isOnlyAFloor = version.hasPrefix(">=")
        let holds = { (command: String) in
            isOnlyAFloor && repository.appending(path: "Library/Homebrew/cmd/\(command).rb").isThere
        }
        self.repository = repository
        self.isOnlyAFloor = isOnlyAFloor
        numbers = version.drop { isOnlyAFloor && ($0 == ">" || $0 == "=") }
            .prefix { $0.isNumber || $0 == "." }
            .split(separator: ".")
            .compactMap { Int($0) }
        holdsBundle = holds("bundle")
        holdsVulns = holds("vulns")
    }

    /// A copy that says whether this account, `user`, may change Homebrew, and if not, which folder stops it.
    func judgedForThisAccount(user: uid_t = getuid()) -> HomebrewInstallation {
        var judged = self
        judged.unwritable = Homebrew.unwritableFolder(cellar: cellar, repository: repository).map { folder in
            let attributes = try? FileManager.default.attributesOfItem(atPath: folder.path(percentEncoded: false))
            let account = (attributes?[.ownerAccountID] as? NSNumber)?.uint32Value
            let owner: Unwritable.Owner =
                account == user ? .thisAccount
                : account == 0 ? .root
                : .another(attributes?[.ownerAccountName] as? String)
            return Unwritable(folder: folder, owner: owner)
        }
        return judged
    }

    private func isAtLeast(_ required: Int...) -> Bool {
        for (index, number) in required.enumerated() {
            let mine = index < numbers.count ? numbers[index] : 0
            guard mine == number else { return mine > number }
        }
        return true
    }
}

/// One thing `brew doctor` found, with the commands Homebrew itself suggests for it.
public struct HomebrewFinding: Sendable, Hashable, Identifiable {
    public let text: String
    public let remedy: String?
    public let commands: [String]

    public var id: String { text }

    public init(text: String, remedy: String?, commands: [String]) {
        self.text = text
        self.remedy = remedy
        self.commands = commands
    }
}

public struct HomebrewVulnerability: Sendable, Hashable, Identifiable {
    public enum Severity: Sendable, Hashable, Comparable {
        case unknown
        case low
        case medium
        case high
        case critical

        public init(name: String) {
            switch name.lowercased() {
            case "low": self = .low
            case "medium": self = .medium
            case "high": self = .high
            case "critical": self = .critical
            default: self = .unknown
            }
        }
    }

    /// What OSV.dev says fixes a vulnerability.
    public enum Fix: Sendable, Hashable {
        case versions([String])
        /// OSV.dev names only the commits that fix it, and no version.
        case commits
        case notListed

        /// Reads Homebrew's `fixed_versions`, where the fix of a Git range is a full commit hash (the OSV schema,
        /// `GIT` ranges) and any other entry is a version.
        init(fixedIn entries: [String]) {
            let versions = entries.filter { !Self.isCommit($0) }
            self = if !versions.isEmpty { .versions(versions) } else if entries.isEmpty { .notListed } else { .commits }
        }

        private static func isCommit(_ entry: String) -> Bool {
            (entry.count == 40 || entry.count == 64) && entry.allSatisfy(\.isHexDigit)
        }
    }

    public let id: String
    public let aliases: [String]
    public let severity: Severity
    public let summary: String
    public let fix: Fix

    public init(id: String, aliases: [String] = [], severity: Severity, summary: String, fix: Fix = .notListed) {
        self.id = id
        self.aliases = aliases
        self.severity = severity
        self.summary = summary
        self.fix = fix
    }
}

public struct HomebrewAdvisory: Sendable, Hashable, Identifiable {
    public let formula: String
    public let version: String
    public let vulnerabilities: [HomebrewVulnerability]
    /// True when Homebrew couldn't tell what the installed version was built from, so it checked the formula as it is
    /// now: `version` is then not the version these were found in.
    public var checkedTheCurrentFormula = false

    public var id: String { formula }

    public var highestSeverity: HomebrewVulnerability.Severity {
        vulnerabilities.map(\.severity).max() ?? .unknown
    }

    public init(formula: String, version: String, vulnerabilities: [HomebrewVulnerability]) {
        self.formula = formula
        self.version = version
        self.vulnerabilities = vulnerabilities
    }
}

public struct HomebrewVulnerabilityReport: Sendable, Hashable {
    public let advisories: [HomebrewAdvisory]
    public let skipped: [String]
    /// The formulae checked as they are now rather than as installed (`outdated_without_sbom`): older than the
    /// formula, and installed before Homebrew recorded what it built from.
    public var checkedTheCurrentFormula: [String] = []
    /// What else `brew vulns` wrote to standard error, in Homebrew's words: that an untrusted tap was not scanned, for
    /// example.
    public var caveats = ""

    public init(advisories: [HomebrewAdvisory], skipped: [String]) {
        self.advisories = advisories
        self.skipped = skipped
    }
}

/// One stanza of a cask. Homebrew writes them as free-form JSON, so only the pieces Peel understands are read.
struct CaskArtifact: Decodable, Sendable {
    let isAnApp: Bool
    let appNames: [String]
    let appTargets: [String]
    let commandLinks: [String]
    let otherTargets: [String]
    let suites: [String]
    let uninstallPatterns: [String]
    let uninstallDeletes: [String]
    let uninstallLoginItems: [String]
    /// The scripts an uninstall runs, and an upgrade too, each by its path.
    let uninstallScripts: [String]
    let leftoverPatterns: [String]
    let emptyFolderPatterns: [String]
    /// Bundle identifiers the cask tells macOS to quit. The surest sign a cask really is a given app.
    let quitIdentifiers: [String]
    /// Installer receipts the cask forgets, which can be matched against the receipts on this Mac.
    let packageIdentifiers: [String]
    let upgradeNeedsAnAdministrator: Bool
    /// `pkgutil`, `delete` and `kext` run as root, and a script when it says `sudo`; `launchctl` goes on without it.
    let uninstallNeedsAnAdministrator: Bool
    let removals: [CaskLinkRemoval]
    let isInstalledByHand: Bool

    private static let removalKeys = ["trash", "delete"]
    private static let stepsRunAsRoot = ["pkgutil", "delete", "kext"]

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode([String: CaskValue].self)) ?? [:]
        // A cask writes its app plainly, inside a folder, or as `{"target": "Krita.app"}` when it renames it.
        let app = raw["app"]
        isAnApp = app != nil
        // Homebrew writes where each artifact it moves goes, installed or not:
        // `{"app": [...], "target": "/Applications/Krita.app"}`.
        let targets = (raw["target"]?.strings ?? []).filter { $0.hasPrefix("/") }
        // A few casks place their app as an `artifact`, which can be anything.
        let placed = raw["artifact"] == nil ? [] : targets.filter(PathComponents.isNamedAsAnApp)
        appNames = ((app?.strings ?? []) + (app?.dictionaries ?? []).flatMap { $0["target"]?.strings ?? [] } + placed)
            .map { ($0 as NSString).lastPathComponent }
            .filter { !$0.isEmpty }
        appTargets = app == nil ? placed : targets
        // A command's link is written the same way: `{"binary": [...], "target": "/opt/homebrew/bin/studio"}`, and
        // so is the link to a script Homebrew writes to run the app's program (`command_wrapper`).
        let linksACommand = raw["binary"] != nil || raw["command_wrapper"] != nil
        commandLinks = linksACommand ? targets : []
        otherTargets = app == nil && placed.isEmpty && !linksACommand ? targets : []
        suites = raw["suite"] == nil ? [] : targets
        uninstallPatterns = (raw["uninstall"]?.dictionaries ?? []).flatMap { stanza in
            (Self.removalKeys + ["rmdir"]).flatMap { stanza[$0]?.strings ?? [] }
        }
        uninstallDeletes = (raw["uninstall"]?.dictionaries ?? []).flatMap { $0["delete"]?.strings ?? [] }
        uninstallLoginItems = (raw["uninstall"]?.dictionaries ?? []).flatMap { $0["login_item"]?.strings ?? [] }
        uninstallScripts = (raw["uninstall"]?.dictionaries ?? []).flatMap { stanza in
            [stanza["early_script"], stanza["script"]].compactMap(\.self).flatMap { script in
                script.strings + script.dictionaries.flatMap { $0["executable"]?.strings ?? [] }
            }
        }

        var patterns: [String] = []
        var emptyFolders: [String] = []
        var quits: [String] = []
        var packages: [String] = []
        for key in ["uninstall", "zap"] {
            for stanza in raw[key]?.dictionaries ?? [] {
                for removal in Self.removalKeys {
                    patterns += stanza[removal]?.strings ?? []
                }
                emptyFolders += stanza["rmdir"]?.strings ?? []
                // `quit` is a string for most casks and a list for a few, like Docker Desktop.
                quits += stanza["quit"]?.strings ?? []
                packages += stanza["pkgutil"]?.strings ?? []
            }
        }
        leftoverPatterns = patterns
        emptyFolderPatterns = emptyFolders
        quitIdentifiers = quits
        packageIdentifiers = packages

        let runsAsRoot = { (script: CaskValue?) in (script?.dictionaries ?? []).contains { $0["sudo"]?.isTrue == true } }
        let removesAsRoot = raw["keyboard_layout"] != nil || (raw["uninstall"]?.dictionaries ?? []).contains { stanza in
            Self.stepsRunAsRoot.contains { stanza[$0] != nil } || runsAsRoot(stanza["script"]) || runsAsRoot(stanza["early_script"])
        }
        let installing = CaskStep.steps(of: ["preflight_steps", "postflight_steps"], in: raw)
        let uninstalling = CaskStep.steps(of: ["uninstall_preflight_steps", "uninstall_postflight_steps"], in: raw)
        // An upgrade leaves the certificates its uninstall steps delete (`uninstall_steps` in `install_steps.rb`).
        let upgrading = installing + uninstalling.filter { $0.type != "delete_keychain_certificate" }
        upgradeNeedsAnAdministrator = removesAsRoot || raw["pkg"] != nil
            || (raw["installer"]?.dictionaries ?? []).contains { runsAsRoot($0["script"]) }
            || upgrading.contains(where: \.alwaysUsesSudo)
        uninstallNeedsAnAdministrator = removesAsRoot
            || (uninstalling + installing.filter(\.isUndoneByAnUninstall)).contains(where: \.alwaysUsesSudo)
        removals = uninstalling.compactMap(\.removal)
        isInstalledByHand = (raw["installer"]?.dictionaries ?? []).contains { $0["manual"] != nil }
    }
}

/// Anything a cask stanza can hold: a string, a list, a dictionary, or something Peel ignores.
indirect enum CaskValue: Decodable, Sendable {
    case string(String)
    case list([CaskValue])
    case dictionary([String: CaskValue])
    case boolean(Bool)
    case other

    /// How many lists and dictionaries one inside another are read. A stanza nests four at most, and each one read
    /// is a step deeper on the stack, where an answer of Homebrew's is read on a thread with a small one.
    static let deepestNesting = 16

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }

        init(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            nil
        }
    }

    init(from decoder: any Decoder) throws {
        self = Self.read(decoder, levels: Self.deepestNesting)
    }

    /// The value `decoder` holds, with a list or a dictionary read only while `levels` are left.
    private static func read(_ decoder: any Decoder, levels: Int) -> CaskValue {
        let single = try? decoder.singleValueContainer()
        if let value = try? single?.decode(String.self) { return .string(value) }
        guard levels > 0 else { return .other }
        if var list = try? decoder.unkeyedContainer() {
            var values: [CaskValue] = []
            while !list.isAtEnd, let element = try? list.superDecoder() {
                values.append(read(element, levels: levels - 1))
            }
            return .list(values)
        }
        if let dictionary = try? decoder.container(keyedBy: Key.self) {
            var values: [String: CaskValue] = [:]
            for key in dictionary.allKeys {
                guard let element = try? dictionary.superDecoder(forKey: key) else { continue }
                values[key.stringValue] = read(element, levels: levels - 1)
            }
            return .dictionary(values)
        }
        if let value = try? single?.decode(Bool.self) { return .boolean(value) }
        return .other
    }

    var strings: [String] {
        switch self {
        case .string(let value): [value]
        case .list(let values): values.flatMap(\.strings)
        case .dictionary, .boolean, .other: []
        }
    }

    var dictionaries: [[String: CaskValue]] {
        switch self {
        case .dictionary(let value): [value]
        case .list(let values): values.flatMap(\.dictionaries)
        case .string, .boolean, .other: []
        }
    }

    var isTrue: Bool {
        if case .boolean(true) = self { true } else { false }
    }
}

public enum Homebrew {
    static let notInstalled = "Homebrew isn’t installed."
    static let changesOnlyWhereHomebrewInstallsItself =
        "Peel upgrades and uninstalls only with a Homebrew where Homebrew installs itself."

    /// The folder that stops this account changing the Homebrew whose Cellar and repository these are, as `brew update`
    /// judges it (`cmd/update.sh`): the Cellar, when there is one, then the repository, each has to be writable.
    static func unwritableFolder(cellar: URL, repository: URL) -> URL? {
        func writable(_ url: URL) -> Bool { access(url.path(percentEncoded: false), W_OK) == 0 }
        if !cellar.isMissing, !writable(cellar) { return cellar }
        return writable(repository) ? nil : repository
    }

    public enum StoppedBySudo: Sendable {
        case hadNoTerminalToAskIn
        /// Homebrew found that this account may not use `sudo`, or that its settings turn it off (`utils/sudo.sh`).
        case unavailable
    }

    /// Read in English, the language `sudo` and Homebrew write in the environment Peel runs Homebrew in.
    public static func stoppedBySudo(in transcript: String) -> StoppedBySudo? {
        let says = { (words: [String]) in words.contains(where: transcript.contains) }
        if says(["a terminal is required to read the password", "a password is required"]) {
            return .hadNoTerminalToAskIn
        }
        return says(["sudo is unavailable or disabled", "sudo is unavailable or HOMEBREW_NO_SUDO"]) ? .unavailable : nil
    }

    /// Homebrew names "your terminal" (`app_management.rb`), while macOS asks the permission of what runs it: Peel.
    public static func appKeptByAppManagement(in transcript: String) -> URL? {
        for line in transcript.split(whereSeparator: \.isNewline) {
            guard let end = line.range(of: "' because your terminal does not have App Management permissions")?.lowerBound,
                  let start = line[..<end].range(of: " '/")?.upperBound
            else { continue }
            return URL(filePath: "/" + line[start..<end], directoryHint: .isDirectory)
        }
        return nil
    }

    /// The commands Homebrew gives for installing and uninstalling it. Each script says what it will do and asks first.
    public static let installCommand = running("install.sh")
    public static let uninstallCommand = running("uninstall.sh")

    private static func running(_ script: String) -> String {
        "/bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/\(script))\""
    }

    public static let website = URL(string: "https://brew.sh")!
    /// How long Homebrew lets its last check for new versions stand before it checks again on its own: the default of
    /// `HOMEBREW_AUTO_UPDATE_SECS` (`man brew`).
    public static let autoUpdateInterval: TimeInterval = 24 * 60 * 60

    public struct CommandFailure: Error, Sendable, Hashable {
        /// What Homebrew printed, or nil when it printed nothing but blank space.
        public let output: String?
        /// True when the run was stopped before it ended on its own.
        public let wasStopped: Bool

        public init(output: String, wasStopped: Bool = false) {
            self.output = output.allSatisfy(\.isWhitespace) ? nil : output
            self.wasStopped = wasStopped
        }
    }

    /// The `brew` executable: the one the person chose in Settings (`HomebrewChoice`), or else the one in either
    /// place Homebrew installs itself by default. An app not started from a shell doesn't get the login shell's
    /// `PATH`, so `which brew` would find nothing. Taking the prefix from the environment would let anything that
    /// can set `HOMEBREW_PREFIX` choose which program Peel runs.
    public static var executableURL: URL? {
        standIn ?? brew(HomebrewChoice().reading()).executable
    }

    /// Which `brew` Peel runs, or why it runs none.
    public struct BrewToRun: Sendable, Equatable {
        public var executable: URL?
        /// Whether Settings names one, also one that can't be run or read.
        public var isChosen = false
        /// The `brew` chosen in Settings when it can't be run, in which case Peel runs none.
        public var unrunnableChoice: HomebrewChoice.Unrunnable?
        /// A `brew` where Homebrew installs itself that another account owns or anyone can change.
        public var refused: HomebrewChoice.Unrunnable?

        /// Whether a Homebrew is on this Mac that Peel doesn't run, so nothing is known of what it installed.
        public var isNotRun: Bool { unrunnableChoice != nil || refused != nil }
    }

    /// Holds no thread of whoever asks while a network disk does not answer. Nil only for a task canceled meanwhile.
    public static func brewToRun() async -> BrewToRun? {
        if let standIn { return BrewToRun(executable: standIn) }
        let reading = HomebrewChoice().reading()
        let brews = switch reading {
        case .nothingChosen: usualPlaces
        case .chosen(let brew): [brew]
        case .unreadable: [URL]()
        }
        var refusals: [URL: HomebrewChoice.Refusal] = [:]
        for brew in brews { refusals[brew] = await HomebrewChoice.awaitedRefusal(of: brew) }
        return Task.isCancelled ? nil : brew(reading) { refusals[$0] }
    }

    /// For whoever can't wait: a `brew` on a network disk counts as one that runs, since asking may take forever.
    public static func brewAtOnce() -> BrewToRun {
        if let standIn { return BrewToRun(executable: standIn) }
        return brew(HomebrewChoice().reading()) { $0.networkDisk == nil ? HomebrewChoice.refusal(of: $0) : nil }
    }

    /// A `brew` in a usual place runs by the rule a chosen one does: this account's or root's, and nobody else can
    /// change it, since its code runs as this account whenever Peel asks Homebrew something.
    static func brew(
        _ choice: HomebrewChoice.Reading, usualPlaces: [URL] = Homebrew.usualPlaces,
        refusal: (URL) -> HomebrewChoice.Refusal? = { HomebrewChoice.refusal(of: $0) }
    ) -> BrewToRun {
        switch choice {
        case .unreadable:
            let unread = HomebrewChoice.Unrunnable(brew: nil, refusal: .unreadable)
            return BrewToRun(isChosen: true, unrunnableChoice: unread)
        case .chosen(let brew):
            guard let why = refusal(brew) else { return BrewToRun(executable: brew, isChosen: true) }
            return BrewToRun(isChosen: true, unrunnableChoice: HomebrewChoice.Unrunnable(brew: brew, refusal: why))
        case .nothingChosen:
            let looked = usualPlaces.map { (brew: $0, why: refusal($0)) }
            if let runs = looked.first(where: { $0.why == nil }) { return BrewToRun(executable: runs.brew) }
            // A place with no `brew` in it is no Homebrew.
            let refused = looked.first { $0.why != .missing && $0.why != .notAProgram }
            return BrewToRun(refused: refused.flatMap { brew, why in
                why.map { HomebrewChoice.Unrunnable(brew: brew, refusal: $0) }
            })
        }
    }

    /// A `brew` a test runs in place of this Mac's, whose folders it can't make unwritable or empty.
    @TaskLocal static var standIn: URL?

    /// The prefixes Homebrew installs itself in by default, from the root of the disk.
    static let usualPrefixes = ["opt/homebrew", "usr/local"]

    static let usualPlaces = usualPrefixes.map { URL(filePath: "/\($0)/bin/brew") }

    /// Whether Peel leaves Homebrew's upgrades and uninstalls to Terminal: they would run with Peel's App Management,
    /// and any program of the account can write which `brew` was chosen in Settings.
    public static var leavesChangesToTerminal: Bool {
        // The choice says so without its disk being asked, since Peel runs no other `brew` in its place.
        standIn == nil && leavesChangesToTerminal(running: HomebrewChoice().load())
    }

    static func leavesChangesToTerminal(running executable: URL?) -> Bool {
        guard let executable, executable != standIn else { return false }
        let path = executable.standardized.path(percentEncoded: false)
        return !usualPlaces.contains { $0.path(percentEncoded: false) == path }
    }

    /// The word that runs this Homebrew in Terminal, for every command Peel gives the person: `brew` for the only one
    /// where Homebrew installs itself, which a shell finds, and otherwise its whole path, since `brew` may be another
    /// Homebrew or none. One Peel starts through Rosetta is started so in Terminal too (`launch`).
    public static var wordForTerminal: String {
        wordForTerminal(running: executableURL)
    }

    public static func wordForTerminal(running executable: URL?) -> String {
        wordForTerminal(
            running: executable, isAppleSilicon: HostArchitecture.isAppleSilicon, hasRosetta: Rosetta.isInstalled
        )
    }

    static func wordForTerminal(
        running executable: URL?,
        usualPlaces: [URL] = Homebrew.usualPlaces,
        isAppleSilicon: Bool,
        hasRosetta: Bool
    ) -> String {
        guard let executable, executable != standIn else { return "brew" }
        let path = executable.standardized.path(percentEncoded: false)
        let started = launch(of: URL(filePath: path), [], isAppleSilicon: isAppleSilicon, hasRosetta: hasRosetta)
        if started.program == "/usr/bin/arch" {
            return (["arch"] + started.arguments).map(\.wordForTheShell).joined(separator: " ")
        }
        let places = usualPlaces.map { $0.path(percentEncoded: false) }
        let isTheOnlyOne = places.contains(path)
            && !places.contains { $0 != path && FileManager.default.isExecutableFile(atPath: $0) }
        return isTheOnlyOne ? "brew" : path.wordForTheShell
    }

    /// The `brew` that counts the cask `token` as installed, the chosen one before the usual ones, among those Peel
    /// would run itself: a command for Terminal names it, often with `sudo` behind it.
    static func brew(
        holding token: String, chosen: URL? = HomebrewChoice().load(),
        root: URL = URL(filePath: "/", directoryHint: .isDirectory)
    ) -> URL? {
        prefixes(chosen: chosen, root: root).filter { isInstalled(caskAt: $0.appending(path: "Caskroom/\(token)")) }
            .map { $0.appending(path: "bin/brew") }.first { HomebrewChoice.refusal(of: $0) == nil }
    }

    /// Whether Homebrew counts the cask with this folder in a Caskroom as installed, without which `brew uninstall`
    /// refuses it: the newest folder of its metadata holds its definition (`cask_installed_caskfile`, `caskroom.rb`).
    private static func isInstalled(caskAt folder: URL) -> Bool {
        let newest = entries(of: folder.appending(path: ".metadata")).flatMap(entries)
            .max { $0.lastPathComponent < $1.lastPathComponent }
        guard let definitions = newest?.appending(path: "Casks") else { return false }
        return ["json", "internal.json", "rb"].contains {
            let definition = definitions.appending(path: "\(folder.lastPathComponent).\($0)")
            return FileManager.default.fileExists(atPath: definition.path(percentEncoded: false))
        }
    }

    private static func entries(of folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? [])
            .filter { !$0.hasPrefix(".") }.map { folder.appending(path: $0) }
    }

    /// The `brew` that installed an app, and the cask the app came from.
    public struct Origin: Sendable, Equatable {
        public let brew: URL
        public let token: String
    }

    /// Which Homebrew installed the app at `app`, whether Peel runs it or not. In place of each app it moves, Homebrew
    /// leaves a link to it in its Caskroom (`post_move`, `cask/artifact/moved/installation.rb`).
    public static func origin(
        of app: URL, chosen: URL? = HomebrewChoice().load(),
        root: URL = URL(filePath: "/", directoryHint: .isDirectory)
    ) -> Origin? {
        let place = PathPattern.comparablePath(of: PathPattern.canonicalWithoutOpening(app))
        for prefix in prefixes(chosen: chosen, root: root) {
            let brew = prefix.appending(path: "bin/brew")
            guard FileManager.default.isExecutableFile(atPath: brew.path(percentEncoded: false)) else { continue }
            let cask = entries(of: prefix.appending(path: "Caskroom")).first { cask in
                entries(of: cask).flatMap(entries).contains {
                    $0.isSymbolicLink && $0.leadsToInTheEnd.map(PathPattern.comparablePath) == place
                } && isInstalled(caskAt: cask)
            }
            if let cask { return Origin(brew: brew, token: cask.lastPathComponent) }
        }
        return nil
    }

    private static func prefixes(chosen: URL?, root: URL) -> [URL] {
        let prefix = { (brew: URL) in brew.deletingLastPathComponent().deletingLastPathComponent() }
        if let standIn { return [prefix(standIn)] }
        return [chosen.map(prefix)].compactMap(\.self).filter { !$0.leadsToASilentDiskNow }
            + usualPrefixes.map { root.appending(path: $0, directoryHint: .isDirectory) }
    }

    /// What `brew.sh` has answered on its own, without Ruby, each answer a `bin/brew` of its own. A reading of Homebrew
    /// asks through one of these, so it asks each question once, however many parts of the reading need the answer.
    public final class Answers: Sendable {
        private let known = Mutex<[[String]: String]>([:])

        private let failure = Mutex<CommandFailure?>(nil)

        public init() {}

        /// What `brew` said the last time it didn't answer, so a reading can say why it ended.
        public var lastFailure: CommandFailure? { failure.withLock { $0 } }

        func answer(_ arguments: [String]) async -> String? {
            if let answer = known.withLock({ $0[arguments] }) { return answer }
            let answer: String?
            do {
                answer = try await Homebrew.answer(arguments, readsTheAPI: false, home: .homeDirectory)
            } catch {
                failure.withLock { $0 = error }
                answer = nil
            }
            known.withLock { $0[arguments] = answer }
            return answer
        }
    }

    /// Returns whether Homebrew's local copy of its definitions is on disk. Without it, any command that may read
    /// them makes Homebrew download the copy first, even with `HOMEBREW_NO_AUTO_UPDATE` set (`fetch_api_files!` in
    /// `brew.rb`, 7.0). So Peel looks for the copy itself, and runs nothing else when it is missing. It asks Homebrew
    /// only what `brew.sh` answers without Ruby, and works out the rest as Homebrew does: only a developer command
    /// could tell it, and running one turns Homebrew's developer mode on for good. Whether Homebrew reads its taps
    /// instead is what its `brew.env` files say, since Peel's own environment never sets it.
    @concurrent
    public static func hasLocalDefinitions(asking answers: Answers = Answers()) async -> Bool {
        await hasLocalDefinitions(home: .homeDirectory) { await answers.answer($0) }
    }

    static func hasLocalDefinitions(home: URL) async -> Bool {
        await hasLocalDefinitions(home: home) { await answerWithoutTheAPI($0, home: home) }
    }

    static func answerWithoutTheAPI(_ arguments: [String], home: URL) async -> String? {
        try? await answer(arguments, readsTheAPI: false, home: home)
    }

    static func hasLocalDefinitions(home: URL, asking ask: (_ arguments: [String]) async -> String?) async -> Bool {
        guard executableURL != nil,
              let cache = await ask(["--cache"]).flatMap(folder(answering:)),
              let repository = await ask(["--repository"]).flatMap(folder(answering:)),
              let prefix = await ask(["--prefix"]).flatMap(folder(answering:))
        else { return false }
        let files = settingsFiles(system: systemSettingsFile, prefix: prefix, home: home)
        // A tap is installed when its folder is there (`Tap#installed?`).
        let taps = repository.appending(path: "Library/Taps/homebrew", directoryHint: .isDirectory)
        let hasCoreTaps = ["homebrew-core", "homebrew-cask"].allSatisfy { tap in
            var isFolder: ObjCBool = false
            let path = taps.appending(path: tap).path(percentEncoded: false)
            return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
        }
        let readsItsTaps = hasCoreTaps && readsTheTaps(settingsIn: files)
        let tag = definitionsTag(repository: repository)
        let readsThePair = await ask(["--version"]).flatMap(version(answering:)).map {
            HomebrewInstallation(version: $0, prefix: prefix, repository: repository).keepsTheDefinitionsAsAPair
        } ?? false
        return hasLocalDefinitions(inCache: cache, tag: tag, readsTheTaps: readsItsTaps, readsThePair: readsThePair)
    }

    /// The folder of the person's own `brew.env` as `bin/brew` names it for Peel, which passes no `XDG_CONFIG_HOME`:
    /// from a `HOMEBREW_XDG_CONFIG_HOME` the system's or the prefix's file sets, taken as written, else `~/.homebrew`.
    static func userConfiguration(home: URL, system: URL, prefix: URL) -> URL {
        let files = [system, prefix.appending(path: "etc/homebrew/brew.env")]
        guard let folder = setting("HOMEBREW_XDG_CONFIG_HOME", in: files), !folder.isEmpty else {
            return home.appending(path: ".homebrew", directoryHint: .isDirectory)
        }
        return URL(filePath: folder, directoryHint: .isDirectory).appending(path: "homebrew", directoryHint: .isDirectory)
    }

    /// The platform Homebrew names its copy for (`Utils::Bottles.tag`), `arm64_tahoe` say: its own name for this
    /// macOS from its table of releases, after `arm64_` while its Ruby runs on Apple silicon, as an Intel one runs
    /// translated. Nil when the table can't be read or names no release for this macOS.
    static func definitionsTag(repository: URL) -> String? {
        let library = repository.appending(path: "Library/Homebrew", directoryHint: .isDirectory)
        guard let table = BoundedRead.data(at: library.appending(path: "macos_version.rb"), maximum: 64 * 1_024) else {
            return nil
        }
        let ruby = library.appending(path: "vendor/portable-ruby/current/bin/ruby")
        let rubyArchitectures = MachOHeader.architectures(ofExecutableAt: ruby) ?? []
        return definitionsTag(
            releases: String(decoding: table, as: UTF8.self),
            macOS: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
            onAppleSilicon: HostArchitecture.isAppleSilicon
                && (rubyArchitectures.isEmpty || rubyArchitectures.contains(.arm64))
        )
    }

    /// The tag for `major` in Homebrew's table of releases, whose lines read `tahoe:       "26",`.
    static func definitionsTag(releases: String, macOS major: Int, onAppleSilicon: Bool) -> String? {
        let name = releases.split(separator: "\n").lazy.compactMap { line in
            line.wholeMatch(of: /\s*([a-z][a-z0-9_]*):\s*"([0-9.]+)",?\s*/).map { (String($0.1), String($0.2)) }
        }.first { $0.1 == String(major) }?.0
        return name.map { onAppleSilicon ? "arm64_\($0)" : $0 }
    }

    /// A settings file `bin/brew` reads from a shell that sets `XDG_CONFIG_HOME` to `~/.config`, and not when Peel runs
    /// it, since Peel runs it without the shell's settings and Homebrew then reads `~/.homebrew/brew.env`. Nil when
    /// Homebrew's own files name another folder for the person's settings.
    public static func unreadSettingsFile(prefix: URL) -> URL? {
        unreadSettingsFile(home: .homeDirectory, system: systemSettingsFile, prefix: prefix)
    }

    static func unreadSettingsFile(home: URL, system: URL, prefix: URL) -> URL? {
        let read = userConfiguration(home: home, system: system, prefix: prefix).path(percentEncoded: false)
        guard read == home.appending(path: ".homebrew", directoryHint: .isDirectory).path(percentEncoded: false) else {
            return nil
        }
        let file = home.appending(path: ".config/homebrew/brew.env")
        var isFolder: ObjCBool = false
        let isThere = FileManager.default.fileExists(atPath: file.path(percentEncoded: false), isDirectory: &isFolder)
        return isThere && !isFolder.boolValue ? file : nil
    }

    @concurrent
    public static func settingsPlaces(prefix: URL?) async -> (unreadFile: URL?, folders: [URL]) {
        prefix.map { (unreadSettingsFile(prefix: $0), settingsFolders(prefix: $0)) } ?? (nil, [])
    }

    static let systemSettingsFile = URL(filePath: "/etc/homebrew/brew.env")

    /// The `brew.env` files `bin/brew` reads when Peel runs it, with the person's in the folder it names for Peel.
    static func settingsFiles(system: URL, prefix: URL, home: URL) -> [URL] {
        let user = userConfiguration(home: home, system: system, prefix: prefix)
        return settingsFiles(system: system, prefix: prefix, userConfiguration: user)
    }

    /// The folders of the `brew.env` files `bin/brew` reads when Peel runs it, each once.
    public static func settingsFolders(prefix: URL) -> [URL] {
        settingsFolders(home: .homeDirectory, system: systemSettingsFile, prefix: prefix)
    }

    static func settingsFolders(home: URL, system: URL, prefix: URL) -> [URL] {
        var seen = Set<String>()
        return settingsFiles(system: system, prefix: prefix, home: home).compactMap { file in
            let folder = PathPattern.comparablePath(of: file.deletingLastPathComponent())
            return seen.insert(folder).inserted ? URL(filePath: folder, directoryHint: .notDirectory) : nil
        }
    }

    /// The `brew.env` files `bin/brew` reads before every command, in its order: the system's, the prefix's, the
    /// user's, and the system's once more when it says it takes priority.
    static func settingsFiles(system: URL, prefix: URL, userConfiguration: URL) -> [URL] {
        let files = [
            system,
            prefix.appending(path: "etc/homebrew/brew.env"),
            userConfiguration.appending(path: "brew.env"),
        ]
        let takesPriority = setting("HOMEBREW_SYSTEM_ENV_TAKES_PRIORITY", in: [system]).map { !$0.isEmpty } == true
        return files + (takesPriority ? [system] : [])
    }

    /// Whether the last line among `files` that sets `HOMEBREW_NO_INSTALL_FROM_API` sets it to anything but blank,
    /// which makes Homebrew read its taps. Peel's own environment never sets it.
    static func readsTheTaps(settingsIn files: [URL]) -> Bool {
        let value = setting("HOMEBREW_NO_INSTALL_FROM_API", in: files) ?? ""
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether the settings `bin/brew` reads have Homebrew fetch its lists before it answers any Ruby command, `brew
    /// config` among them (`Homebrew::API.fetch_api_files!`): `HOMEBREW_FORCE_API_AUTO_UPDATE` turned on, or
    /// `HOMEBREW_NO_AUTO_UPDATE`, which Peel sets, turned off. So this is what can be known without running it.
    public static func fetchesItsListsFirst(prefix: URL) -> Bool {
        fetchesItsListsFirst(
            settingsIn: settingsFiles(system: systemSettingsFile, prefix: prefix, home: .homeDirectory)
        )
    }

    static func fetchesItsListsFirst(settingsIn files: [URL]) -> Bool {
        // `env_config.rb`: the first is off when blank or one of these, the second only when blank.
        let force = setting("HOMEBREW_FORCE_API_AUTO_UPDATE", in: files)?.trimmingCharacters(in: .whitespaces)
        if let force, !["", "false", "no", "off", "nil", "0"].contains(force.lowercased()) { return true }
        return setting("HOMEBREW_NO_AUTO_UPDATE", in: files)?.trimmingCharacters(in: .whitespaces).isEmpty == true
    }

    /// The value the last line of `files` gives `name`, read as `bin/brew` reads them (`read -r`): a line counts only
    /// once it ends, trimmed of spaces and tabs, and the value is what follows the equals sign.
    static func setting(_ name: String, in files: [URL]) -> String? {
        var value: String?
        for file in files {
            guard let data = BoundedRead.data(at: file, maximum: 64 * 1_024) else { continue }
            let lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
            for line in lines.dropLast() {
                let trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
                if trimmed.hasPrefix(name + "=") {
                    value = String(trimmed.dropFirst(name.count + 1))
                }
            }
        }
        return value
    }

    /// Returns whether `cache` holds that copy. In Homebrew 6.0.0 and later, the copy is one file named for the
    /// platform Homebrew reads it for (`tag`), like `api/internal/packages.arm64_tahoe.jws.json`: a file left for
    /// an older macOS is no copy, since Homebrew downloads the one it wants. Earlier versions keep one file for
    /// formulae and one for casks (`cmd/update.sh` in 5.1.9), and both must be there: a query of either kind
    /// downloads its file when it is missing. That pair counts only for a Homebrew known to be older (`readsThePair`):
    /// a later one leaves it behind until its next update and downloads the file of its platform. A Homebrew that
    /// reads its taps needs neither. Without the platform's name, any copy counts.
    static func hasLocalDefinitions(inCache cache: URL, tag: String?, readsTheTaps: Bool, readsThePair: Bool) -> Bool {
        guard !readsTheTaps else { return true }
        let api = cache.appending(path: "api", directoryHint: .isDirectory)
        let internalFolder = api.appending(path: "internal", directoryHint: .isDirectory)
        let copies = tag.map { ["packages.\($0).jws.json"] }
            ?? (try? FileManager.default.contentsOfDirectory(atPath: internalFolder.path(percentEncoded: false)))?
                .filter { $0.hasPrefix("packages.") && $0.hasSuffix(".jws.json") } ?? []
        if copies.contains(where: {
            FileManager.default.fileExists(atPath: internalFolder.appending(path: $0).path(percentEncoded: false))
        }) {
            return true
        }
        return readsThePair && ["formula.jws.json", "cask.jws.json"].allSatisfy {
            FileManager.default.fileExists(atPath: api.appending(path: $0).path(percentEncoded: false))
        }
    }

    /// When Homebrew last checked for new versions: the date of its definitions file while it reads its API, as by
    /// default, since a fetch of its own code leaves them as they were, else when `.git/FETCH_HEAD` was last touched.
    @concurrent
    public static func lastUpdateCheck(asking answers: Answers = Answers()) async -> Date? {
        await lastUpdateCheck(home: .homeDirectory, system: systemSettingsFile) { await answers.answer($0) }
    }

    static func lastUpdateCheck(
        home: URL, system: URL, asking ask: (_ arguments: [String]) async -> String?
    ) async -> Date? {
        guard let repository = await ask(["--repository"]).flatMap(folder(answering:)) else { return nil }
        let cache = await ask(["--cache"]).flatMap(folder(answering:))
        let prefix = await ask(["--prefix"]).flatMap(folder(answering:))
        return await SlowRead.answer(onTheDiskOf: repository) {
            guard let cache, let prefix else { return lastUpdateCheck(inRepository: repository) }
            let files = settingsFiles(system: system, prefix: prefix, home: home)
            return lastUpdateCheck(
                inRepository: repository, cache: cache, readsTheTaps: readsTheTaps(settingsIn: files)
            )
        } ?? nil
    }

    static func lastUpdateCheck(inRepository repository: URL, cache: URL, readsTheTaps: Bool) -> Date? {
        let fetched = lastUpdateCheck(inRepository: repository)
        guard !readsTheTaps else { return fetched }
        return definitionsChecks(inCache: cache).max() ?? fetched
    }

    /// The dates of the packages files in Homebrew's API cache, which it sets at every download or revalidation
    /// (`api.rb`). One it pins to 1970, after a download it couldn't verify, says nothing.
    static func definitionsChecks(inCache cache: URL) -> [Date] {
        let folder = cache.appending(path: "api/internal", directoryHint: .isDirectory)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        return names.filter { $0.hasPrefix("packages.") && $0.hasSuffix(".jws.json") }
            .compactMap { FileIdentity.of(folder.appending(path: $0))?.modificationDate }
            .filter { $0 > Date(timeIntervalSince1970: 2 * 24 * 60 * 60) }
    }

    /// Homebrew reads the file only as a regular file (`find -type f` in `utils/auto-update.sh`), never through a link.
    static func lastUpdateCheck(inRepository repository: URL) -> Date? {
        FileIdentity.of(repository.appending(path: ".git/FETCH_HEAD"))?.modificationDate
    }

    @concurrent
    public static func installedPackages() async throws(CommandFailure) -> [HomebrewPackage] {
        try await installed().packages
    }

    /// The formulae installed, by name, as Homebrew counts them (`Formula.racks` in Homebrew 7's `formula.rb`): the
    /// folders of its Cellar, not hidden and not links, that hold a folder. Empty where there is no Homebrew, and nil
    /// where there is one Peel won't run or the Cellar can't be asked or listed: then they aren't known.
    @concurrent
    public static func installedFormulae(asking answers: Answers = Answers()) async -> Set<String>? {
        guard let brew = await brewToRun() else { return nil }
        guard brew.executable != nil else { return brew.isNotRun ? nil : [] }
        guard let cellar = await cellar(asking: answers) else { return nil }
        return formulae(inCellar: cellar)
    }

    /// Where Homebrew keeps its formulae, as it answers (`brew --cellar`, which `brew.sh` answers without Ruby), or
    /// nil where no `brew` runs or it doesn't answer.
    public static func cellar(asking answers: Answers = Answers()) async -> URL? {
        guard executableURL != nil else { return nil }
        return await answers.answer(["--cellar"]).flatMap(folder(answering:))
    }

    static func formulae(inCellar cellar: URL) -> Set<String>? {
        let racks: [String]
        do {
            racks = try FileManager.default.contentsOfDirectory(atPath: cellar.path(percentEncoded: false))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch {
            return nil
        }
        return Set(racks.filter { name in
            guard !name.hasPrefix(".") else { return false }
            // Without the slash at its end, since `lstat` follows a link named with one.
            let rack = cellar.appending(path: name, directoryHint: .notDirectory).path(percentEncoded: false)
            var info = stat()
            guard lstat(rack, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  let kegs = try? FileManager.default.contentsOfDirectory(atPath: rack)
            else { return false }
            var isFolder: ObjCBool = false
            return kegs.contains { keg in
                FileManager.default.fileExists(atPath: rack + "/" + keg, isDirectory: &isFolder) && isFolder.boolValue
            }
        })
    }

    /// The installed packages, each with what Homebrew's own settings make of it, and those settings, or nil when
    /// Homebrew would not say them.
    public static func installed(asking answers: Answers = Answers()) async throws(CommandFailure)
        -> (packages: [HomebrewPackage], overrides: Overrides?) {
        // Read first, so a check made while the packages are read leaves them dated older than they are, never newer.
        let checked = await lastUpdateCheck(asking: answers)
        async let settings = overrides()
        let asked = Date.now
        let output = try await answer(["info", "--json=v2", "--installed"])
        let caskroom = await answers.answer(["--caskroom"]).flatMap(folder(answering:))
        let cellar = await cellar(asking: answers)
        let answered = Data(output.utf8)
        guard let packages = parseInstalled(answered, caskroom: caskroom, cellar: cellar, askedAt: asked) else {
            throw CommandFailure(output: output)
        }
        let overrides = await settings
        let refused = Set(packages.compactMap(\.tapWithoutDefinition))
        let untrusted = refused.isEmpty ? [] : await untrustedTaps(among: refused)
        let noted = packages.map {
            $0.noting(lastUpdateCheck: checked).noting(overrides).noting(untrustedTaps: untrusted)
        }
        return (await checkedOnThisMac(noted, pkgutil: PackageReceipts.pkgutil), overrides)
    }

    /// Which of `taps` are installed and not trusted, as `brew tap-info` says. Empty when it does not answer.
    static func untrustedTaps(among taps: Set<String>) async -> Set<String> {
        guard let output = try? await answer(["tap-info", "--json=v1"] + taps.sorted()) else { return [] }
        return untrustedTaps(inTapInfo: Data(output.utf8))
    }

    static func untrustedTaps(inTapInfo data: Data) -> Set<String> {
        struct Tap: Decodable {
            let name: String
            let installed: Bool?
            let trusted: Bool?
        }
        let taps = (try? JSONDecoder().decode([Tap].self, from: data)) ?? []
        return Set(taps.filter { $0.installed == true && $0.trusted == false }.map(\.name))
    }

    /// The installed packages with what this Mac says of them: the receipts their casks name, where those packages
    /// wrote apps, and whether their apps are gone.
    static func checkedOnThisMac(
        _ packages: [HomebrewPackage],
        pkgutil: @escaping PackageReceipts.Pkgutil,
        installedApps: @escaping @Sendable () async -> [URL] = { await AppCatalog.places() }
    ) async -> [HomebrewPackage] {
        let receipts = await PackageReceipts.identifiers(pkgutil: pkgutil)
        let onThisMac = AskedOnce(installedApps)
        return await packages.concurrentMap(width: PackageReceipts.concurrentReceipts) { package in
            let named = await PackageReceipts.packages(matching: package.packageIdentifiers, pkgutil: pkgutil)
            let apps = await PackageReceipts.apps(installedBy: named, pkgutil: pkgutil) { await onThisMac.answer() }
            return package.noting(receipts: receipts).noting(packages: named).noting(packagedApps: apps)
                .checkingWhatItInstalled()
        }
    }

    /// Returns the name of every cask Homebrew knows of, read from its local copy of the definitions. It needs
    /// no network and is quick enough to ask on every scan.
    @concurrent
    public static func caskTokens() async -> Set<String> {
        guard let output = try? await answer(["casks"]) else { return [] }
        return Set(
            output.split(whereSeparator: \.isNewline)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        )
    }

    /// Returns the name of every formula Homebrew knows of, read from its local copy of the definitions.
    @concurrent
    public static func formulaNames() async -> Set<String> {
        guard let output = try? await answer(["formulae"]) else { return [] }
        return Set(
            output.split(whereSeparator: \.isNewline)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        )
    }

    /// Asks about several formulae. Only names from `formulaNames()` are ever passed in.
    @concurrent
    public static func formulae(named names: [String]) async -> [HomebrewPackage] {
        await info("--formula", about: names).filter { $0.kind == .formula }
    }

    /// Asks about several casks. Only names from `caskTokens()` are ever passed in.
    @concurrent
    public static func casks(named tokens: [String]) async -> [HomebrewPackage] {
        await info("--cask", about: tokens).filter { $0.kind == .cask }
    }

    /// Past this many calls Homebrew is refusing more than a name or two, and what is left stays unasked. One name
    /// it can't read among 200 takes 17.
    private static let mostCallsForOneQuestion = 32

    /// Asks about `names` in one call, which is quicker than a call for each. Homebrew refuses a whole call over one
    /// definition it can't read, so a call it refuses is asked again in halves, which leaves out only what it can't
    /// read. A call that got no answer at all isn't asked again: Homebrew didn't run, or ran out of time.
    private static func info(_ kind: String, about names: [String]) async -> [HomebrewPackage] {
        var found: [HomebrewPackage] = []
        var pending = names.isEmpty ? [] : [names[...]]
        var calls = 0
        while let asked = pending.popLast(), calls < mostCallsForOneQuestion, !Task.isCancelled {
            calls += 1
            guard let attempt = try? await execute(
                arguments(["info", "--json=v2", kind], naming: Array(asked)), autoUpdate: false,
                timeout: longestAnswer
            ) else { break }
            if attempt.status == 0 {
                found += parseInstalled(Data(attempt.standardOutput.utf8)) ?? []
            } else if asked.count > 1 {
                let middle = asked.startIndex + asked.count / 2
                pending += [asked[middle...], asked[..<middle]]
            }
        }
        return found
    }

    /// Upgrades `package` with no time limit, since Homebrew builds some packages on this Mac and that can take
    /// hours: `onOutput` is handed what Homebrew writes as it writes it, so the person can follow it, and the
    /// upgrade stops when its task is canceled.
    @concurrent
    public static func upgrade(
        _ package: HomebrewPackage,
        onOutput: @escaping @Sendable (Data) -> Void
    ) async throws(CommandFailure) -> String {
        let arguments = Self.arguments(upgradeWords(for: package), naming: [package.name])
        return try await execute(
            arguments, autoUpdate: true, timeout: nil, inWritingOrder: true, onOutput: onOutput,
            changesApps: package.kind.changesApps, caskOptions: caskOptions(of: package)
        ).transcript()
    }

    /// Upgrades `packages` the same way.
    @concurrent
    public static func upgrade(
        _ packages: [HomebrewPackage],
        onOutput: @escaping @Sendable (Data) -> Void
    ) async throws(CommandFailure) -> String {
        // Said once: every call below would fail the same way.
        guard executableURL != nil else { throw CommandFailure(output: notInstalled) }
        return try await upgrade(packages) { arguments, kind, caskOptions throws(CommandFailure) in
            try await execute(
                arguments, autoUpdate: true, timeout: nil, inWritingOrder: true, onOutput: onOutput,
                changesApps: kind.changesApps, caskOptions: caskOptions
            )
        }
    }

    /// Formulae and casks go in separate calls because a name can belong to both, and so do casks with other options.
    /// Every call is made even when one before it failed, but none once the run was stopped.
    static func upgrade(
        _ packages: [HomebrewPackage],
        execute: (
            _ arguments: [String], _ kind: HomebrewPackage.Kind, _ caskOptions: String?
        ) async throws(CommandFailure) -> Attempt
    ) async throws(CommandFailure) -> String {
        var output = ""
        var didFail = false
        var wasStopped = false
        var calls: [(kind: HomebrewPackage.Kind, words: [String], options: String?, names: [String])] = []
        for package in packages.filter({ $0.kind == .formula }) + packages.filter({ $0.kind == .cask }) {
            let options = caskOptions(of: package), words = upgradeWords(for: package)
            if let call = calls.firstIndex(where: { $0.words == words && $0.options == options }) {
                calls[call].names.append(package.name)
            } else {
                calls.append((package.kind, words, options, [package.name]))
            }
        }
        for (kind, words, options, names) in calls where !wasStopped {
            do {
                let attempt = try await execute(arguments(words, naming: names), kind, options)
                output += attempt.output
                didFail = didFail || attempt.status != 0
            } catch {
                // A failure is one sentence with no line ending, and the next call's report starts on a line of
                // its own.
                if let said = error.output { output += said.hasSuffix("\n") ? said : said + "\n" }
                didFail = true
                wasStopped = error.wasStopped
            }
        }
        guard !didFail else { throw CommandFailure(output: output, wasStopped: wasStopped) }
        return output
    }

    /// Without the `HOMEBREW_CASK_OPTS` of its install, an upgrade moves the app to `/Applications` (`cask/config.rb`).
    static func caskOptions(of cask: HomebrewPackage) -> String? {
        struct Config: Decodable {
            let env: [String: CaskValue]?
        }
        guard let folder = cask.caskroomFolder,
              let data = BoundedRead.data(at: folder.appending(path: ".metadata/config.json")),
              let saved = (try? JSONDecoder().decode(Config.self, from: data))?.env
        else { return nil }
        let options = saved.filter { !$0.value.strings.isEmpty }.sorted { $0.key < $1.key }.map { name, value in
            let option = name == "languages" ? "language" : name.replacing("_", with: "-")
            return "--\(option)=\(value.strings.joined(separator: ","))".quotedForTheShell
        }
        return options.isEmpty ? nil : options.joined(separator: " ")
    }

    /// Returns the version and prefix of the Homebrew at `executableURL`. The prefix is the folder holding the
    /// `bin` that `brew` was found in, never one the environment names.
    @concurrent
    public static func installation(asking answers: Answers = Answers()) async -> HomebrewInstallation? {
        guard executableURL != nil, let version = await answers.answer(["--version"]) else { return nil }
        let found = installation(
            versionAnswer: version,
            prefixAnswer: await answers.answer(["--prefix"]),
            cellarAnswer: await answers.answer(["--cellar"]),
            repositoryAnswer: await answers.answer(["--repository"])
        )
        return found?.judgedForThisAccount()
    }

    /// The installation as Homebrew describes it. Its prefix and Cellar are asked, never worked out from where `brew`
    /// is: run from its repository, `bin/brew` moves the prefix to /usr/local when /usr/local/bin/brew leads there, and
    /// the Cellar is in the repository when there is one.
    static func installation(
        versionAnswer: String,
        prefixAnswer: String?,
        cellarAnswer: String?,
        repositoryAnswer: String? = nil
    ) -> HomebrewInstallation? {
        guard let version = Homebrew.version(answering: versionAnswer),
              let prefix = prefixAnswer.flatMap(folder(answering:)),
              let cellar = cellarAnswer.flatMap(folder(answering:))
        else { return nil }
        return HomebrewInstallation(
            version: version,
            prefix: URL(filePath: PathPattern.comparablePath(of: prefix), directoryHint: .notDirectory),
            cellar: cellar,
            repository: repositoryAnswer.flatMap(folder(answering:))
        )
    }

    /// The version in the first line of `brew --version`, `Homebrew <version>`; anything under it names a tap.
    static func version(answering answer: String) -> String? {
        guard let first = answer.split(whereSeparator: \.isNewline).first else { return nil }
        let line = first.trimmingCharacters(in: .whitespaces)
        let label = "Homebrew "
        let version = line.hasPrefix(label) ? String(line.dropFirst(label.count)) : line
        return version.isEmpty ? nil : version
    }

    /// Homebrew's own Brewfile for this Mac, from `brew bundle dump`: the taps with the addresses they came from,
    /// what was installed on request, and what this Mac trusts, as `brew bundle` reads them back on a new Mac.
    /// Like `installedPackages()`, it is asked only once Homebrew's definitions are on this Mac.
    @concurrent
    public static func brewfile(
        from installation: HomebrewInstallation, alsoNaming unread: [HomebrewPackage]
    ) async throws(CommandFailure) -> String {
        guard installation.writesABrewfile else {
            throw CommandFailure(
                output: "Homebrew \(installation.version) keeps `brew bundle` in a tap it would download. "
                    + "Run `\(wordForTerminal) update` first."
            )
        }
        return brewfile(
            try await answer(["bundle", "dump", "--file=-", "--tap", "--formula", "--cask"]), alsoNaming: unread
        )
    }

    /// A Brewfile is Ruby that `brew bundle` runs, so only a name Homebrew could have given is written in it.
    static func brewfile(_ dump: String, alsoNaming unread: [HomebrewPackage]) -> String {
        let lines = unread.filter { $0.isInstalledOnRequest && $0.fullName.utf8.allSatisfy(isUsedInNames) }
            .map { "brew \"\($0.fullName)\"\n" }
        guard !lines.isEmpty else { return dump }
        return dump + (dump.isEmpty || dump.hasSuffix("\n") ? "" : "\n")
            + "# Homebrew left these out, since it could not read them.\n" + lines.joined()
    }

    private static func isUsedInNames(_ byte: UInt8) -> Bool {
        UInt8(ascii: "a")...UInt8(ascii: "z") ~= byte || UInt8(ascii: "A")...UInt8(ascii: "Z") ~= byte
            || UInt8(ascii: "0")...UInt8(ascii: "9") ~= byte || "+-._@/".utf8.contains(byte)
    }

    /// What `brew cleanup` would do, as its dry run says.
    public struct CleanupPreview: Sendable, Hashable {
        /// What it would free, leaving out the formulae it would autoremove. Nil when Homebrew's words can't be read.
        public let bytes: Int64?
        /// The formulae it would uninstall for good because nothing needs them anymore.
        public let autoremoved: [String]
    }

    /// What `brew cleanup` would do. Nothing is removed: `--dry-run` only reports.
    @concurrent
    public static func cleanupPreview(
        asWrittenBy installation: HomebrewInstallation?, keeping kept: [String]
    ) async -> CleanupPreview? {
        guard let output = try? await execute(
            ["cleanup", "--dry-run"], autoUpdate: false, keeping: kept, timeout: longestAnswer
        ).answer() else { return nil }
        return CleanupPreview(
            bytes: reclaimableBytes(in: output, countsInThousands: installation?.countsInThousands ?? true),
            autoremoved: autoremovedFormulae(in: output)
        )
    }

    /// Reads the formulae named under the "Would autoremove" headline, one to a line.
    static func autoremovedFormulae(in output: String) -> [String] {
        let lines = output.split(whereSeparator: \.isNewline).map(String.init)
        guard let headline = lines.firstIndex(where: { $0.hasPrefix("==> Would autoremove") }) else { return [] }
        return Array(lines[(headline + 1)...].prefix { !$0.isEmpty && !$0.contains(" ") })
    }

    /// Reads the total from the one sentence where Homebrew gives it, such as "would free approximately
    /// 61.2MB". Homebrew prints it only when the total is not zero, and lists every file it would remove
    /// ("Would remove: <path> (<size>)"), so a run that lists no file frees nothing. Output worded any other way
    /// gives nil rather than a made-up figure. Homebrew's largest unit is GB.
    static func reclaimableBytes(in output: String, countsInThousands: Bool) -> Int64? {
        guard output.contains("would free approximately") || output.contains("Would remove: ") else { return 0 }
        guard let match = output.firstMatch(of: /would free approximately ([0-9]+(?:\.[0-9]+)?)(GB|MB|KB|B)/),
              let size = Double(match.1)
        else { return nil }
        let step = countsInThousands ? 1000.0 : 1024.0
        let multiplier: Double = switch match.2 {
        case "B": 1
        case "KB": step
        case "MB": step * step
        default: step * step * step
        }
        // `Int64(exactly:)` gives nil for a figure too large to hold, where `Int64(_:)` would crash.
        return Int64(exactly: (size * multiplier).rounded())
    }

    /// Returns what `brew doctor --json` found. Only a Homebrew whose `reportsHealthAsJSON` is true understands
    /// it; an older one is asked for `healthReport()` instead.
    @concurrent
    public static func health() async throws(CommandFailure) -> [HomebrewFinding] {
        let attempt = try await execute(
            ["doctor", "--json"], autoUpdate: false, timeout: longestCommand, writesLinesAsTheyGo: false
        )
        guard let report = try? JSONDecoder().decode(DoctorReport.self, from: Data(attempt.standardOutput.utf8)) else {
            throw CommandFailure(output: attempt.output)
        }
        return report.findings.map(\.finding)
    }

    @concurrent
    public static func vulnerabilities() async throws(CommandFailure) -> HomebrewVulnerabilityReport {
        let attempt = try await execute(["vulns", "--json"], autoUpdate: false, timeout: longestCommand)
        guard
            var report = (try? JSONDecoder().decode(VulnsReport.self, from: Data(attempt.standardOutput.utf8)))?.report
        else {
            throw CommandFailure(output: attempt.output)
        }
        report.caveats = caveats(in: attempt.standardError, besidesThoseAbout: report.checkedTheCurrentFormula)
        return report
    }

    /// What Homebrew warned of, without the message that only lists `formulae`: the report names those.
    static func caveats(in warnings: String, besidesThoseAbout formulae: [String]) -> String {
        var messages: [[Substring]] = [[]]
        for line in warnings.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("Warning: ") || line.hasPrefix("Error: ") { messages.append([]) }
            messages[messages.count - 1].append(line)
        }
        return messages
            .filter { message in
                let listed = message.filter { $0.first?.isWhitespace == true }.map { $0.trimmingPrefix(/\s+/) }
                return listed.isEmpty || Set(listed) != Set(formulae.map { $0[...] })
            }
            .map { $0.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    /// Returns what `brew doctor` prints, for a Homebrew that cannot be asked for JSON.
    @concurrent
    public static func healthReport() async -> String {
        let attempt = try? await execute(
            ["doctor"], autoUpdate: false, timeout: longestCommand, inWritingOrder: true, writesLinesAsTheyGo: false
        )
        return attempt?.output ?? ""
    }

    /// `kept` are the formulae Homebrew must not autoremove afterward.
    @concurrent
    public static func uninstall(
        _ package: HomebrewPackage, keeping kept: [String]
    ) async throws(CommandFailure) -> String {
        let arguments = Self.arguments(uninstallWords(for: package), naming: [package.name])
        return try await execute(
            arguments, autoUpdate: false, keeping: kept, timeout: longestCommand, inWritingOrder: true,
            changesApps: package.kind.changesApps
        ).transcript()
    }

    /// Homebrew never upgrades a cask installed by hand, while a reinstall gets its new installer.
    public static func upgradeWords(for package: HomebrewPackage) -> [String] {
        guard !package.isInstalledByHand else { return ["reinstall", package.kind.option] }
        return ["upgrade", package.kind.option] + (package.isMissingItsUninstallScript ? ["--force"] : [])
    }

    /// `brew uninstall` deletes one version of a formula; with `--force` all of them, a pinned one too.
    public static func uninstallWords(for package: HomebrewPackage) -> [String] {
        let isForced = package.hasOlderVersions && !package.isPinned || package.isMissingItsUninstallScript
        return ["uninstall", package.kind.option] + (isForced ? ["--force"] : [])
    }

    @concurrent
    public static func updateMetadata() async throws(CommandFailure) -> String {
        try await run(["update"], autoUpdate: false)
    }

    /// How much `brew cleanup` removes, each besides the old versions and the formulae nothing needs (`brew cleanup
    /// --help`): what Homebrew judges stale, every cache file older than some days, or every download but those of
    /// what is installed now.
    public enum Cleanup: Sendable, Hashable {
        case standard
        case olderThan(days: Int)
        case everyDownload

        var arguments: [String] {
            switch self {
            case .standard: ["cleanup"]
            case .olderThan(let days): ["cleanup", "--prune=\(days)"]
            case .everyDownload: ["cleanup", "--scrub"]
            }
        }
    }

    /// `kept` are the formulae Homebrew must neither clean up nor autoremove.
    @concurrent
    public static func cleanup(
        _ cleanup: Cleanup = .standard, keeping kept: [String]
    ) async throws(CommandFailure) -> String {
        try await execute(
            cleanup.arguments, autoUpdate: false, keeping: kept, timeout: longestCommand, inWritingOrder: true
        ).transcript()
    }

    static let repairTapsArguments = ["tap", "--repair"]

    /// Adds the links a tap's manual pages and completions are missing, and corrects a tap whose upstream renamed its
    /// main branch (`brew tap --help`). It deletes nothing.
    @concurrent
    public static func repairTaps() async throws(CommandFailure) -> String {
        try await execute(repairTapsArguments, autoUpdate: false, timeout: longestCommand, inWritingOrder: true)
            .transcript()
    }

    /// True when Homebrew, its own `brew.env` files read, still keeps every formula in `kept`. Such a file can
    /// replace the list Peel gives it, and `brew config` says what is in effect.
    @concurrent
    public static func keepsEvery(_ kept: [String]) async -> Bool {
        guard !kept.isEmpty else { return true }
        guard let config = try? await execute(["config"], autoUpdate: false, keeping: kept, timeout: longestAnswer)
            .answer() else { return false }
        return Set(kept).isSubset(of: keptFormulae(inConfig: config))
    }

    /// A package's name as the last word of a `brew` command for Terminal: as it is when it holds only letters, digits,
    /// and `._/@+-`, otherwise in single quotes, and after `--` when it begins with `-`. The name comes from Homebrew's
    /// own files, and a file in a tap can be called anything.
    public static func lastWord(naming name: String) -> String {
        let isPlain = name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._/@+-".contains($0)) }
        return (name.hasPrefix("-") ? "-- " : "") + (isPlain ? name : name.quotedForTheShell)
    }

    /// `words` and then `names` for one of Peel's own runs of `brew`, after `--`, so that `brew` reads a name that
    /// begins with `-` as a name and not as an option.
    static func arguments(_ words: [String], naming names: [String]) -> [String] {
        words + ["--"] + names
    }

    /// `command` for the person to run in Terminal, telling Homebrew to keep `kept`, the formulae the exclusions
    /// cover, as Peel's own runs do: an upgrade cleans up after itself and an uninstall removes what nothing needs,
    /// both for good. The list is quoted, since a folder in the Cellar can be called anything.
    public static func terminalCommand(_ command: String, keeping kept: [String]) -> String {
        guard !kept.isEmpty else { return command }
        let list = kept.joined(separator: ",").replacingOccurrences(of: "'", with: "'\\''")
        return "HOMEBREW_NO_CLEANUP_FORMULAE='\(list)' \(command)"
    }

    /// Reads the `HOMEBREW_NO_CLEANUP_FORMULAE: a,b` line of `brew config`'s answer.
    static func keptFormulae(inConfig config: String) -> Set<String> {
        let prefix = "HOMEBREW_NO_CLEANUP_FORMULAE: "
        let lines = config.split(whereSeparator: \.isNewline)
        guard let line = lines.first(where: { $0.hasPrefix(prefix) }) else { return [] }
        return Set(line.dropFirst(prefix.count).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
    }

    static func folder(answering answer: String) -> URL? {
        let lines = answer.split(whereSeparator: \.isNewline)
        guard lines.count == 1, let path = lines.first.map(String.init), path.hasPrefix("/") else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    static func parseInstalled(
        _ data: Data, caskroom: URL? = nil, cellar: URL? = nil, askedAt: Date = .now
    ) -> [HomebrewPackage]? {
        guard let response = try? JSONDecoder().decode(InfoResponse.self, from: data) else { return nil }

        let formulae = response.formulae.map { formula in
            HomebrewPackage(
                name: formula.name,
                kind: .formula,
                fullName: formula.fullName,
                summary: formula.desc,
                homepage: formula.homepage.flatMap(URL.init(webPage:)),
                installedVersion: formula.installed.last?.version,
                latestVersion: formula.versions.stable.map { stable in
                    (formula.revision ?? 0) > 0 ? "\(stable)_\(formula.revision ?? 0)" : stable
                },
                isOutdated: formula.outdated ?? false,
                isPinned: formula.pinned ?? false,
                isInstalledOnRequest: formula.installed.contains { $0.isInstalledOnRequest == true },
                dependencies: formula.dependencies ?? [],
                retirement: formula.retirement.value
            ).noting(versions: formula.installed.count)
        }
        let casks = response.casks.map { cask in
            let package = HomebrewPackage(
                name: cask.token,
                kind: .cask,
                fullName: cask.fullToken,
                summary: cask.desc,
                homepage: cask.homepage.flatMap(URL.init(webPage:)),
                installedVersion: cask.installed,
                latestVersion: cask.version,
                isOutdated: cask.outdated ?? false,
                isPinned: cask.pinned ?? false,
                isInstalledOnRequest: true,
                dependencies: [],
                appNames: cask.artifacts?.flatMap(\.appNames) ?? [],
                appTargets: cask.artifacts?.flatMap(\.appTargets) ?? [],
                appStanzas: cask.artifacts?.count(where: \.isAnApp) ?? 0,
                commandLinks: cask.artifacts?.flatMap(\.commandLinks) ?? [],
                otherTargets: cask.artifacts?.flatMap(\.otherTargets) ?? [],
                uninstallPatterns: cask.artifacts?.flatMap(\.uninstallPatterns) ?? [],
                uninstallDeletes: cask.artifacts?.flatMap(\.uninstallDeletes) ?? [],
                leftoverPatterns: cask.artifacts?.flatMap(\.leftoverPatterns) ?? [],
                emptyFolderPatterns: cask.artifacts?.flatMap(\.emptyFolderPatterns) ?? [],
                quitIdentifiers: cask.artifacts?.flatMap(\.quitIdentifiers) ?? [],
                packageIdentifiers: cask.artifacts?.flatMap(\.packageIdentifiers) ?? [],
                retirement: cask.retirement.value,
                upgradeNeedsAnAdministrator: cask.artifacts?.contains(where: \.upgradeNeedsAnAdministrator) ?? false,
                uninstallNeedsAnAdministrator: cask.artifacts?.contains(where: \.uninstallNeedsAnAdministrator)
                    ?? false,
                isInstalledByHand: cask.artifacts?.contains(where: \.isInstalledByHand) ?? false,
                uninstallLoginItems: cask.artifacts?.flatMap(\.uninstallLoginItems) ?? [],
                appUpdatesItself: cask.autoUpdates ?? false,
                bundleVersion: cask.bundleShortVersion
            ).placing(
                suites: cask.artifacts?.flatMap(\.suites) ?? [], takingAway: cask.artifacts?.flatMap(\.removals) ?? []
            )
            let listed = cask.isWithoutDefinition ? cask.tap.map(package.listedWithoutDefinition) ?? package : package
            guard let caskroom, cask.installed != nil else { return listed }
            return listed.kept(inCaskroom: caskroom)
        }
        let named = Set(response.formulae.flatMap { [$0.name] + ($0.oldNames ?? []) + ($0.aliases ?? []) })
        let unread = cellar.map { leftOut(of: named, in: $0, askedAt: askedAt) } ?? []
        return (formulae + unread + casks).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Homebrew leaves out without a word a formula it could not load, such as one from a tap it does not trust.
    private static func leftOut(of named: Set<String>, in cellar: URL, askedAt: Date) -> [HomebrewPackage] {
        (formulae(inCellar: cellar) ?? []).subtracting(named).compactMap { name in
            let rack = cellar.appending(path: name, directoryHint: .isDirectory)
            let versions = versions(in: rack)
            guard let version = versions.max(by: { VersionComparison.isNewer($1, than: $0) }) else { return nil }
            let receipt = BoundedRead.data(at: rack.appending(path: "\(version)/INSTALL_RECEIPT.json"))
                .flatMap { try? JSONDecoder().decode(FormulaReceipt.self, from: $0) }
            // One installed since then is only too new for the answer.
            guard receipt?.time.map({ $0 < askedAt.timeIntervalSince1970 }) != false else { return nil }
            let tap = receipt?.source?.tap
            let pin = cellar.deletingLastPathComponent().appending(path: "var/homebrew/pinned/\(name)")
            return HomebrewPackage(
                name: name,
                kind: .formula,
                fullName: tap.map { $0 == "homebrew/core" ? name : "\($0)/\(name)" },
                installedVersion: version,
                isPinned: pin.isSymbolicLink,
                isInstalledOnRequest: receipt?.isInstalledOnRequest ?? true,
                dependencies: receipt?.dependencies?.filter { $0.isDeclared == true }.compactMap(\.fullName) ?? []
            ).leftOut(from: tap).noting(versions: versions.count)
        }
    }

    static func versions(in rack: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: rack.path(percentEncoded: false))) ?? [])
            .filter { !$0.hasPrefix(".") }
    }

    private struct FormulaReceipt: Decodable {
        struct Source: Decodable {
            let tap: String?
        }

        struct Dependency: Decodable {
            enum CodingKeys: String, CodingKey {
                case fullName = "full_name"
                case isDeclared = "declared_directly"
            }

            let fullName: String?
            let isDeclared: Bool?
        }

        enum CodingKeys: String, CodingKey {
            case time, source
            case isInstalledOnRequest = "installed_on_request"
            case dependencies = "runtime_dependencies"
        }

        let time: TimeInterval?
        let source: Source?
        let isInstalledOnRequest: Bool?
        let dependencies: [Dependency]?
    }

    /// The time limit for a command that can run long, such as an uninstall or a cleanup. An upgrade has none.
    private static let longestCommand: TimeInterval = 30 * 60
    /// The time limit for a question Homebrew answers from its local files.
    private static let longestAnswer: TimeInterval = 2 * 60

    /// Runs a command whose output is shown to the user, and returns everything it printed.
    private static func run(_ arguments: [String], autoUpdate: Bool) async throws(CommandFailure) -> String {
        try await execute(arguments, autoUpdate: autoUpdate, timeout: longestCommand, inWritingOrder: true)
            .transcript()
    }

    /// Runs a command whose output Peel reads (JSON, a path, a list, or a version), and returns its stdout.
    private static func answer(
        _ arguments: [String], readsTheAPI: Bool = true, home: URL = .homeDirectory
    ) async throws(CommandFailure) -> String {
        try await execute(arguments, autoUpdate: false, timeout: longestAnswer, readsTheAPI: readsTheAPI, home: home)
            .answer()
    }

    struct Attempt {
        let status: Int32
        let standardOutput: String
        let standardError: String

        var output: String { standardOutput + standardError }

        /// Homebrew writes warnings to stderr and still exits 0, so an answer is what came on stdout alone:
        /// JSON with a warning after it is not JSON.
        func answer() throws(CommandFailure) -> String {
            guard status == 0 else { throw CommandFailure(output: output) }
            return standardOutput
        }

        func transcript() throws(CommandFailure) -> String {
            guard status == 0 else { throw CommandFailure(output: output) }
            return output
        }
    }

    /// What starts `executable`. The Homebrew in `/usr/local` on a Mac with Apple silicon is an Intel one
    /// (`cmd/vendor-install.sh`). Started as it is, its shell says arm64, which chooses the bottles, and its Ruby runs
    /// translated and says Intel, so it runs whole through Rosetta (`man arch`), as `arch -x86_64 brew` does.
    static func launch(
        of executable: URL, _ arguments: [String],
        isAppleSilicon: Bool = HostArchitecture.isAppleSilicon, hasRosetta: Bool = Rosetta.isInstalled
    ) -> (program: String, arguments: [String]) {
        let path = executable.path(percentEncoded: false)
        guard isAppleSilicon, hasRosetta, path.hasPrefix("/usr/local/") else { return (path, arguments) }
        return ("/usr/bin/arch", ["-x86_64", path] + arguments)
    }

    /// Runs `brew`, or `executable` when a test stands in for it, since a real upgrade would change this Mac. A run
    /// shown to the person keeps what Homebrew writes `inWritingOrder`: its warnings and errors among its steps.
    /// Homebrew is the account's own, which any of its programs can rewrite, so it runs on its own and reaches
    /// nothing given to Peel. Only a command the person asks for that `changesApps`, an upgrade or an uninstall,
    /// runs as Peel's, whose App Management it needs to replace or remove an app.
    static func execute(
        _ arguments: [String],
        autoUpdate: Bool,
        keeping kept: [String] = [],
        timeout: TimeInterval?,
        inWritingOrder: Bool = false,
        onOutput: (@Sendable (Data) -> Void)? = nil,
        executable: URL? = executableURL,
        readsTheAPI: Bool = true,
        home: URL = .homeDirectory,
        writesLinesAsTheyGo: Bool = true,
        changesApps: Bool = false,
        caskOptions: String? = nil
    ) async throws(CommandFailure) -> Attempt {
        guard let executable else {
            throw CommandFailure(output: Self.notInstalled)
        }
        if changesApps, leavesChangesToTerminal(running: executable) {
            throw CommandFailure(output: Self.changesOnlyWhereHomebrewInstallsItself)
        }
        var environment = environment(
            autoUpdate: autoUpdate, keeping: kept, executable: executable, readsTheAPI: readsTheAPI, home: home,
            writesLinesAsTheyGo: writesLinesAsTheyGo
        )
        environment["HOMEBREW_CASK_OPTS"] = caskOptions
        let launch = launch(of: executable, arguments)
        // Homebrew runs each command it starts in a group of its own and stops it only on an interrupt.
        let result = changesApps
            ? await Subprocess.run(
                launch.program, launch.arguments, environment: environment, timeout: timeout,
                errorsIntoOutput: inWritingOrder, interruptsFirst: true, onOutput: onOutput
            )
            : await Subprocess.runOnItsOwn(
                launch.program, launch.arguments, environment: environment, timeout: timeout,
                errorsIntoOutput: inWritingOrder, interruptsFirst: true, onOutput: onOutput
            )
        switch result {
        case .success(let output):
            return Attempt(status: output.status, standardOutput: output.text, standardError: output.errorText)
        case .failure(let failure):
            // A run someone follows shows Peel's own sentence where it happened, after what the tool wrote.
            onOutput?(Data((failure.explanation + "\n").utf8))
            throw CommandFailure(output: failure.explanation, wasStopped: failure == .canceled)
        }
    }

    /// What Homebrew's own settings undo of the environment Peel runs it in, or change of what it tells Peel.
    /// `bin/brew` reads `brew.env` files after that environment (`/etc/homebrew`, the prefix's `etc/homebrew`, and
    /// `~/.homebrew`), and a line there with no value turns one of Peel's settings off.
    public struct Overrides: OptionSet, Sendable, Hashable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// An upgrade runs `brew cleanup` by itself, which deletes old versions for good.
        public static let cleansUp = Overrides(rawValue: 1 << 0)
        /// Homebrew sends analytics when Peel runs it.
        public static let sendsAnalytics = Overrides(rawValue: 1 << 1)
        /// Homebrew may update its package lists, over the network, when Peel only asks about them.
        public static let updatesItself = Overrides(rawValue: 1 << 2)
        /// Homebrew leaves casks whose apps update themselves to those apps, and never counts one outdated.
        public static let leavesAppsThatUpdateThemselves = Overrides(rawValue: 1 << 3)
        /// An uninstall and Clean Up leave the formulae nothing needs anymore where they are.
        public static let keepsDependencies = Overrides(rawValue: 1 << 4)

        /// Reads `brew config`'s answer, which lists each setting in effect as `NAME: set`.
        init(config: String) {
            let set = Set(config.split(whereSeparator: \.isNewline).compactMap { line -> Substring? in
                guard line.hasSuffix(": set") else { return nil }
                return line.dropLast(": set".count)
            })
            self = []
            if !set.contains("HOMEBREW_NO_INSTALL_CLEANUP") { insert(.cleansUp) }
            if !set.contains("HOMEBREW_NO_ANALYTICS") { insert(.sendsAnalytics) }
            if !set.contains("HOMEBREW_NO_AUTO_UPDATE") || set.contains("HOMEBREW_FORCE_API_AUTO_UPDATE") { insert(.updatesItself) }
            if set.contains("HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS") { insert(.leavesAppsThatUpdateThemselves) }
            if set.contains("HOMEBREW_NO_AUTOREMOVE") { insert(.keepsDependencies) }
        }
    }

    /// What Homebrew's own settings undo, as it says itself. Nil when it would not say.
    @concurrent
    public static func overrides() async -> Overrides? {
        guard let config = try? await answer(["config"]) else { return nil }
        return Overrides(config: config)
    }

    /// The environment every `brew` call runs in. It is built from nothing rather than inherited: a `HOMEBREW_*`
    /// value set anywhere in the user's session would otherwise decide how Homebrew behaves, and
    /// `HOMEBREW_FORCE_API_AUTO_UPDATE` would undo the setting that keeps Peel off the network. Homebrew's own
    /// `brew.env` files are read after it and can still undo a setting here, which `overrides()` reports.
    static func environment(
        autoUpdate: Bool, keeping kept: [String] = [], executable: URL? = nil, readsTheAPI: Bool = true,
        home: URL = .homeDirectory, writesLinesAsTheyGo: Bool = true
    ) -> [String: String] {
        // `bin/brew` keeps this as the person's PATH, so `brew doctor` judges it: `sbin` stands beside `bin` for each.
        var path = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/local/sbin:/usr/bin:/bin:/usr/sbin:/sbin"
        // A Homebrew in a prefix of its own finds its own programs first, as the default ones do.
        if let executable {
            let bin = (executable.path(percentEncoded: false) as NSString).deletingLastPathComponent
            let sbin = ((bin as NSString).deletingLastPathComponent as NSString).appendingPathComponent("sbin")
            if !path.split(separator: ":").contains(Substring(bin)) {
                path = "\(bin):\(sbin):" + path
            }
        }
        var values = [
            "PATH": path,
            "HOME": home.pathAsHOME,
            "HOMEBREW_NO_ENV_HINTS": "1",
            // Without this every call pings Homebrew's analytics over the network.
            "HOMEBREW_NO_ANALYTICS": "1",
            "HOMEBREW_NO_COLOR": "1",
            // Otherwise an upgrade runs `brew cleanup` by itself, which deletes old versions and downloads for
            // good. Peel deletes those only through Clean Up, which asks first.
            "HOMEBREW_NO_INSTALL_CLEANUP": "1",
            // `brew upgrade` asks before it goes on unless this is set, and nobody is there to answer. It skips
            // the question only because no terminal is attached (`ask.rb`). A version without it ignores it.
            "HOMEBREW_NO_ASK": "1",
            // Peel asks a cask's apps to quit before an upgrade. Homebrew's own step would ask again through Apple
            // events, which macOS judges as Peel's. A version without it ignores it.
            "HOMEBREW_NO_UPGRADE_QUIT_CASKS": "1",
        ]
        // `brew.rb` writes each line as it goes only under `CI`. Otherwise Ruby holds what goes to standard output back
        // in a pipe, and an error printed after a step shows before it. `brew doctor` reads `CI` as a CI run, though,
        // and leaves out its check of the taps' branches, so it is asked without it.
        if writesLinesAsTheyGo {
            values["CI"] = "1"
        }
        if !autoUpdate {
            values["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        }
        if !kept.isEmpty {
            values["HOMEBREW_NO_CLEANUP_FORMULAE"] = kept.joined(separator: ",")
        }
        if !readsTheAPI {
            values["HOMEBREW_NO_INSTALL_FROM_API"] = "1"
        }
        return values
    }

    struct VulnsReport: Decodable {
        struct Finding: Decodable {
            struct Vulnerability: Decodable {
                let id: String
                let severity: String?
                let summary: String?
                let aliases: [String]?
                let fixedVersions: [String]?

                enum CodingKeys: String, CodingKey {
                    case id, severity, summary, aliases
                    case fixedVersions = "fixed_versions"
                }
            }

            let formula: String
            let version: String?
            let vulnerabilities: [Vulnerability]
        }

        enum CodingKeys: String, CodingKey {
            case findings
            case skippedFormulae = "skipped_formulae"
            case outdatedWithoutSBOM = "outdated_without_sbom"
        }

        let findings: [Finding]
        let skippedFormulae: [String]?
        let outdatedWithoutSBOM: [String]?

        /// 6.0.11 to 6.0.18 write the findings as a list on its own, 6.0.19 and later inside an object.
        init(from decoder: any Decoder) throws {
            if let list = try? [Finding](from: decoder) {
                (findings, skippedFormulae, outdatedWithoutSBOM) = (list, nil, nil)
                return
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            findings = try container.decode([Finding].self, forKey: .findings)
            skippedFormulae = try container.decodeIfPresent([String].self, forKey: .skippedFormulae)
            outdatedWithoutSBOM = try container.decodeIfPresent([String].self, forKey: .outdatedWithoutSBOM)
        }

        var report: HomebrewVulnerabilityReport {
            let current = Set(outdatedWithoutSBOM ?? [])
            // Leaves out a formula whose vulnerabilities are all patched, which `brew vulns` lists with none open.
            let advisories = findings.filter { !$0.vulnerabilities.isEmpty }.map { finding in
                var advisory = HomebrewAdvisory(
                    formula: finding.formula,
                    version: finding.version ?? "",
                    vulnerabilities: finding.vulnerabilities
                        .map {
                            HomebrewVulnerability(
                                id: $0.id,
                                aliases: $0.aliases ?? [],
                                severity: HomebrewVulnerability.Severity(name: $0.severity ?? ""),
                                summary: ($0.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                fix: HomebrewVulnerability.Fix(fixedIn: $0.fixedVersions ?? [])
                            )
                        }
                        .sorted {
                            $0.severity == $1.severity
                                ? $0.id.localizedStandardCompare($1.id) == .orderedAscending
                                : $0.severity > $1.severity
                        }
                )
                advisory.checkedTheCurrentFormula = current.contains(finding.formula)
                return advisory
            }
            var report = HomebrewVulnerabilityReport(
                advisories: advisories.sorted {
                    $0.highestSeverity == $1.highestSeverity
                        ? $0.formula.localizedStandardCompare($1.formula) == .orderedAscending
                        : $0.highestSeverity > $1.highestSeverity
                },
                skipped: (skippedFormulae ?? []).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            )
            report.checkedTheCurrentFormula = current.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            return report
        }
    }

    struct DoctorReport: Decodable {
        struct Finding: Decodable {
            struct Remediation: Decodable {
                let commands: [String]?
                let text: String?
            }

            let text: String
            let remediation: Remediation?

            var finding: HomebrewFinding {
                let remedy = remediation?.text?.trimmingCharacters(in: .whitespacesAndNewlines)
                return HomebrewFinding(
                    text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                    remedy: (remedy?.isEmpty == false) ? remedy : nil,
                    commands: remediation?.commands ?? []
                )
            }
        }

        let findings: [Finding]
    }

    private struct InfoResponse: Decodable {
        /// The same fields on a formula and on a cask.
        struct Retirement: Decodable {
            enum CodingKeys: String, CodingKey {
                case deprecated, disabled
                case disableDate = "disable_date"
                case deprecationReason = "deprecation_reason"
                case disableReason = "disable_reason"
                case deprecationReplacementFormula = "deprecation_replacement_formula"
                case deprecationReplacementCask = "deprecation_replacement_cask"
                case disableReplacementFormula = "disable_replacement_formula"
                case disableReplacementCask = "disable_replacement_cask"
            }

            let deprecated: Bool?
            let disabled: Bool?
            let disableDate: String?
            let deprecationReason: String?
            let disableReason: String?
            let deprecationReplacementFormula: String?
            let deprecationReplacementCask: String?
            let disableReplacementFormula: String?
            let disableReplacementCask: String?

            var value: HomebrewRetirement? {
                HomebrewRetirement(
                    deprecated: deprecated, disabled: disabled, disableDate: disableDate,
                    deprecationReason: deprecationReason, disableReason: disableReason,
                    deprecationReplacement: (deprecationReplacementFormula, deprecationReplacementCask),
                    disableReplacement: (disableReplacementFormula, disableReplacementCask)
                )
            }
        }

        struct Formula: Decodable {
            struct Installed: Decodable {
                enum CodingKeys: String, CodingKey {
                    case version
                    case isInstalledOnRequest = "installed_on_request"
                }

                let version: String?
                let isInstalledOnRequest: Bool?
            }

            struct Versions: Decodable {
                let stable: String?
            }

            enum CodingKeys: String, CodingKey {
                case name, aliases, desc, homepage, installed, versions, revision, outdated, pinned, dependencies
                case fullName = "full_name"
                case oldNames = "oldnames"
            }

            let name: String
            let fullName: String?
            let oldNames: [String]?
            let aliases: [String]?
            /// Homebrew's own rebuild of the same upstream version, written after an underscore: `1.11.1_5`.
            let revision: Int?
            let desc: String?
            let homepage: String?
            let installed: [Installed]
            let versions: Versions
            let outdated: Bool?
            let pinned: Bool?
            let dependencies: [String]?
        }

        struct Cask: Decodable {
            enum CodingKeys: String, CodingKey {
                case token, desc, homepage, installed, version, outdated, pinned, artifacts, tap, url
                case fullToken = "full_token"
                case autoUpdates = "auto_updates"
                case rubySourcePath = "ruby_source_path"
                case bundleShortVersion = "bundle_short_version"
            }

            let token: String
            let fullToken: String?
            let desc: String?
            let homepage: String?
            let installed: String?
            let version: String?
            let outdated: Bool?
            let pinned: Bool?
            let autoUpdates: Bool?
            let bundleShortVersion: String?
            /// Free-form stanzas such as `app`, `uninstall`, and `zap`. Only what `CaskArtifact` understands is read.
            let artifacts: [CaskArtifact]?
            let tap: String?
            let url: String?
            let rubySourcePath: String?

            /// Homebrew lists a cask whose definition it can't read from what it recorded at install: no source file
            /// and no address (`Cask::Caskroom.casks`).
            var isWithoutDefinition: Bool {
                rubySourcePath == nil && (url ?? "").isEmpty
            }
        }

        /// A formula or a cask with what it says about retirement, both read from the same object.
        @dynamicMemberLookup
        struct Retiring<Package: Decodable>: Decodable {
            let package: Package
            let retirement: Retirement

            init(from decoder: any Decoder) throws {
                package = try Package(from: decoder)
                retirement = try Retirement(from: decoder)
            }

            subscript<Value>(dynamicMember keyPath: KeyPath<Package, Value>) -> Value {
                package[keyPath: keyPath]
            }
        }

        let formulae: [Retiring<Formula>]
        let casks: [Retiring<Cask>]
    }
}
