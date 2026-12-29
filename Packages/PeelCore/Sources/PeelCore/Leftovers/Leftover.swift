public import Foundation
internal import PeelPrivileged

public enum MatchReason: String, Sendable, Hashable {
    case bundleIdentifier
    case embeddedBundleIdentifier
    case applicationGroup
    case bundleIdentifierPrefix
    case name
    case teamIdentifier
    case vendorPrefix
    case namePrefix
    /// A launchd job whose program sits inside the app, whatever the file is called.
    case launchdJob
    /// A launchd job whose file names the app in `AssociatedBundleIdentifiers` and whose program the app's team signed.
    case jobNamingTheApp
    /// The program such a job runs, in `PrivilegedHelperTools`.
    case programOfTheAppsJob
    /// A link in a folder commands are run from (`CommandFolders`) that leads to a tool inside the app.
    case linksToTheApp
    /// A link that leads to the app itself, such as an alias in an Applications folder.
    case leadsToTheApp
    /// A browser's native messaging manifest whose program sits inside the app.
    case nativeMessagingHost
    /// An installer receipt for this app's identifier, which keeps macOS counting the package as installed.
    case installerReceipt
    /// The folder of the Homebrew cask that installed the app, which keeps Homebrew counting it as installed.
    case homebrewReceipt
    /// A link Homebrew made that leads into that folder, such as the command it puts on the path.
    case leadsIntoItsHomebrewReceipt
    /// The app's Homebrew cask lists this path in its uninstall or zap stanza.
    case homebrewCask
    /// What an area the app manages keeps in the home folder, such as the simulators Xcode makes
    /// (`SpaceInventory.Definition.managedBy`).
    case managedByTheApp
    /// The folder the app's updater keeps its downloads in: electron-updater's, which the app's own settings name, or
    /// Velopack's, named for its id (`InstalledApp.updaterFolder`, `velopackID`).
    case updaterDownloads
    /// What the app's own files name: the folder of its data (`InstalledApp.productFolders`), or the log of Velopack.
    case namedByTheApp
    /// A place the app's maker documents as the app's, which the search can't tell is (`DocumentedPlaces`).
    case documentedByItsMaker
    /// What the app's maker keeps in a folder of its own, such as `Application Support/JetBrains`, while no other
    /// app of that maker is installed (`LeftoverMatcher.makersFolderNames`).
    case inItsMakersFolder
}

/// Written to disk as its number, which is why each case names its own.
public enum MatchConfidence: Int, Sendable, Hashable, Comparable {
    case possible = 0
    case likely = 1
    case certain = 2

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Why an item Peel would otherwise select is shown and left alone. The row gives the reason, so the user can
/// tell a deliberate choice from an oversight.
public enum HoldBack: String, Sendable, Hashable {
    /// A repository inside, so the folder may carry work that was committed and never pushed anywhere.
    case holdsRepository
    /// Git tracks files inside, so the folder is part of the project rather than something a build makes again.
    case trackedByGit
    /// Inside a Git repository whose index could not be read, so whether Git tracks files inside is not known.
    case gitTrackingNotKnown
    /// Reading which files Git tracks there took longer than its budget, so that is not known until a later scan.
    case gitTrackingNotReadInTime
    /// A build folder that also keeps the options its build was set up with, which nothing else in the project holds.
    case keepsItsSetup
    /// A deployment tool's folder that also keeps the state of what the project deployed, which the next deployment
    /// reads to find the resources it made.
    case keepsWhatItDeployed
    /// Only a `CACHEDIR.TAG` says it is a cache, and a person writes one too, so backups leave their own data out.
    case markedOnlyByACacheTag
    /// A launchd job runs from or in the project, so it may need the folder even while it isn't running.
    case usedByALaunchJob
    /// A program running now runs from the project, or runs a script there, so it may need the folder while it runs.
    case usedByARunningProgram
    /// Packages installed with no lockfile beside the project or above it, so installing again may bring others.
    case installedWithoutALockfile
    /// Reading the launchd jobs took longer than its budget, so whether one needs the folder is not known.
    case launchJobsNotReadInTime
    /// `/Users/Shared`, which belongs to every account on the Mac rather than to one app.
    case sharedWithEveryone
    /// A folder a package made, offered whole while it holds what something else put there: another package's
    /// files, or the person's own.
    case holdsWhatOthersPut
    /// Another installed package lists it too, so what that package put on this Mac may use it.
    case listedByAnotherPackage
    /// Claimed on nothing but the app's name (or an identifier that is only a word), in the home folder or at the
    /// top of a Library, where a name alone is only a guess.
    case namedLikeTheApp
    /// Claimed on a name while Spotlight could not name the maker's other apps, one of which may share it.
    case makersAppsNotKnown
    /// Something the user excluded is inside, so the whole item stays.
    case holdsAnExclusion
    /// The folder did not answer in time, so neither its size nor what it holds is known.
    case notMeasured
    case diskDidNotAnswer
    /// macOS refused to let Peel read inside, so what the folder holds is not known, and zero would be a wrong
    /// size. From macOS 27, another team's container is refused outright rather than prompted for.
    case couldNotBeRead
    /// Its permissions kept Peel from reading inside, as with a folder only root may open, so what it holds is not
    /// known. Full Disk Access doesn't open such a folder.
    case closedByPermissions
    /// macOS would not let Peel list a folder inside it, so `RemovalGuard` refuses to move it as the person: what it
    /// never moves may be in there (`GuardRefusal.couldNotLookInside`).
    case couldNotLookInside
    /// A folder inside holds more entries than a look reads, so only a move the person asks for in the app moves it,
    /// once `RemovalGuard` has looked through it whole.
    case tooManyToLookThrough
    /// A folder an area lists holds more items than a scan reads, so what is inside it isn't listed.
    case tooManyToList
    /// In this account's temporary folder and marked so nothing may move it (`SF_NOUNLINK`): macOS removes it at the
    /// next startup.
    case goneAtNextStartup
    /// The copy of itself a browser keeps in `X/` (`SearchLocation.Kind.codeSignClones`), while the browser runs.
    case keptWhileTheAppRuns
    /// A sandboxed app's container whose `Data/Documents` is not empty or cannot be read. That is where the app
    /// keeps what the user made, and `RemovalGuard` refuses to move it.
    case holdsDocuments
    /// A photo, music, or video library is inside, and `RemovalGuard` refuses to move the folder around one.
    case holdsALibrary
    /// A cryptocurrency wallet or a signing key is inside, which may exist nowhere else.
    case holdsAWallet
    /// The file is itself a cryptocurrency wallet or a signing key, which may exist nowhere else.
    case isAWallet
    /// A password database or its key file is inside, which may exist nowhere else.
    case holdsAPasswordDatabase
    /// The file is itself a password database or its key file, which may exist nowhere else.
    case isAPasswordDatabase
    /// Mail kept on this Mac may be inside, such as a local or POP account's (`KeptOnlyHere`).
    case holdsLocalMail
    /// Message history that may exist only on this Mac (`KeptOnlyHere`).
    case holdsMessageHistory
    /// Passwords or sign-in codes that may exist only on this Mac (`KeptOnlyHere`).
    case holdsPasswordsOrCodes
    /// VPN connections, with their keys and certificates, that may exist only on this Mac (`KeptOnlyHere`).
    case holdsVPNConnections
    /// A sign-in to a service a tool saved when the person logged in, such as a registry token (`KeptOnlyHere`).
    case holdsSignIns
    /// The ID and alias a remote access app gave this Mac, which nothing brings back once deleted (`KeptOnlyHere`).
    case holdsTheIDOfThisMac
    /// A torrent client's list of the torrents added to it and how far each one got (`KeptOnlyHere`).
    case holdsTorrents
    /// What the person made with the app, such as saved games, databases, or the app's own backups, that may exist
    /// only on this Mac (`KeptOnlyHere`).
    case holdsWorkMadeWithTheApp
    /// Simulators, with the apps installed in them and their data, which may exist only on this Mac.
    case holdsSimulators
    /// Virtual machines or Windows bottles, with the systems, apps, and files in them, which may exist only on this
    /// Mac (`KeptOnlyHere`).
    case holdsVirtualMachines
    /// A wallet or a key `ProtectedData` names is inside, and `RemovalGuard` refuses to move the folder around it.
    case holdsKeys
    /// Work kept nowhere else is inside a cache folder, such as an editor's local history of the person's files, and
    /// `RemovalGuard` refuses to move the folder around it (`ProtectedData.holdsWorkKeptInACache`).
    case holdsWorkKeptInACache
    /// Claimed on the app's name (or an identifier that is only a word), inside a folder that belongs to another
    /// installed app or to Apple. It is probably the other app's data about this one, as a documentation browser
    /// or a controller app keeps.
    case insideAnotherAppsFolder
    /// Holds what another installed app keeps as its own, as Developer's table names it, such as Xcode's folders in
    /// `~/Library/Developer`: it goes with that app, never with this one.
    case holdsAnotherAppsData
    /// Holds what a developer tool may still use, as the Developer table names it: a kind it never recommends, such as
    /// a store projects link into, which reading leaves undated, or a folder only the name of an app matches.
    case holdsWhatAToolKeeps
    /// Holds models, as Developer's table names a tool's store: a long download to get back, and the ones the person
    /// made or imported may exist only here (`DeveloperCaches.holdsModels`).
    case holdsModels
    /// Part of the sound library GarageBand, Logic Pro, and MainStage share, which they download again when asked.
    case soundLibrary
    /// Terraform's or OpenTofu's state is inside, the only record of what it made when its backend is local.
    case holdsTerraformState
    /// Copies a tool wrote of the unstaged changes in a repository while its hooks ran, as pre-commit writes its
    /// patches, any of which may be the only one left after a run stopped by force.
    case holdsChangesSetAside
    /// Scripts in an app's folder in Application Scripts, which the app can only read: the person put them there for
    /// it to run, and they may exist only on this Mac.
    case holdsScripts
    /// Needs an administrator, and the helper's own rule refuses it (`HelperReach`).
    case beyondTheHelper
    /// On a disk mounted to be read only, where nobody can move it, an administrator included.
    case onAReadOnlyDisk
    /// On a network disk, where macOS keeps no Trash (`ParentAccess.hasATrash`).
    case onADiskWithoutATrash
    /// Locked as Finder's Get Info locks an item (`UF_IMMUTABLE`), which keeps an administrator from moving it too.
    case locked
    case inALockedFolder
    /// Removed by the app's own uninstaller once the app has moved (`UninstallsItself`). Moved first, the file of
    /// the job that runs the uninstaller would stop it, and the rest of its cleanup would never happen.
    case leftToItsUninstaller
    /// The file of the job that runs once the app has moved (`UninstallsItself.watchedByAJob`), or what holds the
    /// program it runs: moved, the job would stop, or its program would go from under it.
    case neededWhenTheAppLeaves
    /// What one updater keeps for all the apps of its maker (`SharedUpdater`).
    case sharedUpdater
    /// The copy macOS installed of an app's system extension, which only macOS removes.
    case systemExtension
    /// A system extension macOS removes at the next restart.
    case systemExtensionGoingAtRestart
    /// The copy macOS installed of a system extension that System Settings deletes (`systemSettingsDeletesIt`).
    case deletableSystemExtension
    /// The copy macOS installed of a system extension for an app bundled inside another, which no move of that app in
    /// Finder removes (`isForAnAppInsideAnother`).
    case systemExtensionOfAnAppInside
    /// The file of a job whose app left (`BackgroundItemOwnership.appThatLeft(running:)`).
    case jobOfAnAppThatLeft
    /// The program such a job runs.
    case programOfAJobOfAnAppThatLeft
    /// The file of a job only the team of an app that left ties to it (`AppThatLeft.isOnlyItsMaker`).
    case jobOfTheMakerOfAnAppThatLeft
    /// The program such a job runs.
    case programOfAJobOfTheMakerOfAnAppThatLeft
    /// An authorization plug-in macOS may load at login (`SignInPlugIns`), left to its maker's uninstaller.
    case signInPlugIn
    /// An audio plug-in, which music apps and other hosts load on their own whatever became of its app.
    case loadedByOtherApps
    /// What macOS keeps for its own services, which may be using it at any moment (`MacOSsOwnItems`).
    case keptByMacOS
    /// Named for an extension or a service macOS runs for an app, which nobody can quit.
    case usedByAnExtension
    /// A copy Mail keeps of an attachment that was opened. One that was edited may exist nowhere else.
    case openedFromMail
    /// A report macOS wrote when the app crashed, which its developer may still ask for.
    case crashReport
    /// It syncs to the person's other devices (`SyncedFolders`), so `RemovalGuard` refuses to move it.
    case inTheCloud
    /// A file a program has open right now, which may still be downloading it.
    case openInAProgram
    /// A disk image attached right now, which macOS holds open until it is ejected.
    case attachedDiskImage
    /// A disk image while which ones are attached isn't known, since `hdiutil` didn't answer.
    case attachedImagesNotKnown
    /// A download that changed within the last day, which may still be going.
    case changedRecently
    /// An installer that arrived in its folder or changed in the last hour, which the person may be installing from.
    case arrivedRecently
    /// A `.part` file no browser left, which a program that resumes downloads, such as a torrent client, may still
    /// finish.
    case mayStillBeResumed
    /// A cache something wrote to in the last few minutes, which a program may still be using.
    case writtenRecently
    /// The folder of a server that still listens on the port it is named for, which keeps its uploads there.
    case serverStillListens
    /// Completions an open zsh loads from the folder as it needs them, which it would miss until it starts again.
    case loadedByAnOpenShell
    /// An installer package in a folder an app keeps in Application Support, which the app may still need.
    case keptByAnApp
    /// A receipt whose package also left items outside the app, which Package Receipts lists only while it stays.
    case packageLeftMore
    /// Homebrew's receipt of a cask whose folder holds more than the app, which Homebrew removes only while it stays.
    case homebrewLeftMore
    /// An update whose app is running, which may install it when it quits.
    case appIsRunning
    /// An update its app has not installed yet, which it would download again.
    case notInstalledYet
    /// An installer that is no installed app's and says nowhere where it was downloaded from: it may be the only copy.
    case mayBeTheOnlyCopy
    /// An encrypted disk image, which holds what the person put in it.
    case encryptedImage
    /// A duplicate with Finder tags, a Finder comment, or a resource fork the other copies lack, which moving it
    /// would lose.
    case keepsWhatTheOthersLack
    /// A duplicate in a folder the person chose to keep in Duplicates.
    case inAFolderYouKeep
    /// A download in iCloud Drive that Keep Downloaded keeps on this Mac, which iCloud downloads again once it is
    /// removed.
    case keptDownloaded
    /// A download in an app's own folder in iCloud, which Finder may not show and the app may expect to find on
    /// this Mac.
    case inAnAppsICloudFolder
    /// A password database or a wallet's keys in iCloud, which opens again only with an internet connection once its
    /// download is removed.
    case opensOnlyOnline
    /// A file inside a repository, which may be part of a project's work.
    case inARepository

    /// True when the item cannot be selected at all, rather than only left unselected: the guard or the helper
    /// would refuse to move it.
    public var cannotBeMoved: Bool {
        self == .holdsDocuments || self == .holdsALibrary || self == .holdsKeys || self == .holdsWorkKeptInACache
            || self == .couldNotLookInside || self == .tooManyToList || self == .goneAtNextStartup
            || self == .diskDidNotAnswer
            || self == .beyondTheHelper || self == .onAReadOnlyDisk || self == .onADiskWithoutATrash
            || self == .locked || self == .inALockedFolder
            || self == .leftToItsUninstaller || self == .neededWhenTheAppLeaves
            || self == .systemExtension || self == .systemExtensionGoingAtRestart || self == .deletableSystemExtension
            || self == .systemExtensionOfAnAppInside
            || self == .signInPlugIn
            || self == .holdsAnExclusion
            || self == .inTheCloud || self == .holdsAnotherAppsData || self == .keepsWhatTheOthersLack
            || self == .inAFolderYouKeep
    }

    public var needsNoReview: Bool {
        [.leftToItsUninstaller, .neededWhenTheAppLeaves, .sharedUpdater].contains(self)
    }

    public var cannotLeaveItsFolder: Bool {
        [.onAReadOnlyDisk, .onADiskWithoutATrash, .locked, .inALockedFolder, .beyondTheHelper].contains(self)
    }

    /// Why what a walk saw leaves a folder to be chosen by hand: a wallet, a signing key, or a repository inside may
    /// exist nowhere else, and a folder the walk could not see into is not known to be empty.
    static func seen(in contents: FolderContents?) -> HoldBack? {
        guard let contents else { return .notMeasured }
        if contents.couldNotBeRead { return unread(contents) }
        return secret(in: contents) ?? (contents.holdsTerraformState ? .holdsTerraformState : nil)
            ?? (contents.holdsRepository ? .holdsRepository : nil)
    }

    /// Why a folder the walk couldn't see all through is held back: closed by its permissions, or refused otherwise.
    static func unread(_ contents: FolderContents) -> HoldBack {
        contents.closedByPermissions ? .closedByPermissions : .couldNotBeRead
    }

    /// Why a folder stays when a look inside it could not see all it looked for.
    static func unknownInside(_ finding: ProtectedData.Finding) -> HoldBack? {
        switch finding {
        case .notKnown: .couldNotLookInside
        case .tooMany: .tooManyToLookThrough
        case .found, .nothing: nil
        }
    }

    /// A wallet, a signing key, or a password database: the file measured, or one seen inside the folder.
    static func secret(in contents: FolderContents) -> HoldBack? {
        if contents.holdsWallet { return contents.isAFile ? .isAWallet : .holdsAWallet }
        guard contents.holdsPasswordDatabase else { return nil }
        return contents.isAFile ? .isAPasswordDatabase : .holdsAPasswordDatabase
    }

    var isASecret: Bool {
        [.holdsAWallet, .isAWallet, .holdsAPasswordDatabase, .isAPasswordDatabase].contains(self)
    }

    /// How long after a write a program may still be using what it wrote (`writtenRecently`).
    static let stillInUse: TimeInterval = 15 * 60

    /// Whether something wrote to `url` within `stillInUse`. The folder's own date counts too: it moves when an entry
    /// is added or removed.
    static func wasWrittenRecently(_ url: URL, contents: FolderContents?) -> Bool {
        let own = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard let written = [own, contents?.newestChange].compactMap(\.self).max() else { return false }
        return Date.now.timeIntervalSince(written) < stillInUse
    }
}

public struct LeftoverMatch: Sendable, Hashable {
    public let reason: MatchReason
    public let confidence: MatchConfidence
    /// Bundle identifiers of other installed apps that match the item equally well.
    public let sharedWith: [String]
    /// Other copies of the app, wherever they are, that use the item too. They share its identifier, so each is
    /// known by its place.
    public let otherCopies: [URL]
    /// The reason the item was left unselected on purpose, if it was.
    public var heldBack: HoldBack?
    /// True when `reason` is an identifier that is a single word, such as `notes`. A bundle writes its own
    /// identifier, so such a claim says no more than a name.
    public let isAWord: Bool

    public init(
        reason: MatchReason,
        confidence: MatchConfidence,
        sharedWith: [String],
        otherCopies: [URL] = [],
        heldBack: HoldBack? = nil,
        isAWord: Bool = false
    ) {
        self.reason = reason
        self.confidence = confidence
        self.sharedWith = sharedWith
        self.otherCopies = Set(otherCopies).sorted { $0.path(percentEncoded: false) < $1.path(percentEncoded: false) }
        self.heldBack = heldBack
        self.isAWord = isAWord
    }

    public var isShared: Bool { !sharedWith.isEmpty || !otherCopies.isEmpty }

    /// True when the claim is the app's name, or an identifier that is only a word.
    public var restsOnAName: Bool { reason == .name || isAWord }

    /// True when the item belongs to this app alone. Holding it back does not change that: a container held
    /// back for the documents inside is still the app's, and a reset still clears the settings beside them.
    public var isTheAppsAlone: Bool { !isShared && confidence >= .likely }

    public var isRecommended: Bool { isTheAppsAlone && heldBack == nil }

    /// Returns the same match, held back for `heldBack`: shown, but never selected.
    public func forReview(_ heldBack: HoldBack) -> LeftoverMatch {
        LeftoverMatch(
            reason: reason,
            confidence: confidence,
            sharedWith: sharedWith,
            otherCopies: otherCopies,
            heldBack: heldBack,
            isAWord: isAWord
        )
    }

    /// Returns the same match, shared with `apps` as well.
    func sharing(with apps: [String]) -> LeftoverMatch {
        LeftoverMatch(
            reason: reason, confidence: confidence, sharedWith: Set(sharedWith).union(apps).sorted(),
            otherCopies: otherCopies, heldBack: heldBack, isAWord: isAWord
        )
    }

    /// Returns the same match, no surer than `ceiling`.
    func atMost(_ ceiling: MatchConfidence) -> LeftoverMatch {
        LeftoverMatch(
            reason: reason, confidence: min(confidence, ceiling), sharedWith: sharedWith, otherCopies: otherCopies,
            heldBack: heldBack, isAWord: isAWord
        )
    }

    /// Combines two apps' claims on one item, cautiously and the same in either order: the weaker claim counts,
    /// and if either one is held back, so is the result.
    func combined(with other: LeftoverMatch) -> LeftoverMatch {
        let weaker = [self, other].min { lhs, rhs in
            lhs.confidence != rhs.confidence
                ? lhs.confidence < rhs.confidence
                : lhs.reason.rawValue < rhs.reason.rawValue
        } ?? self
        // A reason that blocks the move outranks one that only leaves the item unselected.
        let heldBack = [heldBack, other.heldBack].compactMap(\.self).min { lhs, rhs in
            lhs.cannotBeMoved != rhs.cannotBeMoved ? lhs.cannotBeMoved : lhs.rawValue < rhs.rawValue
        }
        return LeftoverMatch(
            reason: weaker.reason,
            confidence: weaker.confidence,
            sharedWith: Set(sharedWith).union(other.sharedWith).sorted(),
            otherCopies: otherCopies + other.otherCopies,
            heldBack: heldBack,
            isAWord: isAWord || other.isAWord
        )
    }
}

public struct Leftover: Sendable, Hashable, Identifiable {
    public let url: URL
    public let kind: SearchLocation.Kind
    public let match: LeftoverMatch
    public let size: Int64
    /// False for what did not answer in time or could not be read: `size` is then zero and means nothing.
    public let isMeasured: Bool
    public let requiresPrivileges: Bool
    /// True for a preference file that is no property list (`PreferenceFile.isDamaged`).
    public var holdsDamagedSettings = false
    /// True when only an administrator can move it, from where the helper can't move it, and nothing else
    /// holds it back.
    public var isLeftForAnAdministrator = false
    /// What keeps it in step with the other devices, when it is held back as `inTheCloud`.
    public var syncedBy: SyncKeeper? = nil
    /// Where it leads in the end, when it is a symbolic link: moving it moves the link, not what is there.
    public var leadsTo: URL? = nil
    /// True for a job's file whose job launchd has loaded from it now, so the job stays loaded until the file moves.
    public var isALoadedJob = false
    /// The folder a scan walked down from to find it, into real folders alone. Nil when it came from elsewhere, such
    /// as a cask's paths.
    public var foundBelow: URL? = nil
    public var scanIdentity: ScanIdentity? = nil
    var sharedBlocks = SharedBlocks()
    var holdsSavedLogins = false

    public var id: URL { url }

    func sharing(with apps: [String]) -> Leftover {
        Leftover(
            url: url, kind: kind, match: match.sharing(with: apps), size: size, isMeasured: isMeasured,
            requiresPrivileges: requiresPrivileges, holdsDamagedSettings: holdsDamagedSettings,
            isLeftForAnAdministrator: isLeftForAnAdministrator, syncedBy: syncedBy, leadsTo: leadsTo,
            isALoadedJob: isALoadedJob, foundBelow: foundBelow, scanIdentity: scanIdentity, sharedBlocks: sharedBlocks,
            holdsSavedLogins: holdsSavedLogins
        )
    }

    /// Returns the same leftover, held back for `reason`: shown, but never selected. A reason that already blocks
    /// the move stays, since it outranks one that only leaves the item unselected.
    func heldBack(_ reason: HoldBack) -> Leftover {
        guard match.heldBack?.cannotBeMoved != true else { return self }
        return Leftover(
            url: url, kind: kind, match: match.forReview(reason), size: size, isMeasured: isMeasured,
            requiresPrivileges: requiresPrivileges, holdsDamagedSettings: holdsDamagedSettings,
            isLeftForAnAdministrator: isLeftForAnAdministrator, syncedBy: syncedBy, leadsTo: leadsTo,
            isALoadedJob: isALoadedJob, foundBelow: foundBelow, scanIdentity: scanIdentity, sharedBlocks: sharedBlocks,
            holdsSavedLogins: holdsSavedLogins
        )
    }
}

extension Leftover: FoundByAScan {}

extension Leftover {
    /// The order every list of leftovers keeps: what could not be measured first, since it is most likely the
    /// biggest, then the largest, then by path.
    static func comesBefore(_ lhs: Leftover, _ rhs: Leftover) -> Bool {
        if lhs.isMeasured != rhs.isMeasured { return !lhs.isMeasured }
        if lhs.size != rhs.size { return lhs.size > rhs.size }
        return lhs.url.path(percentEncoded: false) < rhs.url.path(percentEncoded: false)
    }
}

public struct LeftoverScan: Sendable {
    public let leftovers: [Leftover]
    public let unreadableLocations: [SearchLocation]
    /// The folders whose folders the search inside other folders did not all reach, at its limit.
    public var cutShortLocations: [SearchLocation] = []
    public var crowdedFolders: [CrowdedFolder] = []
    /// The crowded folders the app's page names: those that could hold what an uninstall would take.
    public var crowdedFoldersOfTheApp: [CrowdedFolder] { crowdedFolders.filter(\.concernsTheApp) }
    public var needsFullDiskAccess = false

    /// Holds back, as `beyondTheHelper`, each item that needs an administrator and that the helper would refuse
    /// once `app` has moved. An item already held back by a reason that blocks the move keeps its reason, and one
    /// held back for nothing else is left for an administrator.
    func holdingBack(beyond reach: HelperReach, leaving app: URL) -> LeftoverScan {
        LeftoverScan(
            leftovers: leftovers.map { leftover in
                guard leftover.requiresPrivileges, reach.isBeyond(leftover.url, leaving: app) else { return leftover }
                var held = leftover.heldBack(.beyondTheHelper)
                held.isLeftForAnAdministrator = leftover.match.heldBack == nil
                return held
            },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    /// The same scan, each Launch Agent and Launch Daemon whose job launchd has loaded from its file marked so. A job
    /// whose answer can't be read, or a scan stopped meanwhile, leaves its row unmarked, never out.
    func markingTheJobsLaunchdHasLoaded() async -> LeftoverScan {
        let jobs = leftovers.compactMap { leftover -> LaunchdCleanup.Job? in
            guard leftover.kind == .launchAgents || leftover.kind == .launchDaemons,
                  let definition = JobDefinition(contentsOf: leftover.url)
            else { return nil }
            return LaunchdCleanup.Job(
                label: definition.label, isDaemon: leftover.kind == .launchDaemons, plist: leftover.url,
                loadsInTheBackgroundSession: definition.loadsInTheBackground
            )
        }
        guard !jobs.isEmpty else { return self }
        let loaded = Set(await jobs.concurrentMap(width: LeftoverScanner.concurrentMeasurements) { job in
            await LaunchdCleanup.isLoaded(job) == true ? job.plist : nil
        }.compactMap(\.self))
        return LeftoverScan(
            leftovers: leftovers.map { leftover in
                var marked = leftover
                marked.isALoadedJob = loaded.contains(leftover.url)
                return marked
            },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    /// The same scan, each item holding a place another installed app keeps (`places`) left alone and shared with it.
    func holdingBack(placesOthersKeep places: [(place: String, app: String)]) -> LeftoverScan {
        LeftoverScan(
            leftovers: leftovers.map { leftover in
                let item = PathPattern.comparablePath(of: leftover.url)
                let keepers = Set(places.filter { PathComponents.isPath($0.place, atOrInside: item) }.map(\.app))
                guard !keepers.isEmpty else { return leftover }
                return leftover.sharing(with: keepers.sorted()).heldBack(.holdsAnotherAppsData)
            },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    /// The same scan, each item claimed only on a name, with no other reason, left for the person while the maker's
    /// other apps are not known.
    func holdingBackWhatRestsOnAName() -> LeftoverScan {
        LeftoverScan(
            leftovers: leftovers.map { leftover in
                guard leftover.match.heldBack == nil, leftover.match.restsOnAName else { return leftover }
                return leftover.heldBack(.makersAppsNotKnown)
            },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    /// The copy `app` keeps while it runs, which the app removes as it quits.
    func copiesThatGo(with app: InstalledApp) -> [URL: URL] {
        let copies = leftovers.filter { $0.match.heldBack == .keptWhileTheAppRuns }.map(\.url)
        return Dictionary(copies.map { ($0, app.url) }) { first, _ in first }
    }

    func holdingBack(theLoginsSavedIn app: InstalledApp) -> LeftoverScan {
        guard app.opensWebPages else { return self }
        return LeftoverScan(
            leftovers: leftovers.map { leftover in
                leftover.holdsSavedLogins && [nil, .namedLikeTheApp].contains(leftover.match.heldBack)
                    ? leftover.heldBack(.holdsPasswordsOrCodes) : leftover
            },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    /// Holds back the copy of itself `app` keeps in `X/` while a program runs from inside the app, unless something
    /// else already holds it back.
    func holdingBack(theCopyKeptWhile app: InstalledApp) -> LeftoverScan {
        guard leftovers.contains(where: { $0.kind == .codeSignClones }), OpenFiles().runsSomething(inside: app.url)
        else { return self }
        return LeftoverScan(
            leftovers: leftovers.map { leftover in
                guard leftover.kind == .codeSignClones, leftover.match.heldBack == nil else { return leftover }
                return leftover.heldBack(.keptWhileTheAppRuns)
            },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    func holdingBack(signInPlugInsUnder root: URL) -> LeftoverScan {
        LeftoverScan(
            leftovers: leftovers.map { SignInPlugIns.isOne($0.url, root: root) ? $0.heldBack(.signInPlugIn) : $0 },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    /// Holds back each row that is, holds, or sits inside a place of the sound library GarageBand, Logic Pro, and
    /// MainStage share, unless something else already holds it back.
    func holdingBack(theSoundLibraryUnder root: URL) -> LeftoverScan {
        let places = SpaceInventory.soundLibraryPlaces(root: root).map { PathPattern.comparablePath(of: $0) }
        return LeftoverScan(
            leftovers: leftovers.map { leftover in
                let path = PathPattern.comparablePath(of: leftover.url)
                let isOfIt = places.contains {
                    PathComponents.isPath(path, atOrInside: $0) || PathComponents.isPath($0, inside: path)
                }
                return leftover.match.heldBack == nil && isOfIt ? leftover.heldBack(.soundLibrary) : leftover
            },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    /// Holds back each audio plug-in other apps load on their own, unless something else already holds it back.
    func holdingBack(plugInsOtherAppsLoadIn environment: SearchEnvironment) -> LeftoverScan {
        let folders = Plugins.LoadedByOtherApps(environment: environment)
        return LeftoverScan(
            leftovers: leftovers.map {
                $0.match.heldBack == nil && folders.holds($0.url) ? $0.heldBack(.loadedByOtherApps) : $0
            },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    /// Holds back each row only a name ties to the app when it is the folder of a developer tool with no app, such as
    /// the cache of `brew` for an app called Homebrew, unless something else already holds it back.
    func holdingBack(foldersOfToolsWithNoAppIn environment: SearchEnvironment) async -> LeftoverScan {
        let isOnlyNamed = { (leftover: Leftover) in leftover.match.heldBack == nil && leftover.match.restsOnAName }
        guard leftovers.contains(where: isOnlyNamed) else { return self }
        let tools = await DeveloperCaches.FoldersLeftToDeveloper.read(
            home: environment.homeDirectory, userCache: environment.userCacheDirectory, root: environment.rootDirectory
        )
        return LeftoverScan(
            leftovers: leftovers.map {
                isOnlyNamed($0) && tools.belongsToAToolWithNoApp($0.url) ? $0.heldBack(.holdsWhatAToolKeeps) : $0
            },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    func leavingToItsUninstaller(_ app: UninstallsItself) -> LeftoverScan {
        LeftoverScan(
            leftovers: leftovers.map { leftover in app.holdBack(for: leftover.url).map(leftover.heldBack) ?? leftover },
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    /// The same scan, each folder the walk saw virtual machines in listed by its own items when one of them isn't a
    /// machine, so the machines stay unselected and the rest, such as the system images they were installed from, is
    /// chosen like anything else. A machine's own package, a container, and a place a maker names stay one row.
    func splittingFoldersOfMachines(
        home: String,
        root: String,
        exclusions: Exclusions,
        keepers: SyncedFolders,
        refuses: @escaping LeftoverScanner.Refuses = { ProtectedData.refuses($0, home: $1) },
        measure: @escaping LeftoverScanner.Measure = LeftoverScanner.walk
    ) async -> LeftoverScan {
        var split: [Leftover] = []
        for leftover in leftovers {
            let path = leftover.url.path(percentEncoded: false)
            guard leftover.match.heldBack == .holdsVirtualMachines, leftover.kind != .containers,
                  !KeptOnlyHere.namesAVirtualMachine(leftover.url.lastPathComponent),
                  KeptOnlyHere.reason(for: path, home: home, root: root) == nil, leftover.url.isRealFolder,
                  let names = try? FileManager.default.contentsOfDirectory(atPath: path) else {
                split.append(leftover)
                continue
            }
            var match = leftover.match
            match.heldBack = nil
            let children = names.sorted().map { leftover.url.appending(path: $0) }.filter {
                !refuses($0.path(percentEncoded: false), home) && !exclusions.excludes($0)
                    && !FileAccess.cannotBeRemoved($0)
            }
            let items = await children.concurrentMap(width: LeftoverScanner.concurrentMeasurements) { [match] child in
                await LeftoverScanner.leftover(
                    at: child, kind: leftover.kind, match: match, parent: ParentAccess(leftover.url), home: home,
                    root: root, measure: measure, syncKeeper: keepers.keeper(of:)
                )
            }
            split += items.contains { $0.match.heldBack != .holdsVirtualMachines } ? items : [leftover]
        }
        return LeftoverScan(
            leftovers: split.sorted(by: Leftover.comesBefore),
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    /// Adds findings the scanner didn't see, keeping what it already knows about a path.
    public func adding(_ extra: [Leftover]) -> LeftoverScan {
        // By what each item is on the disk, not by its spelling: a cask can write a folder in another case, or with
        // a slash at the end, and it is still the folder the scan found.
        let known = Set(leftovers.map { ItemKey($0.url) })
        let merged = leftovers + extra.filter { !known.contains(ItemKey($0.url)) }
        return LeftoverScan(
            leftovers: merged.sorted(by: Leftover.comesBefore),
            unreadableLocations: unreadableLocations,
            cutShortLocations: cutShortLocations,
            crowdedFolders: crowdedFolders,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }
}
