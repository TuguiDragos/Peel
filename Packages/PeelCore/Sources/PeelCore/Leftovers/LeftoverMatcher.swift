import Foundation
internal import PeelPrivileged

struct LeftoverMatcher: Sendable {
    /// Where macOS says the app with an identifier is, which can be outside the Applications folders.
    typealias RegisteredApp = @Sendable (String) -> URL?

    private let target: Profile
    private let others: [Profile]
    private let bundlePath: String
    private let registeredApp: RegisteredApp
    /// False when Spotlight could not name the maker's other apps, so one outside the list may share a folder that only
    /// a name claims.
    var makersAreKnown = true

    init(
        app: InstalledApp,
        installedApps: [InstalledApp],
        registeredApp: @escaping RegisteredApp = AppInspector.applicationURL(forBundleIdentifier:)
    ) {
        self.init(app: app, rivals: installedApps.map(Profile.init), registeredApp: registeredApp)
    }

    /// `rivals` are the profiles of the apps `app`'s files are weighed against, which may hold `app` itself.
    init(
        app: InstalledApp,
        rivals: [Profile],
        registeredApp: @escaping RegisteredApp = AppInspector.applicationURL(forBundleIdentifier:)
    ) {
        target = Profile(app)
        // By path, not by URL: two URLs for the same bundle can differ by a trailing slash.
        bundlePath = PathPattern.comparablePath(of: app.url)
        let path = bundlePath
        let real = PathPattern.comparablePath(of: PathPattern.canonical(app.url))
        let identifier = target.identifier
        others = rivals.filter { other in
            guard other.path != path else { return false }
            // Spelled in another case or reached through a link, it is still this app. As its own rival, it would
            // share every file with itself. Only a bundle with the same identifier is worth checking on disk.
            guard other.identifier == identifier else { return true }
            return PathPattern.comparablePath(of: PathPattern.canonical(other.url)) != real
        }
        self.registeredApp = registeredApp
    }

    /// The other installed apps that read `location` too (`SearchLocation.alsoReadBy`). A copy of this app is this app.
    func installedApps(alsoReading location: SearchLocation) -> [String] {
        others.filter { !$0.isACopy(of: target) && location.isAlsoRead(byAppKnownAs: $0.identifier) }
            .map(\.reference).sorted()
    }

    /// Each place on disk an installed app besides this one, and not a copy of it, keeps as its own, as Developer's
    /// table names it, with that app.
    func placesOthersKeep(home: URL) -> [(place: String, app: String)] {
        let owners = others.filter { !$0.isACopy(of: target) }
        return DeveloperCaches.definitions.flatMap { definition -> [(place: String, app: String)] in
            let apps = Set(definition.appBundleIdentifiers.map { $0.lowercased() })
            let prefixes = definition.appIdentifierPrefixes.map { $0.lowercased() }
            guard let owner = owners.first(where: { owner in
                owner.identifier.map { apps.contains($0) || prefixes.contains(where: $0.hasPrefix) } ?? false
            }) else { return [] }
            return definition.folders.filter { $0.base == .home }.flatMap { folder in
                PathPattern.expand(folder.path, home: home, from: .peel).map {
                    (PathPattern.comparablePath(of: $0), owner.reference)
                }
            }
        }
    }

    /// The names of this app's maker's own folder while no other app of that maker is installed, so what is left in it
    /// may be this app's. None for one of Apple's apps.
    var makersFolderNames: Set<String> {
        guard !target.isApplesOwn, !others.contains(where: { !$0.isACopy(of: target) && $0.isSibling(of: target) })
        else { return [] }
        return target.makersFolderNames
    }

    /// The installed apps besides this one that manage the area, and this app's other copies.
    func others(managing area: SpaceInventory.ManagingApps) -> (apps: [String], copies: [URL]) {
        let managing = others.filter { area.includes($0.identifier) }
        return (
            Set(managing.filter { !$0.isACopy(of: target) }.map(\.reference)).sorted(),
            managing.filter { $0.isACopy(of: target) }.map(\.url)
        )
    }

    /// This app's other copies, which share every place its maker documents.
    var otherCopies: [URL] {
        others.filter { $0.isACopy(of: target) }.map(\.url)
    }

    /// This app's claim on the folder its updater keeps its downloads in: electron-updater's, which its
    /// `app-update.yml` names, or Velopack's, named for its id.
    func updatersFolder(at url: URL, home: String) -> LeftoverMatch? {
        guard !target.updaterPlaces.isEmpty else { return nil }
        let path = PathComponents.of(url.path(percentEncoded: false))
        let home = PathComponents.of(home)
        guard path.count > home.count, path.starts(with: home) else { return nil }
        let place = path.dropFirst(home.count).joined(separator: "/").lowercased()
        guard target.updaterPlaces.contains(place) else { return nil }
        let naming = others.filter { $0.updaterPlaces.contains(place) }
        return LeftoverMatch(
            reason: .updaterDownloads,
            confidence: .certain,
            sharedWith: Set(naming.filter { !$0.isACopy(of: target) }.map(\.reference)).sorted(),
            otherCopies: naming.filter { $0.isACopy(of: target) }.map(\.url)
        )
    }

    /// This app's claim on a folder its own product file names for its data.
    func productFolder(at url: URL, home: String) -> LeftoverMatch? {
        guard let folder = target.productFolders.first(where: { $0.isFolder(at: url, home: home) }) else { return nil }
        let naming = others.filter { $0.productFolders.contains { $0.path.lowercased() == folder.path.lowercased() } }
        return LeftoverMatch(
            reason: .namedByTheApp,
            confidence: .certain,
            sharedWith: Set(naming.filter { !$0.isACopy(of: target) }.map(\.reference)).sorted(),
            otherCopies: naming.filter { $0.isACopy(of: target) }.map(\.url),
            heldBack: folder.holdsWork(at: url) ? .holdsWorkMadeWithTheApp : nil
        )
    }

    /// Whether the item called `fileName` in a location of `kind` is named for this app without its channel word.
    func namesTheAppWithoutItsChannel(fileName: String, kind: SearchLocation.Kind) -> Bool {
        target.namesItWithoutItsChannel(Candidate(Self.key(from: fileName, kind: kind)))
    }

    /// This app's claim on the item called `fileName` in a location of `kind`, found at `url` when the caller knows it,
    /// and `nested` when it sits below the location's own entries.
    func match(
        fileName: String, kind: SearchLocation.Kind, at url: URL? = nil, nested: Bool = false
    ) -> LeftoverMatch? {
        let key = Self.key(from: fileName, kind: kind)
        // A name still hidden here is the system's own: `.GlobalPreferences.plist` is the global domain.
        guard !key.hasPrefix(".") else { return nil }
        let candidate = Candidate(key, isMacOSs: !nested && SystemFolders.keeps(fileName, in: kind))
        guard let evidence = target.claim(for: candidate) else {
            // A group the app doesn't declare is judged by the identifier it carries, as one to look at.
            guard kind == .groupContainers || kind == .applicationScripts,
                  let carried = Identifier.withoutGroupPrefix(key)
            else { return nil }
            return match(fileName: carried, kind: kind, at: url, nested: nested)?.atMost(.possible)
        }
        // A copy in `X/` is named by the identifier of the very app, never by its maker, its team, or a name.
        guard kind != .codeSignClones || evidence.reason == .bundleIdentifier else { return nil }

        var sharedWith: Set<String> = []
        var otherCopies: [URL] = []
        func share(with other: Profile) {
            if other.isACopy(of: target) {
                otherCopies.append(other.url)
            } else {
                sharedWith.insert(other.reference)
            }
        }
        // An app inside the item goes with it, such as an agent or an update an app keeps in its own folder.
        let item = url.map(PathPattern.comparablePath)
        func goesWithTheItem(_ other: Profile) -> Bool {
            guard let item, other.path.hasPrefix(item) else { return false }
            return PathComponents.isPath(other.path, atOrInside: item)
        }
        // A job belongs to the app whose program it runs, so another app's program outranks any name.
        let program = url.flatMap { Self.program(ofJobAt: $0, kind: kind) }
            .flatMap { PathComponents.isPath($0, atOrInside: bundlePath) ? nil : $0 }
        let isInItsOwnFolder = url.map {
            namesTheAppOrItsMaker(folder: $0.deletingLastPathComponent().lastPathComponent)
        } ?? false
        for other in others where !goesWithTheItem(other) {
            let runsItsProgram = program.map { PathComponents.isPath($0, atOrInside: other.path) } ?? false
            let rival = runsItsProgram
                ? Evidence(.launchdJob, .certain, specificity: 0) : other.evidence(for: candidate)
            guard let rival else {
                // Siblings from the same maker, like Firefox Nightly beside Firefox, use the same files.
                if target.isSibling(of: other), other.sharesName(with: candidate) {
                    share(with: other)
                } else if evidence.family == .name, !isInItsOwnFolder, other.holdsAsWholeWords(candidate) {
                    // Another maker's app can keep a folder named by a word of its name, as Epic Games Launcher does.
                    share(with: other)
                }
                continue
            }
            if rival.family == .identifier, evidence.family == .identifier {
                // The app whose own identifier names all that the other claims through keeps the item, as Chrome Canary
                // does beside Chrome. Otherwise one of them only carries what names it, and they share it.
                let isOurs = !runsItsProgram && evidence.own >= rival.specificity
                let isTheirs = runsItsProgram || rival.own >= evidence.specificity
                if isTheirs, !isOurs { return nil }
                if isOurs == isTheirs { share(with: other) }
            } else if evidence.isAnotherMakers || rival.isAnotherMakers
                || rival.family != evidence.family && rival.confidence >= .likely && evidence.confidence >= .likely {
                // What a bundle carries of another maker takes nothing from anyone, and of a likely claim by name and
                // one by identifier neither wins, whatever their ranks.
                share(with: other)
            } else if rival.rank > evidence.rank {
                return nil
            } else if rival.rank == evidence.rank {
                share(with: other)
            }
        }
        if evidence.isAnotherMakers {
            sharedWith.formUnion(appsElsewhere(answeringTo: key, longerThan: 1, besides: item))
        } else if evidence.reason == .bundleIdentifierPrefix, let identifier = target.identifier {
            let components = Identifier.componentCount(of: identifier)
            sharedWith.formUnion(appsElsewhere(answeringTo: key, longerThan: components, besides: item))
        }
        if evidence.family == .maker {
            // Apple's domain makes nothing an app's: what it alone names is macOS's.
            guard evidence.reason != .vendorPrefix || !ProtectedData.isApplesName(target.vendorPrefix ?? "") else {
                return nil
            }
            // An item that is itself another app of the maker, such as an input method, or a job that runs a program
            // inside one, belongs to that app, read from its bundle, since macOS registers such an app only at times.
            let programsApp = program.flatMap { PathComponents.outermostApp(of: $0) }
            guard !isAnotherApp(url), !isAnotherApp(programsApp.map { URL(filePath: $0, directoryHint: .isDirectory) })
            else { return nil }
            let named = evidence.reason == .teamIdentifier ? String(key.dropFirst(target.teamPrefix?.count ?? 0)) : key
            // What is named for another app of the maker that macOS knows, such as a build Xcode keeps, is that app's.
            guard appsElsewhere(answeringTo: named, longerThan: 2).isEmpty else { return nil }
        }
        return LeftoverMatch(
            reason: evidence.reason,
            confidence: evidence.confidence,
            sharedWith: sharedWith.sorted(),
            otherCopies: otherCopies,
            isAWord: evidence.isAWord
        )
    }

    /// Identifiers of apps macOS knows, wherever they are installed, that `key` may belong to. The list of
    /// installed apps covers only the two Applications folders, and Chrome Canary on another disk must still
    /// count as a rival for `com.google.Chrome.canary`. macOS is asked about each prefix of `key` with more than
    /// `components` components. An app found inside this bundle is a helper of the app, not a rival, and so is one at
    /// `item` or inside it, an item named under the app identifier.
    private func appsElsewhere(
        answeringTo key: String, longerThan components: Int, besides item: String? = nil
    ) -> [String] {
        let parts = key.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count > components else { return [] }
        return ((components + 1)...parts.count).compactMap { length in
            let identifier = parts.prefix(length).joined(separator: ".")
            guard let url = registeredApp(identifier) else { return nil }
            let path = PathPattern.comparablePath(of: url)
            if let item, PathComponents.isPath(path, atOrInside: item) { return nil }
            return PathComponents.isPath(path, atOrInside: bundlePath) ? nil : identifier
        }
    }

    /// Whether the item at `url` is an app whose own identifier is neither this app identifier nor under it.
    private func isAnotherApp(_ url: URL?) -> Bool {
        guard let url, PathComponents.isNamedAsAnApp(url.lastPathComponent),
              let identifier = Plugins.declaredIdentifier(at: url)?.lowercased()
        else { return false }
        guard let own = target.identifier else { return true }
        return identifier != own && !identifier.hasPrefix(own + ".")
    }

    /// The absolute program the launchd job at `url` runs, spelled to be compared, or nil for anything else.
    static func program(ofJobAt url: URL, kind: SearchLocation.Kind) -> String? {
        guard kind == .launchAgents || kind == .launchDaemons, url.pathExtension == "plist" else { return nil }
        guard let program = JobDefinition(contentsOf: url)?.program, program.hasPrefix("/"), !program.utf8.contains(0)
        else { return nil }
        return PathPattern.comparablePath(of: URL(filePath: program))
    }

    /// Whether a folder with this name is the app's or its maker's.
    func namesTheAppOrItsMaker(folder name: String) -> Bool {
        target.ownFolderNames.contains(Naming.folderName(name))
    }

    /// The other installed apps with any claim on `fileName`, by bundle identifier, and the other copies of this app
    /// with one. A path a Homebrew cask names is checked this way too, so one shared with another app or another
    /// copy is never selected for this app.
    func othersClaiming(fileName: String, kind: SearchLocation.Kind) -> (apps: [String], copies: [URL]) {
        let candidate = Candidate(Self.key(from: fileName, kind: kind))
        let claiming = others.filter { $0.evidence(for: candidate) != nil }
        return (
            claiming.filter { !$0.isACopy(of: target) }.map(\.reference).sorted(),
            claiming.filter { $0.isACopy(of: target) }.map(\.url)
        )
    }

    static func key(from fileName: String, kind: SearchLocation.Kind) -> String {
        switch kind {
        case .preferences, .launchAgents, .launchDaemons:
            fileName.removingSuffix(".plist")
        case .preferencesByHost:
            removingHostIdentifier(from: fileName.removingSuffix(".plist"))
        case .savedApplicationState:
            fileName.removingSuffix(".savedState")
        case .recentDocuments:
            withoutRecentDocumentsExtension(fileName)
        case .cookies, .httpStorages:
            fileName.removingSuffix(".binarycookies")
        case .logs:
            fileName.removingSuffix(".log")
        case .plugIns:
            withoutPlugInExtension(fileName)
        case .frameworks:
            fileName.removingSuffix(".framework")
        case .hiddenHomeFiles:
            fileName.hasPrefix(".") ? String(fileName.dropFirst()) : fileName
        case .caches, .temporaryItems:
            webKitsClient(in: fileName) ?? withoutTheDotBeforeAnIdentifier(fileName)
        case .codeSignClones:
            SearchLocation.Kind.cloneOwner(of: fileName) ?? fileName
        default:
            withoutTheDotBeforeAnIdentifier(fileName)
        }
    }

    /// The app a WebKit process keeps a folder for in the account's cache and temporary folders, named for the
    /// process, a plus, and the app's code signing identifier (`getUserDirectorySuffix`, WebKit's
    /// `AuxiliaryProcessMac.mm`): `com.apple.WebKit.Networking+com.example.app`.
    private static func webKitsClient(in fileName: String) -> String? {
        guard fileName.hasPrefix("com.apple.WebKit."), let plus = fileName.firstIndex(of: "+") else { return nil }
        let client = String(fileName[fileName.index(after: plus)...])
        return Identifier.isValid(client) ? client : nil
    }

    /// An app hides a folder of its own by writing a dot before its identifier: `.com.example.app.backups`.
    private static func withoutTheDotBeforeAnIdentifier(_ fileName: String) -> String {
        let rest = String(fileName.dropFirst())
        return fileName.hasPrefix(".") && Identifier.isReverseDNS(rest) ? rest : fileName
    }

    /// The name a recent documents list carries without its extension, `sfl` and the version macOS writes it in
    /// (`.sfl4` on macOS 26), whichever version that is.
    static func withoutRecentDocumentsExtension(_ fileName: String) -> String {
        guard let dot = fileName.lastIndex(of: ".") else { return fileName }
        let suffix = fileName[fileName.index(after: dot)...]
        let version = suffix.dropFirst(3)
        guard suffix.hasPrefix("sfl"), version.allSatisfy({ $0.isASCII && $0.isNumber }) else { return fileName }
        return String(fileName[..<dot])
    }

    /// The extensions that say a plug-in's kind: the Plug-ins tool's own table, so the two cannot drift, and a
    /// driver's and a file system's (`SearchEnvironment.systemCodeFolders`). A name is cut only at one of these,
    /// never at any last dot: an unknown kind is missed, never given to the wrong app.
    private static let plugInExtensions = Set(Plugins.extensions.values.joined()).union(["kext", "fs"])

    static func withoutPlugInExtension(_ fileName: String) -> String {
        let name = fileName as NSString
        return plugInExtensions.contains(name.pathExtension.lowercased()) ? name.deletingPathExtension : fileName
    }

    /// "com.example.app.0A1B2C3D-…" → "com.example.app"
    private static func removingHostIdentifier(from name: String) -> String {
        guard let dot = name.lastIndex(of: ".") else { return name }
        let suffix = name[name.index(after: dot)...]
        let isHostIdentifier = suffix.count >= 12 && suffix.allSatisfy { $0.isHexDigit || $0 == "-" }
        return isHostIdentifier ? String(name[..<dot]) : name
    }
}

extension LeftoverMatcher {
    struct Candidate {
        let key: String
        let normalized: String
        /// The name without a version written right after it, normalized, for a folder kept for one release.
        let withoutVersion: String?
        /// True for a name only an app Apple signed may claim: one Apple gives its own, or one macOS keeps for its
        /// services in the folder the item is directly in.
        let isApple: Bool

        var isLongEnoughToShare: Bool { normalized.count >= (Naming.isEastAsian(normalized) ? 2 : 4) }

        init(_ key: String, isMacOSs: Bool = false) {
            self.key = key.lowercased()
            normalized = Naming.normalized(key)
            withoutVersion = Naming.withoutAttachedVersion(key).map(Naming.normalized)
            isApple = isMacOSs || ProtectedData.isApplesName(key)
        }
    }

    struct Evidence {
        enum Family {
            case identifier
            case name
            case maker
        }

        let reason: MatchReason
        let confidence: MatchConfidence
        let rank: Int
        let specificity: Int
        let family: Family
        /// An identifier that is only a word, such as `notes`, which a folder of anybody's could be called.
        let isAWord: Bool
        /// How much of the key the app's own identifier names, whatever longer one the claim is through.
        let own: Int
        /// True for a claim through an identifier of another maker, which the bundle only says it carries.
        let isAnotherMakers: Bool

        init(
            _ reason: MatchReason, _ confidence: MatchConfidence, specificity: Int, own: Int = 0,
            isAnotherMakers: Bool = false
        ) {
            self.reason = reason
            self.confidence = confidence
            isAWord = false
            self.specificity = specificity
            self.own = own
            self.isAnotherMakers = isAnotherMakers
            rank = Self.tier(of: reason) * 10_000 + specificity
            family = switch reason {
            case .bundleIdentifier, .embeddedBundleIdentifier, .applicationGroup, .bundleIdentifierPrefix,
                .launchdJob, .linksToTheApp, .leadsToTheApp, .nativeMessagingHost, .installerReceipt, .homebrewReceipt,
                .leadsIntoItsHomebrewReceipt, .managedByTheApp, .updaterDownloads, .namedByTheApp,
                .documentedByItsMaker, .jobNamingTheApp, .programOfTheAppsJob:
                .identifier
            case .name, .namePrefix, .homebrewCask: .name
            case .teamIdentifier, .vendorPrefix, .inItsMakersFolder: .maker
            }
        }

        /// Evidence from an identifier that does not have the shape of one, such as a single word. It proves no
        /// more than a name, so it keeps its reason but ranks and shares like a name.
        init(unproven reason: MatchReason, for candidate: Candidate) {
            self.reason = reason
            confidence = .likely
            isAWord = !candidate.key.contains(".")
            own = 0
            isAnotherMakers = false
            specificity = candidate.normalized.count
            rank = Self.tier(of: .name) * 10_000 + specificity
            family = .name
        }

        private static func tier(of reason: MatchReason) -> Int {
            switch reason {
            // A job's or a manifest's program, or a link's target, lies inside the app's bundle, which no other app
            // can share.
            case .launchdJob, .linksToTheApp, .leadsToTheApp, .nativeMessagingHost, .leadsIntoItsHomebrewReceipt: 8
            case .bundleIdentifier, .installerReceipt, .homebrewReceipt, .managedByTheApp, .updaterDownloads,
                .namedByTheApp, .documentedByItsMaker, .jobNamingTheApp, .programOfTheAppsJob: 7
            case .embeddedBundleIdentifier, .applicationGroup: 6
            case .bundleIdentifierPrefix: 5
            case .name: 4
            case .teamIdentifier: 3
            case .vendorPrefix: 2
            case .namePrefix: 1
            case .homebrewCask, .inItsMakersFolder: 0
            }
        }
    }

    struct EmbeddedIdentifier {
        let value: String
        let isAnotherMakers: Bool
    }

    /// How a name begins that continues an identifier of the app or of something inside it.
    struct Prefix {
        let text: String
        let isAnotherMakers: Bool
    }

    struct Profile {
        /// The team Apple signs some of its own apps with, Xcode among them.
        static let appleTeam = "59gab85efg."
        private static let separators = [".", "-", "_"]

        let url: URL
        /// Where the bundle is, spelled to be compared (`PathPattern.comparablePath`).
        let path: String
        let reference: String
        let identifier: String?
        let embeddedIdentifiers: [EmbeddedIdentifier]
        let prefixes: [Prefix]
        let applicationGroups: Set<String>
        let teamPrefix: String?
        let vendorPrefix: String?
        let names: [String]
        let normalizedNames: Set<String>
        /// The app's names without a release channel's word, normalized: `zed` for Zed Nightly.
        let channelNames: Set<String>
        /// Each run of whole words in the app's names, normalized: Epic Games Launcher holds `epic` and `epicgames`.
        /// None for an app macOS ships, whose words say nothing: `Base` is not AirPort Base Station Agent's.
        let wordRuns: Set<String>
        let ownFolderNames: Set<String>
        let makersFolderNames: Set<String>
        let isApplesOwn: Bool
        let isSignedByTheAppStore: Bool
        let isASafariWebApp: Bool
        /// Where the app's updater keeps its downloads, below the home, lowercased.
        let updaterPlaces: Set<String>
        let productFolders: [ProductFolder]

        init(_ app: InstalledApp) {
            url = app.url
            path = PathPattern.comparablePath(of: app.url)
            reference = app.reference
            identifier = app.bundleIdentifier?.lowercased()
            let vendor = identifier.flatMap(Identifier.vendor(of:))
            let ownPrefix = identifier.flatMap { Identifier.isValid($0) ? $0 + "." : nil }
            embeddedIdentifiers = app.embeddedBundleIdentifiers.map {
                let unscoped = Identifier.unscoped($0).lowercased()
                let isItsMakers = ownPrefix.map((unscoped + ".").hasPrefix) == true
                    || vendor != nil && Identifier.vendor(of: unscoped) == vendor
                return EmbeddedIdentifier(value: $0.lowercased(), isAnotherMakers: !isItsMakers)
            }
            // A name continues an identifier after a dot, a dash, or an underscore, as a package's receipt does.
            let itself = identifier.map { EmbeddedIdentifier(value: $0, isAnotherMakers: false) }
            prefixes = ([itself].compactMap(\.self) + embeddedIdentifiers)
                .filter { Identifier.componentCount(of: $0.value) >= 3 }
                .flatMap { identifier in
                    Self.separators.map {
                        Prefix(text: identifier.value + $0, isAnotherMakers: identifier.isAnotherMakers)
                    }
                }
            applicationGroups = Set(app.applicationGroups.map { $0.lowercased() })
            teamPrefix = app.teamIdentifier.map { $0.lowercased() + "." }
            // What carries on from a two-part identifier is shown as the maker's, never selected.
            vendorPrefix = (vendor ?? identifier.flatMap(Identifier.twoPartDomain)).map { $0 + "." }
            names = app.matchingNames.filter(Naming.isSignificant).map { $0.lowercased() }
            normalizedNames = Set(names.map(Naming.normalized))
            channelNames = Set(names.compactMap(Naming.withoutChannel).map(Naming.normalized))
                .subtracting(normalizedNames)
            wordRuns = app.isSystemProtected ? [] : Set(names.flatMap { name in
                let words = name.split { !$0.isLetter && !$0.isNumber }.map(String.init)
                return words.indices.flatMap { start in words.indices[start...].map { words[start...$0].joined() } }
            })
            ownFolderNames = app.ownFolderNames
            makersFolderNames = app.makersFolderNames
            isApplesOwn = app.isSystemProtected || teamPrefix == Self.appleTeam
            isSignedByTheAppStore = app.isSignedByTheAppStore
            isASafariWebApp = app.isASafariWebApp
            // Only electron-builder's `<name>-updater`: any other name could be a folder other programs share.
            let electron = app.updaterFolder.map { $0.lowercased() }.flatMap { $0.hasSuffix("-updater") ? $0 : nil }
            updaterPlaces = Set(
                (electron.map { folder in ElectronUpdater.places.map { "\($0)/\(folder)".lowercased() } } ?? [])
                    + [app.velopackID.map { "\(Velopack.place)/\($0)".lowercased() }].compactMap(\.self)
            )
            productFolders = app.productFolders
        }

        /// Whether this is another copy of `other`: the same app, known by its identifier, somewhere else.
        func isACopy(of other: Profile) -> Bool {
            identifier != nil && identifier == other.identifier
        }

        func isSibling(of other: Profile) -> Bool {
            if let vendorPrefix, vendorPrefix == other.vendorPrefix { return true }
            if let teamPrefix, teamPrefix == other.teamPrefix { return true }
            return false
        }

        /// True when one of this app's names begins with the candidate, or the candidate begins with it, like
        /// "Firefox Nightly" and "Firefox".
        func sharesName(with candidate: Candidate) -> Bool {
            guard candidate.isLongEnoughToShare else { return false }
            return normalizedNames.contains { $0.hasPrefix(candidate.normalized) || candidate.normalized.hasPrefix($0) }
        }

        func holdsAsWholeWords(_ candidate: Candidate) -> Bool {
            candidate.isLongEnoughToShare && wordRuns.contains(candidate.normalized)
        }

        /// An identifier without an identifier's shape counts as a name, under the names' rule: one too short or too
        /// common for a name, such as a job labelled `updater`, claims nothing.
        private func unproven(_ reason: MatchReason, _ candidate: Candidate) -> Evidence? {
            Naming.isSignificant(candidate.key) ? Evidence(unproven: reason, for: candidate) : nil
        }

        /// How much of `key` this app's own identifier names, with the separator after it.
        private func own(in key: String) -> Int {
            guard let identifier, key.hasPrefix(identifier), Identifier.isValid(identifier) else { return 0 }
            let separator = String(key.dropFirst(identifier.count).prefix(1))
            if separator.isEmpty { return key.count }
            return Self.separators.contains(separator) ? identifier.count + 1 : 0
        }

        /// The app's own claim on the item: its evidence, or, with none, a name of its without the channel word,
        /// which claims only for review, since the release the folder belongs to may be installed elsewhere.
        func claim(for candidate: Candidate) -> Evidence? {
            if let evidence = evidence(for: candidate) { return evidence }
            guard namesItWithoutItsChannel(candidate) else { return nil }
            return Evidence(.name, .possible, specificity: candidate.normalized.count)
        }

        /// Whether the candidate is one of this app's names without its channel word, as Zed is Zed Preview's.
        func namesItWithoutItsChannel(_ candidate: Candidate) -> Bool {
            !candidate.isApple
                && (channelNames.contains(candidate.normalized)
                    || candidate.withoutVersion.map(channelNames.contains) == true)
        }

        func evidence(for candidate: Candidate) -> Evidence? {
            let key = candidate.key
            // Everything an app says about itself (its identifier, what it embeds, the groups it claims)
            // comes from a bundle anyone can write. Only an app Apple signed may answer for Apple's files, a Safari
            // web app for the files named exactly by its own identifier, which Safari made for it alone, and an app
            // the App Store signed for the files named exactly by the identifier it signed it under.
            let isItsOwnName = key == identifier && (isASafariWebApp || isSignedByTheAppStore)
            guard !candidate.isApple || isApplesOwn || isItsOwnName else { return nil }

            if key == identifier {
                guard Identifier.isValid(key) else { return unproven(.bundleIdentifier, candidate) }
                return Evidence(.bundleIdentifier, .certain, specificity: key.count, own: key.count)
            }
            if let embedded = embeddedIdentifiers.first(where: { $0.value == key }) {
                guard Identifier.isValid(key) else { return unproven(.embeddedBundleIdentifier, candidate) }
                return Evidence(
                    .embeddedBundleIdentifier, embedded.isAnotherMakers ? .possible : .certain,
                    specificity: key.count, own: own(in: key), isAnotherMakers: embedded.isAnotherMakers
                )
            }
            if applicationGroups.contains(key) {
                guard Identifier.isGroup(key) else { return unproven(.applicationGroup, candidate) }
                return Evidence(.applicationGroup, .certain, specificity: key.count)
            }
            guard !candidate.isApple else { return nil }

            if let prefix = prefixes.filter({ key.hasPrefix($0.text) }).max(by: { $0.text.count < $1.text.count }) {
                return Evidence(
                    .bundleIdentifierPrefix, prefix.isAnotherMakers ? .possible : .likely,
                    specificity: prefix.text.count, own: own(in: key), isAnotherMakers: prefix.isAnotherMakers
                )
            }
            if normalizedNames.contains(candidate.normalized) {
                return Evidence(.name, .likely, specificity: candidate.normalized.count)
            }
            if let release = candidate.withoutVersion, normalizedNames.contains(release) {
                return Evidence(.name, .likely, specificity: release.count)
            }
            if let teamPrefix, key.hasPrefix(teamPrefix) {
                return Evidence(.teamIdentifier, .possible, specificity: teamPrefix.count)
            }
            if let vendorPrefix, (Identifier.withoutCatalystPrefix(key) + ".").hasPrefix(vendorPrefix) {
                return Evidence(.vendorPrefix, .possible, specificity: vendorPrefix.count)
            }
            if let name = names.filter({ Naming.hasNamePrefix(key, name: $0) }).max(by: { $0.count < $1.count }) {
                return Evidence(.namePrefix, .possible, specificity: name.count)
            }
            return nil
        }
    }
}
