import Foundation
@testable import PeelCore
import Testing

struct HomebrewReceiptTests {
    private let json = """
        {"formulae": [], "casks": [
          {"token": "example", "installed": "1.0", "version": "1.0",
           "artifacts": [{"app": ["Example.app"], "target": "/Applications/Example.app"}]},
          {"token": "other", "version": "2.0"}
        ]}
        """

    @Test func anInstalledCaskKnowsItsFolderInTheCaskroom() throws {
        let caskroom = URL(filePath: "/opt/homebrew/Caskroom", directoryHint: .isDirectory)

        let casks = try #require(Homebrew.parseInstalled(Data(json.utf8), caskroom: caskroom))

        let folder = casks.first { $0.name == "example" }?.caskroomFolder
        #expect(folder?.path(percentEncoded: false) == "/opt/homebrew/Caskroom/example/")
        #expect(casks.first { $0.name == "other" }?.caskroomFolder == nil)
    }

    @Test func readsTheCaskroomHomebrewNames() {
        #expect(Homebrew.folder(answering: "/opt/homebrew/Caskroom\n")?.path(percentEncoded: false)
            == "/opt/homebrew/Caskroom/")
        #expect(Homebrew.folder(answering: "") == nil)
        #expect(Homebrew.folder(answering: "Caskroom\n") == nil)
        #expect(Homebrew.folder(answering: "/opt/homebrew/Caskroom\n/usr/local/Caskroom\n") == nil)
    }

    @Test(.homebrewWithItsDefinitions) func everyCaskInstalledOnThisMacIsReadAsItIsOnTheDisk() async throws {
        for cask in try await Homebrew.installedPackages() where cask.kind == .cask {
            let folder = try #require(cask.caskroomFolder, "\(cask.name)")
            var isFolder: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false), isDirectory: &isFolder))
            #expect(isFolder.boolValue, "\(folder.path())")
            let receipts = URL(filePath: "/private/var/db/receipts", directoryHint: .isDirectory)
            let midUpgrade = try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { version in
                version.hasSuffix(".upgrading") && cask.appTargets.contains {
                    !folder.appending(path: version).appending(path: URL(filePath: $0).lastPathComponent).isMissing
                }
            }
            let gone = cask.appTargets.isEmpty
                ? !cask.packageIdentifiers.isEmpty && cask.packageIdentifiers.allSatisfy { identifier in
                    identifier.range(of: "^[A-Za-z0-9_-][A-Za-z0-9._-]*$", options: .regularExpression) != nil
                        && receipts.appending(path: "\(identifier).plist").isMissing
                }
                : cask.appTargets.allSatisfy { URL(filePath: $0).isMissing } && !midUpgrade
            #expect(cask.isMissingWhatItInstalled == gone, "\(cask.name)")
        }
    }

    /// Homebrew upgrades a cask with no app whose receipts were forgotten, and the upgrade writes them again, while it
    /// can't upgrade a cask whose apps are gone.
    @Test func aPackageCaskWithoutItsReceiptsIsUpgradedAsAnyOther() throws {
        let directory = try TemporaryDirectory()
        let receipts = try directory.directory("receipts")
        let caskroom = try directory.directory("Caskroom")
        let package = HomebrewPackage(
            name: "example-pkg", kind: .cask, installedVersion: "1.0", latestVersion: "2.0", isOutdated: true,
            packageIdentifiers: ["org.example.pkg"]
        ).kept(inCaskroom: caskroom).checkingWhatItInstalled(receipts: receipts)
        let app = HomebrewPackage(
            name: "example-app", kind: .cask, installedVersion: "1.0", latestVersion: "2.0", isOutdated: true,
            appTargets: [directory.url.appending(path: "Applications/Gone.app").path(percentEncoded: false)]
        ).kept(inCaskroom: caskroom).checkingWhatItInstalled(receipts: receipts)

        #expect(package.isMissingWhatItInstalled && !package.isMissingItsApps)
        #expect(package.waitsForAnUpgrade && package.joinsUpgradeAll)
        #expect(app.isMissingItsApps)
        #expect(!app.waitsForAnUpgrade && !app.joinsUpgradeAll)
        #expect(package.installs(package: "ORG.example.pkg") && !app.installs(package: "org.example.pkg"))
    }

    @Test func aCaskWhoseUninstallScriptIsGoneIsForcedPastItWhileSomethingOfItIsLeft() throws {
        let directory = try TemporaryDirectory()
        let caskroom = try directory.directory("Caskroom")
        let script = try directory.file("Tide/uninstall.sh", bytes: 8).path(percentEncoded: false)
        try directory.file("receipts/org.example.tide.plist", bytes: 8)
        func cask(running steps: String?, receipts: String = "receipts") throws -> HomebrewPackage {
            let name = "tide-\(UUID().uuidString)"
            if let steps {
                let written = #"{"uninstall_artifacts": [{"uninstall": [{"quit": "org.example.tide", \#(steps)}]}]}"#
                try directory.file("Caskroom/\(name)/.metadata/INSTALL_RECEIPT.json", contents: Data(written.utf8))
            }
            return HomebrewPackage(
                name: name, kind: .cask, installedVersion: "1.0", latestVersion: "2.0", isOutdated: true,
                packageIdentifiers: ["org.example.tide"]
            ).kept(inCaskroom: caskroom).checkingWhatItInstalled(receipts: directory.url.appending(path: receipts))
        }

        for gone in [
            #""script": "\#(script).gone""#, #""script": {"executable": "\#(script).gone", "sudo": true}"#,
            #""early_script": {"executable": "\#(script).gone"}, "script": "\#(script)""#,
        ] {
            let left = try cask(running: gone)
            #expect(left.isMissingItsUninstallScript && left.waitsForAnUpgrade && left.joinsUpgradeAll)
            #expect(Homebrew.upgradeWords(for: left) == ["upgrade", "--cask", "--force"])
            #expect(Homebrew.uninstallWords(for: left) == ["uninstall", "--cask", "--force"])
            let empty = try cask(running: gone, receipts: "none")
            #expect(empty.isMissingWhatItInstalled && !empty.waitsForAnUpgrade && !empty.joinsUpgradeAll)
        }
        for there in [
            #""script": "\#(script)""#, #""script": "Uninstall.app/Contents/MacOS/Uninstall""#,
            #""script": "/Volumes/org.example.none/uninstall.sh""#, #""pkgutil": "org.example.tide""#, nil,
        ] {
            let cask = try cask(running: there)
            #expect(!cask.isMissingItsUninstallScript && cask.waitsForAnUpgrade, "\(there ?? "nothing written")")
            #expect(Homebrew.upgradeWords(for: cask) == ["upgrade", "--cask"])
            #expect(Homebrew.uninstallWords(for: cask) == ["uninstall", "--cask"])
        }
    }

    @Test func aCaskIsMissingItsAppsOnlyWhenEveryOneIsGone() throws {
        let installed = try Installed()
        let app = try installed.app("Example", identifier: "org.example.app")
        let gone = installed.directory.url.appending(path: "root/Applications/Gone.app", directoryHint: .isDirectory)
        let other = InstalledApp(url: gone, bundleIdentifier: "org.example.gone", name: "Gone")

        #expect(installed.cask(installing: [other]).checkingWhatItInstalled().isMissingWhatItInstalled)
        #expect(!installed.cask(installing: [app]).checkingWhatItInstalled().isMissingWhatItInstalled)
        #expect(!installed.cask(installing: [app, other]).checkingWhatItInstalled().isMissingWhatItInstalled)
        #expect(!installed.cask(installing: []).checkingWhatItInstalled().isMissingWhatItInstalled)
        let known = HomebrewPackage(name: "example", kind: .cask, appTargets: [PathPattern.comparablePath(of: gone)])
        #expect(!known.checkingWhatItInstalled().isMissingWhatItInstalled)
    }

    @Test func aSuiteIsGoneOrStoppedMidUpgradeAsAnAppIs() throws {
        let directory = try TemporaryDirectory()
        let caskroom = try directory.directory("Caskroom")
        let suite = directory.url.appending(path: "Applications/Atlas").path(percentEncoded: false)
        let json = """
            {"formulae": [], "casks": [{"token": "atlas", "installed": "1.0", "version": "1.0", "artifacts": [
              {"suite": ["Atlas"], "target": "\(suite)"}]}]}
            """
        let cask = try #require(Homebrew.parseInstalled(Data(json.utf8), caskroom: caskroom)?.first)
        let gone = cask.checkingWhatItInstalled()
        #expect(gone.isMissingWhatItInstalled && gone.isMissingItsApps)

        try directory.file("Caskroom/atlas/1.0.upgrading/Atlas/Atlas.app/Contents/Info.plist")
        #expect(cask.checkingWhatItInstalled().isStoppedMidUpgrade)
        try directory.directory("Applications/Atlas")
        #expect(cask.checkingWhatItInstalled().isStoppedMidUpgrade)

        try directory.file("Applications/Atlas/Atlas.app/Contents/Info.plist")
        let installed = cask.checkingWhatItInstalled()
        #expect(!installed.isMissingWhatItInstalled && !installed.isStoppedMidUpgrade)
    }

    @Test func aCaskStoppedMidUpgradeKeepsItsAppInTheCaskroom() throws {
        let installed = try Installed()
        let target = installed.directory.url.appending(path: "root/Applications/Example.app", directoryHint: .isDirectory)
        let cask = installed.cask(installing: [InstalledApp(url: target, bundleIdentifier: "org.example.app", name: "Example")])
        #expect(cask.checkingWhatItInstalled().isMissingWhatItInstalled)

        try installed.directory.directory("root/opt/homebrew/Caskroom/example/1.0.upgrading/Example.app")
        let stopped = cask.checkingWhatItInstalled()

        #expect(!stopped.isMissingWhatItInstalled)
        #expect(stopped.isStoppedMidUpgrade)
        #expect(!stopped.joinsUpgradeAll)
    }

    @Test func anEmptyFolderLeftWhereTheAppWasIsNoApp() throws {
        let installed = try Installed()
        let target = installed.directory.url.appending(path: "root/Applications/Example.app", directoryHint: .isDirectory)
        let cask = installed.cask(installing: [InstalledApp(url: target, bundleIdentifier: "org.example.app", name: "Example")])
        try installed.directory.directory("root/Applications/Example.app")
        try installed.directory.file("root/opt/homebrew/Caskroom/example/2.0.upgrading/Example.app/Contents/Info.plist")

        let stopped = cask.checkingWhatItInstalled()
        #expect(stopped.isStoppedMidUpgrade)
        #expect(!stopped.isMissingWhatItInstalled)

        try installed.directory.file("root/Applications/Example.app/Contents/Info.plist")
        #expect(!cask.checkingWhatItInstalled().isStoppedMidUpgrade)
    }

    @Test func aCaskOfPackagesAloneIsGoneOnceEveryReceiptIs() throws {
        let installed = try Installed()
        let receipts = try installed.directory.directory("root/private/var/db/receipts")
        try installed.directory.file("root/private/var/db/receipts/org.example.kept.plist")
        let cask = { (packages: [String]) in
            HomebrewPackage(name: "example", kind: .cask, installedVersion: "1.0", packageIdentifiers: packages)
                .kept(inCaskroom: installed.caskroom)
        }
        let gone = { (cask: HomebrewPackage) in
            cask.checkingWhatItInstalled(receipts: receipts).isMissingWhatItInstalled
        }

        #expect(gone(cask(["org.example.driver", "org.example.app"])))
        #expect(!gone(cask(["org.example.driver", "org.example.kept"])))
        #expect(!gone(cask(["org.example.driver.*"])))
        #expect(!gone(cask([])))
        #expect(!gone(HomebrewPackage(name: "example", kind: .cask, packageIdentifiers: ["org.example.driver"])))
    }

    @Test func anAppOnADiskThatIsNotConnectedIsNotGone() throws {
        let installed = try Installed()
        let disk = "/Volumes/Peel Not Connected \(UUID().uuidString)"
        let cask = HomebrewPackage(
            name: "example", kind: .cask, installedVersion: "1.0", appTargets: ["\(disk)/Applications/Example.app"]
        ).kept(inCaskroom: installed.caskroom)

        #expect(!cask.checkingWhatItInstalled().isMissingWhatItInstalled)
    }

    @Test func aCaskMissingItsAppsWaitsForNoUpgrade() throws {
        let installed = try Installed()
        let gone = installed.directory.url.appending(path: "root/Applications/Gone.app", directoryHint: .isDirectory)
        let cask = HomebrewPackage(
            name: "example",
            kind: .cask,
            installedVersion: "1.0",
            latestVersion: "2.0",
            isOutdated: true,
            appTargets: [PathPattern.comparablePath(of: gone)]
        ).kept(inCaskroom: installed.caskroom)

        #expect(cask.waitsForAnUpgrade)
        #expect(cask.joinsUpgradeAll)
        #expect(!cask.checkingWhatItInstalled().waitsForAnUpgrade)
        #expect(!cask.checkingWhatItInstalled().joinsUpgradeAll)
    }

    @Test func forgettingACaskTakesItsReceiptAndTheLinksIntoItAndIntoItsApps() async throws {
        let installed = try Installed()
        let gone = installed.directory.url.appending(path: "root/Applications/Gone.app", directoryHint: .isDirectory)
        let cask = HomebrewPackage(
            name: "example", kind: .cask, installedVersion: "1.0", appTargets: [PathPattern.comparablePath(of: gone)]
        ).kept(inCaskroom: installed.caskroom).checkingWhatItInstalled()
        let wrapper = try installed.directory.file("root/opt/homebrew/Caskroom/example/1.0/.homebrew-command-wrappers/example")
        let bin = try installed.directory.directory("root/opt/homebrew/bin")
        let completions = try installed.directory.directory("root/opt/homebrew/share/zsh/site-functions")
        try FileManager.default.createSymbolicLink(at: bin.appending(path: "example"), withDestinationURL: wrapper)
        try FileManager.default.createSymbolicLink(
            at: bin.appending(path: "gone"), withDestinationURL: gone.appending(path: "Contents/MacOS/gone")
        )
        try FileManager.default.createSymbolicLink(
            at: completions.appending(path: "_gone"), withDestinationURL: gone.appending(path: "Contents/Resources/_gone")
        )
        try FileManager.default.createSymbolicLink(
            at: bin.appending(path: "tool"),
            withDestinationURL: try installed.directory.file("root/opt/homebrew/Cellar/tool/1.0/bin/tool")
        )

        let items = HomebrewReceipt.items(of: cask, environment: installed.environment)
        let result = await HomebrewReceipt.forget(
            [cask], through: try installed.service(), environment: installed.environment
        )

        #expect(Set(items.map(\.lastPathComponent)) == ["example", "gone", "_gone"])
        #expect(items.first.map { PathPattern.comparablePath(of: $0) }
            == PathPattern.comparablePath(of: installed.caskroom.appending(path: "example")))
        #expect(result.failures.isEmpty, "\(result.failures.map(\.reason))")
        #expect(result.trashed.count == 4)
        #expect(installed.caskroom.appending(path: "example").isMissing)
        #expect(bin.appending(path: "tool").isThere)
    }

    @Test func forgettingACaskTakesTheLinksThatLeadIntoItThroughAnother() throws {
        let installed = try Installed()
        let gone = installed.directory.url.appending(path: "root/Applications/Gone.app", directoryHint: .isDirectory)
        let cask = HomebrewPackage(
            name: "example", kind: .cask, installedVersion: "1.0", appTargets: [PathPattern.comparablePath(of: gone)]
        ).kept(inCaskroom: installed.caskroom).checkingWhatItInstalled()
        let wrapper = try installed.directory.file("root/opt/homebrew/Caskroom/example/1.0/.homebrew-command-wrappers/example")
        let homebrew = try installed.directory.directory("root/opt/homebrew/bin")
        let bin = try installed.directory.directory("root/usr/local/bin")
        try FileManager.default.createSymbolicLink(at: homebrew.appending(path: "example"), withDestinationURL: wrapper)
        try FileManager.default.createSymbolicLink(
            at: homebrew.appending(path: "gone"), withDestinationURL: gone.appending(path: "Contents/MacOS/gone")
        )
        try FileManager.default.createSymbolicLink(
            at: bin.appending(path: "example"), withDestinationURL: homebrew.appending(path: "example")
        )
        try FileManager.default.createSymbolicLink(
            at: bin.appending(path: "gone"), withDestinationURL: homebrew.appending(path: "gone")
        )

        let root = PathPattern.comparablePath(of: installed.directory.url.appending(path: "root"))
        let items = HomebrewReceipt.items(of: cask, environment: installed.environment)
            .map { String(PathPattern.comparablePath(of: $0).dropFirst(root.count)) }

        #expect(Set(items) == [
            "/opt/homebrew/Caskroom/example", "/opt/homebrew/bin/example", "/opt/homebrew/bin/gone",
            "/usr/local/bin/example", "/usr/local/bin/gone",
        ])
    }

    @Test func aCaskWhoseAppIsBackIsNotForgotten() async throws {
        let installed = try Installed()
        let app = try installed.app("Example", identifier: "org.example.app")
        let cask = installed.cask(installing: [app])

        let result = await HomebrewReceipt.forget(
            [cask], through: try installed.service(), environment: installed.environment
        )

        #expect(HomebrewReceipt.items(of: cask, environment: installed.environment).isEmpty)
        #expect(result.trashed.isEmpty)
        #expect(installed.caskroom.appending(path: "example").isThere)
    }

    private struct Installed: ~Copyable {
        let directory: TemporaryDirectory
        let environment: SearchEnvironment
        let caskroom: URL

        init() throws {
            let directory = try TemporaryDirectory()
            try directory.file("root/opt/homebrew/Caskroom/example/.metadata/1.0/20261007000000.000/Casks/example.json")
            environment = SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            )
            caskroom = directory.url.appending(path: "root/opt/homebrew/Caskroom", directoryHint: .isDirectory)
            self.directory = directory
        }

        func app(_ name: String, identifier: String) throws -> InstalledApp {
            InstalledApp(
                url: try directory.directory("root/Applications/\(name).app"),
                bundleIdentifier: identifier,
                name: name
            )
        }

        func service() throws -> TrashService {
            let trash = try directory.directory("home/.Trash")
            return TrashService(environment: environment) { url in
                let destination = trash.appending(path: UUID().uuidString + " " + url.lastPathComponent)
                try FileManager.default.moveItem(at: url, to: destination)
                return destination
            }
        }

        func cask(installing apps: [InstalledApp]) -> HomebrewPackage {
            HomebrewPackage(
                name: "example",
                kind: .cask,
                installedVersion: "1.0",
                appNames: apps.map(\.url.lastPathComponent),
                appTargets: apps.map { PathPattern.comparablePath(of: $0.url) }
            ).kept(inCaskroom: caskroom)
        }

        func trashed(_ path: String, identifier: String) throws -> InstalledApp {
            let url = try directory.directory("home/.Trash/\(path)")
            return InstalledApp(url: url, bundleIdentifier: identifier, name: "Example")
        }

        func place(_ path: String) -> String {
            PathPattern.comparablePath(of: directory.url.appending(path: "root/Applications/\(path)"))
        }

        func cask(placing places: [String], quitting identifiers: [String] = []) -> HomebrewPackage {
            HomebrewPackage(
                name: "example",
                kind: .cask,
                installedVersion: "1.0",
                appNames: places.map { URL(filePath: $0).lastPathComponent },
                appTargets: places,
                quitIdentifiers: identifiers
            ).kept(inCaskroom: caskroom)
        }

        func remember(_ identifier: String, at place: String) async {
            let app = InstalledApp(
                url: URL(filePath: place, directoryHint: .isDirectory), bundleIdentifier: identifier, name: "Example"
            )
            await AppMemory(url: AppMemory.url(inHome: environment.homeDirectory)).remember([app])
        }
    }

    @Test func theAppTakesItsHomebrewReceiptAlong() async throws {
        let installed = try Installed()
        let app = try installed.app("Example", identifier: "org.example.app")

        let plan = await Uninstallation.prepare(
            app, installedApps: [app], casks: [installed.cask(installing: [app])], environment: installed.environment
        )

        let row = try #require(plan.scan.leftovers.first { $0.kind == .homebrewReceipt })
        #expect(PathPattern.comparablePath(of: row.url)
            == PathPattern.comparablePath(of: installed.caskroom.appending(path: "example")))
        #expect(row.match.reason == .homebrewReceipt)
        #expect(row.match.isRecommended)
        #expect(plan.suggestedSelection(canUseHelper: false).contains(row.url))
        #expect(plan.removalOrder(of: [row.url, app.url]) == [app.url, row.url])
    }

    @Test func aCaskWhoseOtherAppStaysKeepsItsReceipt() async throws {
        let installed = try Installed()
        let app = try installed.app("Example", identifier: "org.example.app")
        let other = try installed.app("Example Helper", identifier: "org.example.helper")

        let plan = await Uninstallation.prepare(
            app,
            installedApps: [app, other],
            casks: [installed.cask(installing: [app, other])],
            environment: installed.environment
        )

        let row = try #require(plan.scan.leftovers.first { $0.kind == .homebrewReceipt })
        #expect(row.match.sharedWith == ["org.example.helper"])
        #expect(!plan.suggestedSelection(canUseHelper: false).contains(row.url))
    }

    @Test func anAppInTheTrashTakesTheReceiptOfTheCaskWhosePlacePeelRemembersForIt() async throws {
        let installed = try Installed()
        let app = try installed.trashed("Example.app", identifier: "org.example.app")
        let cask = installed.cask(placing: [installed.place("Example.app")])
        let plan = {
            await Uninstallation.prepare(app, installedApps: [], casks: [cask], environment: installed.environment)
        }

        #expect(!(await plan()).scan.leftovers.contains { $0.kind == .homebrewReceipt }, "a name proves nothing")
        await installed.remember("org.example.app", at: installed.place("Example.app"))

        let row = try #require((await plan()).scan.leftovers.first { $0.kind == .homebrewReceipt })
        #expect(row.match.isRecommended)
    }

    @Test func anOldCopyThrownAwayWhileTheNewOneIsInPlaceLeavesTheReceipt() async throws {
        let installed = try Installed()
        let new = try installed.app("Example", identifier: "org.example.app")
        let old = try installed.trashed("Example.app", identifier: "org.example.app")
        let cask = installed.cask(placing: [installed.place("Example.app")], quitting: ["org.example.app"])
        await installed.remember("org.example.app", at: installed.place("Example.app"))

        let plan = await Uninstallation.prepare(
            old, installedApps: [new], casks: [cask], environment: installed.environment
        )

        #expect(!plan.scan.leftovers.contains { $0.kind == .homebrewReceipt })
    }

    @Test func theReceiptStaysWhileTheFolderHomebrewInstalledHoldsMoreThanTheApp() async throws {
        let installed = try Installed()
        let editor = try installed.app("Example/Apps/Editor", identifier: "org.example.editor")
        let cask = installed.cask(placing: []).placing(suites: [installed.place("Example")], takingAway: [])
        func receipt(beside others: [InstalledApp] = []) async throws -> (row: Leftover, isSuggested: Bool) {
            let plan = await Uninstallation.prepare(
                editor, installedApps: [editor] + others, casks: [cask], environment: installed.environment
            )
            let row = try #require(plan.scan.leftovers.first { $0.kind == .homebrewReceipt })
            return (row, plan.suggestedSelection(canUseHelper: false).contains(row.url))
        }

        _ = try installed.directory.file("root/Applications/Example/.DS_Store")
        let alone = try await receipt()
        #expect(alone.row.match.heldBack == nil && alone.isSuggested)

        let viewer = try installed.app("Example/Viewer", identifier: "org.example.viewer")
        let shared = try await receipt(beside: [viewer])
        #expect(shared.row.match.sharedWith == ["org.example.viewer"] && !shared.isSuggested)

        try FileManager.default.removeItem(at: viewer.url)
        let aloneAgain = try await receipt()
        #expect(aloneAgain.row.match.heldBack == nil && aloneAgain.isSuggested)
        _ = try installed.directory.file("root/Applications/Example/bin/tide")
        let withMore = try await receipt()
        #expect(withMore.row.match.heldBack == .homebrewLeftMore && !withMore.isSuggested)
    }

    @Test func anAppInTheTrashSharesTheReceiptWithAnAppOfItsCaskStillInPlace() async throws {
        let installed = try Installed()
        let app = try installed.trashed("Example.app", identifier: "org.example.app")
        let other = try installed.app("Example Helper", identifier: "org.example.helper")
        let cask = installed.cask(placing: [installed.place("Example.app"), installed.place("Example Helper.app")])
        await installed.remember("org.example.app", at: installed.place("Example.app"))

        let plan = await Uninstallation.prepare(
            app, installedApps: [other], casks: [cask], environment: installed.environment
        )

        let row = try #require(plan.scan.leftovers.first { $0.kind == .homebrewReceipt })
        #expect(row.match.sharedWith == ["org.example.helper"])
        #expect(!plan.suggestedSelection(canUseHelper: false).contains(row.url))
    }

    @Test func anAppThrownAwayWithItsFolderTakesItsReceipt() async throws {
        let installed = try Installed()
        let app = try installed.trashed("Example/Example.app", identifier: "org.example.app")
        let cask = installed.cask(placing: [installed.place("Example/Example.app")])
        await installed.remember("org.example.app", at: installed.place("Example/Example.app"))

        let plan = await Uninstallation.prepare(
            app, installedApps: [], casks: [cask], environment: installed.environment
        )

        #expect(plan.scan.leftovers.contains { $0.kind == .homebrewReceipt })
    }

    @Test func anAppTheTrashRenamedIsKnownByThePlacePeelRemembers() async throws {
        let installed = try Installed()
        let app = try installed.trashed("Example 2.app", identifier: "org.example.app")
        let cask = installed.cask(placing: [installed.place("Example.app")])
        await installed.remember("org.example.app", at: installed.place("Example.app"))

        let plan = await Uninstallation.prepare(
            app, installedApps: [], casks: [cask], environment: installed.environment
        )

        #expect(plan.scan.leftovers.contains { $0.kind == .homebrewReceipt })
    }

    @Test func anAppInTheTrashOfACaskWithNoAppStanzaIsKnownByThePlacePeelRemembers() async throws {
        let installed = try Installed()
        let app = try installed.trashed("Example 2.app", identifier: "org.example.app")
        let cask = HomebrewPackage(
            name: "example", kind: .cask, installedVersion: "1.0", packageIdentifiers: ["org.example.suite.pkg"]
        )
        .kept(inCaskroom: installed.caskroom)
        .noting(packagedApps: [installed.place("Example.app")])
        await installed.remember("org.example.app", at: installed.place("Example.app"))

        let plan = await Uninstallation.prepare(
            app, installedApps: [], casks: [cask], environment: installed.environment
        )

        #expect(plan.scan.leftovers.contains { $0.kind == .homebrewReceipt })
    }

    @Test func anAppInTheTrashIsKnownByTheIdentifierItsCaskQuits() async throws {
        let installed = try Installed()
        let app = try installed.trashed("Example 2.app", identifier: "org.example.app")
        let cask = installed.cask(placing: [installed.place("Example.app")], quitting: ["org.example.app"])

        let plan = await Uninstallation.prepare(
            app, installedApps: [], casks: [cask], environment: installed.environment
        )

        #expect(plan.scan.leftovers.contains { $0.kind == .homebrewReceipt })
    }

    @Test func anAppInTheTrashLeavesTheReceiptOfACaskStoppedMidUpgrade() async throws {
        let installed = try Installed()
        let app = try installed.trashed("Example.app", identifier: "org.example.app")
        _ = try installed.directory.directory("root/opt/homebrew/Caskroom/example/1.0.upgrading/Example.app")
        let cask = installed.cask(placing: [installed.place("Example.app")]).checkingWhatItInstalled()
        try #require(cask.isStoppedMidUpgrade)
        await installed.remember("org.example.app", at: installed.place("Example.app"))

        let plan = await Uninstallation.prepare(
            app, installedApps: [], casks: [cask], environment: installed.environment
        )

        #expect(!plan.scan.leftovers.contains { $0.kind == .homebrewReceipt })
    }

    @Test func anAppInTheTrashLeavesTheReceiptWhileItsPlaceIsOnADiskNotConnected() async throws {
        let installed = try Installed()
        let app = try installed.trashed("Example.app", identifier: "org.example.app")
        let place = "/Volumes/org.example.not-connected/Applications/Example.app"
        try #require(URL(filePath: place).isOnADiskNotConnected)
        await installed.remember("org.example.app", at: place)

        let plan = await Uninstallation.prepare(
            app, installedApps: [], casks: [installed.cask(placing: [place])], environment: installed.environment
        )

        #expect(!plan.scan.leftovers.contains { $0.kind == .homebrewReceipt })
    }

    @Test func aCaskInstalledEveryPackageItsPatternsMatch() async throws {
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            arguments == ["--pkgs=org.example.suite.*"] ? "org.example.suite.app\norg.example.Suite.driver\n" : nil
        }
        let cask = HomebrewPackage(
            name: "example", kind: .cask, installedVersion: "1.0",
            packageIdentifiers: ["org.example.suite.*", "org.example.extra"]
        )

        let checked = try #require(await Homebrew.checkedOnThisMac([cask], pkgutil: pkgutil).first)

        #expect(checked.installs(package: "org.example.suite.app"))
        #expect(checked.installs(package: "org.example.suite.driver"))
        #expect(checked.installs(package: "org.example.extra"), "installed since Homebrew was read")
        #expect(!checked.installs(package: "org.example.other"))
    }

    @Test(.anInstallerPackageOfAnotherMakerIsOnThisMac)
    func aPatternFindsAPackageOfThisMacAsPkgutilMatchesIt() async throws {
        let package = try #require(await packagesOfOtherMakers().first)
        let product = package.split(separator: ".").dropLast().joined(separator: ".")
        let pattern = NSRegularExpression.escapedPattern(for: product) + "\\..*"
        let cask = HomebrewPackage(
            name: "example", kind: .cask, installedVersion: "1.0", packageIdentifiers: [pattern]
        )

        let checked = await Homebrew.checkedOnThisMac([cask], pkgutil: PackageReceipts.pkgutil).first

        #expect(checked?.installs(package: package) == true, "\(package)")
    }

    @Test func anAppACasksPackagesWroteTakesItsHomebrewRecordAlong() async throws {
        let installed = try Installed()
        let app = try installed.app("Example", identifier: "org.example.app")
        let other = try installed.app("Example Effects", identifier: "org.example.effects")
        let location = String(PathPattern.comparablePath(of: app.url.deletingLastPathComponent()).dropFirst())
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments {
            case ["--pkgs=org.example.suite.*"]:
                "org.example.suite.pkg\n"
            case ["--pkg-info-plist", "org.example.suite.pkg"]:
                PkgutilAnswer.packageInfo("org.example.suite.pkg", location: location)
            case ["--files", "org.example.suite.pkg", "--only-dirs"]:
                "Example.app\nExample.app/Contents\nExample Effects.app\n"
            default:
                nil
            }
        }
        let patterns = ["org.example.suite.*"]
        let packages = await PackageReceipts.packages(matching: patterns, pkgutil: pkgutil)
        let cask = HomebrewPackage(name: "example", kind: .cask, installedVersion: "1.0", packageIdentifiers: patterns)
            .kept(inCaskroom: installed.caskroom)
            .noting(packagedApps: await PackageReceipts.apps(installedBy: packages, pkgutil: pkgutil) { [] })

        #expect(cask.packagedApps == [app.url, other.url].map(PathPattern.comparablePath(of:)).sorted())
        let alone = await Uninstallation.prepare(
            app, installedApps: [app], casks: [cask], environment: installed.environment
        )
        let shared = await Uninstallation.prepare(
            app, installedApps: [app, other], casks: [cask], environment: installed.environment
        )

        #expect(alone.scan.leftovers.first { $0.kind == .homebrewReceipt }?.match.isRecommended == true)
        #expect(shared.scan.leftovers.first { $0.kind == .homebrewReceipt }?.match.sharedWith == ["org.example.effects"])
    }

    /// An installer's script can move the apps its package wrote, so the cask's other apps are found by its proof.
    @Test func anotherAppACaskProvesByItsReceiptKeepsItsHomebrewRecord() async throws {
        let installed = try Installed()
        let app = try installed.app("Synth", identifier: "org.example.synth")
        let other = try installed.app("Synth Effects", identifier: "org.example.effects")
        let cask = HomebrewPackage(
            name: "example",
            kind: .cask,
            installedVersion: "1.0",
            packageIdentifiers: ["org.example.synth.app.pkg", "org.example.effects.app.pkg"]
        ).kept(inCaskroom: installed.caskroom).noting(receipts: ["org.example.synth.app.pkg", "org.example.effects.app.pkg"])

        let plan = await Uninstallation.prepare(
            app, installedApps: [app, other], casks: [cask], environment: installed.environment
        )

        let row = try #require(plan.scan.leftovers.first { $0.kind == .homebrewReceipt })
        #expect(row.match.sharedWith == ["org.example.effects"])
        #expect(!plan.suggestedSelection(canUseHelper: false).contains(row.url))
    }

    @Test func theReceiptGoesToTheTrashAfterTheApp() async throws {
        let installed = try Installed()
        let app = try installed.app("Example", identifier: "org.example.app")
        let plan = await Uninstallation.prepare(
            app, installedApps: [app], casks: [installed.cask(installing: [app])], environment: installed.environment
        )

        let result = await plan.move(plan.suggestedSelection(canUseHelper: false), using: try installed.service())

        #expect(result.failures.isEmpty, "\(result.failures.map(\.reason))")
        #expect(result.trashed.map(\.originalURL.lastPathComponent) == ["Example.app", "example"])
    }

    @Test func aCaskTakesItsReceiptAlongOnlyWithAllItsApps() async throws {
        let installed = try Installed()
        let app = try installed.app("Example", identifier: "org.example.app")
        let other = try installed.app("Example Helper", identifier: "org.example.helper")
        let cask = installed.cask(installing: [app, other])

        let both = await BulkUninstallation.prepare(
            [app, other], installedApps: [app, other], casks: [cask], environment: installed.environment
        )
        let one = await BulkUninstallation.prepare(
            [app], installedApps: [app, other], casks: [cask], environment: installed.environment
        )

        #expect(both.items.first { $0.kind == .homebrewReceipt }?.isRecommended == true)
        #expect(one.items.first { $0.kind == .homebrewReceipt }?.isRecommended == false)
        let result = await both.move(Set(both.items.filter(\.isRecommended).map(\.url)), using: try installed.service())
        #expect(result.failures.isEmpty, "\(result.failures.map(\.reason))")
        #expect(result.trashed.last?.originalURL.lastPathComponent == "example")
    }

    @Test func aLinkIntoTheReceiptGoesWithIt() async throws {
        let installed = try Installed()
        let app = try installed.app("Example", identifier: "org.example.app")
        let wrapper = try installed.directory.file("root/opt/homebrew/Caskroom/example/1.0/.homebrew-command-wrappers/example")
        let bin = try installed.directory.directory("root/opt/homebrew/bin")
        let command = bin.appending(path: "example")
        let elsewhere = bin.appending(path: "tool")
        try FileManager.default.createSymbolicLink(at: command, withDestinationURL: wrapper)
        try FileManager.default.createSymbolicLink(
            at: elsewhere, withDestinationURL: try installed.directory.file("root/opt/homebrew/Cellar/tool/1.0/bin/tool")
        )

        let plan = await Uninstallation.prepare(
            app, installedApps: [app], casks: [installed.cask(installing: [app])], environment: installed.environment
        )

        let link = try #require(plan.scan.leftovers.first {
            $0.url.lastPathComponent == "example" && $0.kind == .commandLineTools
        })
        #expect(link.match.reason == .leadsIntoItsHomebrewReceipt)
        #expect(link.match.isRecommended)
        #expect(!plan.scan.leftovers.contains { $0.url.lastPathComponent == "tool" })
        let result = await plan.move(plan.suggestedSelection(canUseHelper: false), using: try installed.service())
        #expect(result.failures.isEmpty, "\(result.failures.map(\.reason))")
        #expect(result.trashed.first?.originalURL == app.url)
        #expect(Set(result.trashed.map(\.originalURL.lastPathComponent)).isSuperset(of: ["example", "Example.app"]))
    }

    @Test func aLinkIntoASharedReceiptStaysWithIt() async throws {
        let installed = try Installed()
        let app = try installed.app("Example", identifier: "org.example.app")
        let other = try installed.app("Example Helper", identifier: "org.example.helper")
        let wrapper = try installed.directory.file("root/opt/homebrew/Caskroom/example/1.0/.homebrew-command-wrappers/example")
        let command = try installed.directory.directory("root/opt/homebrew/bin").appending(path: "example")
        try FileManager.default.createSymbolicLink(at: command, withDestinationURL: wrapper)

        let plan = await Uninstallation.prepare(
            app,
            installedApps: [app, other],
            casks: [installed.cask(installing: [app, other])],
            environment: installed.environment
        )

        let link = try #require(plan.scan.leftovers.first { $0.match.reason == .leadsIntoItsHomebrewReceipt })
        #expect(link.match.sharedWith == ["org.example.helper"])
        #expect(!plan.suggestedSelection(canUseHelper: false).contains(link.url))
    }
}
