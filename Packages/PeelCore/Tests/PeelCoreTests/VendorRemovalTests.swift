import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

struct VendorRemovalTests {
    private func app(
        in directory: borrowing TemporaryDirectory,
        path: String,
        name: String,
        identifier: String = "com.example.app"
    ) -> InstalledApp {
        InstalledApp(
            url: directory.url.appending(path: path, directoryHint: .isDirectory),
            bundleIdentifier: identifier,
            name: name
        )
    }

    private func folders(in home: URL) async -> [URL] {
        await AppCatalog.directories(in: SearchEnvironment(homeDirectory: home, rootDirectory: home))
    }

    @Test func anUninstallerNamedForTheAppButSignedByNobodyIsNotTheMakers() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Applications")
        try directory.file("Applications/Owner.app/Contents/Info.plist")
        try directory.file("Applications/Uninstall Owner.app/Contents/Info.plist")
        let owner = InstalledApp(
            url: folder.appending(path: "Owner.app"), bundleIdentifier: "com.example.owner", name: "Owner",
            teamIdentifier: "ABCDE12345"
        )

        #expect(await VendorRemoval.uninstaller(
            for: owner, applicationsFolders: [folder], isTheMakers: VendorRemoval.isSignedByTheSameTeam
        ) == nil)
    }

    private static let fileMerge = "/Applications/Xcode.app/Contents/Applications/FileMerge.app"

    @Test(.enabled(if: FileManager.default.fileExists(atPath: fileMerge)))
    func anUninstallerSignedByTheAppsTeamIsTheMakers() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Applications")
        try directory.file("Applications/Owner.app/Contents/Info.plist")
        try FileManager.default.copyItem(
            at: URL(filePath: Self.fileMerge), to: folder.appending(path: "Uninstall Owner.app")
        )
        func owner(team: String) -> InstalledApp {
            InstalledApp(
                url: folder.appending(path: "Owner.app"), bundleIdentifier: "com.example.owner", name: "Owner",
                teamIdentifier: team
            )
        }

        func found(for team: String) async -> URL? {
            await VendorRemoval.uninstaller(
                for: owner(team: team), applicationsFolders: [folder], isTheMakers: VendorRemoval.isSignedByTheSameTeam
            )
        }
        #expect(await found(for: "59GAB85EFG") != nil)
        #expect(await found(for: "ABCDE12345") == nil)
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: fileMerge)))
    func anUninstallerOfTheAppsTeamThatChangedAfterItWasSignedIsNotOffered() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Applications")
        try directory.file("Applications/Owner.app/Contents/Info.plist")
        let uninstaller = folder.appending(path: "Uninstall Owner.app")
        try FileManager.default.copyItem(at: URL(filePath: Self.fileMerge), to: uninstaller)
        let owner = InstalledApp(
            url: folder.appending(path: "Owner.app"), bundleIdentifier: "com.example.owner", name: "Owner",
            teamIdentifier: "59GAB85EFG"
        )
        func found() async -> URL? {
            await VendorRemoval.uninstaller(
                for: owner, applicationsFolders: [folder], isTheMakers: VendorRemoval.isVouchedFor
            )
        }
        #expect(await found() != nil)

        let resources = uninstaller.appending(path: "Contents/Resources", directoryHint: .isDirectory)
        let resource = try #require(try FileManager.default.contentsOfDirectory(atPath: resources.path).sorted().first {
            !$0.hasSuffix(".lproj") && !$0.hasSuffix(".car")
        })
        let handle = try FileHandle(forWritingTo: resources.appending(path: resource))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0]))
        try handle.close()

        try #require(CodeSignature.teamIdentifier(at: uninstaller) == "59GAB85EFG")
        try #require(!CodeSignature.sealHolds(at: uninstaller))
        #expect(await found() == nil)
    }

    @Test func anUninstallerWhoseSealIsNotReadInTimeIsNotOffered() async {
        let released = DispatchSemaphore(value: 0)
        defer { released.signal() }
        let owner = InstalledApp(
            url: URL(filePath: "/Applications/Owner.app"), bundleIdentifier: "com.example.owner", name: "Owner",
            teamIdentifier: "ABCDE12345"
        )

        let vouched = await VendorRemoval.isVouchedFor(
            URL(filePath: "/Applications/Uninstall Owner.app"), as: owner, within: 0.2
        ) { _, _ in
            released.wait()
            return true
        }

        #expect(!vouched)
    }

    @Test func findsAnUninstallerShippedWithTheApp() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Suite/Example.app/Contents/Resources/Uninstall Example.app")
        let example = app(in: directory, path: "Suite/Example.app", name: "Example")

        let uninstaller = try #require(
            await VendorRemoval.namedUninstaller(for: example, applicationsFolders: await folders(in: directory.url))
        )
        #expect(uninstaller.lastPathComponent == "Uninstall Example.app")
    }

    @Test func anAppLeftToItsMakerIsOfferedNoOtherUninstaller() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/ESET Endpoint Security.app")
        try directory.directory("Applications/ESET Endpoint Security.app/Contents/Helpers/Uninstaller.app")
        func app(team: String, identifier: String) -> InstalledApp {
            InstalledApp(
                url: bundle, bundleIdentifier: identifier, name: "ESET Endpoint Security", teamIdentifier: team
            )
        }
        let eset = app(team: "P8DQRXPVLP", identifier: "com.eset.ees")
        let other = app(team: "ABCDE12345", identifier: "com.example.app")

        #expect(eset.removedElsewhere != nil)
        #expect(await VendorRemoval.namedUninstaller(for: eset, applicationsFolders: []) == nil)
        #expect(other.removedElsewhere == nil)
        let offered = await VendorRemoval.namedUninstaller(for: other, applicationsFolders: [])
        #expect(offered?.lastPathComponent == "Uninstaller.app")
    }

    @Test func findsAnUninstallerNextToTheApp() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Suite/Example.app")
        try directory.directory("Suite/Example Uninstaller.app")
        let example = app(in: directory, path: "Suite/Example.app", name: "Example")

        let applications = await folders(in: directory.url)
        let uninstaller = await VendorRemoval.namedUninstaller(for: example, applicationsFolders: applications)
        #expect(uninstaller?.lastPathComponent == "Example Uninstaller.app")
    }

    @Test func ignoresUnrelatedAppsNextToIt() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Suite/Example.app")
        try directory.directory("Suite/Helper.app")
        let example = app(in: directory, path: "Suite/Example.app", name: "Example")

        let applications = await folders(in: directory.url)
        #expect(await VendorRemoval.namedUninstaller(for: example, applicationsFolders: applications) == nil)
        #expect(!VendorRemoval.isUninstallerName("Helper.app", app: example))
        #expect(VendorRemoval.isUninstallerName("Uninstall.app", app: example))
    }

    /// Another product's uninstaller is never this app's, whether it sits at the top of an Applications folder
    /// or in a vendor's folder. A folder URL ends in a slash, and `isApplicationsFolder` still has to
    /// recognize it.
    @Test func anotherProductsUninstallerIsNotThisApps() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Applications/Example.app")
        try directory.directory("Applications/Uninstall Pulse Secure.app")
        try directory.directory("Applications/Other Product Uninstaller.app")
        try directory.directory("Suite/Example.app")
        try directory.directory("Suite/Uninstall Other Product.app")

        let applications = await folders(in: directory.url)
        let inApplications = app(in: directory, path: "Applications/Example.app", name: "Example")
        let inSuite = app(in: directory, path: "Suite/Example.app", name: "Example")

        #expect(VendorRemoval.isApplicationsFolder(URL(filePath: "/Applications/Example.app").deletingLastPathComponent()))
        #expect(await VendorRemoval.namedUninstaller(for: inApplications, applicationsFolders: applications) == nil)
        #expect(
            await VendorRemoval.namedUninstaller(for: inSuite, applicationsFolders: applications) == nil,
            "a vendor's folder holds its other products too"
        )
    }

    @Test func aSiblingProductsUninstallerIsNotThisAppsEvenWhenItsNameHoldsThisOne() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Acme/Acme.app")
        try directory.directory("Acme/Acme Pro.app")
        try directory.directory("Acme/Uninstall Acme Pro.app")

        let applications = await folders(in: directory.url)
        let acme = app(in: directory, path: "Acme/Acme.app", name: "Acme")
        let acmePro = app(in: directory, path: "Acme/Acme Pro.app", name: "Acme Pro")

        #expect(await VendorRemoval.namedUninstaller(for: acme, applicationsFolders: applications) == nil)
        #expect(
            await VendorRemoval.namedUninstaller(for: acmePro, applicationsFolders: applications)?.lastPathComponent
                == "Uninstall Acme Pro.app"
        )
    }

    @Test func findsTheUninstallerNamedForTheFolderAnAppSharesWithItsProduct() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Applications/TurboVNC/TurboVNC Viewer.app")
        try directory.directory("Applications/TurboVNC/TurboVNC Viewer (Listen Mode).app")
        try directory.directory("Applications/TurboVNC/Uninstall TurboVNC.app")
        try directory.directory("Applications/Tools/Notes.app")
        try directory.directory("Applications/Tools/Uninstall Tools.app")
        let viewer = app(in: directory, path: "Applications/TurboVNC/TurboVNC Viewer.app", name: "TurboVNC Viewer")
        let listener = app(
            in: directory, path: "Applications/TurboVNC/TurboVNC Viewer (Listen Mode).app",
            name: "TurboVNC Viewer (Listen Mode)"
        )
        let notes = app(in: directory, path: "Applications/Tools/Notes.app", name: "Notes")
        let applications = await folders(in: directory.url)

        #expect(await VendorRemoval.namedUninstaller(for: viewer, applicationsFolders: applications)?
            .lastPathComponent == "Uninstall TurboVNC.app")
        #expect(await VendorRemoval.namedUninstaller(for: listener, applicationsFolders: applications)?
            .lastPathComponent == "Uninstall TurboVNC.app")
        #expect(await VendorRemoval.namedUninstaller(for: notes, applicationsFolders: applications) == nil)
    }

    @Test func findsAnUninstallerWithoutAName() async throws {
        let directory = try TemporaryDirectory()
        let applications = directory.url.appending(path: "Applications", directoryHint: .isDirectory)
        try directory.directory("Applications/krisp.app")
        try directory.directory("Applications/Utilities/krisp/Uninstaller.app")
        try directory.directory("Applications/Notes.app")
        try directory.directory("Applications/Utilities/Other/Uninstaller.app")
        let krisp = app(in: directory, path: "Applications/krisp.app", name: "krisp")
        let notes = app(in: directory, path: "Applications/Notes.app", name: "Notes")

        #expect(await VendorRemoval.namedUninstaller(for: krisp, applicationsFolders: [applications])?
            .lastPathComponent == "Uninstaller.app")
        #expect(await VendorRemoval.namedUninstaller(for: notes, applicationsFolders: [applications]) == nil)
    }

    /// In Homebrew's casks, an uninstaller app sits inside the bundle, beside it, at the top of `/Applications`
    /// (Chrome Remote Desktop Host Uninstaller), or in a maker's folder in Utilities (Adobe Installers). The
    /// last two hold every maker's uninstallers, so there the name must be the app's own name with only
    /// "Uninstall" or "Uninstaller" added.
    @Test func findsAnUninstallerThatNamesTheAppWhereEveryMakerKeepsTheirs() async throws {
        let directory = try TemporaryDirectory()
        let applications = directory.url.appending(path: "Applications", directoryHint: .isDirectory)
        try directory.directory("Applications/Chrome Remote Desktop Host.app")
        try directory.directory("Applications/Chrome Remote Desktop Host Uninstaller.app")
        try directory.directory("Applications/Adobe Photoshop 2025/Adobe Photoshop 2025.app")
        try directory.directory("Applications/Utilities/Adobe Installers/Uninstall Adobe Photoshop 2025.app")
        try directory.directory("Applications/Photos.app")
        try directory.directory("Applications/Uninstall Photoshop.app")

        let chrome = app(in: directory, path: "Applications/Chrome Remote Desktop Host.app", name: "Chrome Remote Desktop Host")
        let photoshop = app(in: directory, path: "Applications/Adobe Photoshop 2025/Adobe Photoshop 2025.app", name: "Adobe Photoshop 2025")
        let photos = app(in: directory, path: "Applications/Photos.app", name: "Photos")

        #expect(await VendorRemoval.namedUninstaller(for: chrome, applicationsFolders: [applications])?
            .lastPathComponent == "Chrome Remote Desktop Host Uninstaller.app")
        #expect(
            await VendorRemoval.namedUninstaller(for: photoshop, applicationsFolders: [applications])?.lastPathComponent
                == "Uninstall Adobe Photoshop 2025.app"
        )
        #expect(await VendorRemoval.namedUninstaller(for: photos, applicationsFolders: [applications]) == nil, "Photoshop's uninstaller names more than Photos")
    }

    /// A folder the person chose for apps holds every maker's apps, as an Applications folder does, whatever it is
    /// called.
    @Test func aFolderChosenForAppsIsReadLikeAnApplicationsFolder() async throws {
        let directory = try TemporaryDirectory()
        let chosen = ["Studio Apps", "Tools"].map { directory.url.appending(path: $0, directoryHint: .isDirectory) }
        try directory.directory("Studio Apps/Studio.app")
        try directory.directory("Studio Apps/Uninstall Studio One.app")
        try directory.directory("Tools/Studio.app")
        try directory.directory("Tools/Uninstall Studio One.app")
        try directory.directory("Tools/Studio Uninstaller.app")
        let inStudioApps = app(in: directory, path: "Studio Apps/Studio.app", name: "Studio")
        let inTools = app(in: directory, path: "Tools/Studio.app", name: "Studio")

        #expect(await VendorRemoval.namedUninstaller(for: inStudioApps, applicationsFolders: [chosen[0]]) == nil)
        let named = await VendorRemoval.namedUninstaller(for: inTools, applicationsFolders: chosen)
        #expect(named?.lastPathComponent == "Studio Uninstaller.app")
    }

    @Test func showsOnlyFilesAPackagePutOutsideTheApp() throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/Example.app")
        try directory.file("Applications/Example.app/Contents/MacOS/Example")
        let tool = try directory.file("usr/local/bin/example")
        let shared = try directory.file("Library/Application Support/Shared/config.plist")
        let folder = try directory.directory("Library/Application Support/Example")

        let example = InstalledApp(url: bundle, bundleIdentifier: "com.example.app", name: "Example")
        let receipt = PackageReceipt(
            identifier: "com.example.app.pkg",
            version: "1.0",
            installDate: nil,
            volume: directory.url,
            items: [
                PackageReceipt.Item(url: bundle, size: 10, requiresPrivileges: false),
                PackageReceipt.Item(url: tool, size: 20, requiresPrivileges: true),
                PackageReceipt.Item(url: shared, size: 30, requiresPrivileges: false),
                PackageReceipt.Item(url: folder, size: 40, requiresPrivileges: false),
            ]
        )
        let other = PackageReceipt(
            identifier: "com.other.pkg",
            version: nil,
            installDate: nil,
            volume: directory.url,
            items: [PackageReceipt.Item(url: shared, size: 30, requiresPrivileges: false)]
        )

        let files = VendorRemoval.filesOutsideBundle(of: receipt, app: example, otherReceipts: [receipt, other])
        // The support folder counts: it is the most common thing a package leaves outside the app. Without it,
        // the list would suggest that everything the package installed lives inside the app.
        #expect(Set(files.map(\.url)) == [folder, tool])
    }

    /// The catalog writes an app's URL with a trailing slash, while a receipt's items are plain paths, so the two
    /// are compared as paths: the bundle is never among what the package put outside it, and neither is anything
    /// inside it, nor a file another receipt names in another spelling.
    @Test func comparesAReceiptWithTheAppAsPaths() throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/Example.app")
        try directory.file("Applications/Example.app/Contents/MacOS/Example")
        let tool = try directory.file("usr/local/bin/example")
        let plain = { (url: URL) in URL(filePath: url.path(percentEncoded: false).removingSuffix("/")) }

        let example = InstalledApp(
            url: URL(filePath: bundle.path(percentEncoded: false), directoryHint: .isDirectory),
            bundleIdentifier: "com.example.app",
            name: "Example"
        )
        let receipt = PackageReceipt(
            identifier: "com.example.app.pkg",
            version: "1.0",
            installDate: nil,
            volume: directory.url,
            items: [
                PackageReceipt.Item(url: plain(bundle), size: 10, requiresPrivileges: false),
                PackageReceipt.Item(url: plain(bundle).appending(path: "Contents/MacOS/Example"), size: 5, requiresPrivileges: false),
                PackageReceipt.Item(url: plain(tool), size: 20, requiresPrivileges: true),
            ]
        )

        let files = VendorRemoval.filesOutsideBundle(of: receipt, app: example, otherReceipts: [receipt])

        #expect(files.map(\.url) == [plain(tool)], "the app's own bundle was listed as outside it")
    }

    @Test func opensAnUninstallerOnlyWhileItsTeamSignedItAndItsWholeSealHolds() {
        let uninstaller = URL(filePath: "/Applications/Example Uninstaller.app", directoryHint: .isDirectory)
        // A test can't make an uninstaller signed with a Developer ID, so the team and the seal are stood in for.
        func opening(team: String?, sealHolds: Bool, given: String? = "ABCDE12345") -> VendorRemoval.Opening {
            VendorRemoval.opening(
                uninstaller, signedBy: given, isGone: { _ in false }, teamOf: { _ in team },
                sealHolds: { _ in sealHolds }
            )
        }

        #expect(opening(team: "ABCDE12345", sealHolds: true) == .allowed)
        #expect(opening(team: "ABCDE12345", sealHolds: false) == .notVouchedFor)
        #expect(opening(team: "FGHIJ67890", sealHolds: true) == .notVouchedFor)
        #expect(opening(team: nil, sealHolds: true, given: nil) == .notVouchedFor)
    }

    @Test func anUninstallerThatLeftIsGoneRatherThanChanged() async throws {
        let folder = try TemporaryDirectory()
        let uninstaller = folder.url.appending(path: "Example Uninstaller.app", directoryHint: .isDirectory)

        #expect(await VendorRemoval.opening(uninstaller, signedBy: "ABCDE12345") == .gone)
    }
}

private extension VendorRemoval {
    /// The uninstaller the name rules find, whoever signed it: a signature with a given team can't be made on demand.
    static func namedUninstaller(for app: InstalledApp, applicationsFolders: [URL]) async -> URL? {
        await uninstaller(for: app, applicationsFolders: applicationsFolders, isTheMakers: { _, _ in true })
    }
}
