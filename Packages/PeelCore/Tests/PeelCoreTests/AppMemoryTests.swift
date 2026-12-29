import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct AppMemoryTests {
    private func app(_ name: String, _ bundleIdentifier: String, isSystemProtected: Bool = false) -> InstalledApp {
        InstalledApp(
            url: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory),
            bundleIdentifier: bundleIdentifier,
            name: name,
            teamIdentifier: "ABCDE12345",
            isSystemProtected: isSystemProtected
        )
    }

    @Test func anAppOnADiskNotConnectedStaysInstalledWhicheverReadingWroteLast() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))
        func copy(at path: String) -> InstalledApp {
            InstalledApp(
                url: URL(filePath: path, directoryHint: .isDirectory), bundleIdentifier: "org.example.foo", name: "Foo"
            )
        }
        let internalCopy = directory.url.appending(path: "Applications/Foo.app").path(percentEncoded: false)
        let onTheDisk = "/Volumes/org.example.Missing/Apps/Foo.app"

        for places in [[internalCopy, onTheDisk], [onTheDisk, internalCopy]] {
            try? FileManager.default.removeItem(at: directory.url.appending(path: "apps.json"))
            for place in places {
                _ = await memory.remember([copy(at: place)])
            }
            let remembered = await memory.load()
            #expect(remembered.first?.stillInstalled() != nil, "\(places)")
        }
    }

    @Test func keepsWhetherTheAppStoreSignedIt() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))
        let pages = InstalledApp(
            url: URL(filePath: "/Volumes/org.example.Missing/Pages.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.apple.iWork.Pages", name: "Pages", isSignedByTheAppStore: true
        )

        _ = await memory.remember([pages, app("Tide", "org.example.tide")])
        let remembered = await memory.load()
        let signed = remembered.first { $0.bundleIdentifier == "com.apple.iWork.Pages" }

        #expect(signed?.isSignedByTheAppStore == true)
        #expect(signed?.stillInstalled()?.isSignedByTheAppStore == true)
        #expect(remembered.first { $0.bundleIdentifier == "org.example.tide" }?.isSignedByTheAppStore == nil)
    }

    /// The name the startup disk has under `/Volumes`, a name any other disk could also be mounted under.
    static func startupDisksName() throws -> String {
        let names = try FileManager.default.contentsOfDirectory(atPath: "/Volumes")
        return try #require(names.first { URL(filePath: "/Volumes/\($0)").resolvingSymlinksInPath().path == "/" })
    }

    @Test func anAppOnADiskWhoseNameAnotherDiskTookStaysInstalled() throws {
        let place = "/Volumes/\(try Self.startupDisksName())/org.example.missing/On Disk.app"
        let app = RememberedApp(
            bundleIdentifier: "org.example.ondisk", name: "On Disk", teamIdentifier: nil, lastSeen: .now,
            lastPath: place, disks: [place: DiskPlace(volume: UUID().uuidString, path: "org.example.missing/On Disk.app")]
        )
        let unknown = RememberedApp(
            bundleIdentifier: "org.example.ondisk", name: "On Disk", teamIdentifier: nil, lastSeen: .now, lastPath: place
        )

        #expect(app.stillInstalled(on: .now())?.url == URL(filePath: place, directoryHint: .isDirectory))
        #expect(unknown.stillInstalled(on: .now()) == nil, "a place Peel knows no disk of goes by its name")
    }

    @Test func anAppOnADiskMountedElsewhereNowIsFoundThere() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "HFS+", mountedAt: directory.url.appending(path: "First"))
        let bundle = disk.url.appending(path: "Apps/On Disk.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: bundle.appending(path: "Contents"), withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": "org.example.ondisk", "CFBundleName": "On Disk", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: bundle.appending(path: "Contents/Info.plist"))
        let app = try #require(AppInspector.inspect(bundle))
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))
        let remembered = try #require(await memory.remember([app]).first)

        try await disk.remount(at: directory.url.appending(path: "Second"))
        let found = remembered.stillInstalled(on: .now())

        #expect(found?.bundleIdentifier == "org.example.ondisk")
        #expect(found?.url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "Second")
    }

    static func appsOnTwinDisks(
        in folder: URL, serial: UInt32
    ) async throws -> (disks: [ScratchVolume], apps: [RememberedApp]) {
        var disks: [ScratchVolume] = []
        for name in ["First", "Second"] {
            disks.append(try await ScratchVolume(fileSystem: "ExFAT", mountedAt: folder.appending(path: name), serial: serial))
        }
        let apps = try disks.enumerated().map { index, disk in
            let bundle = disk.url.appending(path: "Apps/Twin \(index).app", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: bundle.appending(path: "Contents"), withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": "org.example.twin\(index)", "CFBundlePackageType": "APPL"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: bundle.appending(path: "Contents/Info.plist"))
            return try #require(AppInspector.inspect(bundle))
        }
        let memory = AppMemory(url: folder.appending(path: "apps.json"))
        return (disks, await memory.remember(apps))
    }

    @Test func appsOnTwoDisksThatShareAVolumeAreNotTakenForGone() async throws {
        let directory = try TemporaryDirectory()
        let (disks, apps) = try await Self.appsOnTwinDisks(in: directory.url, serial: 0x5EED_0001)

        let found = apps.compactMap { $0.stillInstalled(on: .now())?.bundleIdentifier }

        #expect(found.sorted() == ["org.example.twin0", "org.example.twin1"])
        withExtendedLifetime(disks) {}
    }

    @Test func keepsWhatItHasSeen() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))

        let first = await memory.remember([app("Bear", "net.shinyfrog.bear"), app("Zed", "dev.zed.Zed")])
        #expect(Set(first.map(\.bundleIdentifier)) == ["net.shinyfrog.bear", "dev.zed.Zed"])
        #expect(first.first { $0.bundleIdentifier == "net.shinyfrog.bear" }?.lastPath == "/Applications/Bear.app")

        let second = await memory.remember([app("Bear", "net.shinyfrog.bear")])
        #expect(Set(second.map(\.bundleIdentifier)) == ["net.shinyfrog.bear", "dev.zed.Zed"], "an app it saw before was forgotten")
    }

    @Test func notesWhenItSawAnAppGoOnlyWhereTheAppIsNoLongerThere() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))
        try directory.file(
            "Apps/Tunewell.app/Contents/Info.plist",
            contents: PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": "org.example.tunewell", "CFBundleName": "Tunewell"],
                format: .xml, options: 0
            )
        )
        let still = InstalledApp(
            url: directory.url.appending(path: "Apps/Tunewell.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.tunewell", name: "Tunewell", teamIdentifier: nil
        )
        let seen = Date(timeIntervalSince1970: 1_800_000_000)
        await memory.remember([still, app("Gone", "org.example.gone")], now: seen)

        let left = seen.addingTimeInterval(3_600)
        let after = await memory.remember([], gone: ["org.example.tunewell", "org.example.gone"], now: left)
        #expect(after.first { $0.bundleIdentifier == "org.example.gone" }?.goneSince == left)
        #expect(after.first { $0.bundleIdentifier == "org.example.tunewell" }?.goneSince == nil, "an app still in place")

        let later = await memory.remember([], gone: ["org.example.gone"], now: left.addingTimeInterval(3_600))
        #expect(later.first { $0.bundleIdentifier == "org.example.gone" }?.goneSince == left, "the first time stays")
        let back = await memory.remember([app("Gone", "org.example.gone")], now: left.addingTimeInterval(7_200))
        #expect(back.first { $0.bundleIdentifier == "org.example.gone" }?.goneSince == nil, "installed again")
    }

    @Test func anAppItHadNotSeenIsRememberedAsItLeavesWithWhenItLeft() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))
        let left = Date(timeIntervalSince1970: 1_800_000_000)

        await memory.rememberLeaving(app("Gone", "org.example.gone"), now: left)

        let remembered = await memory.load().first
        #expect(remembered?.bundleIdentifier == "org.example.gone")
        #expect(remembered?.name == "Gone")
        #expect(remembered?.goneSince == left)
    }

    /// A memory that leads nowhere cannot be read, so it is left as it is rather than replaced by a new file.
    @Test func leavesAMemoryItCannotReachAsItIs() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "apps.json")
        let path = url.path(percentEncoded: false)
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: "/nowhere/apps.json")

        _ = await AppMemory(url: url).remember([app("Bear", "net.shinyfrog.bear")])

        let kind = try FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
        #expect(kind == .typeSymbolicLink, "the memory was written over")
    }

    /// macOS's own apps come and go with the system, so remembering them says nothing useful.
    @Test func leavesTheSystemsOwnAppsOut() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))

        let remembered = await memory.remember([
            app("Safari", "com.apple.Safari", isSystemProtected: true),
            app("Bear", "net.shinyfrog.bear"),
        ])
        #expect(remembered.map(\.bundleIdentifier) == ["net.shinyfrog.bear"])
    }

    @Test func namesLeftoverFilesAfterTheAppThatLeftThem() {
        let remembered = [
            RememberedApp(bundleIdentifier: "com.example.app", name: "Example", teamIdentifier: nil, lastSeen: .now, lastPath: "/Applications/Example.app"),
            RememberedApp(bundleIdentifier: "com.example.app.pro", name: "Example Pro", teamIdentifier: nil, lastSeen: .now, lastPath: "/Applications/Example Pro.app"),
        ]

        #expect(AppMemory.app(for: "com.example.app", in: remembered)?.name == "Example")
        #expect(AppMemory.app(for: "COM.EXAMPLE.APP", in: remembered)?.name == "Example")
        // The longest match wins, so a helper isn't credited to the shorter name.
        #expect(AppMemory.app(for: "com.example.app.pro.helper", in: remembered)?.name == "Example Pro")
        #expect(AppMemory.app(for: "com.example.app.helper", in: remembered)?.name == "Example")
        #expect(AppMemory.app(for: "com.other.thing", in: remembered) == nil)
        #expect(AppMemory.app(for: "com.example.apple", in: remembered) == nil, "a longer name was mistaken for a child")
    }

    /// Two components name a maker, not an app: everything that maker ever shipped starts with them.
    @Test func aMakersNameAloneIsNoAppsPrefix() {
        let remembered = [
            RememberedApp(bundleIdentifier: "md.obsidian", name: "Obsidian", teamIdentifier: nil, lastSeen: .now, lastPath: "/Applications/Obsidian.app"),
        ]

        #expect(AppMemory.app(for: "md.obsidian", in: remembered)?.name == "Obsidian")
        #expect(AppMemory.app(for: "md.obsidian.helper", in: remembered) == nil)
    }

    @Test func anAppOnADiskThatIsNotConnectedIsStillInstalled() {
        let place = "/Volumes/Peel Not Connected \(UUID().uuidString)/Applications/Example.app"
        let remembered = RememberedApp(
            bundleIdentifier: "org.example.app", name: "Example", teamIdentifier: nil, lastSeen: .now, lastPath: place
        )

        #expect(remembered.stillInstalled()?.bundleIdentifier == "org.example.app")
        let gone = RememberedApp(
            bundleIdentifier: "org.example.app", name: "Example", teamIdentifier: nil, lastSeen: .now,
            lastPath: "/Applications/Peel Gone \(UUID().uuidString).app"
        )
        #expect(gone.stillInstalled() == nil)
    }

    @Test func anAppWhoseUpdateChangedItsIdentifierHasNotLeft() async throws {
        let directory = try TemporaryDirectory()
        let place = try directory.file(
            "Applications/Tide.app/Contents/Info.plist",
            contents: PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": "org.tidehome.tide", "CFBundleName": "Tide"],
                format: .xml, options: 0
            )
        ).deletingLastPathComponent().deletingLastPathComponent()
        let remembered = { (name: String) in
            RememberedApp(
                bundleIdentifier: "com.former.tide", name: name, teamIdentifier: nil, lastSeen: .now,
                lastPath: PathPattern.comparablePath(of: place)
            )
        }
        let now = try #require(AppInspector.inspect(place))

        let split = await RememberedApp.split([remembered("Tide")], installedApps: [now])
        #expect(split.outOfSight.map(\.bundleIdentifier) == ["com.former.tide"] && split.gone.isEmpty)
        let another = await RememberedApp.split([remembered("Reef")], installedApps: [now])
        #expect(another.gone.map(\.name) == ["Reef"], "another app took its place")
    }

    @Test(arguments: [
        (nil, nil, true), ("ABCDE12345", nil, true), ("ABCDE12345", "ABCDE12345", true),
        ("ABCDE12345", "FGHIJ67890", false),
    ])
    func anAppOfAnotherMakerWithTheSameNameIsNotTheOneThatLeft(before: String?, now: String?, isTheSame: Bool) {
        let place = "/Applications/Tide.app"
        let remembered = RememberedApp(
            bundleIdentifier: "com.former.tide", name: "Tide", teamIdentifier: before, lastSeen: .now, lastPath: place
        )
        let app = InstalledApp(
            url: URL(filePath: place), bundleIdentifier: "org.tidehome.tide", name: "Tide", teamIdentifier: now
        )
        #expect(remembered.isNow(app) == isTheSame)
    }

    @Test func keepsTheFoldersAnAppsProductFileNames() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))
        let folders = ProductFolders.vsCodeFolders(in: ["dataFolderName": ".example-editor"])
        let editor = InstalledApp(
            url: URL(filePath: "/Applications/Example Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.editor", name: "Example Editor", productFolders: folders
        )

        _ = await memory.remember([editor, app("Bear", "net.shinyfrog.bear")])
        let read = await memory.load()

        #expect(read.first { $0.bundleIdentifier == "org.example.editor" }?.productFolders == folders)
        #expect(read.first { $0.bundleIdentifier == "net.shinyfrog.bear" }?.productFolders == nil)
    }

    @Test func survivesBeingWrittenAndReadBack() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "nested/apps.json"))

        _ = await memory.remember([app("Bear", "net.shinyfrog.bear")])
        let read = await memory.load()
        #expect(read.map(\.name) == ["Bear"])
        #expect(read.first?.teamIdentifier == "ABCDE12345")
    }

    /// This file is the only record of the names and places of apps that are gone. A row that cannot be read
    /// costs only that row, and the damaged file is kept under another name.
    @Test func keepsTheAppsItCanReadWhenOneRowMakesNoSense() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "apps.json")
        let memory = AppMemory(url: url)
        _ = await memory.remember([app("Bear", "net.shinyfrog.bear"), app("Zed", "dev.zed.Zed")])
        var rows = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        rows.append(["bundleIdentifier": 1])
        let damaged = try JSONSerialization.data(withJSONObject: rows)
        try damaged.write(to: url)

        let remembered = await memory.remember([app("Arc", "company.thebrowser.Browser")])

        #expect(Set(remembered.map(\.bundleIdentifier)) == ["net.shinyfrog.bear", "dev.zed.Zed", "company.thebrowser.Browser"])
        let kept = try FileManager.default.contentsOfDirectory(atPath: directory.url.path(percentEncoded: false)).filter
        { $0.contains("damaged") }
        #expect(kept.count == 1, "the file as it was is not kept: \(kept)")
    }

    /// A file that is there and cannot be read says nothing about what it holds, so it is never written over.
    @Test(.permissionsHold) func leavesAFileItCannotReadAlone() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "apps.json")
        let memory = AppMemory(url: url)
        _ = await memory.remember([app("Bear", "net.shinyfrog.bear")])
        let before = try Data(contentsOf: url)
        try directory.setPermissions(0o000, of: "apps.json")
        defer { try? directory.setPermissions(0o644, of: "apps.json") }

        let remembered = await memory.remember([app("Zed", "dev.zed.Zed")])

        #expect(remembered.map(\.bundleIdentifier) == ["dev.zed.Zed"], "what is installed now is still known for this run")
        try directory.setPermissions(0o644, of: "apps.json")
        #expect(try Data(contentsOf: url) == before, "a file that could not be read was written over")
    }

    /// Two refreshes can overlap, and each reads, merges, and writes: the later write must not lose the earlier.
    @Test func keepsEveryAppWhenTwoRefreshesOverlap() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))

        await withTaskGroup(of: Void.self) { group in
            for index in 0..<20 {
                group.addTask { _ = await memory.remember([app("App\(index)", "com.example.app\(index)")]) }
            }
        }

        #expect(await memory.load().count == 20)
    }

    @Test func dropsTheLeastRecentlySeenPastTheCap() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))
        let old = Date(timeIntervalSince1970: 1_000)
        _ = await memory.remember((0..<AppMemory.maximumApps).map { app("Old\($0)", "com.example.old\($0)") }, now: old)

        let remembered = await memory.remember([app("New", "com.example.new")])

        #expect(remembered.count == AppMemory.maximumApps)
        #expect(remembered.contains { $0.bundleIdentifier == "com.example.new" })
    }

    @Test func namesAnOrphanGroupAfterTheAppItRemembers() {
        let remembered = [
            RememberedApp(bundleIdentifier: "com.example.app", name: "Example", teamIdentifier: nil, lastSeen: .now, lastPath: "/Applications/Example.app"),
        ]
        let item = OrphanItem(
            url: URL(filePath: "/Users/x/Library/Caches/com.example.app"),
            kind: .caches,
            size: 10,
            modificationDate: nil,
            requiresPrivileges: false
        )

        let groups = OrphanScanner.group([(identifier: "com.example.app", item: item)], remembered: remembered)
        #expect(groups.first?.title == "Example")
        #expect(groups.first?.rememberedApp?.lastPath == "/Applications/Example.app")

        let unknown = OrphanScanner.group([(identifier: "com.example.app", item: item)])
        #expect(unknown.first?.title == "com.example.app")
        #expect(unknown.first?.rememberedApp == nil)
    }

    @Test func anAppLastSeenWhereAnInstallerOrATemporaryFolderPutItWasATemporaryCopy() {
        func seen(at path: String) -> RememberedApp {
            RememberedApp(
                bundleIdentifier: "org.example.app", name: "Example", teamIdentifier: nil, lastSeen: .now, lastPath: path
            )
        }
        let temporary = URL(filePath: "/var/folders/ab/cdef/T/", directoryHint: .isDirectory)

        #expect(seen(at: "/Users/me/Library/Caches/org.example.installer/MountPoints/1234/Example.app")
            .wasLastSeenInATemporaryCopy(temporaryFolder: temporary))
        #expect(seen(at: "/private/var/folders/ab/cdef/T/Installer/Example.app")
            .wasLastSeenInATemporaryCopy(temporaryFolder: temporary))
        #expect(seen(at: "/private/tmp/Example.app").wasLastSeenInATemporaryCopy(temporaryFolder: temporary))
        #expect(!seen(at: "/private/var/folders/ab/cdef/T/AppTranslocation/41B9A/d/Example.app")
            .wasLastSeenInATemporaryCopy(temporaryFolder: temporary))
        #expect(!seen(at: "/Applications/Example.app").wasLastSeenInATemporaryCopy(temporaryFolder: temporary))
        #expect(!seen(at: "/Volumes/Backup/Example.app").wasLastSeenInATemporaryCopy(temporaryFolder: temporary))
    }

    private func remembered(_ name: String, at folder: String) -> RememberedApp {
        RememberedApp(
            bundleIdentifier: "org.example.\(name.lowercased())", name: name, teamIdentifier: nil, lastSeen: .now,
            lastPath: "\(folder)/\(name).app"
        )
    }

    @Test func aFolderWhoseAppsDoNotAnswerCostsOneWaitAndTheyStayOutOfSight() async throws {
        let apps = (0..<40).map { remembered("App\($0)", at: "/nowhere/NAS/Apps") }
        let asked = Mutex(0)
        let disk = DispatchSemaphore(value: 0)
        defer { for _ in 0..<40 { disk.signal() } }

        let split = await RememberedApp.split(apps, installedApps: [], within: 0.2) { _, _ in
            asked.withLock { $0 += 1 }
            _ = disk.wait(timeout: .now() + 3_600)
            return nil
        }

        #expect(split.gone.isEmpty, "an app whose place did not answer was taken for gone")
        #expect(split.outOfSight.count == 40)
        #expect(asked.withLock { $0 } <= max(ProcessInfo.processInfo.activeProcessorCount, 2))
    }

    @Test func anAppInAnotherFolderIsJudgedWhileOneDoesNotAnswer() async throws {
        let silent = remembered("Tunewell", at: "/nowhere/NAS/Apps")
        let left = remembered("Gone", at: "/nowhere/Local")
        let disk = DispatchSemaphore(value: 0)
        defer { disk.signal() }
        let answered = Mutex(false)

        let split = await RememberedApp.split([silent, left], installedApps: [], within: 3) { app, _ in
            guard app == silent else { return nil }
            _ = disk.wait(timeout: .now() + 3_600)
            answered.withLock { $0 = true }
            return nil
        }

        #expect(split.gone == [left])
        #expect(split.outOfSight.map(\.bundleIdentifier) == ["org.example.tunewell"])
        #expect(!answered.withLock { $0 }, "the split waited for a disk that does not answer")
    }

    @Test func whetherAnAppLeftIsAskedOutsideTheLock() async throws {
        let directory = try TemporaryDirectory()
        let memory = AppMemory(url: directory.url.appending(path: "apps.json"))
        let seen = Date(timeIntervalSince1970: 1_800_000_000)
        await memory.remember([app("Tunewell", "org.example.tunewell")], now: seen)
        let disk = DispatchSemaphore(value: 0)
        defer { disk.signal() }
        let asked = Mutex(false)
        let answered = Mutex(false)

        let left = seen.addingTimeInterval(3_600)
        let remembering = Task {
            await memory.remember([], gone: ["org.example.tunewell"], now: left, within: 3_600) { _, _ in
                asked.withLock { $0 = true }
                _ = disk.wait(timeout: .now() + 3_600)
                answered.withLock { $0 = true }
                return nil
            }
        }
        try await until("the memory asks about the app", pause: .milliseconds(2)) { asked.withLock { $0 } }
        let loaded = await memory.load()

        #expect(!answered.withLock { $0 }, "reading the memory waited for an app being asked about")
        #expect(loaded.map(\.goneSince) == [nil])
        disk.signal()
        #expect(await remembering.value.map(\.goneSince) == [left])
    }
}
