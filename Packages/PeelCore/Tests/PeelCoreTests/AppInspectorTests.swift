import AppKit
import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing
import UniformTypeIdentifiers

struct AppInspectorTests {
    @Test func aLastUseOrAnArrivalLaterThanNowSaysNothingOfWhen() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let later = now.addingTimeInterval(300 * 24 * 60 * 60)
        let earlier = now.addingTimeInterval(-3 * 24 * 60 * 60)

        let ahead = AppInspector.believed(lastUsedDate: later, holdsADate: true, isRecorded: true, now: now)
        #expect(ahead.lastUsedDate == nil && !ahead.isRecorded, "opened while the clock was set ahead")
        let before = AppInspector.believed(lastUsedDate: earlier, holdsADate: true, isRecorded: true, now: now)
        #expect(before.lastUsedDate == earlier && before.isRecorded)
        let never = AppInspector.believed(lastUsedDate: nil, holdsADate: false, isRecorded: true, now: now)
        #expect(never.lastUsedDate == nil && never.isRecorded)
        let notGiven = AppInspector.believed(lastUsedDate: nil, holdsADate: true, isRecorded: true, now: now)
        #expect(notGiven.lastUsedDate == nil && !notGiven.isRecorded, "a date Spotlight holds and did not give")
        #expect(AppInspector.notLater(later, than: now) == nil)
        #expect(AppInspector.notLater(earlier, than: now) == earlier)
    }

    @Test func theAppsAreReadWhileSpotlightDoesNotAnswer() async throws {
        let calculator = URL(filePath: "/System/Applications/Calculator.app", directoryHint: .isDirectory)
        let folder = URL(filePath: "/Applications", directoryHint: .isDirectory)
        let app = try #require(AppInspector.inspect(calculator)), listed = await AppCatalog.installedApps(in: [folder])

        let silent = await SlowRead.$isSilent.withValue({ $0.hasPrefix("Spotlight") }) {
            (app: AppInspector.inspect(calculator), listed: await AppCatalog.installedApps(in: [folder]))
        }

        #expect(silent.app == app.withUse(lastUsedDate: nil, isUseRecorded: false))
        #expect(silent.listed.map(\.url) == listed.map(\.url))
        #expect(silent.listed.map(\.isUseRecorded) == listed.map(\.isUseRecorded), "what was known already stays")
    }

    @Test func aRunningAppOnADiskThatDoesNotAnswerIsCalledWhatItCallsItself() throws {
        let directory = try TemporaryDirectory()
        let disk = try directory.directory("Disk"), app = try directory.directory("Disk/Tide Pro.app")
        let name = { AppInspector.name(ofRunningAppAt: app, calledByItself: "Tide") }

        #expect(UnansweringDisk.mounted(at: [disk], name) == "Tide")
        #expect(name() == "Tide Pro")
    }

    private static let thinX86_64: [UInt8] = [0xCF, 0xFA, 0xED, 0xFE, 0x07, 0x00, 0x00, 0x01]

    private static let universal: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00, 0x00, 0x02]
        + [0x01, 0x00, 0x00, 0x07] + [UInt8](repeating: 0, count: 16)
        + [0x01, 0x00, 0x00, 0x0C] + [UInt8](repeating: 0, count: 16)

    @Test(.permissionsHold) func saysWhySomethingCantBeReadAsAnApp() throws {
        let directory = try TemporaryDirectory()
        _ = try directory.directory("Folder")
        _ = try directory.directory("Bare.app/Contents")
        _ = try directory.file("Damaged.app/Contents/Info.plist", contents: Data("not a property list".utf8))
        _ = try directory.file("Closed.app/Contents/Info.plist", contents: Data("not a property list".utf8))
        try directory.setPermissions(0o000, of: "Closed.app/Contents/Info.plist")
        defer { try? directory.setPermissions(0o644, of: "Closed.app/Contents/Info.plist") }
        _ = try directory.file("Shut.app/Contents/Info.plist", contents: Data("not a property list".utf8))
        try directory.setPermissions(0o000, of: "Shut.app/Contents")
        defer { try? directory.setPermissions(0o755, of: "Shut.app/Contents") }
        func why(_ name: String) -> AppInspector.Unreadable {
            AppInspector.whyUnreadable(directory.url.appending(path: name))
        }

        #expect(why("Gone.app") == .gone)
        #expect(why("Folder") == .notAnApp)
        #expect(why("Bare.app") == .noInfo)
        #expect(why("Damaged.app") == .infoDamaged)
        #expect(why("Closed.app") == .infoClosed)
        #expect(why("Shut.app") == .infoClosed)
    }

    @Test func aCopyInATrashIsNotInstalledWhateverItsNameBeginsWith() {
        #expect(AppInspector.isInATrash(URL(filePath: "/Users/x/.Trash/Example.app")))
        #expect(AppInspector.isInATrash(URL(filePath: "/Users/x/.Trash/\u{301}Example.app")))
        #expect(AppInspector.isInATrash(URL(filePath: "/Volumes/Disk/.Trashes/501/Example.app")))
        #expect(!AppInspector.isInATrash(URL(filePath: "/Applications/Example.app")))
        #expect(!AppInspector.isInATrash(URL(filePath: "/Users/x/.Trash Old/Example.app")))
    }

    @Test func knowsWhenAnotherCopyOfATrashedAppIsInstalled() throws {
        let directory = try TemporaryDirectory()
        func bundle(_ path: String, _ identifier: String?) throws -> URL {
            var info: [String: Any] = ["CFBundleName": "Probe", "CFBundlePackageType": "APPL"]
            info["CFBundleIdentifier"] = identifier
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try directory.file("\(path)/Contents/Info.plist", contents: data)
            return directory.url.appending(path: path, directoryHint: .isDirectory)
        }
        let trashed = try bundle("home/.Trash/Probe.app", "org.example.inspector.copy")
        let kept = try bundle("home/Applications/Probe.app", "org.example.inspector.copy")
        let alone = try bundle("home/.Trash/Alone.app", "org.example.inspector.alone")
        let nameless = try bundle("home/.Trash/Nameless.app", nil)
        let installed = [kept, trashed, nameless].compactMap(AppInspector.inspect)
        let listedBeforeItMoved = try bundle("home/Applications/Moved.app", "org.example.inspector.moved")
        let stillListed = [listedBeforeItMoved].compactMap(AppInspector.inspect)
        let moved = directory.url.appending(path: "home/.Trash/Moved.app", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: listedBeforeItMoved, to: moved)

        #expect(AppInspector.anotherCopyIsInstalled(of: trashed, among: installed))
        #expect(!AppInspector.anotherCopyIsInstalled(of: alone, among: installed))
        #expect(!AppInspector.anotherCopyIsInstalled(of: nameless, among: installed))
        #expect(!AppInspector.anotherCopyIsInstalled(of: trashed, among: [trashed].compactMap(AppInspector.inspect)))
        #expect(!AppInspector.anotherCopyIsInstalled(of: moved, among: stillListed))
    }

    @Test func aCopyOnTheDiskImageAnAppCameOnIsNoCopyInstalled() async throws {
        let directory = try TemporaryDirectory()
        let info: [String: Any] = ["CFBundleIdentifier": "org.example.inspector.image", "CFBundlePackageType": "APPL"]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        let place = directory.url.appending(path: "Image", directoryHint: .isDirectory)
        let disk = try await ScratchVolume(fileSystem: "HFS+", mountedAt: place)
        try FileManager.default.createDirectory(
            at: place.appending(path: "Probe.app/Contents"), withIntermediateDirectories: true
        )
        try data.write(to: place.appending(path: "Probe.app/Contents/Info.plist"))
        try await disk.remount(at: place, readOnly: true)
        let onTheImage = place.appending(path: "Probe.app", directoryHint: .isDirectory)
        let trashed = try directory.file("home/.Trash/Probe.app/Contents/Info.plist", contents: data)
            .deletingLastPathComponent().deletingLastPathComponent()
        let kept = try directory.file("home/Applications/Probe.app/Contents/Info.plist", contents: data)
            .deletingLastPathComponent().deletingLastPathComponent()

        #expect(!AppInspector.anotherCopyIsInstalled(of: trashed, among: [], knownCopies: { _ in [onTheImage] }))
        #expect(AppInspector.anotherCopyIsInstalled(of: trashed, among: [], knownCopies: { _ in [kept] }))
        withExtendedLifetime(disk) {}
    }

    /// The shapes a binary comes in: thin (the usual shape of an Intel-only app), and fat with 20-byte or 32-byte
    /// entries. A fat header that claims too many architectures to be real is read as nothing: a Java class file
    /// also starts with `cafebabe`, and its version sits where the count would be.
    @Test func readsMachOArchitectures() {
        let thinARM64: [UInt8] = [0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00, 0x00, 0x01]
        let fat64: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBF, 0x00, 0x00, 0x00, 0x01]
            + [0x01, 0x00, 0x00, 0x07] + [UInt8](repeating: 0, count: 28)
        let javaClass: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00, 0x00, 0x34] + [UInt8](repeating: 0, count: 64)

        #expect(MachOHeader.architectures(inHeader: Self.thinX86_64) == [.x86_64])
        #expect(MachOHeader.architectures(inHeader: thinARM64) == [.arm64])
        #expect(MachOHeader.architectures(inHeader: Self.universal) == [.arm64, .x86_64])
        #expect(MachOHeader.architectures(inHeader: fat64) == [.x86_64])
        #expect(MachOHeader.architectures(inHeader: javaClass).isEmpty)
        // Cut off after the count: an incomplete entry is not read.
        #expect(MachOHeader.architectures(inHeader: Array(Self.universal.prefix(10))).isEmpty)
        #expect(MachOHeader.architectures(inHeader: [0x00, 0x01]).isEmpty)
    }

    @Test func aQuerySpotlightCannotRunIsNoAnswer() {
        let answer: Set<String>? = AppInspector.identifiers(answering: "((")

        #expect(answer == nil)
    }

    @Test func anAnswerWithAResultWhoseIdentifierDidNotComeIsNoAnswer() {
        #expect(AppInspector.identifiers(given: ["org.example.one", nil, "org.example.two"]) == nil)
        #expect(AppInspector.identifiers(given: ["org.example.one", "org.example.two"]) == [
            "org.example.one", "org.example.two",
        ])
        #expect(AppInspector.identifiers(given: []) == [])
    }

    /// Spotlight names the apps whose identifier begins with any prefix asked, wherever they are: every Mac has the
    /// dictation input method in its input methods folder, outside the Applications folders, and TextEdit. The test
    /// waits for a Mac where macOS's own `mdfind` finds TextEdit, and holds Peel's answer to what `mdfind` names.
    @Test(.enabled("Spotlight indexes this Mac") {
        let query = "kMDItemCFBundleIdentifier == \"com.apple.TextEdit\""
        return (try? await Subprocess.run("/usr/bin/mdfind", [query], timeout: nil).get())?.text.isEmpty == false
    })
    func spotlightNamesTheAppsOfOneMaker() async throws {
        let prefixes = ["com.apple.inputmethod.", "com.apple.TextEdit"]
        let query = try #require(AppInspector.spotlightQuery(forIdentifiersBeginningWith: prefixes))
        let found = await AppInspector.askingSpotlight(within: nil) { AppInspector.identifiers(answering: query) }
        let named = try await Self.identifiersMdfindNames(answering: query)

        #expect(named.contains("com.apple.inputmethod.ironwood"))
        #expect(named.contains("com.apple.TextEdit"))
        let lowercased = prefixes.map { $0.lowercased() }
        #expect(named.allSatisfy { identifier in lowercased.contains { identifier.lowercased().hasPrefix($0) } })
        #expect(found == named)
    }

    @Test func spotlightIsAskedOnAThreadOfUserInitiatedQuality() async {
        let quality = await AppInspector.askingSpotlight(within: nil) { qos_class_self().rawValue }
        #expect(quality == QOS_CLASS_USER_INITIATED.rawValue)
    }

    private static func identifiersMdfindNames(answering query: String) async throws -> Set<String> {
        let attribute = "kMDItemCFBundleIdentifier"
        let answer = try await Subprocess.run("/usr/bin/mdfind", ["-attr", attribute, query], timeout: nil).get()
        return Set(answer.text.split(separator: "\n").compactMap { line in
            line.range(of: " \(attribute) = ").map { String(line[$0.upperBound...]) }
        }.filter { $0 != "(null)" })
    }

    /// A bundle writes its own identifier, and a maker's prefix taken from it goes into a Spotlight query. One that
    /// could change the query asks nothing.
    @Test func aPrefixThatCouldChangeTheQueryAsksNothing() async {
        for prefix in ["com.example\" || kMDItemFSName == \"*", "com.example *", "", "com.example.\\"] {
            #expect(await AppInspector.indexedIdentifiers(beginningWith: [prefix]) == [], "\(prefix)")
            #expect(await AppInspector.indexedIdentifiers(beginningWith: ["com.apple.", prefix]) == [], "\(prefix)")
        }
        #expect(await AppInspector.indexedIdentifiers(beginningWith: []) == [])
    }

    /// Reads `/usr/bin/true`, the real binary the `universal` fixture above is modeled on.
    @Test func readsARealBinaryTheSameWay() {
        #expect(MachOHeader.architectures(ofExecutableAt: URL(filePath: "/usr/bin/true"))?.contains(.arm64) == true)
    }

    @Test func inspectsBundleOnDisk() throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "com.example.fake", "CFBundleName": "Fake", "CFBundleShortVersionString": "1.2", "CFBundleExecutable": "Fake"],
                  at: "Fake.app/Contents/Info.plist", in: directory)
        try Data(Self.thinX86_64).write(to: directory.file("Fake.app/Contents/MacOS/Fake"))
        try plist(["CFBundleIdentifier": "com.example.fake.login"], at: "Fake.app/Contents/Library/LoginItems/Login.app/Contents/Info.plist", in: directory)
        try plist(["CFBundleIdentifier": "com.example.fake.menu"], at: "Fake.app/Contents/MacOS/Menu.app/Contents/Info.plist", in: directory)
        try directory.file("Fake.app/Contents/Library/LaunchServices/com.example.fake.privileged")
        try plist(["Label": "com.example.fake.daemon"], at: "Fake.app/Contents/Library/LaunchDaemons/daemon.plist", in: directory)

        let app = try #require(AppInspector.inspect(directory.url.appending(path: "Fake.app")))

        #expect(app.bundleIdentifier == "com.example.fake")
        #expect(app.bundleName == "Fake")
        #expect(app.version == "1.2")
        #expect(app.embeddedBundleIdentifiers == [
            "com.example.fake.daemon", "com.example.fake.login", "com.example.fake.menu", "com.example.fake.privileged",
        ])
        #expect(app.isIntelOnly)
        #expect(!app.isFromAppStore)
        #expect(!app.isSystemProtected)
    }

    @Test func aServiceAFrameworkCarriesIsTheAppsOnce() throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "org.example.carrier"], at: "Carrier.app/Contents/Info.plist", in: directory)
        let framework = directory.url.appending(path: "Carrier.app/Contents/Frameworks/Updater.framework")
        try plist(
            ["CFBundleIdentifier": "org.example.updater.Downloader"],
            at: "Carrier.app/Contents/Frameworks/Updater.framework/Versions/B/XPCServices/Downloader.xpc/Contents/Info.plist",
            in: directory
        )
        try FileManager.default.createSymbolicLink(at: framework.appending(path: "Versions/Current"), withDestinationURL: URL(filePath: "B"))
        try FileManager.default.createSymbolicLink(
            at: framework.appending(path: "XPCServices"), withDestinationURL: URL(filePath: "Versions/Current/XPCServices")
        )

        let app = try #require(AppInspector.inspect(directory.url.appending(path: "Carrier.app")))

        #expect(app.embeddedBundleIdentifiers == ["org.example.updater.Downloader"])
    }

    @Test func knowsAnAppThatCarriesASystemExtension() throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "org.example.guard"], at: "Guard.app/Contents/Info.plist", in: directory)
        try plist(
            ["CFBundleIdentifier": "org.example.guard.filter"],
            at: "Guard.app/Contents/Library/SystemExtensions/org.example.guard.filter.systemextension/Contents/Info.plist",
            in: directory
        )
        try plist(["CFBundleIdentifier": "org.example.plain"], at: "Plain.app/Contents/Info.plist", in: directory)

        #expect(try #require(AppInspector.inspect(directory.url.appending(path: "Guard.app"))).carriesSystemExtensions)
        #expect(try #require(AppInspector.inspect(directory.url.appending(path: "Plain.app"))).carriesSystemExtensions == false)
    }

    @Test(.permissionsHold) func anAppItCannotLookIntoMayCarryASystemExtension() throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "org.example.guard"], at: "Guard.app/Contents/Info.plist", in: directory)
        try plist(
            ["CFBundleIdentifier": "org.example.guard.filter"],
            at: "Guard.app/Contents/Library/SystemExtensions/org.example.guard.filter.systemextension/Contents/Info.plist",
            in: directory
        )
        try directory.setPermissions(0, of: "Guard.app/Contents/Library/SystemExtensions")
        defer { try? directory.setPermissions(0o755, of: "Guard.app/Contents/Library/SystemExtensions") }

        #expect(try #require(AppInspector.inspect(directory.url.appending(path: "Guard.app"))).carriesSystemExtensions)
    }

    /// Spotlight does not index the temporary folder, and answers there with the bundle's modification date for when
    /// it was last used.
    @Test func anAppSpotlightDoesNotIndexHasNoRecordOfBeingOpened() throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "org.example.unindexed"], at: "Unindexed.app/Contents/Info.plist", in: directory)
        let bundle = directory.url.appending(path: "Unindexed.app")
        let written = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes(
            [.modificationDate: written],
            ofItemAtPath: bundle.path(percentEncoded: false)
        )

        let app = try #require(AppInspector.inspect(bundle))

        #expect(app.lastUsedDate == nil)
        #expect(!app.isUseRecorded)
    }

    /// Reading a bundle costs its `Info.plist`, its signature, its Mach-O header, and a Spotlight lookup, and the
    /// list of apps is read again often. So a bundle is read again only when it has changed.
    @Test func readsABundleAgainOnlyWhenItChanged() async throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "com.example.fake", "CFBundleName": "Fake", "CFBundleShortVersionString": "1.0"],
                  at: "Applications/Fake.app/Contents/Info.plist", in: directory)
        let folder = directory.url.appending(path: "Applications", directoryHint: .isDirectory)

        let first = await AppCatalog.installedApps(in: [folder])
        #expect(first.map(\.version) == ["1.0"])

        // Rewritten with another version: the bundle's identity changes, so it is read again.
        try plist(["CFBundleIdentifier": "com.example.fake", "CFBundleName": "Fake", "CFBundleShortVersionString": "2.0"],
                  at: "Applications/Fake.app/Contents/Info.plist", in: directory)
        let second = await AppCatalog.installedApps(in: [folder])
        #expect(second.map(\.version) == ["2.0"], "a bundle that changed was answered from what was known about the old one")

        // Nothing changed: the same answer, and the bundle is not read again.
        let third = await AppCatalog.installedApps(in: [folder])
        #expect(third == second)
    }

    enum FolderOfApps: String, CaseIterable {
        case itself = "Real/Apps"
        case aLinkToIt = "Link to Apps"
        case belowALink = "Link to Real/Apps"
    }

    /// A file rewritten below `Contents`, as a job is here, moves none of the dates a reading compares, whether its app
    /// stays in place or goes away with its folder and comes back.
    @Test(.timeLimit(.minutes(20)), arguments: FolderOfApps.allCases, [false, true])
    func readsABundleAgainOnceSomethingDeepInsideItChanged(folder: FolderOfApps, whileAway: Bool) async throws {
        let directory = try TemporaryDirectory()
        for (app, identifier) in [("Suite/Tide", "org.example.tide"), ("Calm", "org.example.calm")] {
            let info = "Real/Apps/\(app).app/Contents/Info.plist"
            try plist(["CFBundleIdentifier": identifier], at: info, in: directory)
        }
        let agent = "Tide.app/Contents/Library/LaunchAgents/agent.plist"
        try plist(["Label": "org.example.job.0"], at: "Real/Apps/Suite/" + agent, in: directory)
        for (link, target) in [("Link to Apps", "Real/Apps"), ("Link to Real", "Real")] {
            let link = directory.url.appending(path: link).path(percentEncoded: false)
            try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: target)
        }
        let suite = directory.url.appending(path: "Real/Apps/Suite", directoryHint: .isDirectory)
        let away = directory.url.appending(path: "Suite", directoryHint: .isDirectory)
        let watched = directory.url.appending(path: folder.rawValue, directoryHint: .isDirectory)
        let changes = await AppCatalog.changes(in: [watched])
        func app(_ name: String) async throws -> InstalledApp {
            let apps = await AppCatalog.installedApps(in: [watched])
            return try #require(apps.first { $0.bundleIdentifier == "org.example." + name })
        }

        // Twice, since the watch can first tell of what was made just before it began.
        var calm: InstalledApp?
        for label in ["org.example.job.1", "org.example.job.2"] {
            let tide = try await app("tide")
            calm = try await app("calm")
            let rewritten = try PropertyListSerialization.data(fromPropertyList: ["Label": label], format: .xml, options: 0)
            if whileAway { try FileManager.default.moveItem(at: suite, to: away) }
            let job = try FileHandle(forWritingTo: (whileAway ? away : suite).appending(path: agent))
            try job.truncate(atOffset: 0)
            try job.write(contentsOf: rewritten)
            try job.close()
            if whileAway { try FileManager.default.moveItem(at: away, to: suite) }
            while AppCatalog.remembers(tide.url) { try await Task.sleep(for: .milliseconds(10)) }
        }

        #expect(AppCatalog.remembers(try #require(calm).url), "an app nothing changed in is read again")
        #expect(try await app("tide").embeddedBundleIdentifiers == ["org.example.job.2"])
        withExtendedLifetime(changes) {}
    }

    /// The system apps are read on their own, and reading them must not forget what the Applications folders hold.
    @Test func readingSomeFoldersForgetsOnlyWhatLeftThem() async throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "org.example.one", "CFBundleName": "One"], at: "One/One.app/Contents/Info.plist", in: directory)
        try plist(["CFBundleIdentifier": "org.example.two", "CFBundleName": "Two"], at: "Two/Two.app/Contents/Info.plist", in: directory)
        let (one, two) = (directory.url.appending(path: "One"), directory.url.appending(path: "Two"))

        _ = await AppCatalog.installedApps(in: [one])
        _ = await AppCatalog.installedApps(in: [two])
        #expect(AppCatalog.remembers(one.appending(path: "One.app")))

        try FileManager.default.moveItem(at: one.appending(path: "One.app"), to: directory.url.appending(path: "One.app"))
        _ = await AppCatalog.installedApps(in: [one])
        #expect(!AppCatalog.remembers(one.appending(path: "One.app")))
        #expect(AppCatalog.remembers(two.appending(path: "Two.app")))
    }

    @Test(.permissionsHold) func saysWhatItCouldNotReadAndNotWhatIsNotThere() async throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "org.example.one", "CFBundleName": "One"], at: "Open/One.app/Contents/Info.plist", in: directory)
        try plist(["CFBundleIdentifier": "org.example.sealed", "CFBundleName": "Sealed"], at: "Open/Sealed.app/Contents/Info.plist", in: directory)
        try plist(["CFBundleIdentifier": "org.example.two", "CFBundleName": "Two"], at: "Closed/Two.app/Contents/Info.plist", in: directory)
        try directory.setPermissions(0o000, of: "Closed")
        try directory.setPermissions(0o000, of: "Open/Sealed.app/Contents/Info.plist")
        defer {
            try? directory.setPermissions(0o755, of: "Closed")
            try? directory.setPermissions(0o644, of: "Open/Sealed.app/Contents/Info.plist")
        }

        let scan = await AppCatalog.scan(in: ["Open", "Closed", "Missing"].map { directory.url.appending(path: $0) })

        #expect(scan.apps.map(\.bundleIdentifier) == ["org.example.one"])
        #expect(scan.unreadable.map(\.lastPathComponent) == ["Closed", "Sealed.app"])
    }

    @Test func aListOfFoldersThatCannotBeReadIsSaidApart() async throws {
        let directory = try TemporaryDirectory()
        let list = try directory.file("app-folders.json", contents: Data("not a list".utf8))

        let scan = await AppCatalog.scan(choices: AppFolders(url: list))

        #expect(scan.listOfFoldersUnreadable && !scan.readEverything)
        #expect(scan.whyListOfFoldersUnreadable == .damaged)
        #expect(!scan.unreadable.contains(list))
    }

    /// Launch Services would answer Loud Name, and asking it registers the bundle.
    @Test func anAppMacOSDoesNotKnowIsNamedByItsFile() throws {
        let directory = try TemporaryDirectory()
        let info = ["CFBundleIdentifier": "org.example.quiet", "CFBundleName": "Quiet", "LSHasLocalizedDisplayName": "1"]
        try plist(info, at: "Quiet.app/Contents/Info.plist", in: directory)
        try directory.file(
            "Quiet.app/Contents/Resources/en.lproj/InfoPlist.strings",
            contents: Data(#""CFBundleDisplayName" = "Loud Name";"#.utf8)
        )

        let app = try #require(AppInspector.inspect(directory.url.appending(path: "Quiet.app", directoryHint: .isDirectory)))

        #expect(app.name == "Quiet")
    }

    @Test func anAppMacOSDoesNotKnowGetsItsIconFromItsOwnFiles() throws {
        let directory = try TemporaryDirectory()
        let icns = URL(filePath: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericApplicationIcon.icns")
        try plist(["CFBundleIdentifier": "org.example.drawn", "CFBundleIconFile": "Drawn"], at: "Drawn.app/Contents/Info.plist", in: directory)
        try directory.directory("Drawn.app/Contents/Resources")
        try FileManager.default.copyItem(at: icns, to: directory.url.appending(path: "Drawn.app/Contents/Resources/Drawn.icns"))
        try plist(["CFBundleIdentifier": "org.example.plain"], at: "Plain.app/Contents/Info.plist", in: directory)

        let drawnApp = directory.url.appending(path: "Drawn.app", directoryHint: .isDirectory)
        let drawn = AppInspector.icon(ofAppAt: drawnApp)
        let plain = AppInspector.icon(ofAppAt: directory.url.appending(path: "Plain.app", directoryHint: .isDirectory))

        // The icon read from the files apart, so a run that finds the icon empty says which step it was.
        #expect(AppInspector.ownIcon(ofAppAt: drawnApp)?.tiffRepresentation != nil, "the icon read from the app's files")
        #expect(try #require(drawn.tiffRepresentation) == (try #require(NSImage(contentsOf: icns)?.tiffRepresentation)))
        #expect(sizes(of: plain) == sizes(of: NSWorkspace.shared.icon(for: .applicationBundle)))
    }

    @Test func anAppMacOSKnowsGetsItsIconAsFinderDrawsIt() {
        let calculator = URL(filePath: "/System/Applications/Calculator.app", directoryHint: .isDirectory)
        let finder = NSWorkspace.shared.icon(forFile: calculator.path(percentEncoded: false))

        #expect(sizes(of: AppInspector.icon(ofAppAt: calculator)) == sizes(of: finder))
    }

    /// The sizes an icon holds, each with its kind. An icon macOS draws is known by these and not by its bytes:
    /// macOS draws a size when it is first asked for, so two icons that are the same can differ in bytes for a moment.
    private func sizes(of icon: NSImage) -> [String] {
        icon.representations.map { "\(type(of: $0)) \($0.pixelsWide) by \($0.pixelsHigh) for \($0.size.width)" }
    }

    @Test func anAppMacOSKnowsIsNamedAsFinderNamesIt() {
        let calculator = URL(filePath: "/System/Applications/Calculator.app", directoryHint: .isDirectory)
        let shown = FileManager.default.displayName(atPath: calculator.path(percentEncoded: false))
        // Finder shows the extension when Show all filename extensions is on, and an app's name never carries it.
        let finder = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown

        #expect(AppInspector.displayName(of: calculator) == finder)
    }

    @Test func knowsABrowserByTheWebAddressesItOpens() throws {
        let directory = try TemporaryDirectory()
        for (name, schemes) in [("Reef", ["HTTP", "https", "file"]), ("Player", ["player"]), ("Reader", ["https"])] {
            let info: [String: Any] = [
                "CFBundleIdentifier": "org.example.\(name)", "CFBundleURLTypes": [["CFBundleURLSchemes": schemes]],
            ]
            try directory.file(
                "\(name).app/Contents/Info.plist",
                contents: PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            )
            let app = try #require(AppInspector.inspect(directory.url.appending(path: "\(name).app")))
            #expect(app.opensWebPages == (name == "Reef"), "\(name)")
        }
    }

    /// A launchd plist too large to be a job is not read, and neither is a link to something that is not a file
    /// (reading `/dev/zero` never ends). A link to a real job is followed.
    @Test func readsThroughALinkedLaunchdJobAndRefusesWhatIsNoJob() throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "com.example.fake", "CFBundleName": "Fake"], at: "Fake.app/Contents/Info.plist", in: directory)
        try plist(["Label": "com.example.fake.agent"], at: "Fake.app/Contents/Library/LaunchAgents/agent.plist", in: directory)
        let elsewhere = try plist(["Label": "com.example.linked"], at: "elsewhere.plist", in: directory)
        let agents = "Fake.app/Contents/Library/LaunchAgents"
        for (name, target) in [("linked.plist", elsewhere), ("endless.plist", URL(filePath: "/dev/zero"))] {
            try FileManager.default.createSymbolicLink(at: directory.url.appending(path: "\(agents)/\(name)"), withDestinationURL: target)
        }
        let huge = ["Label": "com.example.huge", "Padding": String(repeating: "x", count: BoundedRead.maximumBytes)]
        try plist(huge, at: "\(agents)/huge.plist", in: directory)

        let app = try #require(AppInspector.inspect(directory.url.appending(path: "Fake.app")))

        #expect(app.embeddedBundleIdentifiers == ["com.example.fake.agent", "com.example.linked"])
    }

    /// A short version that is a number or an empty string must not hide the build number.
    @Test func fallsBackToTheBuildWhenTheShortVersionIsNotText() throws {
        let directory = try TemporaryDirectory()
        let info: [String: Any] = ["CFBundleIdentifier": "com.example.fake", "CFBundleShortVersionString": 2, "CFBundleVersion": "2041"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: directory.file("Number.app/Contents/Info.plist"))
        try plist(["CFBundleIdentifier": "com.example.fake", "CFBundleShortVersionString": "", "CFBundleVersion": "7"], at: "Empty.app/Contents/Info.plist", in: directory)

        #expect(AppInspector.inspect(directory.url.appending(path: "Number.app"))?.version == "2041")
        #expect(AppInspector.inspect(directory.url.appending(path: "Empty.app"))?.version == "7")
    }

    @Test func statesNoVersionWhenTheBundleGivesOnlyBlankSpace() throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "org.example.blank", "CFBundleShortVersionString": "", "CFBundleVersion": ""], at: "Blank.app/Contents/Info.plist", in: directory)
        try plist(["CFBundleIdentifier": "org.example.spaces", "CFBundleShortVersionString": " ", "CFBundleVersion": "12"], at: "Spaces.app/Contents/Info.plist", in: directory)

        #expect(try #require(AppInspector.inspect(directory.url.appending(path: "Blank.app"))).version == nil)
        #expect(try #require(AppInspector.inspect(directory.url.appending(path: "Blank.app"))).buildVersion == nil)
        #expect(try #require(AppInspector.inspect(directory.url.appending(path: "Spaces.app"))).version == "12")
    }

    @Test func readsAnAppWhoseInfoPlistNamesNoIdentifier() throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleName": "Plain Editor", "CFBundleVersion": "4.0"], at: "Plain Editor.app/Contents/Info.plist", in: directory)
        try plist(["CFBundleIdentifier": ""], at: "Empty.app/Contents/Info.plist", in: directory)
        try directory.directory("Folder.app/Contents")

        let app = try #require(AppInspector.inspect(directory.url.appending(path: "Plain Editor.app")))

        #expect(app.bundleIdentifier == nil)
        #expect(app.name == "Plain Editor")
        #expect(app.version == "4.0")
        #expect(app.reference == PathPattern.comparablePath(of: directory.url.appending(path: "Plain Editor.app")))
        #expect(AppInspector.inspect(directory.url.appending(path: "Empty.app"))?.bundleIdentifier == nil)
        #expect(AppInspector.inspect(directory.url.appending(path: "Folder.app")) == nil)
    }

    @Test func marksSystemAppsAsProtected() throws {
        let calculator = try #require(AppInspector.inspect(URL(filePath: "/System/Applications/Calculator.app")))
        #expect(calculator.bundleIdentifier == "com.apple.calculator")
        #expect(calculator.isSystemProtected)
        #expect(calculator.architectures.contains(.arm64))
        #expect(calculator.developer == "Apple", "Apple signs its own apps as Software Signing")
    }

    @Test func tellsMacOSsPrivacyFromThePermissionsWhenAnInfoPlistCantBeRead() {
        func why(_ error: Int32, _ access: AccessState) -> AppInspector.Unreadable {
            FullDiskAccess.$listing.withValue(FullDiskAccess.keeping([], closedWith: access)) {
                AppInspector.unreadableInfo(accessError: error)
            }
        }
        #expect(why(EPERM, .missing) == .infoKeptByPrivacy)
        #expect(why(EPERM, .granted) == .infoKeptEvenWithFullDiskAccess)
        #expect(why(EACCES, .missing) == .infoClosed)
    }

    @Test func believesNoSignatureThatNeverSawTheBundlesInfoPlist() throws {
        let directory = try TemporaryDirectory()
        try plist(["CFBundleIdentifier": "org.example.tide", "CFBundleExecutable": "Tide"], at: "Tide.app/Contents/Info.plist", in: directory)
        try directory.directory("Tide.app/Contents/MacOS")
        try FileManager.default.copyItem(at: URL(filePath: "/bin/cat"), to: directory.url.appending(path: "Tide.app/Contents/MacOS/Tide"))

        let tide = try #require(AppInspector.inspect(directory.url.appending(path: "Tide.app")))

        #expect(tide.developer == nil)
        #expect(tide.teamIdentifier == nil)
        #expect(CodeSignature.information(at: URL(filePath: "/bin/cat")) != nil)
    }

    /// A Developer ID leaf certificate names who it was issued to, and the team in parentheses after the name must
    /// be the team the signature carries. Apple signs an App Store app again with a leaf that names nobody, and a
    /// development certificate names a person, not whoever ships the app.
    @Test func namesTheMakerTheCertificateWasIssuedTo() {
        #expect(CodeSignature.developer(fromLeaf: "Developer ID Application: Microsoft Corporation (UBF8T346G9)", team: "UBF8T346G9") == "Microsoft Corporation")
        #expect(CodeSignature.developer(fromLeaf: "Developer ID Application: Acme (Europe) Ltd (ABCDE12345)", team: "ABCDE12345") == "Acme (Europe) Ltd")
        #expect(CodeSignature.developer(fromLeaf: "Developer ID Application: Microsoft Corporation (UBF8T346G9)", team: "ABCDE12345") == nil)
        #expect(CodeSignature.developer(fromLeaf: "Software Signing", team: nil) == "Apple")
        #expect(CodeSignature.developer(fromLeaf: "macOS Software Signing", team: nil) == "Apple")
        #expect(CodeSignature.developer(fromLeaf: "Apple Mac OS Application Signing", team: "59GAB85EFG") == nil)
        #expect(CodeSignature.developer(fromLeaf: "Apple Development: Someone (ZZZZZ99999)", team: "ZZZZZ99999") == nil)
    }

    /// Setapp's documentation: a bundle identifier "must use the -setapp suffix", and apps go to
    /// `/Applications/Setapp`, or `~/Applications/Setapp` for an account that is not an administrator's.
    @Test func knowsAnAppSetappInstalled() {
        func app(_ path: String, _ identifier: String) -> InstalledApp {
            InstalledApp(url: URL(filePath: path, directoryHint: .isDirectory), bundleIdentifier: identifier, name: "App")
        }
        #expect(app("/Applications/Sample.app", "org.example.Sample-setapp").isFromSetapp)
        #expect(app("/Applications/Sample.app", "org.example.Sample-Setapp").isFromSetapp)
        #expect(app("/Applications/Setapp/Sample.app", "org.example.Sample").isFromSetapp)
        #expect(app("/Users/me/Applications/Setapp/Sample.app", "org.example.Sample").isFromSetapp)
        #expect(!app("/Applications/Setapp.app", "com.setapp.DesktopClient").isFromSetapp, "Setapp itself is not an app from Setapp")
        #expect(!app("/Applications/Setapp Tools/Thing.app", "com.example.thing").isFromSetapp)
        #expect(!app("/Applications/Thing.app", "com.example.setappish").isFromSetapp)
    }

    /// Copies `original`, an app Apple signed, and writes `identifier` into the copy's `Info.plist` when one is
    /// given. That breaks the signature, but what it says, Apple's team included, can still be read as a string.
    private func copy(
        of original: String,
        claiming identifier: String?,
        in directory: borrowing TemporaryDirectory
    ) throws -> URL {
        let copy = directory.url.appending(path: UUID().uuidString + ".app", directoryHint: .isDirectory)
        try FileManager.default.copyItem(at: URL(filePath: original), to: copy)
        if let identifier {
            let info = copy.appending(path: "Contents/Info.plist")
            var contents = try #require(
                try PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil) as? [String: Any]
            )
            contents["CFBundleIdentifier"] = identifier
            try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0).write(to: info)
        }
        return copy
    }

    @Test func readsNothingFromASignatureThatDoesNotHold() throws {
        let directory = try TemporaryDirectory()
        let untouched = try copy(of: "/System/Applications/TextEdit.app", claiming: nil, in: directory)
        let forged = try copy(of: "/System/Applications/TextEdit.app", claiming: "com.apple.Music", in: directory)

        #expect(CodeSignature.information(at: untouched)?[kSecCodeInfoIdentifier as String] as? String == "com.apple.TextEdit")
        #expect(CodeSignature.information(at: forged) == nil)
        #expect(CodeSignature.information(at: directory.url) == nil)
    }

    @Test func knowsTheAppStoresLeafByTheMarkAppleGivesIt() throws {
        let data = try #require(Data(base64Encoded: Self.appStoreLeaf, options: .ignoreUnknownCharacters))
        let appStore = try #require(SecCertificateCreateWithData(nil, data as CFData))
        let calculator = URL(filePath: "/System/Applications/Calculator.app")
        let signature = try #require(CodeSignature.information(at: calculator))
        let calculatorsLeaf = try #require((signature[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first)

        #expect(CodeSignature.isTheAppStoresLeaf(appStore))
        #expect(!CodeSignature.isTheAppStoresLeaf(calculatorsLeaf))
        #expect(AppInspector.inspect(calculator)?.isSignedByTheAppStore == false)
    }

    /// The leaf the App Store signs its apps with, as Xcode from the App Store carries it.
    private static let appStoreLeaf = """
        MIIFnzCCBIegAwIBAgIQRoPnSDqZZsM9X4Kk7VQvCTANBgkqhkiG9w0BAQsFADB1MUQwQgYDVQQD
        DDtBcHBsZSBXb3JsZHdpZGUgRGV2ZWxvcGVyIFJlbGF0aW9ucyBDZXJ0aWZpY2F0aW9uIEF1dGhv
        cml0eTELMAkGA1UECwwCRzUxEzARBgNVBAoMCkFwcGxlIEluYy4xCzAJBgNVBAYTAlVTMB4XDTI2
        MDYyOTE0MTIyMVoXDTI4MDcyMDE5NTIxMlowTTEpMCcGA1UEAwwgQXBwbGUgTWFjIE9TIEFwcGxp
        Y2F0aW9uIFNpZ25pbmcxEzARBgNVBAoMCkFwcGxlIEluYy4xCzAJBgNVBAYTAlVTMIIBIjANBgkq
        hkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEArBU5N7m4tL1il7l9WQIGYbZR/D1cLnVkG4Ga7kLt0FTG
        qhZb8gIAXSe/OHx0VpBNaSfqGvdxQJGa2okkQJZXC8IKq1oFNuCWluMykoiWmq1Z6S9PdQQTBq58
        5xPY8cXaVBZ/4SvUMapDGGMs0i2zst+9C9w57YpowTa93GZqVZQYX/5TMajWzPGiyE5Ri1JQSsmE
        onHA9wr0TTqfETFHMnyvPgz4oHOBUMfiUY69V3ekatl1Wpxtocurc+htOS8oieExNJcXPqhIOYIj
        bYoU+w2Ac5UL80p0MUpy2uEDuRp5aj31g9PEdXJcMMcIsHR5pyUAcIKsbvXPzAguoIZHkQIDAQAB
        o4ICUTCCAk0wDAYDVR0TAQH/BAIwADAfBgNVHSMEGDAWgBQZi5eNSltheFf0pVw1Eoo5COOwdTBw
        BggrBgEFBQcBAQRkMGIwLQYIKwYBBQUHMAKGIWh0dHA6Ly9jZXJ0cy5hcHBsZS5jb20vd3dkcmc1
        LmRlcjAxBggrBgEFBQcwAYYlaHR0cDovL29jc3AuYXBwbGUuY29tL29jc3AwMy13d2RyZzUxMDCC
        AR0GA1UdIASCARQwggEQMIIBDAYJKoZIhvdjZAUBMIH+MIHDBggrBgEFBQcCAjCBtgyBs1JlbGlh
        bmNlIG9uIHRoaXMgY2VydGlmaWNhdGUgYnkgYW55IHBhcnR5IGFzc3VtZXMgYWNjZXB0YW5jZSBv
        ZiB0aGUgdGhlbiBhcHBsaWNhYmxlIHN0YW5kYXJkIHRlcm1zIGFuZCBjb25kaXRpb25zIG9mIHVz
        ZSwgY2VydGlmaWNhdGUgcG9saWN5IGFuZCBjZXJ0aWZpY2F0aW9uIHByYWN0aWNlIHN0YXRlbWVu
        dHMuMDYGCCsGAQUFBwIBFipodHRwczovL3d3dy5hcHBsZS5jb20vY2VydGlmaWNhdGVhdXRob3Jp
        dHkwFgYDVR0lAQH/BAwwCgYIKwYBBQUHAwMwMAYDVR0fBCkwJzAloCOgIYYfaHR0cDovL2NybC5h
        cHBsZS5jb20vd3dkcmc1LmNybDAdBgNVHQ4EFgQULy6zoNfRyW8iNMRrHNXme8TbxLowDgYDVR0P
        AQH/BAQDAgeAMBAGCiqGSIb3Y2QGAQkEAgUAMA0GCSqGSIb3DQEBCwUAA4IBAQCCe/efLPrf5rab
        KabwyodKXJGFW1seafp7VED24QTC0VQexy07vrXhQ+N+QxCIczu4d31wS5pw8CxDtDkNOgNPyL2O
        FABi/nlOtd2Z0+TeakSGOfptLEOL/mZ2zHfLSRntwszx7eEWgezSKYJ697jD0maT6Hw/BsGEOI/9
        AIVNSM5ktGHpKNBV4ZEYM5Dm7Am19hbewPWxKJlkuGY2sARWZjP7X8L4hSADI3xTcE2uDT05acQH
        Ls4NARrV03PNAhDV0Q46c3IyFy6BLC19kA09ez5oa9/Qnd6qyUDOZubx7rPByOSkwwkxuyxUJG3H
        IQ2fMtthGgmkNh8Vd6qC/SIi
        """

    private static let fileMerge = "/Applications/Xcode.app/Contents/Applications/FileMerge.app"

    /// A copy of FileMerge that calls itself `com.apple.Music` must not be read as Apple's team, or it could
    /// claim Apple's own files.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: fileMerge)))
    func believesNoTeamFromABundleWhoseSignatureIsBroken() throws {
        let directory = try TemporaryDirectory()
        let untouched = try #require(AppInspector.inspect(try copy(of: Self.fileMerge, claiming: nil, in: directory)))
        let forged = try #require(AppInspector.inspect(try copy(of: Self.fileMerge, claiming: "com.apple.Music", in: directory)))

        #expect(untouched.teamIdentifier == "59GAB85EFG")
        #expect(forged.bundleIdentifier == "com.apple.Music")
        #expect(forged.teamIdentifier == nil, "ATTACK SUCCEEDED: a broken signature is believed about its team")
        #expect(forged.applicationGroups.isEmpty)
    }

    @discardableResult
    private func plist(
        _ dictionary: [String: String],
        at path: String,
        in directory: borrowing TemporaryDirectory
    ) throws -> URL {
        let data = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
        let url = try directory.file(path)
        try data.write(to: url)
        return url
    }

    /// An iPhone or iPad app on a Mac keeps its own bundle, with no `Contents`, where `WrappedBundle` leads.
    @Test func readsAnIPhoneAppFromTheBundleItWraps() throws {
        let directory = try TemporaryDirectory()
        let inner = try directory.directory("Example.app/Wrapper/example.app")
        let info: [String: Any] = [
            "CFBundleIdentifier": "org.example.wrapped", "CFBundleName": "example", "CFBundleExecutable": "example",
            "CFBundleShortVersionString": "3.4", "CFBundleVersion": "189",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: inner.appending(path: "Info.plist"))
        try directory.file("Example.app/Wrapper/example.app/example")
        try directory.file("Example.app/Wrapper/iTunesMetadata.plist")
        let bundle = directory.url.appending(path: "Example.app")
        try FileManager.default.createSymbolicLink(
            atPath: bundle.appending(path: "WrappedBundle").path(percentEncoded: false),
            withDestinationPath: "Wrapper/example.app"
        )

        let share = try directory.directory("Example.app/Wrapper/example.app/PlugIns/Share.appex")
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "org.example.wrapped.share"], format: .xml, options: 0)
            .write(to: share.appending(path: "Info.plist"))

        let app = try #require(AppInspector.inspect(bundle))
        #expect(app.bundleIdentifier == "org.example.wrapped")
        #expect(app.embeddedBundleIdentifiers == ["org.example.wrapped.share"])
        #expect(app.name == "Example")
        #expect(app.version == "3.4")
        #expect(app.isFromAppStore)
        #expect(app.updateFeed == .appStore(.iPhoneAndiPad(item: nil, store: nil)))
    }

    @Test func readsTheListingNumberAndStoreTheAppStoreNotedBesideAnIPhoneApp() throws {
        let directory = try TemporaryDirectory()
        let inner = try directory.directory("Weather.app/Wrapper/weather.app")
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.weather", "CFBundleShortVersionString": "6.9.2"],
            format: .xml, options: 0
        ).write(to: inner.appending(path: "Info.plist"))
        let metadata: [String: Any] = ["itemId": 1234, "storefrontCountryCode": "de", "kind": "software"]
        try PropertyListSerialization.data(fromPropertyList: metadata, format: .binary, options: 0)
            .write(to: directory.url.appending(path: "Weather.app/Wrapper/iTunesMetadata.plist"))
        let bundle = directory.url.appending(path: "Weather.app")
        try FileManager.default.createSymbolicLink(
            atPath: bundle.appending(path: "WrappedBundle").path(percentEncoded: false),
            withDestinationPath: "Wrapper/weather.app"
        )

        let app = try #require(AppInspector.inspect(bundle))
        #expect(app.updateFeed == .appStore(.iPhoneAndiPad(item: 1234, store: "de")))

        let unreadable: [String: Any] = ["itemId": "1234", "storefrontCountryCode": "Deutschland"]
        try PropertyListSerialization.data(fromPropertyList: unreadable, format: .binary, options: 0)
            .write(to: directory.url.appending(path: "Weather.app/Wrapper/iTunesMetadata.plist"))
        let unnumbered = try #require(AppInspector.inspect(bundle))
        #expect(unnumbered.updateFeed == .appStore(.iPhoneAndiPad(item: nil, store: nil)))
    }

    /// Safari writes each web app as a template of its own `com.apple.Safari.WebApp`, named by the UUID it gives it.
    @Test func knowsASafariWebAppByTheTemplateSafariWrote() throws {
        let directory = try TemporaryDirectory()
        let uuid = "0E4F6A2C-1B3D-4E5F-8A9B-0C1D2E3F4A5B"
        func webApp(_ name: String, identifier: String, template: String = "com.apple.Safari.WebApp") throws -> URL {
            let info: [String: Any] = [
                "CFBundleIdentifier": identifier, "CFBundleName": name, "LSTemplateApplication": true,
                "LSTemplateApplicationParameters": [
                    "CFBundleIdentifier": template, "TemplateAppUUID": uuid, "teamIdentifier": "0000000000",
                ],
            ]
            let contents = try directory.directory("\(name).app/Contents")
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appending(path: "Info.plist"))
            return directory.url.appending(path: "\(name).app")
        }

        let wiki = try #require(AppInspector.inspect(try webApp("Wiki", identifier: "com.apple.Safari.WebApp.\(uuid)")))
        #expect(wiki.isASafariWebApp)
        let otherUUID = try #require(
            AppInspector.inspect(try webApp("Other", identifier: "com.apple.Safari.WebApp.1A2B3C4D-0000-4000-8000-000000000000"))
        )
        #expect(!otherUUID.isASafariWebApp)
        let otherTemplate = try #require(
            AppInspector.inspect(try webApp("Mail", identifier: "com.apple.mail.\(uuid)", template: "com.apple.mail"))
        )
        #expect(!otherTemplate.isASafariWebApp)
    }

    /// A Chromium browser writes each web app's shortcut with the browser's identifier and the app's own in its
    /// Info.plist, under an identifier of the browser's followed by `.app.`.
    @Test func knowsAWebAppOfAChromiumBrowserByTheShortcutItWrote() throws {
        let directory = try TemporaryDirectory()
        func shortcut(_ name: String, identifier: String, browser: String = "org.example.Browser") throws -> URL {
            let info: [String: Any] = [
                "CFBundleIdentifier": identifier, "CFBundleName": name, "CFBundleExecutable": "app_mode_loader",
                "CrAppModeShortcutID": "abcdefghijklmnopabcdefghijklmnop", "CrBundleIdentifier": browser,
            ]
            let contents = try directory.directory("\(name).app/Contents")
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appending(path: "Info.plist"))
            return directory.url.appending(path: "\(name).app")
        }

        let music = try #require(AppInspector.inspect(try shortcut(
            "Music Site", identifier: "org.example.Browser.app.abcdefghijklmnopabcdefghijklmnop"
        )))
        #expect(music.webApp == .browser(identifier: "org.example.Browser"))
        #expect(!music.isASafariWebApp)
        let other = try #require(AppInspector.inspect(try shortcut("Other", identifier: "org.example.other")))
        #expect(other.webApp == nil)
    }

    @Test func aWrappedBundleLinkThatLeadsOutOfTheWrapperIsNoApp() throws {
        let directory = try TemporaryDirectory()
        let elsewhere = try directory.directory("Elsewhere/example.app")
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "org.example.elsewhere"], format: .xml, options: 0)
            .write(to: elsewhere.appending(path: "Info.plist"))
        let bundle = try directory.directory("Example.app")
        try directory.directory("Example.app/Wrapper")
        try FileManager.default.createSymbolicLink(
            atPath: bundle.appending(path: "WrappedBundle").path(percentEncoded: false),
            withDestinationPath: "../Elsewhere/example.app"
        )

        #expect(AppInspector.inspect(bundle) == nil)
    }

    @Test func anAppBuiltForAnotherAppleDeviceIsSaidToBe() throws {
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.pocket"], format: .xml, options: 0
        )
        let directory = try TemporaryDirectory()
        try directory.file("Debug-iphonesimulator/Pocket.app/Info.plist", contents: info)
        try directory.directory("Mac/Empty.app/Contents")
        let pocket = directory.url.appending(path: "Debug-iphonesimulator/Pocket.app", directoryHint: .isDirectory)
        let empty = directory.url.appending(path: "Mac/Empty.app", directoryHint: .isDirectory)

        #expect(AppInspector.inspect(pocket) == nil)
        #expect(AppInspector.whyUnreadable(pocket) == .builtForAnotherPlatform)
        #expect(AppInspector.whyUnreadable(empty) == .noInfo)
    }

    @Test func anAppReadThroughALinkKeepsWhereTheLinkLed() throws {
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.tide"], format: .xml, options: 0
        )
        let directory = try TemporaryDirectory()
        try directory.file("Real/Tide.app/Contents/Info.plist", contents: info)
        let folder = PathPattern.canonical(directory.url)
        let real = folder.appending(path: "Real"), link = folder.appending(path: "Linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let own = try #require(AppInspector.inspect(real.appending(path: "Tide.app", directoryHint: .isDirectory)))
        let linked = try #require(AppInspector.inspect(link.appending(path: "Tide.app", directoryHint: .isDirectory)))
        try FileManager.default.removeItem(at: link)

        #expect(own.realURL == nil)
        #expect(linked.realURL.map(PathPattern.comparablePath) == PathPattern.comparablePath(of: own.url))
        let exclusions = Exclusions(paths: [real])
        #expect(exclusions.excludesByName(own) && exclusions.excludesByName(linked))
        #expect(!exclusions.excludes(linked), "the disk was asked, and the link is gone")
        #expect(!Exclusions(paths: [folder.appending(path: "Other")]).excludesByName(linked))
        #expect(Exclusions(bundleIdentifiers: ["org.example.tide"]).excludesByName(linked))
    }

    @Test func theReadingOfAnAppSaysWhetherMovingItNeedsAnAdministrator() throws {
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.tide"], format: .xml, options: 0
        )
        let directory = try TemporaryDirectory()
        try directory.file("Open/Tide.app/Contents/Info.plist", contents: info)
        try directory.file("Closed/Tide.app/Contents/Info.plist", contents: info)
        try directory.setPermissions(0o500, of: "Closed")
        defer { try? directory.setPermissions(0o700, of: "Closed") }
        let app = { (folder: String) in
            AppInspector.inspect(directory.url.appending(path: "\(folder)/Tide.app", directoryHint: .isDirectory))
        }

        #expect(app("Open")?.requiresPrivileges == false)
        #expect(app("Closed")?.requiresPrivileges == true)
    }

    @Test(arguments: [
        ("/x/Work/", UTType.folder), ("/x/Work", .data), ("/x/v2.1/", .folder), ("/x/Report.pdf", .pdf),
        ("/x/Tide.app/", .applicationBundle), ("/x/notes.zzqx", .data),
    ])
    func whatAPersonChoseIsKnownByItsNameUntilItsDiskAnswers(path: String, kind: UTType) {
        #expect(AppInspector.kind(named: URL(filePath: path, directoryHint: .inferFromPath)) == kind)
    }
}
