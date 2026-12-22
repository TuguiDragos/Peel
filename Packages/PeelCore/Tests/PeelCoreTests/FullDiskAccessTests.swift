import Darwin
import Foundation
@testable import PeelCore
import Testing

struct FullDiskAccessTests {
    @Test func tellsAFolderClosedByItsPermissionsFromOneMacOSKeepsPrivate() throws {
        let directory = try TemporaryDirectory()
        let closed = try directory.directory("Closed")
        let path = closed.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }

        #expect(FullDiskAccess.whyUnlistable(closed) == .permissions)
        #expect(FullDiskAccess.whyUnlistable(directory.url) == nil)
        #expect(FullDiskAccess.Refusal(error: EPERM) == .privacy)
    }

    @Test func wouldOpenAFolderMacOSKeepsClosedOnlyWhileItMayBeMissing() {
        let closed = URL(filePath: "/nowhere/Closed")
        let open = URL(filePath: "/")

        for (access, opens) in [(AccessState.missing, true), (.unknown, true), (.granted, false)] {
            let listing = FullDiskAccess.keeping([closed], closedWith: access)
            #expect(FullDiskAccess.wouldOpen(anyOf: [open, closed], listing: listing) == opens, "\(access)")
        }
        var asked: [URL] = []
        #expect(!FullDiskAccess.wouldOpen(anyOf: [open]) { asked.append($0); return nil })
        #expect(asked == [open], "a scan that read everything went on to look for the access")
    }

    @Test(.permissionsHold) func everyScanAsksForFullDiskAccessOnlyWhileItMayBeMissing() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: try directory.directory("root"))
        let logs = try directory.directory("home/Library/Logs")
        let plugIns = try directory.directory("home/Library/Audio/Plug-Ins/VST3")
        let apps = try directory.directory("home/Apps")
        let work = try directory.directory("home/Work")
        let project = try directory.directory("home/Work/Project")
        let cloud = try directory.directory("home/Library/Mobile Documents")
        let container = try directory.directory("home/Library/Containers/org.example.tunewell/Data/Library")
        try directory.file("home/Library/Containers/org.example.tunewell/Data/Documents/notes.txt")
        let downloads = try directory.directory("home/Downloads")
        let closed = [logs, plugIns, apps, project, cloud, container, downloads]
        for folder in closed { chmod(folder.path(percentEncoded: false), 0) }
        defer { for folder in closed { chmod(folder.path(percentEncoded: false), 0o755) } }
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Tunewell.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.tunewell", name: "Tunewell"
        )
        let area = SpaceItem(
            id: "logs", category: .library, urls: [logs], size: SizeTotal(known: 0, isComplete: false), handling: .trash
        )

        let scans: [(name: String, asks: () async throws -> Bool)] = [
            ("apps", { await AppCatalog.scan(in: [apps]).needsFullDiskAccess }),
            ("Intel", {
                await IntelInspector.scan(installedApps: [], environment: environment).needsFullDiskAccess
            }),
            ("projects", { await ProjectArtifacts.scan(roots: [work]).needsFullDiskAccess }),
            ("duplicates", {
                try await DuplicateFinder(homeDirectory: home).scan(.everySize(in: [work])).needsFullDiskAccess
            }),
            ("leftovers", {
                await LeftoverScanner(environment: environment).scan(app, installedApps: [app]).needsFullDiskAccess
            }),
            ("orphans", {
                await OrphanScanner(environment: environment) { _ in false }.scan(installedApps: [app])
                    .needsFullDiskAccess
            }),
            ("plug-ins", { await Plugins.scan(environment: environment).needsFullDiskAccess }),
            ("Space", {
                let report = await SpaceInventory.scan(in: environment, minimumSize: 1)
                #expect(report.staysClosedWithFullDiskAccess != report.needsFullDiskAccess)
                return report.needsFullDiskAccess
            }),
            ("a Space area", {
                await SpaceRemoval.plan(for: area, environment: environment).needsFullDiskAccess
            }),
            ("installers", {
                await Installers.scan(installedApps: [], home: home, root: environment.rootDirectory)
                    .needsFullDiskAccess
            }),
            ("a reset", {
                let reset = await AppReset.prepare(app, installedApps: [app], environment: environment)
                #expect(reset.staysClosedWithFullDiskAccess != reset.needsFullDiskAccess)
                return reset.needsFullDiskAccess
            }),
            ("iCloud Drive", { await CloudStorage.downloaded(home: home).needsFullDiskAccess }),
        ]
        for access in [AccessState.missing, .granted] {
            try await FullDiskAccess.$listing.withValue(FullDiskAccess.keeping(closed, closedWith: access)) {
                for (name, asks) in scans {
                    let asked = try await asks()
                    #expect(asked == (access == .missing), "\(name), \(access)")
                }
            }
        }
    }

    /// macOS 27.3 no longer supports the address of macOS 12 and earlier.
    @Test func opensTheAddressTheSDKGivesForTheFullDiskAccessPane() throws {
        let sdk = try #require(DocumentationTests.sdk())
        let header = try String(contentsOfFile: "\(sdk)/usr/include/EndpointSecurity/ESClient.h", encoding: .utf8)
        let line = try #require(header.split(separator: "\n").first { $0.contains("(macOS 13 and later)") })
        let address = try #require(line.firstMatch(of: /`([^`]+Privacy_AllFiles)`/)?.output.1)

        #expect(FullDiskAccess.settingsURL.absoluteString == address)
    }
}
