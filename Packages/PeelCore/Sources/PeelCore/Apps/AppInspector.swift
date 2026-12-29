import CoreServices
import Darwin
public import AppKit
public import Foundation
import Security
internal import PeelPrivileged
import UniformTypeIdentifiers

public enum AppInspector {
    /// Where macOS thinks an app is, including folders Peel doesn't scan, such as a build folder.
    /// A copy in the Trash doesn't count as installed.
    public static func applicationURL(forBundleIdentifier identifier: String) -> URL? {
        applicationURLs(forBundleIdentifier: identifier).first
    }

    /// Every copy of the app with `identifier` that macOS knows, wherever it is, best first. A copy in the Trash
    /// doesn't count as installed.
    static func applicationURLs(forBundleIdentifier identifier: String) -> [URL] {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: identifier).filter { url in
            !isInATrash(url) && FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
        }
    }

    /// Whether a copy of the app at `url` other than that one is installed, outside a Trash: one of `installedApps`, or
    /// one macOS knows, with the same identifier, that is still there. The list may still name the place the app was
    /// just moved from. An app with no valid identifier has no copies to tell apart.
    public static func anotherCopyIsInstalled(of url: URL, among installedApps: [InstalledApp]) -> Bool {
        anotherCopyIsInstalled(of: url, among: installedApps, knownCopies: applicationURLs(forBundleIdentifier:))
    }

    static func anotherCopyIsInstalled(
        of url: URL, among installedApps: [InstalledApp], knownCopies: (String) -> [URL]
    ) -> Bool {
        inspect(url).map { anotherCopyIsInstalled(of: $0, among: installedApps, knownCopies: knownCopies) } ?? false
    }

    /// `knownCopies` answers which copies macOS knows of an identifier, which a test can't make it know. A copy it
    /// knows on a disk that can't be written and can be ejected, such as the disk image the app came on, isn't
    /// installed.
    static func anotherCopyIsInstalled(
        of app: InstalledApp, among installedApps: [InstalledApp],
        knownCopies: (String) -> [URL] = applicationURLs(forBundleIdentifier:)
    ) -> Bool {
        guard let identifier = app.bundleIdentifier, Identifier.isValid(identifier) else { return false }
        let own = PathPattern.comparablePath(of: app.url)
        let copies = installedApps.filter { $0.bundleIdentifier?.lowercased() == identifier.lowercased() }.map(\.url)
            + knownCopies(identifier)
        return copies.contains { PathPattern.comparablePath(of: $0) != own && staysInstalled($0) }
    }

    /// Whether the app at `url` stays installed: it is there, outside a Trash, and not on a disk that can't be written
    /// and can be ejected, such as the disk image it came on.
    static func staysInstalled(_ url: URL) -> Bool {
        url.isThere && !isInATrash(url) && !isOnAReadOnlyDiskThatEjects(url)
    }

    private static func isOnAReadOnlyDiskThatEjects(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey, .volumeIsEjectableKey])
        return values?.volumeIsReadOnly == true && values?.volumeIsEjectable == true
    }

    static func isInATrash(_ url: URL) -> Bool {
        let names = PathComponents.of(url.path(percentEncoded: false))
        return names.contains(".Trash") || names.contains(".Trashes")
    }

    /// The identifiers of the apps Spotlight has indexed whose identifier begins with one of `prefixes`, wherever they
    /// are, such as every app of one maker. Nil when Spotlight does not answer within `budget`, does not find the home
    /// folder, which it misses while it does not index the volume the person's apps are on, or no longer keeps that
    /// volume's index up to date, as on a full disk, when it still answers with what it held. Empty when a prefix is
    /// not made of an identifier's characters, since each goes into the query as it is.
    static func indexedIdentifiers(
        beginningWith prefixes: [String],
        within budget: TimeInterval = spotlightBudget
    ) async -> Set<String>? {
        if let spotlightStandIn { return spotlightStandIn(prefixes) }
        guard let query = spotlightQuery(forIdentifiersBeginningWith: prefixes) else { return [] }
        let home = URL.homeDirectory
        async let isUpToDate = SpotlightIndex.keepsUpToDate(theDiskHolding: home)
        let answer = await askingSpotlight(within: budget) {
            indexes(home) ? identifiers(answering: query) : nil
        }
        guard let answer else { return nil }
        return await isUpToDate ? answer : nil
    }

    /// Asks Spotlight on a thread of user-initiated quality: a process takes in a query's answer on a worker thread of
    /// the quality it was asked at, and none is free while the process keeps every worker of that quality busy.
    static func askingSpotlight<T: Sendable>(
        within budget: TimeInterval?, _ question: @escaping @Sendable () -> T?
    ) async -> T? {
        await SlowRead.answer(within: budget, quality: .userInitiated) { _ in question() } ?? nil
    }

    /// What Spotlight answers in a test, which can neither turn it off nor make it answer.
    @TaskLocal static var spotlightStandIn: (@Sendable ([String]) -> Set<String>?)?

    /// Whether Spotlight finds `folder` itself in the folder above it, which it does only while it indexes the volume.
    static func indexes(_ folder: URL) -> Bool {
        let name = folder.lastPathComponent
        let path = PathPattern.comparablePath(of: folder)
        guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }),
              let query = MDQueryCreate(
                kCFAllocatorDefault, "kMDItemFSName == \"\(name)\" && kMDItemContentType == \"public.folder\"" as CFString,
                nil, nil
              )
        else { return false }
        MDQuerySetSearchScope(query, [folder.deletingLastPathComponent().path(percentEncoded: false)] as CFArray, 0)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return false }
        return (0..<MDQueryGetResultCount(query)).contains { index in
            guard let result = MDQueryGetResultAtIndex(query, index) else { return false }
            let item = Unmanaged<MDItem>.fromOpaque(result).takeUnretainedValue()
            guard let found = MDItemCopyAttribute(item, kMDItemPath) as? String else { return false }
            return PathPattern.comparablePath(of: URL(filePath: found)) == path
        }
    }

    static func spotlightQuery(forIdentifiersBeginningWith prefixes: [String]) -> String? {
        let isAnIdentifiersStart = { (prefix: String) in
            !prefix.isEmpty && prefix.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
        }
        guard !prefixes.isEmpty, prefixes.allSatisfy(isAnIdentifiersStart) else { return nil }
        let identifiers = prefixes.map { "kMDItemCFBundleIdentifier == \"\($0)*\"c" }.joined(separator: " || ")
        return "kMDItemContentTypeTree == \"com.apple.application-bundle\" && (\(identifiers))"
    }

    /// Blocks until Spotlight has answered `query` in full, so it is asked through `askingSpotlight(within:_:)`. Nil
    /// when Spotlight could not run it: no answer is not an answer of no apps.
    static func identifiers(answering query: String) -> Set<String>? {
        guard let query = MDQueryCreate(kCFAllocatorDefault, query as CFString, nil, nil),
              MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
        else { return nil }
        return identifiers(given: (0..<MDQueryGetResultCount(query)).map { index in
            MDQueryGetResultAtIndex(query, index).flatMap { result in
                let item = Unmanaged<MDItem>.fromOpaque(result).takeUnretainedValue()
                return MDItemCopyAttribute(item, kMDItemCFBundleIdentifier) as? String
            }
        })
    }

    /// The identifiers Spotlight gave for a query's results, or nil when one came without its own: Spotlight can list
    /// every result and still not give their attributes to a process it keeps waiting.
    static func identifiers(given identifiers: [String?]) -> Set<String>? {
        identifiers.contains(nil) ? nil : Set(identifiers.compactMap(\.self))
    }

    /// How long a scan waits for Spotlight. It answers a query on one attribute at once unless it is rebuilding its
    /// index, and a scan can do without the apps it would name.
    private static let spotlightBudget: TimeInterval = 2

    /// Why something can't be read as an app, once `inspect` gave nothing for it.
    public enum Unreadable: Sendable, Equatable {
        case gone
        case notAnApp
        /// The Info.plist, which says what the app is, isn't there.
        case noInfo
        /// Permissions keep this account from reading the Info.plist: its own, or those of a folder on its way.
        case infoClosed
        /// macOS's privacy protection keeps Peel from reading the Info.plist, as in Downloads after Don't Allow.
        case infoKeptByPrivacy
        case infoKeptEvenWithFullDiskAccess
        /// The Info.plist opens but isn't a property list Peel can read.
        case infoDamaged
        /// The Info.plist sits at the bundle's top, where an app for iPhone, iPad, Apple TV, Apple Watch, or Apple
        /// Vision Pro keeps it: a Mac app keeps it in `Contents`.
        case builtForAnotherPlatform
        /// The disk it is on didn't answer in time, as a network volume that stopped answering does.
        case didNotAnswer
    }

    /// Whether `url` is an app bundle itself: a folder named as an app, not a link to one nor a file named like one,
    /// with no link on the way to its Info.plist's folder, which would make it another app.
    public static func isABundle(_ url: URL) -> Bool {
        var info = stat()
        let bundle = PathPattern.comparablePath(of: url)
        guard url.isNamedAsAnApp, lstat(bundle, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return false }
        let infoFolder = PathPattern.comparablePath(of: AppBundleLayout(of: url).infoFolder)
        var folder = bundle
        for name in PathComponents.of(infoFolder).dropFirst(PathComponents.of(bundle).count) {
            folder += "/" + name
            if lstat(folder, &info) == 0, info.st_mode & S_IFMT == S_IFLNK { return false }
        }
        return true
    }

    /// Whether what arrived in the Trash at `url` is an app that left this Mac: a bundle, since a link to one leaves
    /// the app where it is, and no other copy installed.
    public static func isAnAppThatLeft(_ url: URL, among installedApps: [InstalledApp]) -> Bool {
        isABundle(url) && !anotherCopyIsInstalled(of: url, among: installedApps)
    }

    public static func whyUnreadable(_ url: URL) -> Unreadable {
        if url.isMissing { return .gone }
        guard url.isNamedAsAnApp else { return .notAnApp }
        if url.isSymbolicLink {
            // `canonicalWithoutOpening` answers the link itself when it leads nowhere or round in a loop.
            let destination = PathPattern.canonicalWithoutOpening(url)
            return destination.isSymbolicLink ? .gone : whyUnreadable(destination)
        }
        guard isABundle(url) else { return .notAnApp }
        let info = AppBundleLayout(of: url).infoFolder.appending(path: "Info.plist")
        if info.isMissing { return url.appending(path: "Info.plist").isThere ? .builtForAnotherPlatform : .noInfo }
        return access(info.path(percentEncoded: false), R_OK) == 0 ? .infoDamaged : unreadableInfo(accessError: errno)
    }

    /// Why an Info.plist that is there cannot be read, from what `access(2)` answered.
    static func unreadableInfo(accessError: Int32) -> Unreadable {
        switch accessError {
        case EPERM: FullDiskAccess.mayBeMissing() ? .infoKeptByPrivacy : .infoKeptEvenWithFullDiskAccess
        case ENOENT, ENOTDIR, ELOOP: .noInfo
        default: .infoClosed
        }
    }

    public static func inspect(_ url: URL) -> InstalledApp? {
        inspect(url, home: .homeDirectory)
    }

    /// Reads the app at `url` for the account whose home is `home`.
    static func inspect(_ url: URL, home: URL) -> InstalledApp? {
        // A link names the app it leads to, which is what is read: never the link, whose page would select the app's
        // files while only the link moved.
        if url.isSymbolicLink {
            let destination = PathPattern.canonicalWithoutOpening(url).path(percentEncoded: false)
            let bundle = URL(filePath: destination, directoryHint: .isDirectory)
            return isABundle(bundle) ? inspect(bundle, home: home) : nil
        }
        guard isABundle(url) else { return nil }
        let layout = AppBundleLayout(of: url)
        let contents = layout.infoFolder
        guard let info = infoDictionary(in: contents) else { return nil }
        let bundleIdentifier = info["CFBundleIdentifier"] as? String

        let signing = signingInformation(for: layout.signedBundle)
        let executable = (info["CFBundleExecutable"] as? String).map { layout.executableFolder.appending(path: $0) }
        // The App Store leaves its metadata beside a wrapped app, as it leaves a receipt inside a Mac app.
        let receipt = layout.isWrapped
            ? url.appending(path: "Wrapper/iTunesMetadata.plist") : contents.appending(path: "_MASReceipt/receipt")
        let isFromAppStore = FileManager.default.fileExists(atPath: receipt.path(percentEncoded: false))
        let appStoreListing: AppStoreListing? = if !isFromAppStore {
            nil
        } else if layout.isWrapped {
            iPhoneAndiPadListing(metadataAt: receipt)
        } else {
            .mac
        }
        let isSystemProtected = isSystemProtected(url)
        let use = use(of: url)
        let electronConfiguration = ElectronUpdater.configuration(in: contents)
        let architectures = executable.flatMap(MachOHeader.architectures(ofExecutableAt:)) ?? []
        let asksForIntelFirst = (info["LSArchitecturePriority"] as? [String])?.first == "x86_64"
        let vsCodeProduct = ProductFolders.vsCodeProduct(of: url)
        let version = statedVersion(in: info)
        let loader = AppLoader.ofApp(at: url)

        return InstalledApp(
            url: url,
            realURL: realURL(of: url),
            requiresPrivileges: FileAccess.requiresPrivilegesToRemove(url) && !TrashService.isInsideATrash(url),
            bundleIdentifier: bundleIdentifier,
            name: displayName(of: url, identifier: bundleIdentifier),
            bundleName: info["CFBundleName"] as? String,
            version: version,
            runningVersion: loader?.runningVersion(of: bundleIdentifier, installed: version, home: home),
            loader: loader,
            buildVersion: stated(info["CFBundleVersion"]),
            teamIdentifier: signing.teamIdentifier,
            developer: signing.developer,
            applicationGroups: signing.applicationGroups,
            embeddedBundleIdentifiers: embeddedBundleIdentifiers(in: contents, isWrapped: layout.isWrapped),
            architectures: architectures,
            asksForIntelFirst: asksForIntelFirst,
            isFromAppStore: isFromAppStore,
            isSignedByTheAppStore: signing.appStoreIdentifier.map { $0 == bundleIdentifier } == true,
            isSystemProtected: isSystemProtected,
            enclosingPackage: url.enclosingPackage,
            lastUsedDate: use?.lastUsedDate,
            isUseRecorded: use?.isRecorded == true,
            dateAdded: dateAdded(of: url),
            updateFeed: UpdateFeed.detect(
                info: info,
                electronConfiguration: electronConfiguration,
                vsCodeFeed: vsCodeProduct.flatMap {
                    VSCodeUpdateService.feedURL(product: $0)
                },
                microsoftCatalog: MicrosoftAutoUpdate.manifest(
                    identifier: bundleIdentifier, team: signing.teamIdentifier
                ),
                appStoreListing: appStoreListing,
                isSystemProtected: isSystemProtected,
                isFromSetapp: InstalledApp.isFromSetapp(at: url, identifier: bundleIdentifier)
            ),
            updaterFolder: electronConfiguration.flatMap(ElectronUpdater.downloadsFolder(fromConfiguration:)),
            velopackID: Velopack.id(in: contents),
            productFolders: ProductFolders.of(appAt: url, vsCodeProduct: vsCodeProduct),
            webApp: bundleIdentifier.flatMap { WebApp.of(identifier: $0, info: info) },
            opensWebPages: Set(DefaultApps.schemes(declaredIn: info)).isSuperset(of: ["http", "https"]),
            carriesSystemExtensions: AppExtensions.systemExtensions(carriedBy: url).map { !$0.isEmpty } ?? true,
            isSealIntact: MakersUninstaller.keepsItsScriptInside(
                team: signing.teamIdentifier, identifier: bundleIdentifier
            ) || CommandToRunFirst.runsAPackageInside(team: signing.teamIdentifier, identifier: bundleIdentifier)
                || UninstallsItself.keepsItsScriptInside(team: signing.teamIdentifier, identifier: bundleIdentifier)
                ? CodeSignature.sealHolds(at: url) : nil
        )
    }

    private static func realURL(of url: URL) -> URL? {
        let real = PathPattern.canonicalWithoutOpening(url)
        return PathPattern.comparablePath(of: real) == PathPattern.comparablePath(of: url) ? nil : real
    }

    /// The version `app` runs for the account at `home` when it updated itself outside its bundle, asked again from
    /// what the listing knows of its loader, so nothing in the bundle is opened.
    static func runningVersion(of app: InstalledApp, home: URL) -> String? {
        app.loader?.runningVersion(of: app.bundleIdentifier, installed: app.version, home: home)
    }

    private static func iPhoneAndiPadListing(metadataAt url: URL) -> AppStoreListing {
        let metadata = BoundedRead.data(at: url, maximum: 1_048_576).flatMap {
            try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
        }
        let item = (metadata?["itemId"] as? Int).flatMap { $0 > 0 ? $0 : nil }
        let store = (metadata?["storefrontCountryCode"] as? String)?.lowercased()
        let isACountry = store.map { $0.count == 2 && $0.allSatisfy { $0.isASCII && $0.isLetter } } ?? false
        return .iPhoneAndiPad(item: item, store: isACountry ? store : nil)
    }

    private static let embeddedBundleDirectories = [
        "Library/LoginItems",
        "Library/SystemExtensions",
        "PlugIns",
        "Extensions",
        "XPCServices",
        "Helpers",
        "Frameworks",
        "MacOS",
    ]

    private static let embeddedBundleExtensions: Set<String> = ["app", "appex", "xpc", "systemextension"]

    static func infoDictionary(in contents: URL) -> [String: Any]? {
        guard let data = BoundedRead.data(at: contents.appending(path: "Info.plist")) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    /// The version a bundle's Info.plist states: its short version, else its build number.
    static func statedVersion(in info: [String: Any]?) -> String? {
        stated(info?["CFBundleShortVersionString"]) ?? stated(info?["CFBundleVersion"])
    }

    /// A value of an Info.plist as text. One that is not text, or holds only blank space, states nothing, so it is
    /// never shown as an empty line.
    static func stated(_ value: Any?) -> String? {
        guard let text = value as? String, !text.allSatisfy(\.isWhitespace) else { return nil }
        return text
    }

    /// Whether macOS will not let Peel open the bundle's Info.plist, so nothing can be told about the app. One that
    /// leads nowhere, is a folder, or is too large to read is a damaged bundle, which keeps nothing from being told.
    static func isClosed(_ bundle: URL) -> Bool {
        let info = AppBundleLayout(of: bundle).infoFolder.appending(path: "Info.plist")
        guard case .failed(let error) = BoundedRead.whyUnreadable(info) else { return false }
        return error.code == Int(EACCES) || error.code == Int(EPERM)
    }

    /// The name Finder shows for the app macOS knows by `identifier`, or the identifier itself when it knows none.
    public static func knownName(forBundleIdentifier identifier: String) -> String {
        applicationURL(forBundleIdentifier: identifier).map(displayName(of:)) ?? identifier
    }

    /// The name Finder shows for a bundle, in the user's language when the app translates its name. Asking Launch
    /// Services for it registers the bundle, so one it does not know yet is named by its file.
    public static func displayName(of url: URL) -> String {
        displayName(of: url, identifier: bundleIdentifier(ofAppAt: url))
    }

    /// The name of a running app as Finder and the Dock show it, its bundle's, which can differ from the name the app
    /// gives itself, as Visual Studio Code calls itself Code. Without a bundle, or with one on a disk that does not
    /// answer, the name it gives itself.
    public static func name(ofRunningAppAt bundle: URL?, calledByItself ownName: String?) -> String? {
        bundle.flatMap { $0.isOnASilentDisk ? nil : displayName(of: $0) } ?? ownName
    }

    static func bundleIdentifier(ofAppAt url: URL) -> String? {
        infoDictionary(in: AppBundleLayout(of: url).infoFolder)?["CFBundleIdentifier"] as? String
    }

    static func displayName(of url: URL, identifier: String?) -> String {
        let name = identifier.map { isKnown(url, as: $0) } == true
            ? FileManager.default.displayName(atPath: url.path(percentEncoded: false)) : url.lastPathComponent
        return PathComponents.isNamedAsAnApp(name) ? String(name.dropLast(4)) : name
    }

    private static func isKnown(_ url: URL, as identifier: String) -> Bool {
        let path = PathPattern.comparablePath(of: PathPattern.canonicalWithoutOpening(url))
        return NSWorkspace.shared.urlsForApplications(withBundleIdentifier: identifier).contains {
            PathPattern.comparablePath(of: PathPattern.canonicalWithoutOpening($0)) == path
        }
    }

    /// The icon of the app at `url`. Asking IconServices registers a bundle, as asking its name does, so only an app
    /// Launch Services knows at that place is asked there; any other's comes from its own files, or is the generic one.
    public static func icon(ofAppAt url: URL) -> NSImage {
        if bundleIdentifier(ofAppAt: url).map({ isKnown(url, as: $0) }) == true {
            return NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        }
        return ownIcon(ofAppAt: url) ?? NSWorkspace.shared.icon(for: .applicationBundle)
    }

    static func icon(ofFileAt url: URL) -> NSImage {
        IconDrawing.looksLikeAnyFolder(url)
            ? NSWorkspace.shared.icon(for: .folder) : NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
    }

    public static func isOnAnOwnDisk(_ url: URL) -> Bool {
        let disks = OwnDisks.held
        return disks.hold(disks.end(of: url.path(percentEncoded: false)))
    }

    public static func icon(elsewhere url: URL, within budget: TimeInterval = FileSize.budget) async -> NSImage? {
        await SlowRead.answer(about: OwnDisks.held.mountPoint(of: url.path(percentEncoded: false)), within: budget) {
            let own = IconPixels(of: url.isNamedAsAnApp ? icon(ofAppAt: url) : icon(ofFileAt: url))
            let ofItsKind = iconOfItsKind(url)
            return ReadIcon(own == IconPixels(of: ofItsKind) ? ofItsKind : own.image)
        }?.image
    }

    /// The icon of any file or folder named as `url` is, which asks no disk.
    public static func iconOfItsKind(_ url: URL) -> NSImage {
        NSWorkspace.shared.icon(for: kind(named: url))
    }

    static func kind(named url: URL) -> UTType {
        let isAFolder = url.hasDirectoryPath
        let named = UTType(filenameExtension: url.pathExtension, conformingTo: isAFolder ? .directory : .data)
        if let named, !named.isDynamic { return named }
        return isAFolder ? .folder : .data
    }

    /// An image read on one thread and drawn on another.
    private final class ReadIcon: @unchecked Sendable {
        let image: NSImage

        init(_ image: NSImage) {
            self.image = image
        }
    }

    static func ownIcon(ofAppAt url: URL) -> NSImage? {
        guard let bundle = Bundle(url: AppBundleLayout(of: url).signedBundle), let info = bundle.infoDictionary else {
            return nil
        }
        if let file = info["CFBundleIconFile"] as? String,
           let icns = bundle.url(forResource: file, withExtension: file.hasSuffix(".icns") ? nil : "icns"),
           let image = NSImage(contentsOf: icns) {
            return image
        }
        if let name = info["CFBundleIconName"] as? String, let image = bundle.image(forResource: name) {
            return image
        }
        return nil
    }

    /// What a checked signature says of the bundle at `url`; `appStoreIdentifier` is the identifier the App Store
    /// signed it under, nil unless the App Store did.
    static func signingInformation(
        for url: URL
    ) -> (teamIdentifier: String?, developer: String?, applicationGroups: [String], appStoreIdentifier: String?) {
        guard let information = CodeSignature.information(at: url) else { return (nil, nil, [], nil) }
        let team = information[kSecCodeInfoTeamIdentifier as String] as? String
        let leaf = (information[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first
        let isTheAppStores = leaf.map(CodeSignature.isTheAppStoresLeaf) == true
        return (
            team,
            leaf.flatMap { SecCertificateCopySubjectSummary($0) as String? }.flatMap {
                CodeSignature.developer(fromLeaf: $0, team: team)
            },
            applicationGroups(in: information),
            isTheAppStores ? information[kSecCodeInfoIdentifier as String] as? String : nil
        )
    }

    /// The application groups the bundle's checked signature claims.
    static func applicationGroups(at url: URL) -> [String] {
        CodeSignature.information(at: url).map(applicationGroups(in:)) ?? []
    }

    private static func applicationGroups(in information: [String: Any]) -> [String] {
        let entitlements = information[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        return entitlements?["com.apple.security.application-groups"] as? [String] ?? []
    }

    private static func embeddedBundleIdentifiers(in contents: URL, isWrapped: Bool) -> [String] {
        let fileManager = FileManager.default
        var identifiers: [String] = []

        for directory in embeddedBundleDirectories {
            let folder = contents.appending(path: directory, directoryHint: .isDirectory)
            guard let children = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            else {
                continue
            }
            for child in children where embeddedBundleExtensions.contains(child.pathExtension.lowercased()) {
                // An iOS bundle keeps its Info.plist at its top, so those inside a wrapped app do too.
                let childContents = isWrapped ? child : child.appending(path: "Contents", directoryHint: .isDirectory)
                if let identifier = infoDictionary(in: childContents)?["CFBundleIdentifier"] as? String {
                    identifiers.append(identifier)
                }
            }
        }

        if !isWrapped {
            var unread: [URL] = []
            let app = contents.deletingLastPathComponent()
            for bundle in IntelInspector.frameworkProcesses(inside: app, bundlesOnly: true, unreadable: &unread) {
                let info = infoDictionary(in: bundle.appending(path: "Contents", directoryHint: .isDirectory))
                if let identifier = info?["CFBundleIdentifier"] as? String { identifiers.append(identifier) }
            }
        }

        let launchServices = contents.appending(path: "Library/LaunchServices", directoryHint: .isDirectory)
        if let helpers = try? fileManager.contentsOfDirectory(atPath: launchServices.path(percentEncoded: false)) {
            identifiers += helpers.filter { $0.split(separator: ".").count >= 3 }
        }

        return Array(Set(identifiers + jobLabels(in: contents))).sorted()
    }

    private static func jobLabels(in contents: URL) -> [String] {
        ["Library/LaunchAgents", "Library/LaunchDaemons"].flatMap { directory in
            let folder = contents.appending(path: directory, directoryHint: .isDirectory)
            let plists = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            return (plists ?? []).filter { $0.pathExtension == "plist" }
                .compactMap { BoundedRead.propertyList(at: $0)?["Label"] as? String }
        }
    }

    private static func isSystemProtected(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { return false }
        return info.st_flags & UInt32(SF_RESTRICTED) != 0
    }

    /// Nil while Spotlight does not answer, as when a network disk whose server is gone holds the app.
    static func use(of url: URL, now: Date = .now) -> (lastUsedDate: Date?, isRecorded: Bool)? {
        let turn = PathPattern.comparablePath(of: url).utf8.reduce(0) { $0 + Int($1) } % 8
        return SlowRead.answersNow(about: ["Spotlight \(turn)"], within: spotlightBudget) { _ in
            recordedUse(of: url, now: now)
        }[0]
    }

    /// Asked for its last used date, an item outside Spotlight's index answers its modification date. So the date is
    /// read only when the item holds it, and the index holds the item when it holds a content type.
    private static func recordedUse(of url: URL, now: Date) -> (lastUsedDate: Date?, isRecorded: Bool) {
        guard
            let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
            let names = MDItemCopyAttributeNames(item) as? [String]
        else { return (nil, false) }
        let holdsADate = names.contains(kMDItemLastUsedDate as String)
        return believed(
            lastUsedDate: holdsADate ? MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date : nil,
            holdsADate: holdsADate, isRecorded: names.contains(kMDItemContentType as String), now: now
        )
    }

    /// A date later than `now` was written with the clock set ahead and says nothing of when.
    static func notLater(_ date: Date?, than now: Date) -> Date? {
        date.flatMap { $0 <= now ? $0 : nil }
    }

    /// A last use later than `now`, or one the item holds and Spotlight did not give, counts as no record: the app
    /// shows no date and never counts as unused.
    static func believed(
        lastUsedDate: Date?, holdsADate: Bool, isRecorded: Bool, now: Date
    ) -> (lastUsedDate: Date?, isRecorded: Bool) {
        guard !holdsADate || lastUsedDate != nil else { return (nil, false) }
        guard lastUsedDate != nil, notLater(lastUsedDate, than: now) == nil else { return (lastUsedDate, isRecorded) }
        return (nil, false)
    }

    /// When the app appeared in its folder, which is the closest thing to an install date.
    private static func dateAdded(of url: URL, now: Date = .now) -> Date? {
        notLater((try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate, than: now)
    }
}
