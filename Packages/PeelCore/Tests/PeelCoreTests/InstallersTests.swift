import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct InstallersTests {
    @Test(.fillsAFolderPastALimit) func aFolderTooFullToReadIsNamedAndNotRead() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Downloads/Tool-1.dmg", bytes: 400_000)
        let downloads = directory.url.appending(path: "Downloads").path(percentEncoded: false)
        for number in 0...ScanReads.entryLimit {
            FileManager.default.createFile(atPath: "\(downloads)/note-\(number).txt", contents: nil)
        }
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil, attachedImages: [])
        )

        #expect(scan.items.isEmpty)
        #expect(scan.crowded.map(\.url.lastPathComponent) == ["Downloads"])
        #expect(scan.crowded.first?.entries == ScanReads.entryLimit + 2)
    }

    @Test(.fillsAFolderPastALimit)
    func aFolderTooFullWhereAppsKeepInstallersAndUpdatesIsNamedAndNotRead() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Application Support/Tidepool/Tidepool Setup.pkg", bytes: 400_000)
        for folder in ["Library/Application Support/Tidepool/cache", "Library/Caches"] {
            let path = try directory.directory(folder).path(percentEncoded: false)
            for number in 0...ScanReads.entryLimit {
                FileManager.default.createFile(atPath: "\(path)/\(number).bin", contents: nil)
            }
        }
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil, attachedImages: [])
        )

        #expect(scan.items.map(\.url.lastPathComponent) == ["Tidepool Setup.pkg"])
        #expect(scan.crowded.map(\.url.lastPathComponent) == ["cache", "Caches"])
        #expect(scan.crowded.allSatisfy { $0.entries == ScanReads.entryLimit + 1 })
    }

    @Test(.permissionsHold) func aFolderInsideAPlaceItCannotReadIsNamed() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Downloads/locked/setup.dmg", bytes: 200_000)
        try directory.setPermissions(0o000, of: "Downloads/locked")
        defer { try? directory.setPermissions(0o755, of: "Downloads/locked") }

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        #expect(scan.unreadableLocations.map(\.lastPathComponent).contains("locked"))
    }

    /// A disk mounted on a folder inside a place, as a virtual machine's shared folder on the Desktop, is no part of
    /// the place: listing a network one makes macOS ask about network volumes.
    @Test func aDiskMountedInsideAPlaceIsNotRead() async throws {
        let directory = try TemporaryDirectory()
        let mounted = directory.url.appending(path: "Downloads/Mounted", directoryHint: .isDirectory)
        let disk = try await ScratchVolume(fileSystem: "HFS+", mountedAt: mounted)
        try Data(count: 200_000).write(to: mounted.appending(path: "setup.dmg"))
        try directory.file("Downloads/Folder/other.dmg", bytes: 200_000)

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        #expect(scan.items.map(\.name).contains("other.dmg"))
        #expect(!scan.items.map(\.name).contains("setup.dmg"))
        withExtendedLifetime(disk) {}
    }

    @Test func whatIsOnADiskThatDoesNotAnswerIsNamedAndTheRestIsRead() async throws {
        let directory = try TemporaryDirectory()
        for place in ["Downloads", "Desktop", "Documents/nas", "Library/iTunes/iPhone Software Updates"] {
            try directory.file("\(place)/\(place.prefix(3)).ipsw", bytes: 200_000)
        }
        for backup in ["00008030-0001", "00008030-0002"] {
            try directory.file("Library/Application Support/MobileSync/Backup/\(backup)/Manifest.db", bytes: 64)
        }
        let mounted = [
            "Downloads", "Documents/nas", "Library/iTunes",
            "Library/Application Support/MobileSync/Backup/00008030-0002",
        ].map { directory.url.appending(path: $0) }

        let scan = await UnansweringDisk.mounted(at: mounted) {
            await Installers.scan(installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000)
        }

        #expect(scan.items.map(\.name).sorted() == ["00008030-0001", "Des.ipsw"])
        #expect(scan.unreadableLocations.map(\.lastPathComponent) == ["Downloads", "00008030-0002"])
        #expect(scan.keptElsewhere.map(\.url.lastPathComponent).contains("iPhone Software Updates"))
        #expect(scan.keptElsewhere.allSatisfy { $0.isOnASilentDisk && $0.link.lastPathComponent == "iTunes" })
    }

    @Test func aDiskImageIsNotSuggestedWhileTheAttachedImagesAreNotKnown() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Downloads/Tool-1.dmg", bytes: 400_000)
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil, attachedImages: nil)
        )

        #expect(scan.items.map(\.heldBack) == [.attachedImagesNotKnown])
    }

    @Test func countsAndSizesOnlyWhatCanMoveNow() {
        let image = InstallerItem(
            url: URL(filePath: "/Users/example/Downloads/Tool.dmg"), kind: .appInstaller, name: "Tool.dmg", size: 10,
            date: nil, installedApp: nil, isReadOnly: false, notes: []
        )
        let backup = InstallerItem(
            url: URL(filePath: "/Users/example/Library/Application Support/MobileSync/Backup/0001"),
            kind: .deviceBackup, name: "iPhone", size: 1_000, date: nil, installedApp: nil, isReadOnly: true, notes: []
        )
        var root = InstallerItem(
            url: URL(filePath: "/Applications/Install macOS Example.app"), kind: .macOSInstaller,
            name: "Install macOS Example", size: 100, date: nil, installedApp: nil, isReadOnly: false, notes: []
        )
        root.requiresPrivileges = true

        #expect([image, backup, root].movableItems(canUseHelper: false).map(\.name) == ["Tool.dmg"])
        #expect([image, backup, root].movableItems(canUseHelper: true).map(\.name) == ["Tool.dmg", "Install macOS Example"])
    }

    @Test func aSearchFindsAnItemByWhatItsRowShows() {
        func item(
            _ name: String, kind: InstallerItem.Kind, for app: String? = nil, notes: [InstallerItem.Note] = []
        ) -> InstallerItem {
            InstallerItem(
                url: URL(filePath: "/Users/x/Downloads/\(name)"), kind: kind, name: name, size: 1, date: nil,
                installedApp: app, isReadOnly: false, notes: notes
            )
        }
        var update = item("org.sparkle-project.Sparkle", kind: .updateDownload)
        update.update = InstallerItem.Update(app: "Firefox", version: "152.0.1")
        let installer = item("Setup.dmg", kind: .appInstaller, for: "Slack")
        let backup = item("00008030-001", kind: .deviceBackup, notes: [.name("Ana’s iPhone"), .encrypted])

        #expect(update.matches("firefox") && update.matches("152.0"))
        #expect(installer.matches("slack") && installer.matches("setup"))
        #expect(backup.matches("ana’s"))
        #expect(!update.matches("slack") && !installer.matches("firefox"))
    }

    /// The macOS installers and the firmware are scanned after the downloads, and those later steps must stop
    /// as well.
    @Test func aStoppedScanStops() async throws {
        let directory = try TemporaryDirectory()
        for index in 1...30 {
            try directory.file("Downloads/Installer \(index).dmg", bytes: 16)
        }
        for index in 1...3 {
            try directory.directory("Applications/Install macOS \(index).app/Contents")
            try directory.file("Library/iTunes/iPhone Software Updates/iPhone \(index).ipsw", bytes: 16)
            try directory.file("Library/Application Support/Tool \(index)/Update.pkg", bytes: 16)
        }
        let unanswered = Unanswered()

        let stop = try await unanswered.stop {
            _ = await Installers.scan(
                installedApps: [],
                home: directory.url,
                root: directory.url,
                exclusions: .none,
                minimumSize: 0,
                measure: unanswered.walk
            )
        }

        #expect(stop.took < Unanswered.returnsForTheCancel)
        #expect(stop.askedBefore < 30)
        #expect(stop.askedAfter == 0)
    }

    private func app(_ name: String, bundleIdentifier: String) -> InstalledApp {
        InstalledApp(url: URL(filePath: "/Applications/\(name).app"), bundleIdentifier: bundleIdentifier, name: name)
    }

    /// Random, so an archive of it is as big as it: zeros shrink to nothing and fall under the floor.
    private func randomData(count: Int) -> Data {
        var data = Data(count: count)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, count) }
        return data
    }

    private func run(_ tool: String, _ arguments: [String], in folder: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0, "\(tool) \(arguments) failed")
    }

    /// Apple ships Xcode as a `.xip`, which can leave gigabytes in Downloads. A `.zip` could hold anything, so it
    /// counts only when it holds one app and nothing else, the way a maker packs one. The app inside is matched to
    /// an installed app, whatever the browser called the file.
    @Test func findsAppsDownloadedAsXipOrZip() async throws {
        let directory = try TemporaryDirectory()
        let build = directory.url.appending(path: "Build", directoryHint: .isDirectory)
        try directory.file("Build/Rectangle.app/Contents/MacOS/Rectangle", contents: randomData(count: 400_000))
        try directory.file("Build/Notes/a.txt", contents: randomData(count: 400_000))
        try directory.file("Downloads/Xcode_26.1.xip", bytes: 400_000)
        try run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", "Rectangle.app", "../Downloads/download (3).zip"], in: build)
        try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", "Notes", "../Downloads/Notes.zip"], in: build)
        try run("/usr/bin/zip", ["-qr", "../Downloads/Both.zip", "Rectangle.app", "Notes"], in: build)
        try directory.file("Build/Magnet.app/Contents/MacOS/Magnet", contents: randomData(count: 400_000))
        try run("/usr/bin/zip", ["-qr", "../Downloads/Two apps.zip", "Rectangle.app", "Magnet.app"], in: build)
        for name in ["Xcode_26.1.xip", "download (3).zip"] {
            try quarantined(directory.url.appending(path: "Downloads/\(name)"))
        }
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [app("Xcode", bundleIdentifier: "com.apple.dt.Xcode"), app("Rectangle", bundleIdentifier: "com.knollsoft.Rectangle")],
            home: directory.url,
            root: directory.url,
            minimumSize: 100_000
        )

        let installers = scan.items(in: .appInstaller)
        #expect(Set(installers.map(\.name)) == ["Xcode_26.1.xip", "download (3).zip"])
        #expect(installers.first { $0.name.hasSuffix(".xip") }?.installedApp == "Xcode")
        #expect(installers.first { $0.name.hasSuffix(".zip") }?.installedApp == "Rectangle")
    }

    /// A maker also packs a disk image or a package into a zip. It counts only when it is the one thing inside.
    @Test func findsAnInstallerDownloadedInsideAZip() async throws {
        let directory = try TemporaryDirectory()
        let build = directory.url.appending(path: "Build", directoryHint: .isDirectory)
        try directory.file("Build/Rectangle-0.87.dmg", contents: randomData(count: 400_000))
        try directory.file("Build/Tool.mpkg/Contents/Packages/a.pkg", contents: randomData(count: 400_000))
        try directory.file("Build/README.txt", contents: randomData(count: 400_000))
        try directory.directory("Downloads")
        try run("/usr/bin/zip", ["-q", "../Downloads/download (4).zip", "Rectangle-0.87.dmg"], in: build)
        try run("/usr/bin/zip", ["-qr", "../Downloads/Tool.zip", "Tool.mpkg"], in: build)
        try run("/usr/bin/zip", ["-q", "../Downloads/With a note.zip", "Rectangle-0.87.dmg", "README.txt"], in: build)
        try quarantined(directory.url.appending(path: "Downloads/download (4).zip"))
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [app("Rectangle", bundleIdentifier: "com.knollsoft.Rectangle")],
            home: directory.url,
            root: directory.url,
            minimumSize: 100_000
        )

        let installers = scan.items(in: .appInstaller)
        #expect(Set(installers.map(\.name)) == ["download (4).zip", "Tool.zip"])
        #expect(installers.first { $0.name.hasPrefix("download") }?.installedApp == "Rectangle")
    }

    /// An archive past 4 GB or 65,535 entries keeps its directory in ZIP64 records, which `zip -fz` writes on any
    /// archive. Anything that is not a whole archive answers nothing, never a guess.
    @Test func readsTheAppInsideAnArchiveOfEitherKind() throws {
        let directory = try TemporaryDirectory()
        let build = directory.url.appending(path: "Build", directoryHint: .isDirectory)
        try directory.file("Build/Rectangle.app/Contents/MacOS/Rectangle", contents: randomData(count: 1_000))
        try run("/usr/bin/zip", ["-qr", "-fz", "../large.zip", "Rectangle.app"], in: build)
        let large = directory.url.appending(path: "large.zip")
        let whole = try Data(contentsOf: large)
        let cut = try directory.file("cut.zip", contents: whole.dropLast(10))
        let text = try directory.file("notes.zip", contents: Data("not an archive".utf8))

        #expect(ZipDirectory.names(at: large)?.contains("Rectangle.app/Contents/MacOS/Rectangle") == true)
        #expect(Installers.installerInside(zip: large) == "Rectangle")
        #expect(ZipDirectory.names(at: cut) == nil)
        #expect(ZipDirectory.names(at: text) == nil)
    }

    @Test func aCombiningMarkAfterASlashInAZipHidesNoFolder() throws {
        let directory = try TemporaryDirectory()
        let build = directory.url.appending(path: "Build", directoryHint: .isDirectory)
        try directory.file("Build/Example.app/\u{301}x", contents: randomData(count: 1_000))
        try run("/usr/bin/zip", ["-qr", "../example.zip", "Example.app"], in: build)
        let archive = directory.url.appending(path: "example.zip")

        #expect(ZipDirectory.names(at: archive)?.contains("Example.app/\u{301}x") == true)
        #expect(Installers.installerInside(zip: archive) == "Example")
    }

    @Test func findsBigInstallersAndSaysWhichAppIsAlreadyInstalled() async throws {
        let directory = try TemporaryDirectory()
        try quarantined(directory.file("Downloads/VisualStudioCode-1.99.0.dmg", bytes: 400_000))
        try directory.file("Downloads/SomethingNobodyHas-2.pkg", bytes: 400_000)
        try directory.file("Downloads/small.dmg", bytes: 16)
        try directory.file("Downloads/notes.txt", bytes: 400_000)
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [app("Visual Studio Code", bundleIdentifier: "com.microsoft.VSCode")],
            home: directory.url,
            root: directory.url,
            minimumSize: 100_000
        )

        let installers = scan.items(in: .appInstaller)
        #expect(Set(installers.map(\.name)) == ["VisualStudioCode-1.99.0.dmg", "SomethingNobodyHas-2.pkg"])
        #expect(installers.first { $0.name.hasPrefix("VisualStudioCode") }?.installedApp == "Visual Studio Code")
        #expect(installers.first { $0.name.hasPrefix("Something") }?.installedApp == nil)
        #expect(installers.allSatisfy { !$0.isReadOnly })
    }

    /// An installer can be downloaded again when it is an installed app's, or when it says where it was downloaded
    /// from, wherever it is kept. One that says nothing may be the only copy, in Downloads too.
    @Test func recommendsOnlyAnInstallerThatCanBeDownloadedAgain() async throws {
        let directory = try TemporaryDirectory()
        let unknown = try directory.file("Downloads/Unknown-1.dmg", bytes: 400_000)
        let fromTheWeb = try directory.file("Documents/FromTheWeb-2.dmg", bytes: 400_000)
        let copied = try directory.file("Downloads/Copied-3.pkg", bytes: 400_000)
        let known = try directory.file("Documents/VisualStudioCode-1.99.0.dmg", bytes: 400_000)
        let photos = try directory.file("Documents/Photos 2019.dmg", bytes: 400_000)
        let backup = try directory.file("Desktop/Backup.iso", bytes: 400_000)
        let secrets = try directory.directory("Downloads").appending(path: "Secrets.dmg")
        try await makeEncryptedImage(at: secrets)
        let letters = directory.url.appending(path: "Documents/Letters.iso")
        try FileManager.default.copyItem(at: secrets, to: letters)
        try directory.directory("Applications")
        for url in [unknown, fromTheWeb] { try downloaded(url) }
        try quarantined(known)
        let old = [copied, known, photos, backup, secrets, letters]
        for url in old { try age(url, changedHoursAgo: 2, addedHoursAgo: 2) }

        let scan = await Installers.scan(
            installedApps: [app("Visual Studio Code", bundleIdentifier: "com.microsoft.VSCode")],
            home: directory.url,
            root: directory.url,
            minimumSize: 100_000
        )

        let heldBack = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0.heldBack) })
        #expect(heldBack["Unknown-1.dmg"] == .some(nil))
        #expect(heldBack["FromTheWeb-2.dmg"] == .some(nil))
        #expect(heldBack["Copied-3.pkg"] == .mayBeTheOnlyCopy)
        #expect(heldBack["VisualStudioCode-1.99.0.dmg"] == .some(nil))
        #expect(heldBack["Photos 2019.dmg"] == .mayBeTheOnlyCopy)
        #expect(heldBack["Backup.iso"] == .mayBeTheOnlyCopy)
        #expect(heldBack["Secrets.dmg"] == .encryptedImage)
        #expect(heldBack["Letters.iso"] == .encryptedImage)
        let rows = scan.items.selectableRows(canUseHelper: false)
        #expect(Set(rows.recommended.map { PathPattern.comparablePath(of: $0) })
            == Set([unknown, fromTheWeb, known].map { PathPattern.comparablePath(of: $0) }))
        #expect(Set(rows.notRecommendedAdded(by: []).map { PathPattern.comparablePath(of: $0) })
            == Set([copied, photos, backup, secrets, letters].map { PathPattern.comparablePath(of: $0) }))
    }

    @Test func aFileNothingShowsWasDownloadedIsNoInstalledAppsInstaller() async throws {
        let directory = try TemporaryDirectory()
        let archive = try directory.file("Documents/Keynote 2019.dmg", bytes: 400_000)
        let final = try directory.file("Documents/Keynote final.dmg", bytes: 400_000)
        let downloaded = try directory.file("Downloads/Keynote-14.2.dmg", bytes: 400_000)
        let quarantined = try directory.file("Downloads/Keynote 14.3.dmg", bytes: 400_000)
        try directory.directory("Applications")
        try self.downloaded(downloaded)
        try self.quarantined(quarantined)
        for url in [archive, final, quarantined] { try age(url, changedHoursAgo: 2, addedHoursAgo: 2) }

        let scan = await Installers.scan(
            installedApps: [app("Keynote", bundleIdentifier: "com.apple.iWork.Keynote")],
            home: directory.url, root: directory.url, minimumSize: 100_000
        )

        let items = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0) })
        #expect(items["Keynote 2019.dmg"]?.installedApp == nil)
        #expect(items["Keynote 2019.dmg"]?.heldBack == .mayBeTheOnlyCopy)
        #expect(items["Keynote final.dmg"]?.heldBack == .mayBeTheOnlyCopy)
        #expect(items["Keynote-14.2.dmg"]?.heldBack == .some(nil))
        #expect(items["Keynote 14.3.dmg"]?.installedApp == "Keynote")
        #expect(items["Keynote 14.3.dmg"]?.heldBack == .some(nil))
    }

    @Test func aFileSomeoneSentOrAnAppWroteIsNoInstalledAppsInstaller() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Applications")
        let events = try directory.directory("Library/Preferences")
            .appending(path: "com.apple.LaunchServices.QuarantineEventsV2")
        // The number `LSQuarantineTypeNumber` holds for each constant of LSQuarantine.h, and 6 for AirDrop.
        let recorded = [
            ("Keynote 2018.dmg", "sharingd", 6), ("Keynote 2019.dmg", "Mail", 2), ("Keynote 2020.dmg", "Messages", 3),
            ("Keynote 14.1.dmg", "Safari", 0), ("Keynote 14.2.dmg", "Curlew", 1),
        ].map { (name: $0, agent: $1, kind: $2, identifier: UUID().uuidString) }
        try quarantineEvents(at: events, recorded.map {
            "INSERT INTO LSQuarantineEvent (LSQuarantineEventIdentifier, LSQuarantineTypeNumber) VALUES ('\($0.identifier)', \($0.kind))"
        })
        let marks = Dictionary(uniqueKeysWithValues: recorded.map { ($0.name, "0081;66f0f0f0;\($0.agent);\($0.identifier)") })
            .merging([
                "Keynote 2021.dmg": "0081;66f0f0f0;sharingd;", "Keynote 2022.dmg": "0081;66f0f0f0;Mail;",
                "Keynote 2023.dmg": "0086;66f0f0f0;Archiver;", "Keynote 14.3.dmg": "0083;66f0f0f0;Safari;",
            ], uniquingKeysWith: { first, _ in first })
        for (name, mark) in marks {
            let file = try directory.file("Downloads/\(name)", bytes: 400_000)
            try setAttribute("com.apple.quarantine", Data(mark.utf8), on: file)
            if mark.contains("Mail") { try whereFrom(file, "Ana <ana@example.org>") }
            try age(file, changedHoursAgo: 2, addedHoursAgo: 2)
        }

        let items = await Installers.scan(
            installedApps: [app("Keynote", bundleIdentifier: "com.apple.iWork.Keynote")],
            home: directory.url, root: directory.url, minimumSize: 100_000
        ).items

        let recommended = items.filter { $0.installedApp == "Keynote" && $0.heldBack == nil }.map(\.name)
        #expect(Set(recommended) == ["Keynote 14.1.dmg", "Keynote 14.2.dmg", "Keynote 14.3.dmg"])
        #expect(items.filter { $0.installedApp == nil && $0.heldBack == .mayBeTheOnlyCopy }.count == 6)
    }

    @Test func holdsBackAnInstallerThatJustArrived() async throws {
        let directory = try TemporaryDirectory()
        let fresh = try directory.file("Downloads/Fresh-1.dmg", bytes: 400_000)
        let moved = try directory.file("Documents/Moved-2.dmg", bytes: 400_000)
        let old = try directory.file("Downloads/Old-3.dmg", bytes: 400_000)
        try directory.directory("Applications")
        for url in [fresh, moved, old] {
            try whereFrom(url, "https://example.com/\(url.lastPathComponent)")
        }
        try age(moved, changedHoursAgo: 2, addedHoursAgo: 0)
        try age(old, changedHoursAgo: 2, addedHoursAgo: 2)

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        let heldBack = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0.heldBack) })
        #expect(heldBack["Fresh-1.dmg"] == .arrivedRecently)
        #expect(heldBack["Moved-2.dmg"] == .arrivedRecently)
        #expect(heldBack["Old-3.dmg"] == .some(nil))
    }

    @Test func listsAnInstallerCopiedOnTheSameDisk() async throws {
        let directory = try TemporaryDirectory()
        let original = try directory.file("Downloads/Tool-1.xip", bytes: 400_000)
        try downloaded(original)
        let copy = try directory.directory("Documents").appending(path: "Tool-1 copy.xip")
        try #require(clonefile(original.path(percentEncoded: false), copy.path(percentEncoded: false), 0) == 0)
        try age(copy, changedHoursAgo: 2, addedHoursAgo: 2)

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        let items = scan.items(in: .appInstaller)
        #expect(Set(items.map(\.name)) == ["Tool-1.xip", "Tool-1 copy.xip"])
        #expect(items.allSatisfy { ($0.takesOnDisk ?? 0) >= 400_000 && ($0.size ?? .max) < 400_000 })
    }

    @Test func twoCopiesOfAnInstallerCountOnceAndComeBeforeASmallerOne() async throws {
        let directory = try TemporaryDirectory()
        let original = try directory.savedFile("Downloads/Tool-1.xip", bytes: 1_048_576)
        let copy = try directory.directory("Documents").appending(path: "Tool-1 copy.xip")
        try directory.clone(original, to: copy)
        let smaller = try directory.savedFile("Downloads/Other-2.dmg", bytes: 262_144)
        for url in [original, copy, smaller] { try age(url, changedHoursAgo: 2, addedHoursAgo: 2) }

        let items = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        ).items(in: .appInstaller)

        let (big, small) = (ReclaimableSpace.allocated(original), ReclaimableSpace.allocated(smaller))
        #expect(items.last?.name == "Other-2.dmg")
        #expect(items.map(\.size) == [0, 0, small], "each alone")
        #expect(items.total == SizeTotal([big, small]))
        #expect(items.figure(of: .appInstaller, canUseHelper: false) == SizeTotal([big, small]))
        #expect(items.filter { $0.url != copy }.total == SizeTotal([small]), "the copy that stays holds them")
    }

    @Test func listsTheBackupsKeptOnAnotherDiskThroughALink() async throws {
        let directory = try TemporaryDirectory()
        let elsewhere = try directory.directory("Disk/Backup/00008030-00AB")
        try directory.file("Disk/Backup/00008030-00AB/Manifest.db", bytes: 400_000)
        try directory.directory("Home/Library/Application Support/MobileSync")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "Home/Library/Application Support/MobileSync/Backup"),
            withDestinationURL: elsewhere.deletingLastPathComponent()
        )
        let home = directory.url.appending(path: "Home", directoryHint: .isDirectory)

        let scan = await Installers.scan(installedApps: [], home: home, root: home, minimumSize: 100_000)

        #expect(scan.items(in: .deviceBackup).count == 1)
        #expect(scan.unreadableLocations.isEmpty)
    }

    @Test func listsABackupKeptOnAnotherDiskThroughALinkBesideTheOthers() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Home/Library/Application Support/MobileSync/Backup/00008030-0001/Manifest.db", bytes: 64)
        let elsewhere = try directory.directory("Disk/00008030-0002")
        try directory.file("Disk/00008030-0002/Manifest.db", bytes: 64)
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "Home/Library/Application Support/MobileSync/Backup/00008030-0002"),
            withDestinationURL: elsewhere
        )
        let home = directory.url.appending(path: "Home", directoryHint: .isDirectory)

        let scan = await Installers.scan(installedApps: [], home: home, root: home, minimumSize: 100_000)

        #expect(scan.items(in: .deviceBackup).count == 2)
    }

    @Test func namesABackupFolderOnADiskThatIsNotConnected() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Home/Library/Application Support/MobileSync")
        let backups = directory.url.appending(path: "Home/Library/Application Support/MobileSync/Backup")
        try FileManager.default.createSymbolicLink(
            at: backups, withDestinationURL: URL(filePath: "/Volumes/PeelTests-\(UUID().uuidString)/Backup")
        )
        let home = directory.url.appending(path: "Home", directoryHint: .isDirectory)

        let scan = await Installers.scan(installedApps: [], home: home, root: home, minimumSize: 100_000)

        #expect(scan.unreadableLocations.map(\.lastPathComponent) == ["Backup"])
        #expect(!scan.needsFullDiskAccess)
    }

    @Test(.permissionsHold) func namesAFolderItsOwnPermissionsCloseWithoutAskingForFullDiskAccess() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Downloads/Tool-1.dmg", bytes: 400_000)
        try directory.setPermissions(0, of: "Downloads")
        defer { try? directory.setPermissions(0o755, of: "Downloads") }

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        #expect(scan.unreadableLocations.map(\.lastPathComponent) == ["Downloads"])
        #expect(!scan.needsFullDiskAccess)
    }

    @Test func saysWhichFoldersItMovesFromAreKeptElsewhere() async throws {
        let directory = try TemporaryDirectory()
        let caches = try directory.directory("Disk/Caches")
        try directory.file("Disk/Caches/org.example.tide/org.sparkle-project.Sparkle/a1/Tide.zip", bytes: 400_000)
        try directory.directory("Home/Library")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "Home/Library/Caches"), withDestinationURL: caches
        )
        let home = directory.url.appending(path: "Home", directoryHint: .isDirectory)

        let scan = await Installers.scan(installedApps: [], home: home, root: home, minimumSize: 100_000)

        #expect(scan.keptElsewhere.map(\.url.lastPathComponent) == ["Caches"])
        #expect(scan.items(in: .updateDownload).isEmpty)
    }

    @Test func saysAFolderItReachesThroughALinkIsKeptElsewhere() async throws {
        let directory = try TemporaryDirectory()
        let library = try directory.directory("Disk/Library")
        try directory.file(
            "Disk/Library/Caches/org.example.tide/org.sparkle-project.Sparkle/a1/Tide.zip", bytes: 400_000
        )
        try directory.directory("Home")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "Home/Library"), withDestinationURL: library
        )
        let home = directory.url.appending(path: "Home", directoryHint: .isDirectory)

        let scan = await Installers.scan(installedApps: [], home: home, root: home, minimumSize: 100_000)

        #expect(scan.keptElsewhere.map(\.url.lastPathComponent) == ["Caches"])
        #expect(scan.keptElsewhere.first?.link.lastPathComponent == "Library")
        #expect(
            scan.keptElsewhere.first?.target.map(PathPattern.comparablePath) == PathPattern.comparablePath(of: library)
        )
        #expect(scan.items(in: .updateDownload).isEmpty)
    }

    @Test func refusesToMoveARowThatALinkNowLeadsAway() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Downloads/Tool-1.dmg", bytes: 400_000)
        try directory.file("Elsewhere/Tool-1.dmg", bytes: 400_000)
        try directory.directory("Applications")
        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil, attachedImages: [])
        )
        let row = try #require(scan.items.first { $0.name == "Tool-1.dmg" })

        let downloads = directory.url.appending(path: "Downloads")
        try FileManager.default.moveItem(at: downloads, to: directory.url.appending(path: "Old"))
        try FileManager.default.createSymbolicLink(
            at: downloads, withDestinationURL: directory.url.appending(path: "Elsewhere")
        )

        #expect(TrashService.refusingWhatChangedSinceTheScan([row])(row.url) == .linkOnTheWay)
    }

    /// Marks `url` as downloaded from the web, as a browser does, two hours ago.
    private func downloaded(_ url: URL) throws {
        try whereFrom(url, "https://example.com/\(url.lastPathComponent)")
        try age(url, changedHoursAgo: 2, addedHoursAgo: 2)
    }

    /// Marks `url` as a download whose address nothing kept, as a private window or a download tool leaves one.
    private func quarantined(_ url: URL) throws {
        try setAttribute("com.apple.quarantine", Data("0083;6553a0c0;Safari;".utf8), on: url)
    }

    /// Writes the address a browser writes on a download, as a binary property list of addresses.
    private func whereFrom(_ url: URL, _ address: String) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: [address], format: .binary, options: 0)
        try setAttribute("com.apple.metadata:kMDItemWhereFroms", data, on: url)
    }

    private func ageWhole(_ top: URL) throws {
        let inside = FileManager.default.enumerator(at: top, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL } ?? []
        for url in inside + [top] {
            try age(url, changedHoursAgo: 2, addedHoursAgo: 2)
        }
    }

    /// Dates `url` as changed and as added to its folder so many hours ago (`setattrlist(2)` sets the second).
    private func age(_ url: URL, changedHoursAgo changed: Double, addedHoursAgo added: Double) throws {
        let path = url.path(percentEncoded: false)
        try FileManager.default.setAttributes(
            [.modificationDate: Date.now.addingTimeInterval(-changed * 3_600)], ofItemAtPath: path
        )
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_ADDEDTIME)
        var time = timespec(tv_sec: Int(Date.now.addingTimeInterval(-added * 3_600).timeIntervalSince1970), tv_nsec: 0)
        try #require(setattrlist(path, &list, &time, MemoryLayout<timespec>.size, 0) == 0)
    }

    private func makeEncryptedImage(at url: URL) async throws {
        try await DiskImageTool.hdiutil(
            "create", "-encryption", "AES-128", "-stdinpass", "-size", "1m", "-fs", "APFS", "-volname", "Probe",
            url.path(percentEncoded: false), input: Data("probe".utf8)
        )
    }

    @Test func findsADiskImageInTheISOFormat() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Downloads/ubuntu-24.04-desktop-arm64.iso", bytes: 400_000)
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        #expect(scan.items(in: .appInstaller).map(\.name) == ["ubuntu-24.04-desktop-arm64.iso"])
    }

    /// Installers are also left in Public and Shared, and in a folder a browser or a chat app makes in Downloads.
    /// A repository, a project, a package, and a link are never looked into: what is in them is work or is theirs.
    @Test func looksOneFolderDownInEveryPlaceInstallersAreLeft() async throws {
        let directory = try TemporaryDirectory()
        try downloaded(try directory.file("Downloads/Chat Desktop/Tool-1.dmg", bytes: 400_000))
        try directory.file("Public/Drop Box/Other-2.pkg", bytes: 400_000)
        try directory.file("Users/Shared/Old-3.dmg", bytes: 400_000)
        try directory.file("Downloads/a/b/Deep-4.dmg", bytes: 400_000)
        try directory.file("Documents/MyApp/.git/HEAD", bytes: 16)
        try directory.file("Documents/MyApp/MyApp-5.dmg", bytes: 400_000)
        try directory.file("Documents/Site/package.json", bytes: 16)
        try directory.file("Documents/Site/Site-6.dmg", bytes: 400_000)
        try directory.file("Downloads/Viewer.app/Contents/Setup-7.dmg", bytes: 400_000)
        try directory.file("Elsewhere/Linked-8.dmg", bytes: 400_000)
        try directory.directory("Desktop")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "Desktop/Linked"),
            withDestinationURL: directory.url.appending(path: "Elsewhere")
        )
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        let heldBack = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0.heldBack) })
        #expect(Set(heldBack.keys) == ["Tool-1.dmg", "Other-2.pkg", "Old-3.dmg"])
        #expect(heldBack["Tool-1.dmg"] == .some(nil))
        #expect(heldBack["Old-3.dmg"] == .sharedWithEveryone)
    }

    /// macOS asks before an app reads Downloads, Desktop, or Documents. A folder it refused is named, never read as
    /// holding no installers.
    @Test func namesTheFoldersMacOSWouldNotLetItRead() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Downloads")
        try directory.file("Desktop/Tool-2.dmg", bytes: 400_000)
        let home = directory.url
        let downloads = home.appending(path: "Downloads", directoryHint: .isDirectory)
        let refusal = FullDiskAccess.keeping([downloads], closedWith: .missing)

        let scan = await FullDiskAccess.$listing.withValue(refusal) {
            await Installers.scan(installedApps: [], home: home, root: home, minimumSize: 100_000)
        }

        #expect(scan.unreadableLocations.map(\.lastPathComponent) == ["Downloads"])
        #expect(scan.needsFullDiskAccess)
        #expect(scan.items.map(\.name) == ["Tool-2.dmg"])
    }

    /// An installer that is a folder, with something the person excluded inside, is left out like any excluded
    /// item: the guard would refuse to move it anyway.
    @Test func leavesOutAnInstallerHoldingSomethingExcluded() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Applications/Install macOS Tahoe.app/Contents/MacOS/app", bytes: 400_000)
        let kept = try directory.file("Applications/Install macOS Tahoe.app/Contents/Resources/notes.txt", bytes: 16)
        try directory.file("Downloads/Tool.pkg/Contents/Archive.pax.gz", bytes: 400_000)
        let alsoKept = try directory.file("Downloads/Tool.pkg/Contents/Resources/license.txt", bytes: 16)
        try directory.file("Downloads/Other-2.dmg", bytes: 400_000)

        let exclusions = Exclusions(paths: [kept, alsoKept])
        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: exclusions, minimumSize: 100_000,
            measure: LeftoverScanner.walk
        )

        #expect(scan.items.map(\.name) == ["Other-2.dmg"])
    }

    @Test func anInstallerThatSyncsToTheCloudCannotBeSelected() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Documents/Tool-2.dmg", bytes: 400_000)
        try directory.directory("Documents/Install macOS Tahoe.app/Contents")
        try directory.file("Documents/Install macOS Tahoe.app/Contents/MacOS/app", bytes: 400_000)
        try downloaded(try directory.file("Downloads/Other-3.dmg", bytes: 400_000))
        let documents = PathPattern.comparablePath(of: directory.url.appending(path: "Documents"))

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk,
            syncKeeper: { PathPattern.comparablePath(of: $0.deletingLastPathComponent()) == documents ? .cloud : nil }
        )

        let heldBack = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0.heldBack) })
        #expect(heldBack["Tool-2.dmg"] == .inTheCloud)
        #expect(heldBack["Install macOS Tahoe"] == .inTheCloud)
        #expect(heldBack["Other-3.dmg"] == .some(nil))
        let selectable = scan.items.selectableRows(canUseHelper: true).selectable
        #expect(Set(scan.items.filter { selectable.contains($0.url) }.map(\.name)) == ["Other-3.dmg"])
    }


    @Test(.everySyncAppOnThisMac) func namesTheAppThatSyncsAnInstallerItLeavesAlone() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Documents/.megaignore")
        try directory.file("Documents/Tool-2.dmg", bytes: 400_000)

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk
        )

        let item = try #require(scan.items.first { $0.name == "Tool-2.dmg" })
        #expect(item.heldBack == .inTheCloud)
        let mega = SyncKeeper.app(.mega, marker: directory.url.appending(path: "Documents/.megaignore"))
        #expect(item.syncedBy?.resolved == mega.resolved)
    }

    @Test func countsToRemoveOnlyWhatCanMove() {
        func item(
            _ name: String,
            kind: InstallerItem.Kind = .appInstaller,
            isReadOnly: Bool = false,
            heldBack: HoldBack? = nil
        ) -> InstallerItem {
            var item = InstallerItem(
                url: URL(filePath: "/Users/me/Downloads/\(name)"), kind: kind, name: name, size: 1_000, date: nil,
                installedApp: nil, isReadOnly: isReadOnly, notes: []
            )
            item.heldBack = heldBack
            return item
        }
        let items = [
            item("Tool.dmg"), item("Synced.dmg", heldBack: .inTheCloud),
            item("iPhone", kind: .deviceBackup, isReadOnly: true), item("Old.iso", heldBack: .mayBeTheOnlyCopy),
        ]

        #expect(items.movable(canUseHelper: true) == SizeTotal(known: 2_000, isComplete: true))
        #expect(items.filter(\.canBeMoved).map(\.name) == ["Tool.dmg", "Old.iso"])
    }

    @Test(.noSyncAppOnThisMac) func anInstallerWhereASyncAppThatIsGoneLeftItsMarkerCanBeSelected() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Documents/.stfolder")
        try downloaded(try directory.file("Documents/Tool-2.dmg", bytes: 400_000))

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk
        )

        let item = try #require(scan.items.first { $0.name == "Tool-2.dmg" })
        #expect(item.heldBack == nil)
        #expect(item.syncedBy == nil)
    }

    @Test(.everySyncAppOnThisMac) func anInstallerInAFolderASyncAppKeepsInStepCannotBeSelected() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Documents/.stfolder")
        try directory.file("Documents/Tool-2.dmg", bytes: 400_000)
        try downloaded(try directory.file("Downloads/Other-3.dmg", bytes: 400_000))

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk
        )

        let heldBack = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0.heldBack) })
        #expect(heldBack["Tool-2.dmg"] == .inTheCloud)
        #expect(heldBack["Other-3.dmg"] == .some(nil))
    }

    @Test func anInstallerLockedInFinderIsLeftAloneWithTheReason() async throws {
        let directory = try TemporaryDirectory()
        let locked = try directory.file("home/Downloads/Tool-1.dmg", bytes: 400_000)
        try directory.file("home/Desktop/Tool-2.dmg", bytes: 400_000)
        let paths = [locked, locked.deletingLastPathComponent()].map { $0.path(percentEncoded: false) }
        defer { for path in paths { chflags(path, 0) } }

        for (path, reason) in zip(paths, [HoldBack.locked, .inALockedFolder]) {
            for other in paths { chflags(other, other == path ? UInt32(UF_IMMUTABLE) : 0) }
            let scan = await Installers.scan(
                installedApps: [], home: directory.url.appending(path: "home", directoryHint: .isDirectory),
                root: directory.url.appending(path: "root", directoryHint: .isDirectory), minimumSize: 100_000
            )

            #expect(scan.items.first { $0.name == "Tool-1.dmg" }?.heldBack == reason)
            #expect(scan.items.movableItems(canUseHelper: true).map(\.name) == ["Tool-2.dmg"])
        }
    }

    /// An item only an administrator can move goes through the helper, which takes a macOS installer from
    /// Applications and anything in the home's Library, and nothing else in the home folder. One it would refuse
    /// cannot be selected at all.
    @Test(.permissionsHold) func leavesAloneWhatTheHelperWouldRefuse() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Downloads/Tool-1.dmg", bytes: 400_000)
        try directory.file("home/Library/iTunes/iPhone Software Updates/iPhone17,1_26.1.ipsw", bytes: 400_000)
        try directory.file("root/Applications/Install macOS Tahoe.app/Contents/MacOS/app", bytes: 400_000)
        for path in ["home/Library/iTunes/iPhone Software Updates/iPhone17,1_26.1.ipsw", "root/Applications/Install macOS Tahoe.app"] {
            try ageWhole(directory.url.appending(path: path))
        }
        let locked = ["home/Downloads", "home/Library/iTunes/iPhone Software Updates", "root/Applications"]
        for folder in locked { try directory.setPermissions(0o555, of: folder) }
        defer { for folder in locked { try? directory.setPermissions(0o755, of: folder) } }

        let scan = await Installers.scan(
            installedApps: [],
            home: directory.url.appending(path: "home", directoryHint: .isDirectory),
            root: directory.url.appending(path: "root", directoryHint: .isDirectory),
            minimumSize: 100_000
        )

        let items = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0) })
        #expect(items.values.allSatisfy { $0.requiresPrivileges })
        #expect(items["Tool-1.dmg"]?.heldBack == .beyondTheHelper)
        #expect(items["iPhone17,1_26.1.ipsw"]?.heldBack == .some(nil))
        #expect(items["Install macOS Tahoe"]?.heldBack == .some(nil))
    }

    /// A browser writes a download under a name of its own until it ends: `.crdownload` for Chromium, `.part` for
    /// Firefox. One left behind is an unfinished download; one that changed in the last day may still be going.
    @Test func findsUnfinishedDownloadsAndLeavesARecentOneToChoose() async throws {
        let directory = try TemporaryDirectory()
        let abandoned = try directory.file("Downloads/Video.mp4.crdownload", bytes: 400_000)
        try directory.file("Downloads/Archive.zip.part", bytes: 400_000)
        try directory.file("Downloads/notes.txt", bytes: 400_000)
        try directory.directory("Applications")
        let old = Date.now.addingTimeInterval(-3 * 24 * 60 * 60)
        try FileManager.default.setAttributes(
            [.modificationDate: old], ofItemAtPath: abandoned.path(percentEncoded: false)
        )

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let items = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0) })
        #expect(Set(items.keys) == ["Video.mp4.crdownload", "Archive.zip.part"])
        #expect(items.values.allSatisfy { $0.kind == .incompleteDownload })
        #expect(items["Video.mp4.crdownload"]?.heldBack == .some(nil))
        #expect(items["Archive.zip.part"]?.heldBack == .changedRecently)
    }

    @Test func aPartFileNoBrowserLeftIsLeftToChoose() async throws {
        let directory = try TemporaryDirectory()
        let torrent = try directory.file("Downloads/Film.mkv.part", bytes: 400_000)
        let firefox = try directory.file("Downloads/Disk.dmg.part", bytes: 400_000)
        try directory.file("Downloads/Disk.dmg", bytes: 0)
        try directory.directory("Applications")
        let old: [FileAttributeKey: Any] = [.modificationDate: Date.now.addingTimeInterval(-3 * 24 * 60 * 60)]
        for url in [torrent, firefox] {
            try FileManager.default.setAttributes(old, ofItemAtPath: url.path(percentEncoded: false))
        }

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let items = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0) })
        #expect(items["Film.mkv.part"]?.heldBack == .mayStillBeResumed)
        #expect(items["Disk.dmg.part"]?.heldBack == .some(nil))
    }

    /// Safari keeps a download in a `.download` package until it ends. The package is the unfinished download, and
    /// the file growing inside it is what says when it last changed.
    @Test func findsSafarisUnfinishedDownloadsByTheirNewestWrite() async throws {
        let directory = try TemporaryDirectory()
        let abandoned = try directory.directory("Downloads/Movie.mov.download")
        let abandonedFile = try directory.file("Downloads/Movie.mov.download/Movie.mov", bytes: 400_000)
        let going = try directory.directory("Downloads/Disk.dmg.download")
        try directory.file("Downloads/Disk.dmg.download/Disk.dmg", bytes: 400_000)
        try directory.directory("Applications")
        let old: [FileAttributeKey: Any] = [.modificationDate: Date.now.addingTimeInterval(-3 * 24 * 60 * 60)]
        for url in [abandonedFile, abandoned, going] {
            try FileManager.default.setAttributes(old, ofItemAtPath: url.path(percentEncoded: false))
        }

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let items = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0) })
        #expect(Set(items.keys) == ["Movie.mov.download", "Disk.dmg.download"])
        #expect(items.values.allSatisfy { $0.kind == .incompleteDownload && ($0.size ?? 0) >= 400_000 })
        #expect(items["Movie.mov.download"]?.heldBack == .some(nil))
        #expect(items["Disk.dmg.download"]?.heldBack == .changedRecently)
    }

    @Test func findsPackagesKeptInApplicationSupportAndLeavesThemToChoose() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Application Support/org.example.Studio/Updates/Studio-2.4.pkg", bytes: 400_000)
        try directory.file("Library/Application Support/Toolbox/Installer.mpkg/Contents/Archive", bytes: 400_000)
        try directory.file("Library/Application Support/Toolbox/a/b/Deeper.pkg", bytes: 400_000)
        try directory.file("Library/Application Support/MobileSync/Backup.pkg", bytes: 400_000)
        try directory.file("Library/Application Support/AddressBook/Contacts.pkg", bytes: 400_000)
        try directory.file("Library/Application Support/Toolbox/notes.txt", bytes: 400_000)
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [app("Studio", bundleIdentifier: "org.example.Studio")], home: directory.url,
            root: directory.url, exclusions: .none, minimumSize: 100_000, measure: LeftoverScanner.walk,
            openFiles: OpenFiles(excluding: nil)
        )

        let items = Dictionary(uniqueKeysWithValues: scan.items(in: .appInstaller).map { ($0.name, $0) })
        #expect(Set(items.keys) == ["Studio-2.4.pkg", "Installer.mpkg"])
        #expect(items["Studio-2.4.pkg"]?.installedApp == "Studio")
        #expect(items.values.allSatisfy { $0.heldBack == .keptByAnApp })
    }

    @Test func findsTheSystemImagesAppsKeepForMakingVirtualMachines() async throws {
        let directory = try TemporaryDirectory()
        let library = "Library/Application Support/VirtualBuddy"
        let used = try directory.file("\(library)/_Downloads/UniversalMac_27.2_26B123_Restore.ipsw", bytes: 400_000)
        let unused = try directory.file("\(library)/_Downloads/UniversalMac_27.2_26B118_Restore.ipsw", bytes: 400_000)
        try directory.file("\(library)/Sonoma.vbvm/.vbdata/Metadata.plist", contents: try metadata(installedFrom: used))
        let tools = try directory.file("Library/Application Support/Tidewater/Tools.iso", bytes: 400_000)
        try directory.file("Library/Application Support/Tidewater/Ventura.vimi/Restore.ipsw", bytes: 400_000)
        let parallels = try directory.file("Library/Parallels/Downloads/Windows 11.iso", bytes: 400_000)
        let fusion = try directory.file("Virtual Machines.localized/VMWIsoImages/Windows 11.iso", bytes: 400_000)
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let items = Dictionary(uniqueKeysWithValues: scan.items.map { (PathPattern.comparablePath(of: $0.url), $0) })
        let path = { (url: URL) in PathPattern.comparablePath(of: url) }
        #expect(Set(items.keys) == Set([used, unused, tools, parallels, fusion].map(path)))
        #expect(items[path(used)]?.kind == .firmware)
        #expect(items[path(used)]?.notes == [])
        #expect(items[path(unused)]?.notes == [.unusedByAnyVirtualMachine])
        #expect(items[path(tools)]?.kind == .appInstaller)
        #expect(items.values.allSatisfy { $0.heldBack == .keptByAnApp })
    }

    @Test func callsNoImageTheInstallerOfTheAppThatKeepsIt() async throws {
        let directory = try TemporaryDirectory()
        let library = "Library/Application Support/VirtualBuddy"
        let unused = try directory.file("\(library)/_Downloads/UniversalMac_27.2_26B118_Restore.ipsw", bytes: 400_000)
        let tools = try directory.file("Library/Application Support/Tidewater/Tools.iso", bytes: 400_000)
        let setup = try directory.file("Library/Application Support/Tidewater/Tidewater-2.0.dmg", bytes: 400_000)
        let parallels = try directory.file("Library/Parallels/Downloads/Windows 11.iso", bytes: 400_000)
        try directory.directory("Applications")
        let apps = ["VirtualBuddy", "Tidewater", "Parallels Desktop"].map { name in
            InstalledApp(url: directory.url.appending(path: "Applications/\(name).app"), bundleIdentifier: nil, name: name)
        }

        let scan = await Installers.scan(
            installedApps: apps, home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let items = Dictionary(uniqueKeysWithValues: scan.items.map { (PathPattern.comparablePath(of: $0.url), $0) })
        let path = { (url: URL) in PathPattern.comparablePath(of: url) }
        #expect(items[path(unused)]?.installedApp == nil)
        #expect(items[path(unused)]?.notes == [.unusedByAnyVirtualMachine])
        #expect(items[path(tools)]?.installedApp == nil)
        #expect(items[path(parallels)]?.installedApp == nil)
        #expect(items[path(setup)]?.installedApp == "Tidewater")
    }

    @Test func callsNoImageUnusedWhileAMachinesRecordCannotBeRead() async throws {
        let directory = try TemporaryDirectory()
        let library = "Library/Application Support/VirtualBuddy"
        let image = try directory.file("\(library)/_Downloads/UniversalMac_27.2_26B118_Restore.ipsw", bytes: 400_000)
        try directory.file("\(library)/Sonoma.vbvm/.vbdata/Metadata.plist", contents: Data("not a list".utf8))
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let item = try #require(scan.items.first { $0.url.lastPathComponent == image.lastPathComponent })
        #expect(item.notes == [])
    }

    private func metadata(installedFrom image: URL) throws -> Data {
        try PropertyListSerialization.data(
            fromPropertyList: ["installImageURL": ["relative": image.absoluteString]], format: .binary, options: 0
        )
    }

    /// Sparkle and Squirrel keep a downloaded update in the app's caches until they install it. One whose app is
    /// running may be installed when the app quits, and a folder Developer lists is left to it.
    @Test func findsUpdatesAppsDownloadedAndLeavesARunningAppsOneToChoose() async throws {
        let directory = try TemporaryDirectory()
        let caches = "Library/Caches"
        try directory.file("\(caches)/org.example.studio.ShipIt/update.a1/Studio.app/Contents/Studio", bytes: 400_000)
        try directory.file(
            "\(caches)/org.example.notes/org.sparkle-project.Sparkle/PersistentDownloads/b2/Notes.zip", bytes: 400_000
        )
        try directory.file("\(caches)/com.apple.finder.ShipIt/update.c3/Finder.zip", bytes: 400_000)
        try directory.file("\(caches)/org.example.small.ShipIt/ShipIt_stdout.log", bytes: 1_000)
        try directory.file("\(caches)/com.microsoft.VSCode.ShipIt/update.d4/Code.zip", bytes: 400_000)
        try directory.directory("Applications")
        let installed = [
            app("Studio", bundleIdentifier: "org.example.studio"), app("Notes", bundleIdentifier: "org.example.notes"),
        ]

        let scan = await Installers.scan(
            installedApps: installed, home: directory.url, root: directory.url, exclusions: .none,
            minimumSize: 100_000, measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let updates = scan.items(in: .updateDownload)
        let items = Dictionary(uniqueKeysWithValues: updates.map { ($0.url.lastPathComponent, $0) })
        #expect(Set(items.keys) == [
            "org.example.studio.ShipIt", "org.sparkle-project.Sparkle", "com.apple.finder.ShipIt",
        ])
        #expect(items["org.example.studio.ShipIt"]?.installedApp == .some(nil))
        #expect(items["org.example.studio.ShipIt"]?.update == InstallerItem.Update(app: "Studio"))
        #expect(items["org.sparkle-project.Sparkle"]?.update == InstallerItem.Update(app: "Notes"))
        #expect(items["org.example.studio.ShipIt"]?.heldBack == .some(nil))
        #expect(items["com.apple.finder.ShipIt"]?.heldBack == .appIsRunning)
    }

    @Test func leavesPeelsOwnDownloadedUpdateToPeel() async throws {
        let directory = try TemporaryDirectory()
        try directory.file(
            "Library/Caches/com.tuguidragos.Peel/org.sparkle-project.Sparkle/PersistentDownloads/a1/Peel.dmg",
            bytes: 400_000
        )

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none,
            minimumSize: 100_000, measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        #expect(scan.items(in: .updateDownload).isEmpty)
    }

    @Test func leavesOutWhatAnExcludedAppDownloaded() async throws {
        let directory = try TemporaryDirectory()
        let caches = "Library/Caches"
        try directory.file("\(caches)/org.example.studio.ShipIt/update.a1/Studio.app/Contents/Studio", bytes: 400_000)
        try directory.file(
            "\(caches)/org.example.notes/org.sparkle-project.Sparkle/PersistentDownloads/b2/Notes.zip", bytes: 400_000
        )
        try directory.file("\(caches)/chat-updater/pending/update-info.json", bytes: 100)
        try directory.file("\(caches)/chat-updater/pending/Chat-2.0-mac.zip", bytes: 400_000)
        try directory.file("\(caches)/org.example.other.ShipIt/update.c3/Other.zip", bytes: 400_000)
        try directory.directory("Applications")
        let chat = InstalledApp(
            url: URL(filePath: "/Applications/Chat.app"), bundleIdentifier: "org.example.chat", name: "Chat",
            updaterFolder: "chat-updater"
        )
        let excluded: Set<String> = ["org.example.studio", "org.example.notes", "org.example.chat"]

        let scan = await Installers.scan(
            installedApps: [app("Studio", bundleIdentifier: "org.example.studio"), chat], home: directory.url,
            root: directory.url, exclusions: Exclusions(bundleIdentifiers: excluded), minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        #expect(scan.items(in: .updateDownload).map(\.name) == ["org.example.other.ShipIt"])
    }

    @Test func anElectronAppRunningFromElsewhereKeepsItsUpdate() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Caches/chat-updater/update.zip", bytes: 400_000)
        try directory.file("Library/Caches/other-updater/update.zip", bytes: 400_000)
        try directory.file(
            "Elsewhere/Chat.app/Contents/Resources/app-update.yml",
            contents: Data("provider: generic\nupdaterCacheDirName: chat-updater\n".utf8)
        )
        try directory.file(
            "Elsewhere/Chat.app/Contents/Info.plist",
            contents: try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": "org.example.chat"], format: .xml, options: 0
            )
        )
        let process = try directory.runningProgram("Elsewhere/Chat.app/Contents/MacOS/Chat")
        defer { process.terminate() }
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let updates = Dictionary(uniqueKeysWithValues: scan.items(in: .updateDownload).map { ($0.name, $0) })
        #expect(updates["chat-updater"]?.heldBack == .appIsRunning)
        #expect(updates["chat-updater"]?.update == InstallerItem.Update(app: "Chat"))
        #expect(updates["chat-updater"]?.updatesApp?.identifier == "org.example.chat")
        #expect(updates["other-updater"]?.heldBack == nil)
        #expect(updates["other-updater"]?.updatesApp == nil)
    }

    @Test func aVelopackAppRunningFromElsewhereKeepsItsUpdate() async throws {
        let directory = try TemporaryDirectory()
        for id in ["TideTables", "Other"] {
            try directory.file("Library/Caches/velopack/\(id)/packages/\(id)-2.0-full.nupkg", bytes: 400_000)
        }
        try directory.file(
            "Elsewhere/Tide.app/Contents/Resources/sq.version",
            contents: Data("<package><metadata><id>TideTables</id><version>1.0</version></metadata></package>".utf8)
        )
        try bundle("Tide", "org.example.tide", "1.0", in: "Elsewhere", of: directory)
        let process = try directory.runningProgram("Elsewhere/Tide.app/Contents/MacOS/Tide")
        defer { process.terminate() }
        // Beside the program only once it is signed, since a bundle with an unsigned program inside takes no signature.
        try directory.file("Elsewhere/Tide.app/Contents/MacOS/UpdateMac")
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let updates = Dictionary(uniqueKeysWithValues: scan.items(in: .updateDownload).map { ($0.name, $0) })
        #expect(updates["TideTables"]?.heldBack == .appIsRunning)
        #expect(updates["TideTables"]?.update == InstallerItem.Update(app: "Tide"))
        #expect(updates["TideTables"]?.updatesApp?.identifier == "org.example.tide")
        #expect(updates["Other"]?.heldBack == .some(nil) && updates["Other"]?.update == nil)
    }

    /// Packs an app at `version`, padded past the size a row takes, as the update an updater downloaded.
    private func packUpdate(
        _ name: String, _ identifier: String, _ version: String, build: String? = nil, as archive: String,
        in directory: borrowing TemporaryDirectory
    ) throws {
        let build = try bundle(
            name, identifier, version, build: build, in: "Build-\(UUID().uuidString)", of: directory
        ).deletingLastPathComponent()
        try randomData(count: 400_000).write(to: build.appending(path: "\(name).app/Contents/Resources.bin"))
        let target = directory.url.appending(path: archive)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try run("/usr/bin/zip", ["-qr", target.path(percentEncoded: false), "\(name).app"], in: build)
    }

    @discardableResult
    private func bundle(
        _ name: String, _ identifier: String, _ version: String, build: String? = nil, in folder: String,
        of directory: borrowing TemporaryDirectory
    ) throws -> URL {
        var info = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version]
        info["CFBundleVersion"] = build
        try directory.file(
            "\(folder)/\(name).app/Contents/Info.plist",
            contents: try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        )
        return directory.url.appending(path: "\(folder)/\(name).app", directoryHint: .isDirectory)
    }

    @Test func saysWhichVersionADownloadedUpdateHoldsAndRecommendsOnlyOneTheAppIsPast() async throws {
        let directory = try TemporaryDirectory()
        var installed: [InstalledApp] = []
        for (name, version, download) in [
            ("Notes", "1.2", "1.2"), ("Studio", "1.2", "1.10"), ("Tide", "2.0", "1.9"), ("Chat", "3.0", nil),
        ] as [(String, String, String?)] {
            let identifier = "org.example.\(name.lowercased())", folder = "\(name.lowercased())-updater"
            installed.append(InstalledApp(
                url: try bundle(name, identifier, version, in: "Applications", of: directory),
                bundleIdentifier: identifier, name: name, version: "0", updaterFolder: folder
            ))
            if let download {
                try packUpdate(name, identifier, download, as: "Library/Caches/\(folder)/update.zip", in: directory)
            } else {
                try directory.file("Library/Caches/\(folder)/update.zip", bytes: 400_000)
            }
        }
        // The update of another app, in the folder that Chat names.
        try packUpdate(
            "Other", "org.example.other", "3.1", as: "Library/Caches/chat-updater/pending/Other.zip", in: directory
        )
        try directory.file(
            "Library/Caches/chat-updater/pending/update-info.json", contents: Data(#"{"fileName":"Other.zip"}"#.utf8)
        )

        let scan = await Installers.scan(
            installedApps: installed, home: directory.url, root: directory.url, exclusions: .none,
            minimumSize: 100_000, measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let updates = Dictionary(uniqueKeysWithValues: scan.items(in: .updateDownload).map { ($0.name, $0) })
        #expect(updates.mapValues(\.update) == [
            "notes-updater": InstallerItem.Update(app: "Notes", version: "1.2", standing: .installed),
            "studio-updater": InstallerItem.Update(app: "Studio", version: "1.10", standing: .notInstalledYet),
            "tide-updater": InstallerItem.Update(app: "Tide", version: "1.9", standing: .older),
            "chat-updater": InstallerItem.Update(app: "Chat"),
        ])
        #expect(updates.mapValues(\.heldBack) == [
            "notes-updater": nil, "studio-updater": .notInstalledYet, "tide-updater": nil, "chat-updater": nil,
        ])
        #expect(updates.filter { $0.value.updatesApp != nil }.keys.sorted() == ["chat-updater", "studio-updater"])
    }

    /// Finder always runs, so it stands for an app that runs from a place Peel does not list.
    @Test func aRunningAppKeepsOnlyAnUpdateItMayStillInstall() async throws {
        let directory = try TemporaryDirectory()
        let finder = try #require(AppInspector.infoDictionary(
            in: URL(filePath: "/System/Library/CoreServices/Finder.app/Contents", directoryHint: .isDirectory)
        ))
        let version = try #require(finder["CFBundleShortVersionString"] as? String)
        for (folder, download) in [("same-updater", version), ("next-updater", "\(version).1")] {
            try packUpdate(
                "Finder", "com.apple.finder", download, build: finder["CFBundleVersion"] as? String,
                as: "Library/Caches/\(folder)/update.zip", in: directory
            )
        }
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let updates = Dictionary(uniqueKeysWithValues: scan.items(in: .updateDownload).map { ($0.name, $0) })
        #expect(updates["same-updater"]?.update?.standing == .installed)
        #expect(updates["same-updater"]?.heldBack == .some(nil) && updates["same-updater"]?.updatesApp == nil)
        #expect(updates["next-updater"]?.update?.standing == .notInstalledYet)
        #expect(updates["next-updater"]?.heldBack == .appIsRunning && updates["next-updater"]?.updatesApp != nil)
    }

    @Test func knowsByWhatIsInTheArchiveTheAppOfAFolderNoAppNames() async throws {
        let directory = try TemporaryDirectory()
        for name in ["Notes", "Chat", "Gone"] {
            try packUpdate(
                name, "org.example.\(name.lowercased())", "2.0",
                as: "Library/Caches/old-\(name.lowercased())-updater/update.zip", in: directory
            )
        }
        let installed = try ["Notes", "Chat"].map { name in
            InstalledApp(
                url: try bundle(name, "org.example.\(name.lowercased())", "2.0", in: "Applications", of: directory),
                bundleIdentifier: "org.example.\(name.lowercased())", name: name
            )
        }

        let scan = await Installers.scan(
            installedApps: installed, home: directory.url, root: directory.url,
            exclusions: Exclusions(bundleIdentifiers: ["org.example.chat"]), minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let updates = Dictionary(uniqueKeysWithValues: scan.items(in: .updateDownload).map { ($0.name, $0.update) })
        #expect(updates == [
            "old-notes-updater": InstallerItem.Update(app: "Notes", version: "2.0", standing: .installed),
            "old-gone-updater": InstallerItem.Update(app: "Gone", version: "2.0"),
        ])
    }

    @Test func aKindShowsWhatCanMoveAndABackupWhatIsThere() {
        let download = { (heldBack: HoldBack?) in
            InstallerItem(
                url: URL(filePath: "/Users/me/Downloads/\(UUID().uuidString).dmg"), kind: .appInstaller, name: "Tool.dmg",
                size: 100, date: nil, installedApp: nil, isReadOnly: false, notes: [], heldBack: heldBack
            )
        }
        let items = [download(nil), download(.inTheCloud)]
        #expect(items.figure(of: .appInstaller, canUseHelper: true)?.known == 100)
        #expect(items.figure(of: .deviceBackup, canUseHelper: true)?.known == 200)
    }

    @Test func findsWhatElectronUpdaterDownloadedInEitherPlace() async throws {
        let directory = try TemporaryDirectory()
        let old = "Library/Application Support/Caches"
        try directory.file("\(old)/notes-updater/update.zip", bytes: 400_000)
        try directory.file("\(old)/notes-updater/pending/update-info.json", bytes: 100)
        try directory.file("Library/Caches/studio-updater/pending/update-info.json", bytes: 100)
        try directory.file("Library/Caches/studio-updater/pending/Studio-2.0-mac.zip", bytes: 400_000)
        try directory.file("Library/Caches/finder-updater/update.zip", bytes: 400_000)
        try directory.file("\(old)/gone-updater/update.zip", bytes: 400_000)
        try directory.file("\(old)/tide/update.zip", bytes: 400_000)
        try directory.file("\(old)/other-updater/settings.json", bytes: 400_000)
        try directory.file("\(old)/notes/update.zip", bytes: 400_000)
        try directory.directory("Applications")
        let installed = [
            ("Notes", "org.example.notes", "notes-updater"), ("Studio", "org.example.studio", "studio-updater"),
            ("Finder", "com.apple.finder", "finder-updater"), ("Tide", "org.example.tide", "tide"),
        ].map { name, identifier, folder in
            InstalledApp(
                url: URL(filePath: "/Applications/\(name).app"), bundleIdentifier: identifier, name: name,
                updaterFolder: folder
            )
        }

        let scan = await Installers.scan(
            installedApps: installed, home: directory.url, root: directory.url, exclusions: .none,
            minimumSize: 100_000, measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let items = Dictionary(uniqueKeysWithValues: scan.items(in: .updateDownload).map { ($0.name, $0) })
        #expect(Set(items.keys) == ["notes-updater", "studio-updater", "finder-updater", "gone-updater", "tide"])
        #expect(items["notes-updater"]?.update == InstallerItem.Update(app: "Notes"))
        #expect(items["studio-updater"]?.update == InstallerItem.Update(app: "Studio"))
        #expect(items["tide"]?.update == InstallerItem.Update(app: "Tide"))
        #expect(items["gone-updater"]?.update == nil)
        #expect(items.values.allSatisfy { $0.installedApp == nil })
        #expect(items["notes-updater"]?.heldBack == .some(nil))
        #expect(items["finder-updater"]?.heldBack == .appIsRunning)
    }

    @Test func findsTheUpdatesVelopackDownloaded() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Caches/velopack/TidewaterStudio/packages/TidewaterStudio-2.0-full.nupkg", bytes: 400_000)
        try directory.file("Library/Caches/velopack/GoneApp/packages/GoneApp-1.1-full.nupkg", bytes: 400_000)
        try directory.file("Library/Caches/velopack/Empty/packages/notes.txt", bytes: 400_000)
        try directory.directory("Applications")
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Tidewater Studio.app"), bundleIdentifier: "org.example.tidewater",
            name: "Tidewater Studio", velopackID: "TidewaterStudio"
        )

        let scan = await Installers.scan(
            installedApps: [app], home: directory.url, root: directory.url, exclusions: .none,
            minimumSize: 100_000, measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let items = Dictionary(uniqueKeysWithValues: scan.items(in: .updateDownload).map { ($0.name, $0) })
        #expect(Set(items.keys) == ["TidewaterStudio", "GoneApp"])
        #expect(items["TidewaterStudio"]?.update == InstallerItem.Update(app: "Tidewater Studio"))
        #expect(items["TidewaterStudio"]?.updatesApp?.identifier == "org.example.tidewater")
        #expect(items["GoneApp"]?.update == nil)
    }

    @Test func aDownloadAProgramStillHasOpenIsLeftForThePersonToChoose() async throws {
        let directory = try TemporaryDirectory()
        let downloading = try directory.file("Downloads/Tool-1.dmg", bytes: 400_000)
        try downloaded(try directory.file("Downloads/Other-2.dmg", bytes: 400_000))
        try directory.directory("Applications")
        let writer = try FileHandle(forWritingTo: downloading)
        defer { try? writer.close() }

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        let heldBack = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0.heldBack) })
        #expect(heldBack["Tool-1.dmg"] == .openInAProgram)
        #expect(heldBack["Other-2.dmg"] == .some(nil))
        #expect(scan.items.first { $0.name == "Tool-1.dmg" }?.openBy == [OpenFiles.name(of: getpid())])
        #expect(scan.items.first { $0.name == "Other-2.dmg" }?.openBy == [])
    }

    @Test func findsMacOSInstallersAndDeviceFirmware() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Applications/Install macOS Tahoe.app/Contents/MacOS/app", bytes: 400_000)
        try directory.file("Applications/Safari.app/Contents/MacOS/app", bytes: 400_000)
        try directory.file("Library/iTunes/iPhone Software Updates/iPhone17,1_26.1.ipsw", bytes: 400_000)
        try directory.directory("Downloads")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        #expect(scan.items(in: .macOSInstaller).map(\.name) == ["Install macOS Tahoe"])
        #expect(scan.items(in: .firmware).map(\.name) == ["iPhone17,1_26.1.ipsw"])
    }

    @Test func holdsBackAMacOSInstallerOrFirmwareThatJustArrived() async throws {
        let directory = try TemporaryDirectory()
        for path in [
            "Applications/Install macOS Tahoe.app/Contents/SharedSupport/SharedSupport.dmg",
            "Applications/Install macOS Sequoia.app/Contents/SharedSupport/SharedSupport.dmg",
            "Downloads/Fresh.ipsw", "Downloads/Old.ipsw", "Library/iTunes/iPhone Software Updates/Kept.ipsw",
        ] {
            try directory.file(path, bytes: 400_000)
        }
        for path in ["Applications/Install macOS Sequoia.app", "Downloads/Old.ipsw"] {
            try ageWhole(directory.url.appending(path: path))
        }

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        let heldBack = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0.heldBack) })
        #expect(heldBack["Install macOS Tahoe"] == .arrivedRecently)
        #expect(heldBack["Install macOS Sequoia"] == .some(nil))
        #expect(heldBack["Fresh.ipsw"] == .arrivedRecently)
        #expect(heldBack["Old.ipsw"] == .some(nil))
        #expect(heldBack["Kept.ipsw"] == .arrivedRecently)
    }

    @Test func readsTheFirmwareFoldersMacOSNamesAndWhatHoldsThem() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/iTunes/HomePod Software Updates/HomePod.ipsw", bytes: 400_000)
        try directory.file("Library/iTunes/Watch Software Updates/Watch.ipsw", bytes: 400_000)
        let held = try directory.file("Library/iTunes/iPad Software Updates/iPad.ipsw", bytes: 400_000)
        let handle = try FileHandle(forReadingFrom: held)
        defer { try? handle.close() }
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, exclusions: .none, minimumSize: 100_000,
            measure: LeftoverScanner.walk, openFiles: OpenFiles(excluding: nil)
        )

        #expect(scan.items(in: .firmware).map(\.name) == ["iPad.ipsw"])
        #expect(scan.items(in: .firmware).first?.heldBack == .openInAProgram)
        #expect(scan.items(in: .firmware).first?.openBy == [OpenFiles.name(of: getpid())])
    }

    @Test func readsTheFirmwareAppleConfiguratorKeepsWhereMacOSCountsIt() async throws {
        let directory = try TemporaryDirectory()
        for group in ProtectedData.appleConfiguratorsGroups {
            try directory.file("Library/Group Containers/\(group)/Library/Caches/Firmware/\(group).ipsw", bytes: 400_000)
        }
        let caches = "Library/Group Containers/\(ProtectedData.appleConfiguratorsGroups[0])/Library/Caches"
        try directory.file("\(caches)/Firmware/Old/Deeper.ipsw", bytes: 400_000)
        try directory.file("\(caches)/Firmware/Index.zip", bytes: 400_000)
        try directory.file("\(caches)/Devices/Device.ipsw", bytes: 400_000)
        try directory.file("Library/Group Containers/group.com.apple.notes/Library/Caches/Firmware/Notes.ipsw", bytes: 400_000)
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        #expect(Set(scan.items(in: .firmware).map(\.name)) == Set(ProtectedData.appleConfiguratorsGroups.map { "\($0).ipsw" }))
    }

    @Test func namesAppleConfiguratorsFirmwareFolderWhenMacOSKeepsItClosed() async throws {
        let directory = try TemporaryDirectory()
        let firmware = "Library/Group Containers/\(ProtectedData.appleConfiguratorsGroups[0])/Library/Caches/Firmware"
        try directory.file("\(firmware)/iPad.ipsw", bytes: 400_000)
        try directory.directory("Applications")
        let home = directory.url
        let refusal = FullDiskAccess.keeping([home.appending(path: firmware)], closedWith: .missing)

        let scan = await FullDiskAccess.$listing.withValue(refusal) {
            await Installers.scan(installedApps: [], home: home, root: home, minimumSize: 100_000)
        }

        #expect(scan.unreadableLocations.map(\.lastPathComponent) == ["Firmware"])
        #expect(scan.needsFullDiskAccess)
        #expect(scan.items(in: .firmware).isEmpty)
    }

    @Test func aScanCanceledBeforeTheFirmwareAsksNothingOfItsFolders() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Applications/Install macOS Tahoe.app/Contents")
        let firmware = "Library/Group Containers/\(ProtectedData.appleConfiguratorsGroups[0])/Library/Caches/Firmware"
        try directory.file("\(firmware)/iPad.ipsw", bytes: 400_000)
        let home = directory.url
        let asked = Mutex<[String]>([])

        let scan = Task {
            await FullDiskAccess.$listing.withValue({ url in
                asked.withLock { $0.append(url.lastPathComponent) }
                return nil
            }) {
                await Installers.scan(
                    installedApps: [], home: home, root: home, exclusions: .none, minimumSize: 100_000,
                    measure: { url in
                        withUnsafeCurrentTask { $0?.cancel() }
                        return await LeftoverScanner.walk(url)
                    }
                )
            }
        }
        _ = await scan.value

        #expect(asked.withLock { $0.contains("Downloads") && !$0.contains("Firmware") })
    }

    @Test func aPlaceThatLeadsIntoAnotherListsWhatIsThereOnce() async throws {
        let directory = try TemporaryDirectory()
        let moved = try directory.directory("Documents/Downloads")
        try directory.file("Documents/Downloads/Tool-1.dmg", bytes: 400_000)
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "Downloads"), withDestinationURL: moved
        )
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        #expect(scan.items.map(\.name) == ["Tool-1.dmg"])
    }

    @Test func aPlaceThatLeadsElsewhereIsLookedIn() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let disk = try directory.directory("Disk/Downloads")
        try directory.file("Disk/Downloads/Tool-1.dmg", bytes: 400_000)
        try FileManager.default.createSymbolicLink(at: home.appending(path: "Downloads"), withDestinationURL: disk)

        let scan = await Installers.scan(
            installedApps: [], home: home, root: directory.url, minimumSize: 100_000
        )

        #expect(scan.items.map(\.name) == ["Tool-1.dmg"])
    }

    @Test func aMacOSInstallerWithABlankVersionNotesNone() async throws {
        let directory = try TemporaryDirectory()
        for (name, version) in [("Install macOS Tahoe", ""), ("Install macOS Sequoia", "15.6")] {
            try directory.file("Applications/\(name).app/Contents/MacOS/app", bytes: 400_000)
            try directory.file(
                "Applications/\(name).app/Contents/Info.plist",
                contents: try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": version], format: .xml, options: 0)
            )
        }

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )

        #expect(try #require(scan.items(in: .macOSInstaller).first { $0.name == "Install macOS Tahoe" }).notes == [])
        #expect(try #require(scan.items(in: .macOSInstaller).first { $0.name == "Install macOS Sequoia" }).notes == [.version("15.6")])
    }

    @Test func findsMacOSInstallersWhereverThePersonKeepsApps() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("root/Applications/Install OS X El Capitan.app/Contents/MacOS/app", bytes: 400_000)
        try directory.file("home/Applications/Install macOS Sequoia.app/Contents/MacOS/app", bytes: 400_000)
        try directory.file("Apps/Install macOS Ventura.app/Contents/MacOS/app", bytes: 400_000)
        try directory.file("Apps/Install Tool.app/Contents/MacOS/app", bytes: 400_000)
        let chosen = home.appending(path: "Library/Application Support/Peel/app-folders.json")
        let apps = directory.url.appending(path: "Apps", directoryHint: .isDirectory)
        try #require(AppFolders(url: chosen).add([apps]) == .saved)

        let scan = await Installers.scan(
            installedApps: [], home: home, root: directory.url.appending(path: "root", directoryHint: .isDirectory),
            minimumSize: 100_000
        )

        #expect(Set(scan.items(in: .macOSInstaller).map(\.name))
            == ["Install OS X El Capitan", "Install macOS Sequoia", "Install macOS Ventura"])
    }

    /// A folder is measured by walking all of it. Only a name that ends like an installer can ever be kept, so
    /// the name is read first: a projects folder in Documents is never walked to find out it is not a disk image.
    @Test func measuresOnlyWhatIsNamedLikeAnInstaller() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Documents/Projects/app/node_modules/left-pad/index.js", bytes: 400_000)
        try directory.file("Downloads/notes.txt", bytes: 400_000)
        try directory.file("Downloads/Thing-1.dmg", bytes: 400_000)
        try directory.directory("Applications")
        let asked = Mutex<[String]>([])

        let scan = await Installers.scan(
            installedApps: [],
            home: directory.url,
            root: directory.url,
            exclusions: .none,
            minimumSize: 100_000
        ) { url in
            asked.withLock { $0.append(url.lastPathComponent) }
            return await FileSize.contents(of: url)
        }

        #expect(asked.withLock { $0 } == ["Thing-1.dmg"])
        #expect(scan.items.map(\.name) == ["Thing-1.dmg"])
    }

    /// Leaving the page cancels the scan, and a scan that was canceled measures nothing more.
    @Test func aScanThatWasCanceledStopsMeasuring() async throws {
        let directory = try TemporaryDirectory()
        for index in 0..<12 {
            try directory.file("Downloads/Thing-\(index).dmg", bytes: 400_000)
        }
        try directory.directory("Applications")
        let unanswered = Unanswered()

        let stop = try await unanswered.stop {
            _ = await Installers.scan(
                installedApps: [],
                home: directory.url,
                root: directory.url,
                exclusions: .none,
                minimumSize: 100_000,
                measure: unanswered.walk
            )
        }

        #expect(stop.askedBefore == 1)
        #expect(stop.askedAfter == 0, "it went on measuring after it was canceled")
    }

    @Test func aDiskImageOpenRightNowIsNotSuggested() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Applications")
        let image = try await AttachedImage(at: directory.url.appending(path: "Downloads/Tool.dmg"))
        try downloaded(try directory.file("Downloads/Other.dmg", bytes: 400_000))

        let scan = await Installers.scan(
            installedApps: [], home: directory.url, root: directory.url, minimumSize: 100_000
        )
        image.detach()

        let heldBack = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.name, $0.heldBack) })
        #expect(heldBack["Tool.dmg"] == .attachedDiskImage)
        #expect(heldBack["Other.dmg"] == .some(nil))
    }

    @Test func aScanCanceledWhileMacOSAsksAsksNothingMore() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Applications")
        let home = directory.url
        let asked = Mutex<[String]>([])
        let isAsked = DispatchSemaphore(value: 0)
        let answer = DispatchSemaphore(value: 0)

        let scan = Task {
            await FullDiskAccess.$listing.withValue({ url in
                let isFirst = asked.withLock { asked in
                    asked.append(url.lastPathComponent)
                    return asked.count == 1
                }
                // Only the first question waits, so a scan that asks again fails here rather than waiting for good.
                if isFirst, url.lastPathComponent == "Downloads" {
                    isAsked.signal()
                    answer.wait()
                }
                return nil
            }) {
                await Installers.scan(
                    installedApps: [], home: home, root: home, exclusions: .none, minimumSize: 100_000,
                    measure: LeftoverScanner.walk
                )
            }
        }
        // The person answers from outside this process's tasks, since the question holds the thread the scan runs on.
        Thread {
            isAsked.wait()
            scan.cancel()
            answer.signal()
        }.start()
        _ = await scan.value

        #expect(asked.withLock { $0 } == ["Downloads"])
    }

    /// A device backup can hold hundreds of thousands of files, so it is the most likely to run out of time. An
    /// unknown size is not zero: the backup is listed first, where the biggest go, and its size reads as unknown.
    @Test func aBackupThatDidNotAnswerInTimeIsNotReadAsEmpty() async throws {
        let directory = try TemporaryDirectory()
        let slow = try directory.directory("Library/Application Support/MobileSync/Backup/slow")
        let quick = try directory.directory("Library/Application Support/MobileSync/Backup/quick")
        try directory.file("Library/Application Support/MobileSync/Backup/quick/blob", bytes: 400_000)
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [],
            home: directory.url,
            root: directory.url,
            exclusions: .none,
            minimumSize: 100_000
        ) { url in
            url.lastPathComponent == "slow" ? nil : await FileSize.contents(of: url)
        }

        let backups = scan.items(in: .deviceBackup)
        #expect(backups.map(\.url.lastPathComponent) == [slow.lastPathComponent, quick.lastPathComponent])
        #expect(backups.first?.size == nil)
        #expect(try #require(backups.last?.size) >= 400_000)
    }

    /// A package can be a folder. One that did not answer may be any size, so the floor does not drop it, and what
    /// is inside is not known, so it is left for the person to choose.
    @Test func keepsAnInstallerWhoseSizeIsNotKnown() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Downloads/Suite.mpkg/Contents/Packages/one.pkg", bytes: 16)
        try directory.directory("Applications")

        let scan = await Installers.scan(
            installedApps: [],
            home: directory.url,
            root: directory.url,
            exclusions: .none,
            minimumSize: 100_000
        ) { _ in nil }

        #expect(scan.items(in: .appInstaller).map(\.name) == ["Suite.mpkg"])
        #expect(scan.items.first?.size == nil)
        #expect(scan.items.first?.heldBack == .notMeasured)
    }

    /// A backup is the only thing here Peel won't move: it says what is in it and leaves it to Finder.
    @Test func readsWhatABackupSaysAboutItselfAndLeavesItAlone() async throws {
        let directory = try TemporaryDirectory()
        let backup = try directory.directory("Backup/00008030-001234567890ABCD")
        let info: [String: Any] = [
            "Device Name": "Zoë's iPhone",
            "Product Name": "iPhone 17 Pro",
            "Product Version": "26.1",
            "Last Backup Date": Date(timeIntervalSince1970: 1_700_000_000),
        ]
        try (PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0))
            .write(to: backup.appending(path: "Info.plist"))
        try (PropertyListSerialization.data(fromPropertyList: ["IsEncrypted": true], format: .xml, options: 0))
            .write(to: backup.appending(path: "Manifest.plist"))

        var crowded: [CrowdedFolder] = []
        let items = await Installers.backups(
            in: directory.url.appending(path: "Backup", directoryHint: .isDirectory),
            measure: LeftoverScanner.walk, crowded: &crowded
        )
        let item = try #require(items.first)

        #expect(item.name == "Zoë's iPhone")
        #expect(item.notes == [.name("iPhone 17 Pro"), .name("iOS 26.1"), .encrypted])

        // An iPad runs iPadOS, which its model code says.
        let tablet = try directory.directory("Backup/00008112-00AB")
        try (PropertyListSerialization.data(fromPropertyList: ["Product Type": "iPad13,4", "Product Version": "26.1"], format: .xml, options: 0))
            .write(to: tablet.appending(path: "Info.plist"))
        let tablets = await Installers.backups(
            in: directory.url.appending(path: "Backup", directoryHint: .isDirectory),
            measure: LeftoverScanner.walk, crowded: &crowded
        )
        #expect(tablets.first { $0.url.lastPathComponent == "00008112-00AB" }?.notes == [.name("iPad13,4"), .name("iPadOS 26.1")])
        #expect(item.date == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(item.isReadOnly)
        #expect(item.kind == .deviceBackup)
    }

    @Test func aBackupWhoseInfoIsTooBigToReadIsNamedFromItsManifest() async throws {
        let directory = try TemporaryDirectory()
        let backup = try directory.directory("Backup/00008140-000A1B2C3D4E5F60")
        let icon = Data(repeating: 0x89, count: 60_000)
        let applications = Dictionary(uniqueKeysWithValues: (0..<160).map { index in
            ("org.example.app\(index)", ["PlaceholderIcon": icon, "iTunesMetadata": icon] as [String: Any])
        })
        let info: [String: Any] = [
            "Applications": applications,
            "Device Name": "Ana’s iPhone",
            "Product Name": "iPhone 16 Pro",
            "Product Type": "iPhone17,1",
            "Product Version": "26.1",
            "Last Backup Date": Date(timeIntervalSince1970: 1_800_000_000),
        ]
        let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try #require(infoData.count > BoundedRead.maximumBytes)
        try infoData.write(to: backup.appending(path: "Info.plist"))
        let manifest: [String: Any] = [
            "Lockdown": ["DeviceName": "Ana’s iPhone", "ProductType": "iPhone17,1", "ProductVersion": "26.1"],
            "Date": Date(timeIntervalSince1970: 1_800_000_000),
            "IsEncrypted": false,
        ]
        try (PropertyListSerialization.data(fromPropertyList: manifest, format: .binary, options: 0))
            .write(to: backup.appending(path: "Manifest.plist"))

        var crowded: [CrowdedFolder] = []
        let items = await Installers.backups(
            in: directory.url.appending(path: "Backup", directoryHint: .isDirectory),
            measure: LeftoverScanner.walk, crowded: &crowded
        )
        let item = try #require(items.first)

        #expect(item.name == "Ana’s iPhone")
        #expect(item.notes == [.name("iPhone17,1"), .name("iOS 26.1")])
        #expect(item.date == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func honorsExclusionsAndTheSizeFloor() async throws {
        let directory = try TemporaryDirectory()
        let installer = try directory.file("Downloads/Thing-1.dmg", bytes: 400_000)
        try directory.directory("Applications")

        let kept = await Installers.scan(
            installedApps: [],
            home: directory.url,
            root: directory.url,
            exclusions: Exclusions(paths: [installer]),
            minimumSize: 100_000
        )
        #expect(kept.items.isEmpty)

        let tooSmall = await Installers.scan(
            installedApps: [],
            home: directory.url,
            root: directory.url,
            minimumSize: 1_000_000
        )
        #expect(tooSmall.items.isEmpty)
    }

    /// `/Library/Updates` belongs to Software Update, and a backup is never Peel's to move.
    @Test func theGuardRefusesStagedSystemUpdates() throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url,
            rootDirectory: directory.url.appending(path: "root")
        )
        let guardian = RemovalGuard(environment: environment)

        #expect(!guardian.allowsRemoval(of: URL(filePath: "/Library/Updates")))
        #expect(!guardian.allowsRemoval(of: URL(filePath: "/Library/Updates/Rosetta")))
        #expect(!guardian.allowsRemoval(of: directory.url.appending(path: "Library/Application Support/MobileSync/Backup/00008030")))
        #expect(guardian.allowsRemoval(of: directory.url.appending(path: "Downloads/Thing-1.dmg")))
    }

    @Test func matchesAnInstallerOnlyToANameThatMeansSomething() {
        let apps = [app("Setup", bundleIdentifier: "com.example.setup"), app("Bear", bundleIdentifier: "net.shinyfrog.bear")]

        #expect(Installers.installedApp(for: URL(filePath: "/x/Bear-2.4.dmg"), in: apps)?.name == "Bear")
        #expect(Installers.installedApp(for: URL(filePath: "/x/Setup-1.0.dmg"), in: apps) == nil)
        #expect(Installers.installedApp(for: URL(filePath: "/x/Unrelated.dmg"), in: apps) == nil)
    }

    @Test func matchesAnInstallerToANameOfTwoIdeograms() {
        let apps = [app("抖音", bundleIdentifier: "org.example.douyin")]

        #expect(Installers.installedApp(for: URL(filePath: "/x/抖音-2.4.dmg"), in: apps)?.name == "抖音")
        #expect(Installers.installedApp(for: URL(filePath: "/x/抖音极速版.dmg"), in: apps) == nil)
    }

    /// "Already installed" is what makes someone delete their only copy, so it is the name before the version
    /// that has to match, not any name the file name begins with.
    @Test func doesNotCallAnotherProductsInstallerTheInstalledApp() {
        let apps = [app("Xcode", bundleIdentifier: "com.apple.dt.Xcode"), app("Arc", bundleIdentifier: "company.thebrowser.Browser")]

        #expect(Installers.installedApp(for: URL(filePath: "/x/Xcodes-1.4.dmg"), in: apps) == nil)
        #expect(Installers.installedApp(for: URL(filePath: "/x/Archiver-4.dmg"), in: apps) == nil)
        // The same name, written the ways installers write it.
        #expect(Installers.installedApp(for: URL(filePath: "/x/Xcode.dmg"), in: apps)?.name == "Xcode")
        #expect(Installers.installedApp(for: URL(filePath: "/x/Xcode_26.1.xip"), in: apps)?.name == "Xcode")
        #expect(Installers.installedApp(for: URL(filePath: "/x/Xcode 26.dmg"), in: apps)?.name == "Xcode")
        #expect(Installers.installedApp(for: URL(filePath: "/x/Arc-arm64.dmg"), in: apps)?.name == "Arc")
        #expect(Installers.installedApp(for: URL(filePath: "/x/Arc universal.dmg"), in: apps)?.name == "Arc")

        // Other people's products whose names begin with an installed app's.
        let others = [app("Bear", bundleIdentifier: "net.shinyfrog.bear"), app("Signal", bundleIdentifier: "org.whispersystems.signal"), app("Notion", bundleIdentifier: "notion.id")]
        #expect(Installers.installedApp(for: URL(filePath: "/x/Bearable-1.2.dmg"), in: others) == nil)
        #expect(Installers.installedApp(for: URL(filePath: "/x/SignalRGB.dmg"), in: others) == nil)
        #expect(Installers.installedApp(for: URL(filePath: "/x/Notion Calendar.dmg"), in: others) == nil)
        #expect(Installers.installedApp(for: URL(filePath: "/x/Notion-2.3.dmg"), in: others)?.name == "Notion")
    }

    /// A word that only begins like one an installer adds is another word: `Macros` is not `mac`.
    @Test func aWordAfterTheNameCountsOnlyWhole() {
        let apps = [
            app("Alfred", bundleIdentifier: "com.runningwithcrayons.Alfred"),
            app("Figma", bundleIdentifier: "com.figma.Desktop"),
        ]

        #expect(Installers.installedApp(for: URL(filePath: "/x/Alfred-Macros-Pack.dmg"), in: apps) == nil)
        #expect(Installers.installedApp(for: URL(filePath: "/x/Figma-Fullscreen-Helper.dmg"), in: apps) == nil)
        #expect(Installers.installedApp(for: URL(filePath: "/x/Alfred_5.5.1_2273.dmg"), in: apps)?.name == "Alfred")
        #expect(Installers.installedApp(for: URL(filePath: "/x/Figma-mac-x86_64.dmg"), in: apps)?.name == "Figma")
        #expect(Installers.installedApp(for: URL(filePath: "/x/FigmaSetup.dmg"), in: apps)?.name == "Figma")
        #expect(Installers.installedApp(for: URL(filePath: "/x/Figma-v124.dmg"), in: apps)?.name == "Figma")
    }
}
