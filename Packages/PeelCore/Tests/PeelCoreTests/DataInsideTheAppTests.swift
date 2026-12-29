import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import Testing

struct DataInsideTheAppTests {
    private static let multiMC = "org.multimc.MultiMC"
    private static let atLauncher = "com.atlauncher.App"
    private static let ryujinx = "org.ryujinx.Ryujinx"
    private static let blender = "org.blenderfoundation.blender"

    private func folder(
        of identifier: String?, holding files: [String], in directory: borrowing TemporaryDirectory
    ) throws -> String? {
        let app = try directory.directory("Applications/Example.app")
        for file in files {
            try directory.file("Applications/Example.app/" + file)
        }
        return DataInsideTheApp.of(InstalledApp(url: app, bundleIdentifier: identifier, name: "Example"))?.folder
    }

    @Test(arguments: [
        (multiMC, "Data/instances/Vanilla/instance.cfg", "Data"),
        ("org.multimc.MultiMC5", "Contents/MacOS/instances/Vanilla/instance.cfg", "Contents/MacOS/instances"),
        (atLauncher, "Contents/Java/instances/Vanilla/instance.json", "Contents/Java"),
        (atLauncher, "Contents/Java/servers/Friends/server.json", "Contents/Java"),
        (ryujinx, "Contents/MacOS/portable/Config.json", "Contents/MacOS/portable"),
        (blender, "Contents/Resources/portable/config/userpref.blend", "Contents/Resources/portable"),
    ])
    func namesTheFolderInsideTheAppThatHoldsWhatIsThePersons(identifier: String, file: String, folder: String) throws {
        let directory = try TemporaryDirectory()
        #expect(try self.folder(of: identifier, holding: [file], in: directory) == folder)
    }

    @Test(arguments: [
        (multiMC, "Data/instances/_LAUNCHER_TEMP/leftover.zip"), (multiMC, "Data/multimc.cfg"),
        (atLauncher, "Contents/Java/ATLauncher.jar"), (atLauncher, "Contents/Java/instances/Vanilla/instance.cfg"),
        (ryujinx, "Contents/MacOS/portable/.DS_Store"), (ryujinx, "Contents/MacOS/Ryujinx"),
        (blender, "Contents/Resources/5.3/scripts/startup/bl_ui.py"),
        ("org.example.other", "Data/instances/Vanilla/instance.cfg"),
    ])
    func saysNothingOfAnAppThatHoldsNothingOfThePersons(identifier: String, file: String) throws {
        let directory = try TemporaryDirectory()
        #expect(try folder(of: identifier, holding: [file], in: directory) == nil)
    }

    @Test func aFolderKeptElsewhereThroughALinkStaysWhereItIs() throws {
        let directory = try TemporaryDirectory()
        try directory.file("Elsewhere/instances/Vanilla/instance.cfg")
        let app = try directory.directory("Applications/Example.app")
        try FileManager.default.createSymbolicLink(
            at: app.appending(path: "Data"), withDestinationURL: directory.url.appending(path: "Elsewhere")
        )

        #expect(try folder(of: Self.multiMC, holding: [], in: directory) == nil)
    }

    @Test(.permissionsHold) func aFolderThatCannotBeListedIsNotTakenForAnEmptyOne() throws {
        let directory = try TemporaryDirectory()
        let instances = try directory.directory("Applications/Example.app/Data/instances")
        try directory.setPermissions(0o000, of: instances)
        defer { try? directory.setPermissions(0o755, of: instances) }

        #expect(try folder(of: Self.multiMC, holding: [], in: directory) == "Data")
    }

    @Test func anUninstallSaysHowToKeepItOnlyWhenTheAppGoes() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url
        )
        _ = try folder(of: Self.multiMC, holding: ["Data/instances/Vanilla/instance.cfg"], in: directory)
        let app = InstalledApp(
            url: directory.url.appending(path: "Applications/Example.app"), bundleIdentifier: Self.multiMC, name: "MultiMC"
        )

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)

        let data = try #require(plan.dataInsideTheApp(moving: [app.url]))
        #expect(data.folder == "Data" && plan.warns(moving: [app.url]))
        #expect(plan.suggestedSelection(canUseHelper: false).contains(app.url), "the person asked for it to go")
        let files: Set = [directory.url.appending(path: "home/Library/Caches/org.multimc.MultiMC")]
        #expect(plan.dataInsideTheApp(moving: files) == nil && !plan.warns(moving: files))
        let said = UninstallCommand.warnings(
            moving: [app.url], of: app, uninstallsItself: nil, leftInTheSystem: nil, commandToRunFirst: nil,
            dataInsideTheApp: data, resettingPrivacy: false
        )
        #expect(said == [
            "MultiMC keeps your data inside the app itself, so it goes to the Trash too. To keep it, copy \(Output.path(data.url)) somewhere else first.",
        ])
    }

    @Test func aReceiptNamesItForTheAppItsPackagePutInPlace() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        try directory.file(
            "Applications/MultiMC.app/Contents/Info.plist",
            contents: PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": Self.multiMC, "CFBundleName": "MultiMC"], format: .xml, options: 0
            )
        )
        try directory.file("Applications/MultiMC.app/Data/instances/Vanilla/instance.cfg")
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["volume": volume.path(percentEncoded: false), "install-location": "/"], format: .xml, options: 0
        )
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages("org.example.multimc")
            case "--pkg-info-plist": String(data: info, encoding: .utf8)
            case "--files": "Applications/MultiMC.app"
            default: nil
            }
        }

        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: pkgutil,
            environment: SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume),
            systemExtensions: { [] }
        )

        #expect(scan.receipts.flatMap(\.items).map(\.dataInsideTheApp?.folder) == ["Data"])
    }

    /// Homebrew backs the app up in its Caskroom, then deletes the backup, at an uninstall and at an upgrade.
    @Test func aCaskNamesItForTheAppItInstalled() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url
        )
        _ = try folder(of: Self.blender, holding: ["Contents/Resources/portable/config/userpref.blend"], in: directory)
        let app = InstalledApp(
            url: directory.url.appending(path: "Applications/Example.app"), bundleIdentifier: Self.blender, name: "Blender"
        )
        let cask = HomebrewPackage(name: "blender", kind: .cask, appTargets: ["/Applications/Example.app"])
        let other = HomebrewPackage(name: "other", kind: .cask, appTargets: ["/Applications/Other.app"])

        let kept = [DataInsideTheApp(app: app.url, appName: "Blender", folder: "Contents/Resources/portable")]
        #expect(await LeftByHomebrew.of(cask, apps: [app], environment: environment).dataInsideItsApps == kept)
        #expect(await LeftByHomebrew.of(other, apps: [app], environment: environment).dataInsideItsApps.isEmpty)
        #expect(await DataInsideTheApp.of([other, cask], apps: [app], environment: environment) == kept)
    }
}
