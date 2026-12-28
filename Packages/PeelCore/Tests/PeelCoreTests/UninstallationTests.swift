import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct UninstallationTests {
    private let app = InstalledApp(url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "com.example.app", name: "Example")

    private func leftover(
        _ name: String,
        confidence: MatchConfidence = .certain,
        sharedWith: [String] = [],
        requiresPrivileges: Bool = false
    ) -> Leftover {
        Leftover(
            url: URL(filePath: "/Users/me/Library/Caches/\(name)"),
            kind: .caches,
            match: LeftoverMatch(reason: .bundleIdentifier, confidence: confidence, sharedWith: sharedWith),
            size: 1_000,
            isMeasured: true,
            requiresPrivileges: requiresPrivileges
        )
    }

    private func uninstallation(
        app: InstalledApp? = nil,
        appRequiresPrivileges: Bool = false,
        leftovers: [Leftover]
    ) -> Uninstallation {
        Uninstallation(
            app: app ?? self.app,
            appSize: 10_000,
            appRequiresPrivileges: appRequiresPrivileges,
            scan: LeftoverScan(leftovers: leftovers, unreadableLocations: []),
            removedElsewhere: (app ?? self.app).removedElsewhere
        )
    }

    @Test func countsWhatItFoundOnceWhenOneItemSitsInsideAnother() {
        let folder = Leftover(
            url: URL(filePath: "/Users/me/Library/Application Support/Steam", directoryHint: .isDirectory),
            kind: .applicationSupport,
            match: LeftoverMatch(reason: .name, confidence: .likely, sharedWith: []),
            size: 1_300,
            isMeasured: true,
            requiresPrivileges: false
        )
        let bundle = Leftover(
            url: folder.url.appending(path: "Steam.AppBundle", directoryHint: .isDirectory),
            kind: .applicationSupport,
            match: LeftoverMatch(reason: .homebrewCask, confidence: .likely, sharedWith: []),
            size: 1_290,
            isMeasured: true,
            requiresPrivileges: false
        )
        let plan = uninstallation(leftovers: [bundle, leftover("Steam"), folder])

        #expect(plan.foundSize == SizeTotal(known: 10_000 + 1_000 + 1_300, isComplete: true))
        #expect(plan.itemsInsideOthers.holder(of: bundle.url) == folder.url)
        #expect(plan.itemsInsideOthers.holder(of: folder.url) == nil)
    }

    @Test func anAppOnADiskThatCanOnlyBeReadStaysAndNeedsNoAdministrator() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))
        let home = disk.url.appending(path: "home", directoryHint: .isDirectory)
        let bundle = disk.url.appending(path: "Applications/Reader.app", directoryHint: .isDirectory)
        for folder in [home.appending(path: "Library/Caches/org.example.reader"), bundle] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try await disk.remount(at: disk.url, readOnly: true)
        let app = InstalledApp(url: bundle, bundleIdentifier: "org.example.reader", name: "Reader")
        let environment = SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)

        #expect(plan.whyNobodyCanMoveTheApp == .onAReadOnlyDisk)
        #expect(!plan.appRequiresPrivileges && !plan.isAppBeyondTheHelper)
        #expect(plan.appStays(canUseHelper: true) && plan.selectable(canUseHelper: true).isEmpty)
        let cache = try #require(plan.scan.leftovers.first { $0.url.lastPathComponent == "org.example.reader" })
        #expect(cache.match.heldBack == .onAReadOnlyDisk && !cache.requiresPrivileges)
        let why = UninstallCommand.whyItStays(plan)?.description ?? ""
        #expect(why.contains("can only be read") && !why.contains("administrator"), "\(why)")
        withExtendedLifetime(disk) {}
    }

    @Test func whatIsLockedInFinderStaysAtTheUninstallWithTheReason() async throws {
        let directory = try TemporaryDirectory()
        let settings = try directory.file("home/Library/Preferences/org.example.reader.plist")
        try directory.file("home/Library/Caches/org.example.reader/cache.db")
        let bundle = try directory.directory("Applications/Reader.app")
        let locked = [settings, bundle].map { $0.path(percentEncoded: false) }
        #expect(chflags(locked[0], UInt32(UF_IMMUTABLE)) == 0)
        defer { for path in locked { chflags(path, 0) } }
        let app = InstalledApp(url: bundle, bundleIdentifier: "org.example.reader", name: "Reader")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)
        #expect(chflags(locked[1], UInt32(UF_IMMUTABLE)) == 0)
        let ofALockedApp = await Uninstallation.prepare(app, installedApps: [app], environment: environment)

        let reasons = plan.scan.leftovers.map { ($0.url.lastPathComponent, $0.match.heldBack) }
        #expect(reasons.first { $0.0 == "org.example.reader.plist" }?.1 == .locked)
        let suggested = plan.suggestedSelection(canUseHelper: true).map(\.lastPathComponent)
        #expect(Set(suggested) == ["Reader.app", "org.example.reader"])
        #expect(ofALockedApp.whyNobodyCanMoveTheApp == .locked && ofALockedApp.appStays(canUseHelper: true))
        #expect(BulkUninstallation(uninstallations: [ofALockedApp]).selectable(canUseHelper: true)
            .isDisjoint(with: [bundle]))
        #expect(UninstallCommand.whyItStays(ofALockedApp)?.description.contains("Get Info") == true)
    }

    @Test(arguments: [[], nil] as [Set<String>?])
    func theSoundLibraryTheAppsShareStaysAtTheUninstallOfOne(spotlight: Set<String>?) async throws {
        let directory = try TemporaryDirectory()
        try directory.file("root/Library/Application Support/GarageBand/Instrument Library/Sampler/Grand Piano.exs")
        let app = InstalledApp(
            url: try directory.directory("root/Applications/GarageBand.app"),
            bundleIdentifier: "org.example.garageband", name: "GarageBand"
        )
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let plan = await AppInspector.$spotlightStandIn.withValue({ _ in spotlight }) {
            await Uninstallation.prepare(app, installedApps: [app], environment: environment)
        }

        let library = try #require(plan.scan.leftovers.first { $0.url.lastPathComponent == "GarageBand" })
        #expect(library.match.heldBack == .soundLibrary)
        let suggested = plan.suggestedSelection(canUseHelper: true).map(PathPattern.comparablePath(of:))
        #expect(!suggested.contains(PathPattern.comparablePath(of: library.url)))
    }

    @Test func aPreparationAsksOnceWhetherNextcloudIsOnThisMacHoweverManyRowsItFinds() async throws {
        let directory = try TemporaryDirectory()
        let apps = try ["Tide", "Reef"].map { name in
            let identifier = "org.example.\(name.lowercased())"
            try directory.file("home/Library/Preferences/\(identifier).plist")
            try directory.directory("home/Library/Caches/\(identifier)")
            try directory.directory("home/Library/Application Support/\(identifier)")
            let bundle = try directory.directory("root/Applications/\(name).app")
            return InstalledApp(url: bundle, bundleIdentifier: identifier, name: name)
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let asked = Mutex(0)
        let answering: @Sendable (SyncApp) -> Bool = { app in
            if app == .nextcloud { asked.withLock { $0 += 1 } }
            return false
        }

        let plan = await SyncApp.$standIn.withValue(answering) {
            await Uninstallation.prepare(apps[0], installedApps: apps, environment: environment)
        }
        #expect(plan.scan.leftovers.count == 3)
        #expect(asked.withLock { $0 } == 1)

        asked.withLock { $0 = 0 }
        let several = await SyncApp.$standIn.withValue(answering) {
            await BulkUninstallation.prepare(
                apps, installedApps: apps, systemExtensions: { [] }, environment: environment
            )
        }
        #expect(several.items.count == 8)
        #expect(asked.withLock { $0 } == 1)
    }

    @Test func theHelperIsAskedForOnlyWhatThePageCanDoWithIt() {
        let receiptFile = leftover("org.example.app.bom", requiresPrivileges: true)
        let receiptPlist = leftover("org.example.app.plist", requiresPrivileges: true)
        #expect(uninstallation(leftovers: [receiptFile, receiptPlist]).helperUse(receipts: 1) == .moving(2))
        #expect(uninstallation(leftovers: []).helperUse(receipts: 1) == .forgettingAReceipt)
        #expect(uninstallation(leftovers: []).helperUse(receipts: 0) == nil)

        let held = Leftover(
            url: URL(filePath: "/Users/me/Library/Containers/held"),
            kind: .containers,
            match: LeftoverMatch(
                reason: .bundleIdentifier, confidence: .certain, sharedWith: [], heldBack: .holdsDocuments
            ),
            size: 1_000,
            isMeasured: true,
            requiresPrivileges: true
        )
        #expect(uninstallation(leftovers: [held]).helperUse(receipts: 0) == nil)
        let bulk = BulkUninstallation(uninstallations: [uninstallation(leftovers: [held, receiptFile])])
        #expect(bulk.rowsWaitingForTheHelper == 1)

        let agent = InstalledApp(
            url: URL(filePath: "/Applications/GlobalProtect.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.paloaltonetworks.GlobalProtect.client", name: "GlobalProtect",
            teamIdentifier: "PXPZ95SK77"
        )
        #expect(uninstallation(app: agent, leftovers: [receiptFile]).helperUse(receipts: 1) == nil)
    }

    /// A management or security agent goes by its maker's uninstaller, so like Peel itself it is listed and nothing of
    /// it is selected, counted, moved, or handed to the helper.
    @Test func leavesAnAgentAndItsFilesToItsMakersUninstaller() {
        let agent = InstalledApp(
            url: URL(filePath: "/Applications/GlobalProtect.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.paloaltonetworks.GlobalProtect.client", name: "GlobalProtect",
            teamIdentifier: "PXPZ95SK77"
        )
        let daemon = leftover("com.paloaltonetworks.gp.pangpsd.plist", requiresPrivileges: true)
        let support = leftover("com.paloaltonetworks.GlobalProtect.client")
        let plan = uninstallation(app: agent, appRequiresPrivileges: true, leftovers: [daemon, support])

        #expect(plan.removedElsewhere != nil)
        #expect(plan.appStays(canUseHelper: true))
        #expect(plan.suggestedSelection(canUseHelper: true).isEmpty)
        #expect(plan.selectable(canUseHelper: true).isEmpty)
        #expect(plan.movable(among: plan.scan.leftovers, withApp: true, canUseHelper: true).count == 0)
        #expect(plan.privilegedURLs.isEmpty)
        #expect(plan.removalOrder(of: [agent.url, daemon.url, support.url]).isEmpty)
    }

    private func appCarryingAFilter(in directory: borrowing TemporaryDirectory) throws -> InstalledApp {
        let bundle = try directory.directory("root/Applications/Example.app")
        try directory.file(
            "root/Applications/Example.app/Contents/Library/SystemExtensions/org.example.filter.systemextension/Contents/Info.plist",
            contents: PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": "org.example.filter", "CFBundleName": "Example Filter"],
                format: .xml,
                options: 0
            )
        )
        return InstalledApp(url: bundle, bundleIdentifier: "org.example.app", name: "Example", teamIdentifier: "ABCDE12345")
    }

    private func installed(
        _ election: AppExtension.Election,
        team: String? = "ABCDE12345",
        identifier: String = "org.example.filter",
        category: String? = nil
    ) -> AppExtensions.SystemExtensionsAnswer {
        let item = AppExtension(
            identifier: identifier, name: "Example Filter", kind: .systemExtension, point: nil, owner: nil, url: nil,
            election: election, teamIdentifier: team, reportedState: nil, category: category
        )
        return { [item] }
    }

    @Test func saysWhetherSystemSettingsDeletesEverySystemExtensionAnAppCarries() async throws {
        let directory = try TemporaryDirectory()
        let app = try appCarryingAFilter(in: directory)
        try directory.file(
            "root/Applications/Example.app/Contents/Library/SystemExtensions/org.example.guard.systemextension/Contents/Info.plist",
            contents: PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": "org.example.guard", "CFBundleName": "Example Guard"],
                format: .xml,
                options: 0
            )
        )
        func item(_ identifier: String, _ name: String, _ category: String) -> AppExtension {
            AppExtension(
                identifier: identifier, name: name, kind: .systemExtension, point: nil, owner: nil, url: nil,
                election: .on, teamIdentifier: "ABCDE12345", reportedState: nil, category: category
            )
        }
        let network = "com.apple.system_extension.network_extension"
        let filter = item("org.example.filter", "Example Filter", network)
        let networkGuard = item("org.example.guard", "Example Guard", network)
        let securityGuard = item("org.example.guard", "Example Guard", "com.apple.system_extension.endpoint_security")

        let networkOnly = await AppExtensions.installed(carriedBy: app) { [filter, networkGuard] }
        let mixed = await AppExtensions.installed(carriedBy: app) { [filter, securityGuard] }
        let unanswered = await AppExtensions.installed(carriedBy: app) { nil }

        #expect(networkOnly.names == ["Example Filter", "Example Guard"])
        if #available(macOS 27, *) {
            #expect(networkOnly.systemSettingsDeletesThem)
        } else {
            #expect(!networkOnly.systemSettingsDeletesThem)
        }
        #expect(!mixed.systemSettingsDeletesThem, "System Settings is proved to delete only a network extension")
        #expect(unanswered.names == ["Example Filter", "Example Guard"])
        #expect(!unanswered.systemSettingsDeletesThem, "with no answer the category is not known")
    }

    @Test func namesOnceAnExtensionMacOSListsTwiceDuringAnUpdate() async throws {
        let directory = try TemporaryDirectory()
        let app = try appCarryingAFilter(in: directory)
        func version(_ state: String, _ version: String) -> AppExtension {
            AppExtension(
                identifier: "org.example.filter", name: "Example Filter", kind: .systemExtension, point: nil,
                owner: nil, url: nil, election: AppExtensions.election(forSystemExtensionState: state),
                teamIdentifier: "ABCDE12345", reportedState: state, version: version
            )
        }

        let listed = [version("activated waiting to upgrade", "1.0/100"), version("activated enabled", "2.0/200")]

        let carried = await AppExtensions.installed(carriedBy: app) { listed }

        #expect(carried.names == ["Example Filter"])
    }

    @Test func saysWhenAnAppHasNotAskedForItsSystemExtensionAgain() async throws {
        let directory = try TemporaryDirectory()
        let app = try appCarryingAFilter(in: directory)
        func filter(isAskedFor: Bool) -> AppExtension {
            AppExtension(
                identifier: "org.example.filter", name: "Example Filter", kind: .systemExtension, point: nil,
                owner: "Example", url: nil, election: .on, teamIdentifier: "ABCDE12345", reportedState: nil,
                installedFor: app.url.path(percentEncoded: false), isAskedFor: isAskedFor
            )
        }
        let (asked, idle) = (filter(isAskedFor: true), filter(isAskedFor: false))

        #expect(await !AppExtensions.installed(carriedBy: app) { [asked] }.appHasYetToAsk)
        #expect(await AppExtensions.installed(carriedBy: app) { [idle] }.appHasYetToAsk)
        #expect(await !AppExtensions.installed(carriedBy: app) { nil }.appHasYetToAsk)
    }

    @Test(.permissionsHold) func leavesToFinderAnAppItCannotLookInto() async throws {
        let directory = try TemporaryDirectory()
        let app = try appCarryingAFilter(in: directory)
        let extensions = "root/Applications/Example.app/Contents/Library/SystemExtensions"
        try directory.setPermissions(0, of: extensions)
        defer { try? directory.setPermissions(0o755, of: extensions) }

        let carried = await AppExtensions.installed(carriedBy: app) { [] }
        let several = await BulkUninstallation.prepare(
            [app], installedApps: [app], systemExtensions: { [] },
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            )
        )

        #expect(RemovedElsewhere.of(app, installedSystemExtensions: carried) == .byFinder(systemExtensions: .notKnown))
        #expect(several.items.first?.removedElsewhere == .byFinder(systemExtensions: .notKnown))
    }

    private func extensionInstalled(
        for container: String?,
        identifier: String = "org.example.guard",
        name: String = "Example Guard",
        team: String? = "ABCDE12345",
        election: AppExtension.Election = .on
    ) -> AppExtension {
        AppExtension(
            identifier: identifier, name: name, kind: .systemExtension, point: nil, owner: nil, url: nil,
            election: election, teamIdentifier: team, reportedState: nil, installedFor: container,
            category: "com.apple.system_extension.endpoint_security"
        )
    }

    @Test func findsTheSystemExtensionsMacOSInstalledForAnAppInsideIt() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(
            url: try directory.directory("root/Applications/Example.app"), bundleIdentifier: "org.example.app",
            name: "Example", teamIdentifier: "ABCDE12345"
        )
        let helper = try directory.directory("root/Applications/Example.app/Contents/MacOS/Helper.app")
            .path(percentEncoded: false)
        let listed = [
            extensionInstalled(for: helper),
            extensionInstalled(
                for: "/Applications/Other.app/Contents/MacOS/Helper.app", identifier: "org.example.other",
                name: "Other Guard"
            ),
            extensionInstalled(
                for: app.url.path(percentEncoded: false), identifier: "org.example.former", name: "Former Guard"
            ),
            extensionInstalled(for: helper, identifier: "org.example.team", name: "Team Guard", team: "ZYXWV98765"),
            extensionInstalled(for: helper, identifier: "org.example.leaving", name: "Leaving Guard", election: .beingRemoved),
            extensionInstalled(for: helper, identifier: "org.example.off", name: "Off Guard", election: .off),
            extensionInstalled(
                for: helper, identifier: "org.example.waiting", name: "Waiting Guard", election: .waitingForApproval
            ),
        ]

        let carried = await AppExtensions.installed(carriedBy: app) { listed }
        let unanswered = await AppExtensions.installed(carriedBy: app) { nil }

        #expect(carried.names == ["Example Guard"])
        #expect(carried.inAnAppInside == ["Example Guard"])
        #expect(!carried.keepsTheAppInPlace)
        #expect(RemovedElsewhere.of(app, installedSystemExtensions: carried) == .onceItsSystemExtensionsAreOff(carried))
        #expect(unanswered == .none)
        #expect(RemovedElsewhere.of(app, installedSystemExtensions: unanswered) == nil)
    }

    @Test func looksIntoTheAppsInsideWhenMacOSDoesNotSayWhoseASystemExtensionIs() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(
            url: try directory.directory("root/Applications/Privileges.app"), bundleIdentifier: "corp.sap.privileges",
            name: "Privileges", teamIdentifier: "7R5ZEU67FQ"
        )
        let inside = "root/Applications/Privileges.app/Contents/MacOS/PrivilegesHelper.app/Contents/Library/SystemExtensions"
        try directory.file(
            "\(inside)/corp.sap.privileges.extension.systemextension/Contents/Info.plist",
            contents: PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": "corp.sap.privileges.extension", "CFBundleName": "Guard"],
                format: .xml, options: 0
            )
        )
        let guarding = extensionInstalled(
            for: nil, identifier: "corp.sap.privileges.extension", name: "Guard", team: "7R5ZEU67FQ"
        )
        let turnedOff = extensionInstalled(
            for: nil, identifier: "corp.sap.privileges.extension", name: "Guard", team: "7R5ZEU67FQ", election: .off
        )
        let ofAnotherTeam = extensionInstalled(
            for: nil, identifier: "corp.sap.privileges.extension", name: "Guard", team: "ZYXWV98765"
        )

        let unanswered = await AppExtensions.installed(carriedBy: app) { nil }
        let running = await AppExtensions.installed(carriedBy: app) { [guarding] }
        let off = await AppExtensions.installed(carriedBy: app) { [turnedOff] }
        let another = await AppExtensions.installed(carriedBy: app) { [ofAnotherTeam] }

        for carried in [unanswered, running] {
            #expect(carried.inAnAppInside == ["Guard"])
            #expect(carried.keepsTheAppInPlace)
            let removed = RemovedElsewhere.of(app, installedSystemExtensions: carried)
            #expect(removed == .onceItsSystemExtensionsAreOff(carried))
        }
        #expect(off == .none)
        #expect(another == .none)
    }

    @Test func leavesPrivilegesOnlyWhileItsSystemExtensionRuns() async throws {
        let directory = try TemporaryDirectory()
        let privileges = InstalledApp(
            url: try directory.directory("root/Applications/Privileges.app"), bundleIdentifier: "corp.sap.privileges",
            name: "Privileges", teamIdentifier: "7R5ZEU67FQ"
        )
        let helper = try directory.directory("root/Applications/Privileges.app/Contents/MacOS/PrivilegesHelper.app")
        let guarding = extensionInstalled(
            for: helper.path(percentEncoded: false), identifier: "corp.sap.privileges.extension",
            name: "Privileges System Extension", team: "7R5ZEU67FQ"
        )

        let turnedOff = extensionInstalled(
            for: helper.path(percentEncoded: false), identifier: "corp.sap.privileges.extension",
            name: "Privileges System Extension", team: "7R5ZEU67FQ", election: .off
        )

        let running = await AppExtensions.installed(carriedBy: privileges) { [guarding] }
        let off = await AppExtensions.installed(carriedBy: privileges) { [turnedOff] }
        let notInstalled = await AppExtensions.installed(carriedBy: privileges) { [] }

        #expect(running.inAnAppInside == ["Privileges System Extension"])
        #expect(running.keepsTheAppInPlace)
        let removed = RemovedElsewhere.of(privileges, installedSystemExtensions: running)
        #expect(removed == .onceItsSystemExtensionsAreOff(running))
        #expect(RemovedElsewhere.of(privileges, installedSystemExtensions: off) == nil)
        #expect(RemovedElsewhere.of(privileges, installedSystemExtensions: notInstalled) == nil)
    }

    @Test func asksMacOSAboutSeveralAppsThoughNoneCarriesAnExtensionInItsOwnFolder() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(
            url: try directory.directory("root/Applications/Example.app"), bundleIdentifier: "org.example.app",
            name: "Example", teamIdentifier: "ABCDE12345"
        )
        let helper = try directory.directory("root/Applications/Example.app/Contents/MacOS/Helper.app")

        let several = await BulkUninstallation.prepare(
            [app], installedApps: [app],
            systemExtensions: { [extensionInstalled(for: helper.path(percentEncoded: false))] },
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            )
        )

        #expect(several.items.first?.removedElsewhere == .onceItsSystemExtensionsAreOff(
            CarriedSystemExtensions(names: ["Example Guard"], inAnAppInside: ["Example Guard"])
        ))
    }

    @Test func listsAnAppsSignInPlugInAndNeverOffersIt() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(
            url: try directory.directory("root/Applications/Hexachord.app"), bundleIdentifier: "org.example.hexachord",
            name: "Hexachord"
        )
        let plugIn = try directory.file(
            "root/Library/Security/SecurityAgentPlugins/HexachordAuth.bundle/Contents/Info.plist",
            contents: Data(#"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.example.hexachord.AuthorizationPlugin</string></dict></plist>"#.utf8)
        ).deletingLastPathComponent().deletingLastPathComponent()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)

        let place = PathPattern.comparablePath(of: plugIn)
        let leftover = try #require(plan.scan.leftovers.first { PathPattern.comparablePath(of: $0.url) == place })
        #expect(leftover.match.heldBack == .signInPlugIn)
        #expect(!plan.selectable(canUseHelper: true).contains(leftover.url))
    }

    @Test func knowsTheCopiesOfTheAppThatStayInstalled() async throws {
        let directory = try TemporaryDirectory()
        let stray = InstalledApp(
            url: try directory.directory("root/Users/Shared/Editor.app"), bundleIdentifier: "org.example.editor", name: "Editor"
        )
        let kept = InstalledApp(
            url: try directory.directory("root/Applications/Editor.app"), bundleIdentifier: "org.example.editor", name: "Editor"
        )
        let thrownAway = InstalledApp(
            url: try directory.directory("home/.Trash/Editor.app"), bundleIdentifier: "org.example.editor", name: "Editor"
        )
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let installed = [stray, kept, thrownAway]
        let plan = await Uninstallation.prepare(stray, installedApps: installed, environment: environment)

        #expect(plan.otherCopies.map(PathPattern.comparablePath) == [PathPattern.comparablePath(of: kept.url)])
    }

    @Test(.spotlightNamesNoOtherApp)
    func listsAFolderOfMachinesByItsItemsSoOnlyItsMachinesStayUnselected() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(
            url: try directory.directory("root/Applications/Tidewater.app"), bundleIdentifier: "org.example.tidewater",
            name: "Tidewater"
        )
        try directory.file("home/Library/Application Support/Tidewater/Sonoma.vbvm/Disk.img", bytes: 64)
        try directory.file("home/Library/Application Support/Tidewater/_Downloads/UniversalMac_Restore.ipsw", bytes: 64)
        try directory.file("home/Library/Application Support/Tidewater/_GuestImage/guest.dmg", bytes: 64)
        try directory.file("home/Library/Application Support/org.example.tidewater/Ventura.vbvm/Disk.img", bytes: 64)
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)

        let rows = Dictionary(uniqueKeysWithValues: plan.scan.leftovers.map {
            (PathPattern.comparablePath(of: $0.url), $0.match)
        })
        let support = PathPattern.comparablePath(
            of: environment.homeDirectory.appending(path: "Library/Application Support")
        )
        #expect(rows["\(support)/Tidewater"] == nil)
        #expect(rows["\(support)/Tidewater/Sonoma.vbvm"]?.heldBack == .holdsVirtualMachines)
        #expect(rows["\(support)/Tidewater/_Downloads"]?.isRecommended == true)
        #expect(rows["\(support)/Tidewater/_GuestImage"]?.isRecommended == true)
        #expect(rows["\(support)/org.example.tidewater"]?.heldBack == .holdsVirtualMachines)
        #expect(rows["\(support)/org.example.tidewater/Ventura.vbvm"] == nil)
    }

    @Test func whatOnlyANameClaimsWaitsWhileSpotlightCannotNameTheMakersApps() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(
            url: try directory.directory("root/Applications/Tidewater.app"), bundleIdentifier: "org.example.tidewater",
            name: "Tidewater"
        )
        try directory.file("home/Library/Application Support/Tidewater/state.db", bytes: 64)
        try directory.file("home/Library/Application Support/org.example.tidewater/prefs.db", bytes: 64)
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let support = PathPattern.comparablePath(
            of: environment.homeDirectory.appending(path: "Library/Application Support")
        )
        func rows(whenSpotlightAnswers answer: Set<String>?) async -> [String: LeftoverMatch] {
            let plan = await AppInspector.$spotlightStandIn.withValue({ _ in answer }) {
                await Uninstallation.prepare(app, installedApps: [app], environment: environment)
            }
            return Dictionary(uniqueKeysWithValues: plan.scan.leftovers.map {
                (PathPattern.comparablePath(of: $0.url), $0.match)
            })
        }

        let silent = await rows(whenSpotlightAnswers: nil)
        let answered = await rows(whenSpotlightAnswers: [])

        #expect(silent["\(support)/Tidewater"]?.heldBack == .makersAppsNotKnown)
        #expect(silent["\(support)/org.example.tidewater"]?.isRecommended == true)
        #expect(answered["\(support)/Tidewater"]?.isRecommended == true)
    }

    @Test func anIndexSpotlightOnlyReadsNamesNoneOfTheMakersApps() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(
            url: try directory.directory("root/Applications/Tidewater.app"), bundleIdentifier: "org.example.tidewater",
            name: "Tidewater"
        )
        try directory.file("home/Library/Application Support/Tidewater/state.db", bytes: 64)
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let plan = await SpotlightIndex.$mdutilStandIn.withValue({ _ in .readOnly }) {
            await Uninstallation.prepare(app, installedApps: [app], environment: environment)
        }

        let folder = try #require(plan.scan.leftovers.first { $0.url.lastPathComponent == "Tidewater" })
        #expect(folder.match.heldBack == .makersAppsNotKnown)
        #expect(!plan.suggestedSelection(canUseHelper: false).contains(folder.url))
    }

    @Test func holdsBackAnAudioPlugInOtherAppsLoad() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(
            url: try directory.directory("root/Applications/Surge XT.app"), bundleIdentifier: "org.example.surgext",
            name: "Surge XT"
        )
        let plugIn = try directory.file(
            "root/Library/Audio/Plug-Ins/VST3/Surge XT.vst3/Contents/Info.plist",
            contents: Data(#"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.example.surgext.vst3</string></dict></plist>"#.utf8)
        ).deletingLastPathComponent().deletingLastPathComponent()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)

        let place = PathPattern.comparablePath(of: plugIn)
        let leftover = try #require(plan.scan.leftovers.first { PathPattern.comparablePath(of: $0.url) == place })
        #expect(leftover.match.heldBack == .loadedByOtherApps)
        #expect(!plan.suggestedSelection(canUseHelper: true).contains(leftover.url))
        #expect(plan.selectable(canUseHelper: true).contains(leftover.url))
    }

    @Test func whatIsNamedForAnAppInAFolderOfPlugInsIsThatAppsWhateverMacOSHasRegistered() async throws {
        let directory = try TemporaryDirectory()
        for (name, identifier) in [("Example IME", "org.example.ime"), ("Suite IME", "org.example.suite.ime")] {
            let info = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": identifier], format: .xml, options: 0
            )
            _ = try directory.file("root/Library/Input Methods/\(name).app/Contents/Info.plist", contents: info)
        }
        for domain in ["org.example.ime", "org.example.other", "org.example.suite.ime", "org.example.suite.data"] {
            _ = try directory.file("home/Library/Preferences/\(domain).plist")
        }
        let uninstaller = InstalledApp(
            url: try directory.directory("root/Applications/Uninstall Example IME.app"),
            bundleIdentifier: "org.example.ime.Uninstaller", name: "Uninstall Example IME"
        )
        let suite = InstalledApp(
            url: try directory.directory("root/Applications/Suite.app"), bundleIdentifier: "org.example.suite",
            name: "Suite"
        )
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let installed = [uninstaller, suite]

        let ofTheUninstaller = await Uninstallation.prepare(
            uninstaller, installedApps: installed, environment: environment
        )
        let ofTheSuite = await Uninstallation.prepare(suite, installedApps: installed, environment: environment)

        let names = Set(ofTheUninstaller.scan.leftovers.map(\.url.lastPathComponent))
        #expect(!names.contains("org.example.ime.plist"))
        #expect(names.contains("org.example.other.plist"))
        let found = Dictionary(
            uniqueKeysWithValues: ofTheSuite.scan.leftovers.map { ($0.url.lastPathComponent, $0.match) }
        )
        #expect(found["org.example.suite.ime.plist"]?.isShared == true)
        #expect(found["org.example.suite.ime.plist"]?.isRecommended == false)
        #expect(found["org.example.suite.data.plist"]?.isRecommended == true)
    }

    @Test func knowsFromTheListAloneWhichAppsAreRemovedElsewhere() async throws {
        let directory = try TemporaryDirectory()
        let filtering = try appCarryingAFilter(in: directory)
        let plain = InstalledApp(
            url: directory.url.appending(path: "root/Applications/Plain.app"), bundleIdentifier: "org.example.plain",
            name: "Plain"
        )
        let peel = InstalledApp(
            url: URL(filePath: "/Applications/Peel.app"), bundleIdentifier: HelperIdentity.appIdentifier, name: "Peel"
        )
        let byFinder = RemovedElsewhere.byFinder(systemExtensions: CarriedSystemExtensions(names: ["Example Filter"]))

        let removed = await InstalledApp.removedElsewhere(among: [plain, filtering, peel], asking: installed(.on))
        let onItsWayOut = await InstalledApp.removedElsewhere(among: [filtering], asking: installed(.beingRemoved))

        #expect(removed == [filtering.id: byFinder, peel.id: .byRemovePeel])
        #expect(onItsWayOut.isEmpty)
        #expect(await InstalledApp.removedElsewhere(among: [filtering], asking: { [] }).isEmpty)
    }

    @Test func answersForTheOtherAppsWhileTheDiskOfOneDoesNotAnswer() async throws {
        let directory = try TemporaryDirectory()
        let silent = InstalledApp(
            url: try directory.directory("nas/Example.app"), bundleIdentifier: "org.example.app", name: "Example"
        )
        let peel = InstalledApp(
            url: URL(filePath: "/Applications/Peel.app"), bundleIdentifier: HelperIdentity.appIdentifier, name: "Peel"
        )

        let removed = await UnansweringDisk.mounted(at: [directory.url.appending(path: "nas")]) {
            await InstalledApp.removedElsewhere(among: [silent, peel], asking: { [] })
        }

        #expect(removed == [silent.id: .byFinder(systemExtensions: .notKnown), peel.id: .byRemovePeel])
        #expect(await RemovedElsewhere.of(silent, asking: { [] }) == nil)
    }

    @Test func leavesToFinderAnAppWhoseSystemExtensionMacOSInstalled() async throws {
        let directory = try TemporaryDirectory()
        let app = try appCarryingAFilter(in: directory)
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        func prepared(_ answer: AppExtensions.SystemExtensionsAnswer) async -> Uninstallation {
            await Uninstallation.prepare(app, installedApps: [app], systemExtensions: answer, environment: environment)
        }
        let byFinder = RemovedElsewhere.byFinder(systemExtensions: CarriedSystemExtensions(names: ["Example Filter"]))

        let plan = await prepared(installed(.on))
        #expect(plan.removedElsewhere == byFinder)
        #expect(plan.suggestedSelection(canUseHelper: true).isEmpty)
        #expect(plan.selectable(canUseHelper: true).isEmpty)
        #expect(await prepared(installed(.waitingForApproval)).removedElsewhere == byFinder)
        #expect(await prepared { nil }.removedElsewhere == byFinder, "macOS gave no answer")
        #expect(await prepared(installed(.beingRemoved)).removedElsewhere == nil)
        #expect(await prepared(installed(.on, team: "OTHER12345")).removedElsewhere == nil)
        #expect(await prepared(installed(.on, identifier: "org.example.other")).removedElsewhere == nil)
        #expect(await prepared { [] }.removedElsewhere == nil)
    }

    @Test func leavesAloneAFolderHoldingWhatAnotherInstalledAppKeeps() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/Library/Unity/cache/packages/org.example.package/package.json", bytes: 64)
        let unity = InstalledApp(
            url: try directory.directory("root/Applications/Unity.app"), bundleIdentifier: "org.example.unity",
            name: "Unity"
        )
        let editor = InstalledApp(
            url: try directory.directory("root/Applications/Unity Editor.app"),
            bundleIdentifier: "com.unity3d.UnityEditor5.x", name: "Unity Editor"
        )
        let environment = SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let folder = PathPattern.comparablePath(of: home.appending(path: "Library/Unity"))
        func plan(installed: [InstalledApp]) async -> Uninstallation {
            await Uninstallation.prepare(
                unity, installedApps: installed, systemExtensions: { [] }, environment: environment
            )
        }

        let withTheEditor = await plan(installed: [unity, editor])
        let kept = try #require(withTheEditor.scan.leftovers.first { PathPattern.comparablePath(of: $0.url) == folder })
        #expect(kept.match.heldBack == .holdsAnotherAppsData)
        #expect(kept.match.sharedWith == ["com.unity3d.UnityEditor5.x"])
        #expect(!withTheEditor.selectable(canUseHelper: true).contains(kept.url))
        let alone = await plan(installed: [unity])
        let named = alone.scan.leftovers.first { PathPattern.comparablePath(of: $0.url) == folder }
        #expect(named?.match.heldBack == .namedLikeTheApp)
    }

    @Test func leavesUnselectedTheFolderOfAToolWithNoAppThatOnlyTheNameMatches() async throws {
        let directory = try TemporaryDirectory()
        for path in ["Homebrew/downloads/tool.tar.gz", "org.example.brew/list.json", "Zed/index.db"] {
            try directory.file("home/Library/Caches/\(path)")
        }
        // A folder kept on another disk, with a link in its place, belongs to the tool too.
        try FileManager.default.createSymbolicLink(
            at: try directory.directory("home/Library/Logs").appending(path: "Homebrew"),
            withDestinationURL: try directory.directory("disk/logs")
        )
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let brew = InstalledApp(
            url: try directory.directory("root/Applications/Homebrew.app"), bundleIdentifier: "org.example.brew",
            name: "Homebrew"
        )
        let zed = InstalledApp(
            url: try directory.directory("root/Applications/Zed.app"), bundleIdentifier: "org.example.zed", name: "Zed"
        )
        func plan(for app: InstalledApp, whenSpotlightAnswers answer: Set<String>?) async -> Uninstallation {
            await AppInspector.$spotlightStandIn.withValue({ _ in answer }) {
                await Uninstallation.prepare(
                    app, installedApps: [brew, zed], systemExtensions: { [] }, environment: environment
                )
            }
        }
        func suggested(_ plan: Uninstallation) -> Set<String> {
            Set(plan.suggestedSelection(canUseHelper: true).map(\.lastPathComponent))
        }

        for answer: Set<String>? in [[], nil] {
            let plan = await plan(for: brew, whenSpotlightAnswers: answer)
            let named = plan.scan.leftovers.filter { $0.url.lastPathComponent == "Homebrew" }
            #expect(named.map(\.match.heldBack) == [.holdsWhatAToolKeeps, .holdsWhatAToolKeeps])
            #expect(plan.selectable(canUseHelper: true).isSuperset(of: named.map(\.url)))
            #expect(suggested(plan) == ["Homebrew.app", "org.example.brew"])
        }
        #expect(suggested(await plan(for: zed, whenSpotlightAnswers: [])) == ["Zed.app", "Zed"])
    }

    @Test func severalAppsAskMacOSOnce() async throws {
        let directory = try TemporaryDirectory()
        let example = try appCarryingAFilter(in: directory)
        let plain = InstalledApp(
            url: try directory.directory("root/Applications/Plain.app"), bundleIdentifier: "org.example.plain", name: "Plain"
        )
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let asked = Mutex(0)
        let answer = installed(.on)
        let counted: AppExtensions.SystemExtensionsAnswer = {
            asked.withLock { $0 += 1 }
            return await answer()
        }

        let both = await BulkUninstallation.prepare(
            [example, plain], installedApps: [example, plain], systemExtensions: counted, environment: environment
        )
        _ = await BulkUninstallation.prepare(
            [plain], installedApps: [example, plain], systemExtensions: counted, environment: environment
        )

        #expect(asked.withLock { $0 } == 2, "once for each set of apps, whatever their own folders hold")
        #expect(both.items.first { $0.url == example.url }?.removedElsewhere
            == .byFinder(systemExtensions: CarriedSystemExtensions(names: ["Example Filter"])))
        #expect(!both.selectable(canUseHelper: true).contains(example.url))
        #expect(both.selectable(canUseHelper: true).contains(plain.url))
    }

    /// When an app removes itself, nobody reviews a list first, so a match on its name is not enough. Only what is
    /// certainly its own or named inside its own identifier goes, and nothing that needs the helper. What is locked is
    /// asked too, to be named with what stayed. If the app itself needs the helper, nothing goes at all.
    @Test func takesOnlyWhatIsCertainWhenNobodyReviewsTheList() {
        let own = leftover("com.example.app")
        let named = leftover("Example", confidence: .likely)
        let shared = leftover("shared", sharedWith: ["com.example.other"])
        let rootOwned = leftover("daemon.plist", requiresPrivileges: true)
        let tool = leftover("com.example.App.CLI", confidence: .likely)
        let sharedTool = leftover("com.example.app.Sync", confidence: .likely, sharedWith: ["com.example.other"])
        let locked = leftover("com.example.app.plist").heldBack(.locked)
        let kept = leftover("com.example.app.keys").heldBack(.holdsKeys)
        let plan = uninstallation(leftovers: [own, named, shared, rootOwned, tool, sharedTool, locked, kept])

        #expect(plan.unreviewedSelection == [app.url, own.url, tool.url, locked.url])
        #expect(uninstallation(appRequiresPrivileges: true, leftovers: [own]).unreviewedSelection.isEmpty)
    }

    /// Remove Peel hands the helper the app's own links in a folder only an administrator can change, and nothing
    /// else that needs the helper.
    @Test func handsTheHelperOnlyItsOwnLinksWhenNobodyReviewsTheList() {
        func link(_ name: String, sharedWith: [String] = []) -> Leftover {
            Leftover(
                url: URL(filePath: "/usr/local/bin/\(name)"),
                kind: .commandLineTools,
                match: LeftoverMatch(reason: .linksToTheApp, confidence: .certain, sharedWith: sharedWith),
                size: 0,
                isMeasured: true,
                requiresPrivileges: true
            )
        }
        let tool = link("example")
        let shared = link("shared", sharedWith: ["com.example.other"])
        let daemon = leftover("daemon.plist", requiresPrivileges: true)
        let plan = uninstallation(leftovers: [tool, shared, daemon])

        #expect(plan.unreviewedLinks == [tool.url])
        #expect(!plan.unreviewedSelection.contains(tool.url))
        #expect(uninstallation(appRequiresPrivileges: true, leftovers: [tool]).unreviewedLinks.isEmpty)
    }

    @Test func selectsTheAppAndRecommendedLeftovers() {
        let recommended = leftover("recommended")
        let shared = leftover("shared", sharedWith: ["com.example.other"])
        let possible = leftover("possible", confidence: .possible)
        let privileged = leftover("privileged", requiresPrivileges: true)
        let plan = uninstallation(leftovers: [recommended, shared, possible, privileged])

        #expect(plan.suggestedSelection(canUseHelper: false) == [app.url, recommended.url])
        #expect(plan.suggestedSelection(canUseHelper: true) == [app.url, recommended.url, privileged.url])
        #expect(plan.privilegedURLs == [privileged.url])
    }

    @Test func leavesProtectedAndPrivilegedAppsAlone() {
        let protectedApp = InstalledApp(url: URL(filePath: "/System/Applications/Chess.app"), bundleIdentifier: "com.apple.Chess", name: "Chess", isSystemProtected: true)

        #expect(uninstallation(app: protectedApp, leftovers: []).suggestedSelection(canUseHelper: true).isEmpty)
        // An app macOS keeps stays, so what it holds is data in use, not a leftover. For Notes, that is every note.
        #expect(
            uninstallation(app: protectedApp, leftovers: [leftover("com.apple.Chess")]).suggestedSelection(
                canUseHelper: true
            ).isEmpty
        )
        #expect(
            uninstallation(appRequiresPrivileges: true, leftovers: []).suggestedSelection(canUseHelper: false).isEmpty
        )
        #expect(
            uninstallation(appRequiresPrivileges: true, leftovers: []).suggestedSelection(canUseHelper: true) == [
                app.url
            ]
        )
        #expect(uninstallation(appRequiresPrivileges: true, leftovers: []).privilegedURLs == [app.url])
    }

    /// A checkbox can select what a row lets the person choose: nothing Peel leaves alone or with something
    /// excluded inside, nothing that needs the helper while it cannot act, and nothing of an app the person excluded
    /// or of Peel. Everything Peel suggests is among it.
    @Test func selectsOnlyWhatARowLetsThePersonChoose() {
        let plain = leftover("plain")
        let possible = leftover("possible", confidence: .possible)
        let keys = leftover("keys").heldBack(.holdsKeys)
        let excluded = leftover("excluded").heldBack(.holdsAnExclusion)
        let unmeasured = leftover("unmeasured").heldBack(.notMeasured)
        let privileged = leftover("privileged", requiresPrivileges: true)
        let plan = uninstallation(leftovers: [plain, possible, keys, excluded, unmeasured, privileged])

        #expect(plan.selectable(canUseHelper: false) == [app.url, plain.url, possible.url, unmeasured.url])
        #expect(
            plan.selectable(canUseHelper: true) == [app.url, plain.url, possible.url, unmeasured.url, privileged.url]
        )
        for canUseHelper in [false, true] {
            #expect(
                plan.suggestedSelection(canUseHelper: canUseHelper)
                    .isSubset(of: plan.selectable(canUseHelper: canUseHelper))
            )
        }

        let needsHelper = uninstallation(appRequiresPrivileges: true, leftovers: [plain])
        #expect(needsHelper.selectable(canUseHelper: false) == [plain.url])
        #expect(needsHelper.selectable(canUseHelper: true) == [app.url, plain.url])
        var beyond = needsHelper
        beyond.isAppBeyondTheHelper = true
        #expect(beyond.selectable(canUseHelper: true) == [plain.url])

        let protectedApp = InstalledApp(url: URL(filePath: "/System/Applications/Chess.app"), bundleIdentifier: "com.apple.Chess", name: "Chess", isSystemProtected: true)
        #expect(uninstallation(app: protectedApp, leftovers: [plain]).selectable(canUseHelper: true) == [plain.url])

        var excludedApp = uninstallation(leftovers: [plain])
        excludedApp.isExcluded = true
        #expect(excludedApp.selectable(canUseHelper: true).isEmpty)

        let peel = InstalledApp(url: URL(filePath: "/Applications/Peel.app"), bundleIdentifier: "com.tuguidragos.Peel", name: "Peel")
        #expect(uninstallation(app: peel, leftovers: [plain]).selectable(canUseHelper: true).isEmpty)
    }

    /// An app that would stay gets nothing selected, as an app macOS keeps does: its leftovers would go first
    /// and leave it without its settings. It stays when the helper may not move it, or when it needs the helper
    /// and the helper is not there. In a batch, what such an app shares with another chosen app stays too.
    @Test func anAppThatWouldStayGetsNothingSelected() {
        let own = leftover("com.example.app")
        let needsHelper = uninstallation(appRequiresPrivileges: true, leftovers: [own])
        var beyond = needsHelper
        beyond.isAppBeyondTheHelper = true

        #expect(needsHelper.suggestedSelection(canUseHelper: false).isEmpty, "the helper is not there to move the app")
        #expect(needsHelper.suggestedSelection(canUseHelper: true) == [app.url, own.url])
        #expect(beyond.suggestedSelection(canUseHelper: true).isEmpty, "the helper may not move the app")

        let other = InstalledApp(url: URL(filePath: "/Applications/Other.app"), bundleIdentifier: "com.example.other", name: "Other")
        let shared = leftover("shared", sharedWith: [other.reference])
        let otherPlan = Uninstallation(
            app: other, appSize: 10_000, appRequiresPrivileges: false,
            scan: LeftoverScan(
                leftovers: [leftover("com.example.other"), leftover("shared", sharedWith: [app.reference])],
                unreadableLocations: []
            )
        )
        let bulk = BulkUninstallation(uninstallations: [
            uninstallation(appRequiresPrivileges: true, leftovers: [own, shared]), otherPlan,
        ])

        #expect(bulk.suggestedSelection(canUseHelper: false) == [other.url, URL(filePath: "/Users/me/Library/Caches/com.example.other")])
        #expect(bulk.suggestedSelection(canUseHelper: true).isSuperset(of: [app.url, own.url, shared.url, other.url]))
    }

    @Test func removePeelTakesItsFilesWhateverOtherCopyOfPeelIsKnown() {
        let peel = InstalledApp(url: URL(filePath: "/Applications/Peel.app"), bundleIdentifier: "com.tuguidragos.Peel", name: "Peel")
        func file(_ name: String, sharedWith apps: [String] = [], heldBack: HoldBack? = nil) -> Leftover {
            Leftover(
                url: URL(filePath: "/Users/me/Library/Preferences/\(name)"),
                kind: .preferences,
                match: LeftoverMatch(
                    reason: .bundleIdentifier, confidence: .certain, sharedWith: apps,
                    otherCopies: [URL(filePath: "/Volumes/Peel/Peel.app")], heldBack: heldBack
                ),
                size: 1_000,
                isMeasured: true,
                requiresPrivileges: false
            )
        }
        let settings = file("com.tuguidragos.Peel.plist")
        let shared = file("com.tuguidragos.shared.plist", sharedWith: ["com.example.other"])
        let container = file("com.tuguidragos.Peel.box", heldBack: .holdsDocuments)
        let plan = uninstallation(app: peel, leftovers: [settings, shared, container])

        #expect(plan.unreviewedSelection == [peel.url, settings.url])
    }

    /// Peel is removed only from its own Settings, where its helper and login item go first. Its page lists its
    /// files, but nothing of it can be selected or moved there, alone or among other apps. Remove Peel still takes
    /// what is certainly its own.
    @Test func peelIsRemovedOnlyFromItsOwnSettings() {
        let peel = InstalledApp(url: URL(filePath: "/Applications/Peel.app"), bundleIdentifier: "com.tuguidragos.Peel", name: "Peel")
        let own = leftover("com.tuguidragos.Peel")
        let plan = uninstallation(app: peel, leftovers: [own])

        #expect(plan.removedElsewhere == .byRemovePeel)
        #expect(plan.suggestedSelection(canUseHelper: true).isEmpty)
        #expect(plan.removalOrder(of: [peel.url, own.url]).isEmpty)
        #expect(plan.movable(among: [own], withApp: true, canUseHelper: true).count == 0)
        #expect(plan.privilegedURLs.isEmpty)
        #expect(plan.unreviewedSelection == [peel.url, own.url], "Remove Peel no longer takes what is Peel's")

        let example = leftover("com.example.app")
        let bulk = BulkUninstallation(uninstallations: [plan, uninstallation(leftovers: [example])])
        #expect(bulk.suggestedSelection(canUseHelper: true) == [app.url, example.url])
        #expect(bulk.removalOrder(of: [peel.url, own.url, app.url, example.url]) == [app.url, example.url])
        #expect(Set(bulk.items.filter { $0.removedElsewhere == .byRemovePeel }.map(\.url)) == [peel.url, own.url])
        #expect(bulk.total(canUseHelper: true).known == 11_000, "Peel's files were counted as something to remove")
    }

    /// An app the helper may not move would stay, and so would everything of its own, so it is never offered.
    /// Neither is an app macOS keeps, wherever it sits.
    @Test(.permissionsHold) func anAppTheHelperMayNotMoveIsNeverOffered() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("root/Applications/Scribbler.app/Contents/Info.plist", bytes: 4_096)
        try directory.file("root/Volumes/Other/Applications/Scribbler.app/Contents/Info.plist", bytes: 4_096)
        let inReach = directory.url.appending(path: "root/Applications/Scribbler.app")
        let beyond = directory.url.appending(path: "root/Volumes/Other/Applications/Scribbler.app")
        for bundle in [inReach, beyond] {
            try directory.setPermissions(0o555, of: bundle)
        }
        defer {
            for bundle in [inReach, beyond] {
                try? FileManager.default.setAttributes(
                    [.posixPermissions: 0o755],
                    ofItemAtPath: bundle.path(percentEncoded: false)
                )
            }
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"),
            rootDirectory: directory.url.appending(path: "root")
        )

        for (bundle, isBeyond) in [(inReach, false), (beyond, true)] {
            for isKept in [false, true] {
                let app = InstalledApp(url: bundle, bundleIdentifier: "com.example.scribbler", name: "Scribbler", isSystemProtected: isKept)
                let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)
                let bulk = BulkUninstallation(uninstallations: [plan])
                let item = try #require(bulk.items.first { $0.isApplication })
                let isOffered = !isBeyond && !isKept

                #expect(plan.appRequiresPrivileges)
                #expect(plan.isAppBeyondTheHelper == (isBeyond && !isKept))
                #expect(plan.suggestedSelection(canUseHelper: true).contains(app.url) == isOffered)
                #expect(plan.privilegedURLs.contains(app.url) == isOffered)
                #expect(plan.movable(among: [], withApp: true, canUseHelper: true).count == (isOffered ? 1 : 0))
                #expect(item.isBeyondTheHelper == (isBeyond && !isKept))
                #expect(bulk.suggestedSelection(canUseHelper: true).contains(app.url) == isOffered)
                #expect(bulk.privilegedURLs.contains(app.url) == isOffered)
                #expect((bulk.total(canUseHelper: true).known > 0) == isOffered)
            }
        }
    }

    /// Section headers count by the same rule as the page's total, so they add up to it. A row Peel leaves
    /// alone is listed but not counted.
    @Test func aHeaderCountsWhatCouldGoAsTheTotalDoes() {
        let own = leftover("com.example.app")
        let named = leftover("Example").heldBack(.namedLikeTheApp)
        let slow = Leftover(
            url: URL(filePath: "/Users/me/Library/Caches/slow"),
            kind: .caches,
            match: LeftoverMatch(reason: .bundleIdentifier, confidence: .certain, sharedWith: [])
                .forReview(.notMeasured),
            size: 0,
            isMeasured: false,
            requiresPrivileges: false
        )
        let beyond = leftover("vendor", requiresPrivileges: true).heldBack(.beyondTheHelper)
        let excluded = leftover("kept").heldBack(.holdsAnExclusion)
        let documents = leftover("container").heldBack(.holdsDocuments)
        let plan = uninstallation(leftovers: [own, named, slow, beyond, excluded, documents])

        let picked = plan.scan.leftovers.filter(\.match.isRecommended)
        let others = plan.scan.leftovers.filter { !$0.match.isRecommended }
        let recommended = plan.movable(among: picked, withApp: true, canUseHelper: true)
        let review = plan.movable(among: others, withApp: false, canUseHelper: true)
        let total = plan.movable(among: plan.scan.leftovers, withApp: true, canUseHelper: true)

        #expect(recommended.count == 2)
        #expect(recommended.size == SizeTotal(known: 11_000, isComplete: true))
        #expect(review.count == 2, "a row that cannot go was counted")
        #expect(review.size == SizeTotal(known: 1_000, isComplete: false))
        #expect(total.count == recommended.count + review.count)
        #expect(total.size == SizeTotal(known: recommended.size.known + review.size.known, isComplete: false))
    }

    @Test func anAppThatStaysRecommendsNothingAndCountsOnlyWhatCanGo() {
        let own = leftover("com.example.app")
        let daemon = leftover("com.example.app.daemon.plist", requiresPrivileges: true)
        let plan = uninstallation(appRequiresPrivileges: true, leftovers: [own, daemon])
        let rows = [plan.app.url, own.url, daemon.url]

        let withoutHelper = plan.selectableRows(rows, canUseHelper: false)
        #expect(withoutHelper.recommended.isEmpty)
        #expect(withoutHelper.notRecommendedAdded(by: []) == [own.url])
        #expect(plan.movable(among: [own, daemon], withApp: true, canUseHelper: false).count == 1)

        let withHelper = plan.selectableRows(rows, canUseHelper: true)
        #expect(Set(withHelper.recommended) == Set(rows))
        #expect(plan.movable(among: [own, daemon], withApp: true, canUseHelper: true).count == 3)
    }

    /// A Homebrew cask can name a folder inside one the scan found, such as Steam's bundle inside its Application
    /// Support folder: both are listed, and the bytes they share are counted once.
    @Test func theTotalCountsARowInsideAnotherRowOnce() {
        let plan = uninstallation(leftovers: [leftover("Steam"), leftover("Steam/Steam.AppBundle")])

        let total = plan.movable(among: plan.scan.leftovers, withApp: false, canUseHelper: true)
        #expect(total.size == SizeTotal(known: 1_000, isComplete: true))
    }

    /// An app bundle macOS will not let Peel read has no known size: its row reads "Unknown", never zero.
    @Test(.permissionsHold) func anAppBundleThatCannotBeReadIsNotMeasured() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let bundle = try directory.directory("home/Applications/Example.app")
        try directory.file("home/Applications/Example.app/Contents/Info.plist", bytes: 4_096)
        try directory.setPermissions(0, of: "home/Applications/Example.app")
        defer { try? directory.setPermissions(0o755, of: "home/Applications/Example.app") }
        let installed = InstalledApp(url: bundle, bundleIdentifier: "com.example.app", name: "Example")
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))

        let plan = await Uninstallation.prepare(installed, installedApps: [installed], environment: environment)

        #expect(!plan.isAppMeasured, "an app that could not be read counted as measured, at zero bytes")
    }

    /// A copy of an app made as an APFS clone of another, as the Finder copies on one disk, frees almost nothing while
    /// the other is there, though it takes its full size: the page says so rather than leave a small figure
    /// unexplained.
    @Test func anAppThatSharesItsStorageWithAnotherCopySaysSo() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let payload = try directory.file(
            "home/.Trash/Example.app/Contents/payload.bin",
            contents: Data((0..<1_048_576).map { _ in UInt8.random(in: 0...255) })
        )
        let handle = try FileHandle(forWritingTo: payload)
        try handle.synchronize()
        try handle.close()
        let bundle = try directory.directory("home/Applications/Example.app/Contents")
            .deletingLastPathComponent()
        let clone = bundle.appending(path: "Contents/payload.bin").path(percentEncoded: false)
        #expect(clonefile(payload.path(percentEncoded: false), clone, 0) == 0)
        let installed = InstalledApp(url: bundle, bundleIdentifier: "org.example.app", name: "Example")
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))

        let plan = await Uninstallation.prepare(installed, installedApps: [installed], environment: environment)

        #expect(plan.appSharesStorage)
    }

    /// Watch the Trash leads to the page of an app already in the Trash, so what it left behind can go too. Its bundle
    /// can't move again, so it is neither selected nor counted, on its own page or among several apps, and the app
    /// does not count as one that stays, which would hold its leftovers back.
    @Test(arguments: ["home/.Trash/Example.app", "home/.Trash/Old Apps/Example.app"])
    func anAppAlreadyInTheTrashLeavesOnlyItsLeftoversToMove(place: String) async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let bundle = try directory.directory(place)
        try directory.file("\(place)/Contents/Info.plist", bytes: 4_096)
        try directory.file("home/Library/Preferences/org.example.app.plist")
        let installed = InstalledApp(url: bundle, bundleIdentifier: "org.example.app", name: "Example")
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))

        let plan = await Uninstallation.prepare(installed, installedApps: [installed], environment: environment)
        #expect(plan.isAppInTheTrash)
        #expect(plan.suggestedSelection(canUseHelper: true).map(\.lastPathComponent) == ["org.example.app.plist"])
        #expect(!plan.selectable(canUseHelper: true).contains(bundle))
        #expect(plan.movable(among: plan.scan.leftovers, withApp: true, canUseHelper: true).count == 1)
        #expect(!plan.privilegedURLs.contains(bundle))

        let several = await BulkUninstallation.prepare(
            [installed],
            installedApps: [installed],
            environment: environment
        )
        #expect(several.suggestedSelection(canUseHelper: true).map(\.lastPathComponent) == ["org.example.app.plist"])
        #expect(!several.selectable(canUseHelper: true).contains(bundle))
        #expect(several.staying(selected: []).isEmpty, "an app already in the Trash held its leftovers back")
        let total = SizeTotal(plan.scan.leftovers.map { $0.isMeasured ? $0.size : nil })
        #expect(several.total(canUseHelper: true) == total)
    }

    @Test(.permissionsHold, arguments: [true, false])
    func anAppInTheTrashItsAccountCannotWriteLeavesItsLeftoversToMove(canUseHelper: Bool) async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.file("home/Library/Preferences/org.example.app.plist")
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))
        func plan(_ place: String) async throws -> (one: Uninstallation, several: BulkUninstallation) {
            let bundle = try directory.directory(place)
            try directory.file("\(place)/Contents/Info.plist", bytes: 4_096)
            try directory.setPermissions(0o555, of: place)
            defer { try? directory.setPermissions(0o755, of: place) }
            let installed = InstalledApp(url: bundle, bundleIdentifier: "org.example.app", name: "Example")
            return (
                await Uninstallation.prepare(installed, installedApps: [installed], environment: environment),
                await BulkUninstallation.prepare([installed], installedApps: [installed], environment: environment)
            )
        }

        let thrownAway = try await plan("home/.Trash/Example.app")
        #expect(!thrownAway.one.appStays(canUseHelper: canUseHelper))
        for suggested in [
            thrownAway.one.suggestedSelection(canUseHelper: canUseHelper),
            thrownAway.several.suggestedSelection(canUseHelper: canUseHelper),
        ] {
            #expect(suggested.map(\.lastPathComponent) == ["org.example.app.plist"])
        }
        #expect(UninstallCommand.whyItStays(thrownAway.one, isProtectedByPrivacy: { _ in true }) == nil)

        let inPlace = try await plan("home/Applications/Example.app")
        #expect(inPlace.one.appRequiresPrivileges && inPlace.one.appStays(canUseHelper: false))
        #expect(UninstallCommand.whyItStays(inPlace.one, isProtectedByPrivacy: { _ in false }) != nil)
    }

    /// The helper reaches the Trash of the home and of no other disk.
    @Test(.permissionsHold) func anAppInTheTrashOfAnotherDiskLeavesItsLeftoversToMove() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Preferences/org.example.app.plist")
        let disk = try await ScratchVolume(
            fileSystem: "APFS", mountedAt: directory.url.appending(path: "disk", directoryHint: .isDirectory), owners: true
        )
        let bundle = try disk.trash().appending(path: "Example.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: bundle.appending(path: "Contents"), withIntermediateDirectories: true
        )
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.app"], format: .xml, options: 0
        ).write(to: bundle.appending(path: "Contents/Info.plist"))
        try directory.setPermissions(0o555, of: bundle)
        defer { try? directory.setPermissions(0o755, of: bundle) }
        let app = try #require(AppInspector.inspect(bundle))
        #expect(FileAccess.requiresPrivilegesToRemove(bundle) && !app.requiresPrivileges)

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        ))

        #expect(!plan.isAppBeyondTheHelper && !plan.appStays(canUseHelper: true))
        #expect(plan.suggestedSelection(canUseHelper: true).map(\.lastPathComponent) == ["org.example.app.plist"])
        withExtendedLifetime(disk) {}
    }

    /// Moved alone, an app inside another app's bundle would be cut out of it. It stays, on its own page and among
    /// several apps alike.
    @Test func anAppInsideAnotherAppStaysWithIt() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.outer.inner"], format: .xml, options: 0
        )
        let bundle = try directory.directory("home/Applications/Outer.app/Contents/Applications/Inner.app")
        try directory.file("home/Applications/Outer.app/Contents/Applications/Inner.app/Contents/Info.plist", contents: info)
        try directory.file("home/Library/Preferences/org.example.outer.inner.plist")
        let installed = try #require(AppInspector.inspect(bundle))
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))

        let plan = await Uninstallation.prepare(installed, installedApps: [installed], environment: environment)
        #expect(installed.enclosingPackage?.lastPathComponent == "Outer.app")
        #expect(plan.appStays(canUseHelper: true))
        #expect(plan.suggestedSelection(canUseHelper: true).isEmpty)
        #expect(!plan.selectable(canUseHelper: true).contains(bundle))
        let leftovers = plan.scan.leftovers
        #expect(plan.movable(among: leftovers, withApp: true, canUseHelper: true).count == leftovers.count)

        let several = await BulkUninstallation.prepare(
            [installed],
            installedApps: [installed],
            environment: environment
        )
        #expect(several.suggestedSelection(canUseHelper: true).isEmpty)
        #expect(!several.selectable(canUseHelper: true).contains(bundle))
        let total = SizeTotal(plan.scan.leftovers.map { $0.isMeasured ? $0.size : nil })
        #expect(several.total(canUseHelper: true) == total)
    }

    @Test(.permissionsHold) func anAppInsideAnotherInApplicationsStaysOnlyAsItsPart() async throws {
        let directory = try TemporaryDirectory()
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.outer.inner"], format: .xml, options: 0
        )
        let inner = "root/Applications/Outer.app/Contents/Applications/Inner.app"
        let bundle = try directory.directory(inner)
        try directory.file(inner + "/Contents/Info.plist", contents: info)
        try directory.setPermissions(0o555, of: inner)
        defer { try? directory.setPermissions(0o755, of: inner) }
        let installed = try #require(AppInspector.inspect(bundle))
        let environment = SearchEnvironment(
            homeDirectory: try directory.directory("home"), rootDirectory: directory.url.appending(path: "root")
        )

        let plan = await Uninstallation.prepare(installed, installedApps: [installed], environment: environment)
        let item = try #require(BulkUninstallation(uninstallations: [plan]).items.first { $0.isApplication })

        #expect(plan.appRequiresPrivileges)
        #expect(plan.appStays(canUseHelper: true))
        #expect(!plan.isAppBeyondTheHelper)
        #expect(item.enclosingPackage != nil)
        #expect(!item.isBeyondTheHelper)
    }

    /// Excluded by identifier or by path, the app and everything the scan would find are left alone.
    @Test func leavesAnExcludedAppAndItsFilesAlone() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let bundle = try directory.directory("home/Applications/Example.app")
        try directory.file("home/Library/Preferences/com.example.app.plist")
        let installed = InstalledApp(url: bundle, bundleIdentifier: "com.example.app", name: "Example")
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))

        let free = await Uninstallation.prepare(installed, installedApps: [installed], environment: environment)
        #expect(free.suggestedSelection(canUseHelper: true).count == 2)

        for exclusions in [Exclusions(bundleIdentifiers: ["com.example.app"]), Exclusions(paths: [bundle])] {
            let plan = await Uninstallation.prepare(
                installed,
                installedApps: [installed],
                exclusions: exclusions,
                environment: environment
            )
            #expect(plan.isExcluded)
            #expect(plan.scan.leftovers.isEmpty)
            #expect(plan.suggestedSelection(canUseHelper: true).isEmpty)
            #expect(plan.privilegedURLs.isEmpty)
            #expect(plan.removalOrder(of: free.suggestedSelection(canUseHelper: true)).isEmpty)
        }
    }

    /// A command-line tool's link in root's `/usr/local/bin` that leads into the app goes with it, through the
    /// helper, which takes it once the app has moved and the link leads nowhere.
    @Test(.permissionsHold) func aToolsLinkInRootsFolderGoesWithTheApp() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(url: directory.url.appending(path: "root/Applications/Scribbler.app"), bundleIdentifier: "com.example.scribbler", name: "Scribbler")
        try directory.file("root/Applications/Scribbler.app/Contents/MacOS/scribble")
        let bin = try directory.directory("root/usr/local/bin")
        let link = bin.appending(path: "scribble")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app.url.appending(path: "Contents/MacOS/scribble"))
        try directory.setPermissions(0o555, of: bin)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: bin.path(percentEncoded: false)
            )
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"),
            rootDirectory: directory.url.appending(path: "root")
        )

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)
        let leftover = try #require(plan.scan.leftovers.first { $0.url.lastPathComponent == "scribble" })
        #expect(leftover.requiresPrivileges)
        #expect(leftover.match.heldBack == nil, "held back: \(String(describing: leftover.match.heldBack))")
        #expect(plan.suggestedSelection(canUseHelper: true).contains(leftover.url))
        #expect(plan.privilegedURLs.contains(leftover.url))
    }

    /// A folder the helper would refuse to move, such as root's `/Library/Developer` matched on the name of an
    /// app called Developer, is held back and cannot be selected, so it never reaches the helper to be refused.
    @Test(.permissionsHold) func whatTheHelperMayNotMoveIsNeverOffered() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(url: directory.url.appending(path: "root/Applications/Scribbler.app"), bundleIdentifier: "com.example.scribbler", name: "Scribbler")
        let served = try directory.directory("root/Library/Application Support/com.example.scribbler")
        let named = try directory.directory("root/Library/Scribbler")
        let identified = try directory.directory("root/Library/com.example.scribbler")
        for folder in [served, named, identified] {
            try directory.setPermissions(0o555, of: folder)
        }
        defer {
            for folder in [served, named, identified] {
                try? FileManager.default.setAttributes(
                    [.posixPermissions: 0o755],
                    ofItemAtPath: folder.path(percentEncoded: false)
                )
            }
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"),
            rootDirectory: directory.url.appending(path: "root")
        )

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)
        func leftover(_ url: URL) throws -> Leftover {
            try #require(
                plan.scan.leftovers.first {
                    PathPattern.comparablePath(of: $0.url) == PathPattern.comparablePath(of: url)
                }
            )
        }
        let suggested = plan.suggestedSelection(canUseHelper: true)
        let bulk = BulkUninstallation(uninstallations: [plan])

        let inReach = try leftover(served)
        #expect(inReach.requiresPrivileges)
        #expect(inReach.match.heldBack == nil)
        #expect(suggested.contains(inReach.url))
        #expect(plan.privilegedURLs.contains(inReach.url))
        #expect(bulk.privilegedURLs.contains(inReach.url))

        for url in [named, identified] {
            let beyond = try leftover(url)
            #expect(beyond.requiresPrivileges)
            #expect(beyond.match.heldBack == .beyondTheHelper, "\(url.lastPathComponent) is \(String(describing: beyond.match.heldBack))")
            #expect(beyond.match.heldBack?.cannotBeMoved == true)
            #expect(!suggested.contains(beyond.url))
            #expect(!plan.privilegedURLs.contains(beyond.url))
            #expect(!bulk.privilegedURLs.contains(beyond.url))
            #expect(!bulk.suggestedSelection(canUseHelper: true).contains(beyond.url))
        }
    }

    @Test func leavesForAnAdministratorOnlyWhatSitsWhereAnUninstallSearches() {
        var searched = leftover("com.example.app", requiresPrivileges: true).heldBack(.beyondTheHelper)
        searched.isLeftForAnAdministrator = true
        var elsewhere = Leftover(
            url: URL(filePath: "/opt/example"),
            kind: .elsewhere,
            match: LeftoverMatch(reason: .homebrewCask, confidence: .likely, sharedWith: []),
            size: 1,
            isMeasured: true,
            requiresPrivileges: true
        ).heldBack(.beyondTheHelper)
        elsewhere.isLeftForAnAdministrator = true

        let plan = uninstallation(leftovers: [searched, elsewhere])

        #expect(plan.leftForAnAdministrator.map(\.url) == [searched.url])
    }

    @Test(.permissionsHold) func whatOnlyAnAdministratorKeepsHereIsLeftForOneOnceTheAppIsGone() async throws {
        let directory = try TemporaryDirectory()
        let app = InstalledApp(url: directory.url.appending(path: "root/Applications/Scribbler.app"), bundleIdentifier: "com.example.scribbler", name: "Scribbler")
        let served = try directory.directory("root/Library/Application Support/com.example.scribbler")
        let named = try directory.directory("root/Library/Scribbler")
        let identified = try directory.directory("root/Library/com.example.scribbler")
        let coin = try directory.directory("root/Library/com.example.scribbler.coin")
        try directory.file("root/Library/com.example.scribbler.coin/wallet.dat")
        let locked = [served, named, identified, coin]
        for folder in locked {
            try directory.setPermissions(0o555, of: folder)
        }
        defer {
            for folder in locked {
                try? FileManager.default.setAttributes(
                    [.posixPermissions: 0o755],
                    ofItemAtPath: folder.path(percentEncoded: false)
                )
            }
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"),
            rootDirectory: directory.url.appending(path: "root")
        )

        let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)
        func leftover(_ url: URL) throws -> Leftover {
            try #require(
                plan.scan.leftovers.first {
                    PathPattern.comparablePath(of: $0.url) == PathPattern.comparablePath(of: url)
                }
            )
        }
        let moved = TrashResult(trashed: [
            TrashedItem(originalURL: app.url, trashedURL: directory.url.appending(path: "Trash/Scribbler.app"), date: .now),
        ])

        #expect(try leftover(identified).isLeftForAnAdministrator)
        for url in [served, named, coin] {
            #expect(try !leftover(url).isLeftForAnAdministrator, "\(url.lastPathComponent)")
        }
        #expect(plan.leftForAnAdministrator(after: TrashResult()).isEmpty)
        let records = plan.leftForAnAdministrator(after: moved)
        #expect(records.map(\.path) == [PathPattern.comparablePath(of: identified)])
        #expect(records.first?.apps == [.init(reference: "com.example.scribbler", name: "Scribbler")])
        #expect(records.first?.kind == .library)
        #expect(records.first?.confidence == .certain)
    }

    /// Many casks name `/Applications/<Name>.app` among what they delete. The app's URL ends in a slash and the
    /// cask's path does not, so they are compared as paths, and the app is never listed as its own leftover.
    @Test func doesNotListTheAppAsItsOwnLeftover() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let bundle = try directory.directory("home/Applications/Example.app")
        let cache = try directory.directory("home/Library/Caches/com.example.app")
        let installed = InstalledApp(url: bundle, bundleIdentifier: "com.example.app", name: "Example")
        let path = PathPattern.comparablePath(of: bundle)
        let cask = HomebrewPackage(
            name: "example",
            kind: .cask,
            appNames: ["Example.app"],
            leftoverPatterns: [path, path + "/", PathPattern.comparablePath(of: cache) + "/"]
        )
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))

        let plan = await Uninstallation.prepare(
            installed,
            installedApps: [installed],
            casks: [cask],
            environment: environment
        )

        #expect(!plan.scan.leftovers.contains { PathPattern.comparablePath(of: $0.url) == path }, "the app is listed as its own leftover")
        #expect(plan.scan.leftovers.count { $0.url.lastPathComponent == "com.example.app" } == 1, "one folder, two rows")
    }

    /// Two locations share the home folder, one for hidden items and one for plain ones. A path belongs to the
    /// location whose rule would have found it, not to whichever comes first in the table: no single order gets
    /// both of the first two checks right.
    @Test func readsAPathByTheLocationThatWouldHaveFoundIt() {
        let home = URL(filePath: "/Users/me", directoryHint: .isDirectory)
        let environment = SearchEnvironment(
            homeDirectory: home,
            rootDirectory: URL(filePath: "/", directoryHint: .isDirectory)
        )

        func place(_ path: String) -> SearchLocation.Kind {
            Uninstallation.place(of: URL(filePath: path), in: environment).kind
        }

        #expect(place("/Users/me/Postman") == .homeFolder)
        #expect(place("/Users/me/.spotify") == .hiddenHomeFiles)
        #expect(place("/Users/me/Documents/Foo") == .elsewhere)
        #expect(place("/Users/me/Postman/files") == .elsewhere)
        #expect(place("/Users/me/Library/Preferences/com.example.app.plist") == .preferences)
        #expect(place("/Users/me/Library/Thunderbird/profile") == .library)
    }

    /// A name that starts with a combining mark is read whole: split by Swift's characters, the slash before it
    /// and the mark are one, and the mark would be lost.
    @Test func readsANameThatStartsWithACombiningMarkWhole() {
        let home = URL(filePath: "/Users/me", directoryHint: .isDirectory)
        let root = URL(filePath: "/", directoryHint: .isDirectory)
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: root)
        let caches = PathPattern.comparablePath(of: home.appending(path: "Library/Caches"))

        let place = Uninstallation.place(of: URL(filePath: caches + "/\u{301}Foo/cache.db"), in: environment)

        #expect(place.kind == .caches)
        #expect(place.components == ["\u{301}Foo", "cache.db"])
    }

    @Test func movesTheAppBeforeItsLeftovers() {
        let first = leftover("first")
        let second = leftover("second")
        let plan = uninstallation(leftovers: [first, second])

        #expect(plan.removalOrder(of: [app.url, second.url, first.url]) == [app.url, first.url, second.url])
        #expect(plan.removalOrder(of: [second.url]) == [second.url])
    }

    /// A service that moves into the test's own Trash and refuses `refused`, as macOS refuses an app it won't let
    /// Peel move.
    private func service(in directory: borrowing TemporaryDirectory, refusing refused: URL?) throws -> TrashService {
        let trash = try directory.directory("Trash")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        return TrashService(environment: environment) { url in
            guard url != refused else { throw CocoaError(.fileWriteNoPermission) }
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
    }

    /// An app's files move only once the app has, so an app that stays keeps everything of its own.
    @Test func anAppThatStaysKeepsEverythingOfItsOwn() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/Example.app")
        let cache = try directory.directory("home/Library/Caches/com.example.app")
        let plan = uninstallation(
            app: InstalledApp(url: bundle, bundleIdentifier: "com.example.app", name: "Example"),
            leftovers: [Leftover(
                url: cache,
                kind: .caches,
                match: LeftoverMatch(reason: .bundleIdentifier, confidence: .certain, sharedWith: []),
                size: 16,
                isMeasured: true,
                requiresPrivileges: false
            )]
        )

        let stayed = await plan.move([bundle, cache], using: try service(in: directory, refusing: bundle))
        #expect(stayed.trashed.isEmpty)
        #expect(stayed.failures.map(\.url) == [bundle])
        #expect(FileManager.default.fileExists(atPath: cache.path(percentEncoded: false)), "a file moved although its app stayed")
        #expect(plan.keptItsFiles(after: stayed, selection: [bundle, cache]))
        #expect(!plan.keptItsFiles(after: stayed, selection: [bundle]))

        let went = await plan.move([bundle, cache], using: try service(in: directory, refusing: nil))
        #expect(went.trashed.map(\.originalURL) == [bundle, cache])
        #expect(went.failures.isEmpty)
        #expect(!plan.keptItsFiles(after: went, selection: [bundle, cache]))
    }

    /// What the scan reached through real folders alone stays once one of them is a link: it became one since the
    /// scan, and what it leads to was never listed.
    @Test func anItemWhoseFolderBecameALinkSinceTheScanStays() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/DirApp.app")
        let support = try directory.directory("home/Library/Application Support")
        let item = try directory.file("home/Library/Application Support/Holder/org.example.DirApp/state.json")
            .deletingLastPathComponent()
        let cache = try directory.directory("home/Library/Caches/org.example.DirApp")
        let elsewhere = try directory.file("elsewhere/Holder/org.example.DirApp/state.json").deletingLastPathComponent()
        let app = InstalledApp(url: bundle, bundleIdentifier: "org.example.DirApp", name: "DirApp")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let scan = await LeftoverScanner(environment: environment).scan(app, installedApps: [app])
        let found = Dictionary(scan.leftovers.map { (PathPattern.comparablePath(of: $0.url), $0) }) { first, _ in
            first
        }
        let nested = try #require(found[PathPattern.comparablePath(of: item)])
        let direct = try #require(found[PathPattern.comparablePath(of: cache)])
        #expect(nested.foundBelow.map(PathPattern.comparablePath(of:)) == PathPattern.comparablePath(of: support))
        #expect(direct.foundBelow.map(PathPattern.comparablePath(of:)) == PathPattern.comparablePath(of: cache)
            .components(separatedBy: "/").dropLast().joined(separator: "/"))
        let holder = item.deletingLastPathComponent()
        try FileManager.default.removeItem(at: holder)
        try FileManager.default.createSymbolicLink(
            at: holder, withDestinationURL: elsewhere.deletingLastPathComponent()
        )

        let plan = Uninstallation(app: app, appSize: 10_000, appRequiresPrivileges: false, scan: scan)
        let went = await plan.move([bundle, nested.url, direct.url], using: try service(in: directory, refusing: nil))

        #expect(Set(went.trashed.map { PathPattern.comparablePath(of: $0.originalURL) })
            == Set([bundle, direct.url].map(PathPattern.comparablePath(of:))))
        #expect(went.failures.map(\.reason) == [.linkOnTheWay])
        #expect(!elsewhere.isMissing)
    }

    @Test func aFolderThatBecameALinkSinceTheScanStaysWhileASavedFileGoes() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/SwapApp.app")
        let cache = try directory.directory("home/Library/Caches/org.example.SwapApp")
        try directory.file("home/Library/Caches/org.example.SwapApp/cache.db")
        let settings = try directory.file("home/Library/Preferences/org.example.SwapApp.plist")
        let real = try directory.directory("elsewhere").appending(path: "real")
        let app = InstalledApp(url: bundle, bundleIdentifier: "org.example.SwapApp", name: "SwapApp")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let scan = await LeftoverScanner(environment: environment).scan(app, installedApps: [app])
        let found = Dictionary(scan.leftovers.map { (PathPattern.comparablePath(of: $0.url), $0.url) }) { first, _ in
            first
        }
        let scannedCache = try #require(found[PathPattern.comparablePath(of: cache)])
        let scannedSettings = try #require(found[PathPattern.comparablePath(of: settings)])
        try FileManager.default.moveItem(at: cache, to: real)
        try FileManager.default.createSymbolicLink(at: cache, withDestinationURL: real)
        let saved = try directory.file("home/Library/Preferences/saved.tmp")
        #expect(rename(saved.path(percentEncoded: false), settings.path(percentEncoded: false)) == 0)

        let plan = Uninstallation(app: app, appSize: 10_000, appRequiresPrivileges: false, scan: scan)
        let went = await plan.move(
            [bundle, scannedCache, scannedSettings], using: try service(in: directory, refusing: nil)
        )

        #expect(Set(went.trashed.map { PathPattern.comparablePath(of: $0.originalURL) })
            == Set([bundle, settings].map(PathPattern.comparablePath(of:))))
        #expect(went.failures.map(\.reason) == [.changedSinceScan])
        #expect(cache.isSymbolicLink && !real.appending(path: "cache.db").isMissing)
    }

    private func file(_ url: URL, _ kind: SearchLocation.Kind) -> Leftover {
        Leftover(
            url: url,
            kind: kind,
            match: LeftoverMatch(reason: .bundleIdentifier, confidence: .certain, sharedWith: []),
            size: 16,
            isMeasured: true,
            requiresPrivileges: false
        )
    }

    @Test func aMakersFolderTheUninstallLeavesEmptyGoesToo() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/Notes.app")
        let support = "home/Library/Application Support"
        let product = try directory.directory("\(support)/Example/Notes")
        try directory.file("\(support)/Example/Notes/data")
        let top = try directory.directory("\(support)/org.example.Notes")
        let help = try directory.directory("home/Library/Caches/com.apple.helpd/Generated/org.example.Notes")
        let plan = uninstallation(
            app: InstalledApp(url: bundle, bundleIdentifier: "org.example.Notes", name: "Notes"),
            leftovers: [file(product, .applicationSupport), file(top, .applicationSupport), file(help, .caches)]
        )

        let service = try service(in: directory, refusing: nil)
        let moves = MoveCount()

        let went = await MoveCount.$current.withValue(moves) {
            await plan.move([bundle, product, top, help], using: service)
        }

        let maker = directory.url.appending(path: "\(support)/Example")
        #expect(Set(went.trashed.map { PathPattern.comparablePath(of: $0.originalURL) })
            == Set([bundle, product, top, help, maker].map(PathPattern.comparablePath(of:))))
        #expect(moves.value == 4)
        let records = RemovalPart(source: "Notes", sourceKey: nil, tool: "applications")
            .records(of: went, sizes: [bundle: 4_096], batch: UUID())
        let size = { (url: URL) in
            let path = PathPattern.comparablePath(of: url)
            return records.first { PathPattern.comparablePath(of: $0.originalURL) == path }?.size
        }
        #expect(size(maker) == 0)
        #expect(size(product) == nil)
        #expect(size(bundle) == 4_096)
        #expect(!directory.url.appending(path: "home/Library/Caches/com.apple.helpd/Generated").isMissing)
        #expect(!directory.url.appending(path: support).isMissing)
        #expect(went.failures.isEmpty)
    }

    @Test func theQuestionKnowsTheFoldersTheMoveLeavesEmpty() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/Notes.app")
        let alone = try directory.directory("home/Library/Application Support/Example/Notes")
        let shared = try directory.directory("home/Library/Logs/Example/Notes")
        try directory.file("home/Library/Logs/Example/Other.log")
        let app = InstalledApp(url: bundle, bundleIdentifier: "org.example.Notes", name: "Notes")
        let plan = uninstallation(app: app, leftovers: [file(alone, .applicationSupport), file(shared, .logs)])
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let selection: Set<URL> = [bundle, alone, shared]

        let predicted = plan.foldersLeftEmpty(by: selection, in: environment).map(PathPattern.comparablePath(of:))
        #expect(predicted == [PathPattern.comparablePath(of: alone.deletingLastPathComponent())])

        let went = await plan.move(selection, using: try service(in: directory, refusing: nil))
        #expect(Set(went.emptied.map(PathPattern.comparablePath(of:))) == Set(predicted))
    }

    @Test func onlyAnEmptyFolderInsideALibraryLocationEverGoes() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/Notes.app")
        let cache = try directory.directory("home/Library/Caches/org.example.Notes")
        let config = try directory.directory("home/.config/Example/org.example.Notes")
        let logs = try directory.directory("home/Library/Logs/Example/Notes")
        try directory.file("home/Library/Logs/Example/.DS_Store")
        let target = try directory.directory("home/Library/Application Support/Linked/Notes")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "home/Library/Application Support/Example"),
            withDestinationURL: target.deletingLastPathComponent()
        )
        let throughLink = directory.url.appending(path: "home/Library/Application Support/Example/Notes")
        let app = InstalledApp(url: bundle, bundleIdentifier: "org.example.Notes", name: "Notes")
        let plan = uninstallation(app: app, leftovers: [
            file(cache, .caches), file(config, .hiddenHomeFiles), file(logs, .logs),
            file(throughLink, .applicationSupport),
        ])
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let candidates = MakersFolders(environment: environment, names: plan.makersFolderNames)
            .above([cache, config, logs])
        #expect(
            candidates.map(PathPattern.comparablePath(of:))
                == [PathPattern.comparablePath(of: logs.deletingLastPathComponent())]
        )
        #expect(MakersFolders(environment: environment, names: ["caches", "library"]).above([cache]).isEmpty)

        let all = [bundle, cache, config, logs, throughLink]
        let went = await plan.move(Set(all), using: try service(in: directory, refusing: nil))

        #expect(Set(went.trashed.map { PathPattern.comparablePath(of: $0.originalURL) })
            == Set(all.map(PathPattern.comparablePath(of:))))
        let kept = [
            "home/Library/Caches", "home/.config/Example", "home/Library/Logs/Example",
            "home/Library/Application Support/Example",
        ]
        for kept in kept {
            #expect(!directory.url.appending(path: kept).isMissing, "\(kept) went")
        }
    }

    @Test func anEmptiedFolderMacOSKeepsUnderTheAppsNameStays() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/Knowledge.app")
        let own = try directory.directory("home/Library/Application Support/Knowledge/org.example.knowledge")
        let plan = uninstallation(
            app: InstalledApp(url: bundle, bundleIdentifier: "org.example.knowledge", name: "Knowledge"),
            leftovers: [file(own, .applicationSupport)]
        )

        let went = await plan.move([bundle, own], using: try service(in: directory, refusing: nil))

        #expect(went.failures.isEmpty)
        #expect(Set(went.trashed.map(\.originalURL)) == [bundle, own])
        #expect(!directory.url.appending(path: "home/Library/Application Support/Knowledge").isMissing)
    }

    /// A maker's folder can be named for the developer the app's signature names rather than for its identifier,
    /// as in `BraveSoftware/Brave-Browser`: once the profile has moved, the empty folder around it goes too.
    @Test func aMakersFolderNamedForTheDeveloperIsTheMakers() throws {
        let directory = try TemporaryDirectory()
        let profile = try directory.directory("home/Library/Application Support/Seaside Works/Seaside-Browser")
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Seaside Browser.app"),
            bundleIdentifier: "org.example.browser",
            name: "Seaside Browser",
            developer: "Seaside Works, Inc."
        )
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )

        let found = MakersFolders(environment: environment, names: MakersFolders.names(of: [app])).above([profile])

        #expect(
            found.map(PathPattern.comparablePath(of:))
                == [PathPattern.comparablePath(of: profile.deletingLastPathComponent())]
        )
    }

    /// The receipt is what keeps macOS counting the package as installed, so it goes with the app. A receipt
    /// proves an app only up to a separator: `com.example.app2.pkg` is another package's.
    @Test func offersTheInstallerReceiptWithTheApp() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        for name in ["com.example.app.pkg", "com.example.app2.pkg", "com.other.thing"] {
            try directory.file("root/private/var/db/receipts/\(name).bom", bytes: 32)
            try directory.file("root/private/var/db/receipts/\(name).plist", bytes: 32)
        }
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkg-info-plist": PkgutilAnswer.packageInfo(arguments[1], location: "/")
            case "--files": "Applications/Example.app\nApplications/Example.app/Contents\n"
            default: nil
            }
        }

        let found = await Uninstallation.receiptLeftovers(
            for: app,
            receipts: ["com.example.app.pkg", "com.example.app2.pkg", "com.other.thing"],
            installedApps: [app],
            exclusions: .none,
            environment: environment, keepers: SyncedFolders(),
            pkgutil: pkgutil
        )

        #expect(found.map(\.url.lastPathComponent) == ["com.example.app.pkg.bom", "com.example.app.pkg.plist"])
        #expect(found.map(\.match.reason) == [.installerReceipt, .installerReceipt])
        #expect(found.map(\.match.confidence) == [.certain, .certain])
        #expect(found.map(\.match.isRecommended) == [true, true])
        #expect(found.map(\.kind) == [.receipts, .receipts])
    }

    @Test func anAppInstalledForOneAccountTakesItsReceiptFromThatAccountsLibrary() async throws {
        let directory = try TemporaryDirectory()
        let root = PathPattern.canonical(directory.url)
        let home = root.appending(path: "home", directoryHint: .isDirectory)
        try directory.directory("home/Applications/Example.app")
        try directory.file("home/Library/Receipts/com.example.app.pkg.bom")
        try directory.file("home/Library/Receipts/com.example.app.pkg.plist")
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: root)
        let bundle = home.appending(path: "Applications/Example.app", directoryHint: .isDirectory)
        let app = InstalledApp(url: bundle, bundleIdentifier: "com.example.app", name: "Example")
        let volume = home.path(percentEncoded: false)
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            guard arguments.prefix(2) == ["--volume", volume] else { return nil }
            switch arguments[2] {
            case "--pkgs-plist": return PkgutilAnswer.packages("com.example.app.pkg")
            case "--pkg-info-plist": return PkgutilAnswer.packageInfo(arguments[3], volume: volume, location: "")
            case "--files": return "Applications\nApplications/Example.app\nApplications/Example.app/Contents\n"
            default: return nil
            }
        }

        let found = await Uninstallation.receiptLeftovers(
            for: app, receipts: [], installedApps: [app], exclusions: .none, environment: environment,
            keepers: SyncedFolders(), pkgutil: pkgutil
        )

        #expect(found.map(\.url.lastPathComponent) == ["com.example.app.pkg.bom", "com.example.app.pkg.plist"])
        #expect(found.allSatisfy { $0.url.deletingLastPathComponent().lastPathComponent == "Receipts" })
        #expect(found.map(\.match.isRecommended) == [true, true])
    }

    @Test func keepsAReceiptWhosePackageLeftMoreOutsideTheApp() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let bundle = try directory.directory("root/Applications/Example.app")
        try directory.file("root/Library/LaunchDaemons/com.example.helper.plist", bytes: 32)
        try directory.file("root/private/var/db/receipts/com.example.app.pkg.bom", bytes: 32)
        let example = InstalledApp(url: bundle, bundleIdentifier: "com.example.app", name: "Example")
        let root = String(PathPattern.comparablePath(of: PathPattern.canonical(environment.rootDirectory)).dropFirst())
        let asking = { (daemon: Bool) -> PackageReceipts.Pkgutil in
            { arguments in
                switch arguments.first {
                case "--pkg-info-plist": PkgutilAnswer.packageInfo(arguments[1], location: root)
                case "--files":
                    "Applications/Example.app\nApplications/Example.app/Contents\n"
                        + (daemon ? "Library/LaunchDaemons/com.example.helper.plist\n" : "")
                default: nil
                }
            }
        }
        let found = { (daemon: Bool) in
            await Uninstallation.receiptLeftovers(
                for: example, receipts: ["com.example.app.pkg"], installedApps: [example], exclusions: .none,
                environment: environment, keepers: SyncedFolders(), pkgutil: asking(daemon)
            )
        }

        #expect(await found(true).map(\.match.heldBack) == [.packageLeftMore])
        #expect(await found(false).map(\.match.heldBack) == [nil])
    }

    /// A receipt whose name begins with this app's identifier can still be another installed app's, one whose
    /// identifier carries on past the separator: `org.example.synth-fx.app.pkg` installed Synth FX, not Synth.
    @Test func leavesAReceiptToTheAppItNamesMoreClosely() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let receipts = ["org.example.synth.app.pkg", "org.example.synth-fx.app.pkg"]
        for name in receipts {
            try directory.file("root/private/var/db/receipts/\(name).plist", bytes: 32)
        }
        let synth = InstalledApp(
            url: URL(filePath: "/Applications/Synth.app"), bundleIdentifier: "org.example.synth", name: "Synth"
        )
        let effects = InstalledApp(
            url: URL(filePath: "/Applications/Synth FX.app"), bundleIdentifier: "org.example.synth-fx", name: "Synth FX"
        )

        let found = await Uninstallation.receiptLeftovers(
            for: synth,
            receipts: Set(receipts),
            installedApps: [synth, effects],
            exclusions: .none,
            environment: environment, keepers: SyncedFolders()
        )

        #expect(found.map(\.url.lastPathComponent) == ["org.example.synth.app.pkg.plist"])
    }

    /// A receipt named for its package is the app's when the package wrote the app and nothing else.
    @Test func offersAReceiptWhosePackageWroteOnlyTheApp() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let bundle = try directory.directory("root/Applications/Example.app")
        let example = InstalledApp(url: bundle, bundleIdentifier: "org.example.app", name: "Example")
        for name in ["org.example.package.Example.app", "org.example.suite"] {
            try directory.file("root/private/var/db/receipts/\(name).bom", bytes: 32)
        }
        let applications = PathPattern.canonical(bundle.deletingLastPathComponent())
        let location = String(PathPattern.comparablePath(of: applications).dropFirst())
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--file-info-plist":
                arguments[1].hasSuffix("/Example.app")
                    ? PkgutilAnswer.fileInfo(
                        arguments[1], packages: "org.example.package.Example.app", "org.example.suite"
                    )
                    : PkgutilAnswer.fileInfo(arguments[1])
            case "--pkg-info-plist":
                PkgutilAnswer.packageInfo(arguments[1], location: location)
            case "--files":
                arguments[1] == "org.example.suite"
                    ? "Example.app\nExample.app/Contents\nOther.app\n"
                    : ".\nExample.app\nExample.app/Contents\nExample.app/Contents/Info.plist\n"
            default:
                nil
            }
        }

        let found = await Uninstallation.receiptLeftovers(
            for: example,
            receipts: ["org.example.package.example.app", "org.example.suite"],
            installedApps: [example],
            exclusions: .none,
            environment: environment, keepers: SyncedFolders(),
            pkgutil: pkgutil
        )

        #expect(found.map(\.url.lastPathComponent) == ["org.example.package.Example.app.bom"])
        #expect(found.map(\.match.isRecommended) == [true])
    }

    /// An app's page asks about the app's receipts twice, for its uninstall and for its own page: each question goes to
    /// `pkgutil` once, and an account with no package of its own is asked nothing more.
    @Test func asksPkgutilEachQuestionOnceAndNothingMoreOfAnAccountWithoutPackages() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let environment = SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let bundle = try directory.directory("home/Applications/Example.app")
        let example = InstalledApp(url: bundle, bundleIdentifier: "org.example.app", name: "Example")
        let asked = Mutex<[[String]: Int]>([:])
        let answers = PackageReceipts.Answers { arguments in
            asked.withLock { $0[arguments, default: 0] += 1 }
            return arguments.last == "--pkgs-plist"
                ? PkgutilAnswer.packages() : PkgutilAnswer.fileInfo(arguments.last ?? "")
        }

        _ = await Uninstallation.receiptLeftovers(
            for: example, receipts: [], installedApps: [example], exclusions: .none, environment: environment,
            keepers: SyncedFolders(), pkgutil: answers.answer
        )
        _ = await PackageReceipts.receipts(
            installing: bundle, exclusions: .none, pkgutil: answers.answer, environment: environment,
            systemExtensions: { [] }
        )

        let questions = asked.withLock { $0 }
        #expect(questions.filter { $0.value > 1 }.keys.map { $0.joined(separator: " ") }.sorted() == [])
        #expect(questions.keys.filter { $0.first == "--volume" && $0.last != "--pkgs-plist" }.isEmpty)
        #expect(questions.keys.contains(["--volume", home.path(percentEncoded: false), "--pkgs-plist"]))
    }

    @Test func asksPkgutilWhileItSearchesTheFolders() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: try directory.directory("home"),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        try directory.file("home/Library/Caches/org.example.app/data", bytes: 32)
        let bundle = try directory.directory("root/Applications/Example.app")
        let example = InstalledApp(url: bundle, bundleIdentifier: "org.example.app", name: "Example")
        let asked = Atomic(false)
        let askedInTime = Mutex<[Bool]>([])
        let scanner = LeftoverScanner(environment: environment) { url in
            let isAsked = try? await holds(within: .seconds(20)) { asked.load(ordering: .relaxed) }
            askedInTime.withLock { $0.append(isAsked == true) }
            return await FileSize.contents(of: url)
        }

        let plan = await Uninstallation.prepare(
            example, installedApps: [example], exclusions: .none, casks: [], receipts: [], systemExtensions: { [] },
            environment: environment, scanner: scanner, rivals: nil,
            answers: PackageReceipts.Answers { _ in
                asked.store(true, ordering: .relaxed)
                return nil
            }
        )

        #expect(plan.scan.leftovers.map(\.url.lastPathComponent) == ["org.example.app"])
        #expect(askedInTime.withLock { $0 } == [true])
    }

    @Test func offersNoReceiptWhenNoneNamesTheApp() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        try directory.file("root/private/var/db/receipts/com.example.appointments.bom", bytes: 32)

        let found = await Uninstallation.receiptLeftovers(
            for: app,
            receipts: ["com.example.appointments"],
            installedApps: [app],
            exclusions: .none,
            environment: environment, keepers: SyncedFolders()
        )

        #expect(found.isEmpty)
    }

    private func machines(managedBy identifiers: [String], paths: [String] = ["Library/Example/Machines"])
        -> SpaceInventory.Definition {
        SpaceInventory.Definition(
            id: "machines",
            category: .virtualMachines,
            paths: paths + ["/Library/Example/Shared"],
            handling: .readOnly,
            managedBy: .init(identifiers: identifiers, leftBehind: .holdsWorkMadeWithTheApp)
        )
    }

    private func leftoversOfManagedAreas(
        of app: InstalledApp,
        among installedApps: [InstalledApp],
        exclusions: Exclusions = .none,
        areas: [SpaceInventory.Definition],
        environment: SearchEnvironment
    ) async -> [Leftover] {
        let matcher = await LeftoverScanner(environment: environment, exclusions: exclusions)
            .matcher(for: app, installedApps: installedApps)
        return await Uninstallation.leftoversOfManagedAreas(
            of: app, matcher: matcher, exclusions: exclusions, environment: environment, keepers: SyncedFolders(),
            areas: areas
        )
    }

    @Test func listsWhatAnAreaTheAppManagesKeepsInTheHomeForReview() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.file("home/Library/Example/Machines/one/disk.img", bytes: 4_096)
        try directory.file("root/Library/Example/Shared/runtime.img", bytes: 4_096)
        let app = InstalledApp(
            url: try directory.directory("home/Applications/Machines.app"),
            bundleIdentifier: "org.example.machines",
            name: "Machines"
        )
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))

        let found = await leftoversOfManagedAreas(
            of: app, among: [app], areas: [machines(managedBy: ["org.example.machines"])], environment: environment
        )

        let leftover = try #require(found.first)
        #expect(found.count == 1, "the place every account shares was offered")
        #expect(PathPattern.comparablePath(of: leftover.url) == PathPattern.comparablePath(
            of: home.appending(path: "Library/Example/Machines")
        ))
        #expect(leftover.match.reason == .managedByTheApp)
        #expect(leftover.match.confidence == .certain)
        #expect(leftover.match.heldBack == .holdsWorkMadeWithTheApp)
        #expect(!leftover.match.isRecommended)
        #expect(leftover.isMeasured && leftover.size >= 4_096)
    }

    @Test func anotherCopyOrAnotherAppThatManagesTheAreaUsesItToo() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.file("home/Library/Example/Machines/one/disk.img", bytes: 4_096)
        func app(_ name: String, _ identifier: String) throws -> InstalledApp {
            InstalledApp(
                url: try directory.directory("home/Applications/\(name).app"), bundleIdentifier: identifier, name: name
            )
        }
        let machinesApp = try app("Machines", "org.example.machines")
        let copy = try app("Machines Beta", "org.example.machines")
        let fleet = try app("Fleet", "org.example.fleet")
        let bystander = try app("Notes", "org.example.notes")
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))

        let found = await leftoversOfManagedAreas(
            of: machinesApp,
            among: [machinesApp, copy, fleet, bystander],
            areas: [machines(managedBy: ["org.example.machines", "org.example.fleet"])],
            environment: environment
        )

        let leftover = try #require(found.first)
        #expect(leftover.match.sharedWith == ["org.example.fleet"])
        #expect(leftover.match.otherCopies.map(PathPattern.comparablePath(of:)) == [
            PathPattern.comparablePath(of: copy.url)
        ])
    }

    @Test func leavesAnAreaToTheAppsThatManageItAndToExclusions() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let disk = try directory.file("home/Library/Example/Machines/one/disk.img", bytes: 4_096)
        let place = disk.deletingLastPathComponent().deletingLastPathComponent()
        let app = InstalledApp(
            url: try directory.directory("home/Applications/Machines.app"),
            bundleIdentifier: "org.example.machines",
            name: "Machines"
        )
        let notes = InstalledApp(
            url: try directory.directory("home/Applications/Notes.app"),
            bundleIdentifier: "org.example.notes",
            name: "Notes"
        )
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))
        let area = machines(managedBy: ["org.example.machines"])

        let forAnotherApp = await leftoversOfManagedAreas(
            of: notes, among: [app, notes], areas: [area], environment: environment
        )
        let excluded = await leftoversOfManagedAreas(
            of: app, among: [app], exclusions: Exclusions(paths: [place]), areas: [area], environment: environment
        )
        let holdingAnExclusion = await leftoversOfManagedAreas(
            of: app, among: [app], exclusions: Exclusions(paths: [disk]), areas: [area], environment: environment
        )
        let missing = await leftoversOfManagedAreas(
            of: app,
            among: [app],
            areas: [machines(managedBy: ["org.example.machines"], paths: ["Library/Example/Nothing"])],
            environment: environment
        )

        #expect(forAnotherApp.isEmpty)
        #expect(excluded.isEmpty)
        #expect(holdingAnExclusion.map(\.match.heldBack) == [.holdsAnExclusion])
        #expect(missing.isEmpty)
    }

    @Test func uninstallingXcodeListsItsSimulatorsUnselected() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.file("home/Library/Developer/CoreSimulator/Devices/device_set.plist", bytes: 351)
        let xcode = InstalledApp(
            url: try directory.directory("home/Applications/Xcode.app"),
            bundleIdentifier: "com.apple.dt.Xcode",
            name: "Xcode"
        )
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))

        let plan = await Uninstallation.prepare(xcode, installedApps: [xcode], environment: environment)

        let devices = try #require(plan.scan.leftovers.first { $0.url.lastPathComponent == "Devices" })
        #expect(devices.match.reason == .managedByTheApp)
        #expect(devices.match.heldBack == .holdsSimulators)
        #expect(!plan.suggestedSelection(canUseHelper: true).contains(devices.url))
    }

    @Test func aPlaceOfAManagedAreaInAFolderTheScanListsIsNotListedAgain() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.file("home/Library/Application Support/CrossOver/Bottles/Steam/drive_c/windows/win.ini", bytes: 4_096)
        try directory.file("home/Library/Application Support/CrossOver/support/scripts.d/hook", bytes: 128)
        let crossOver = InstalledApp(
            url: try directory.directory("home/Applications/CrossOver.app"),
            bundleIdentifier: "com.codeweavers.CrossOver",
            name: "CrossOver"
        )
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url.appending(path: "root"))

        let plan = await Uninstallation.prepare(crossOver, installedApps: [crossOver], environment: environment)

        let paths = plan.scan.leftovers.map { PathPattern.comparablePath(of: $0.url) }
        let bottles = plan.scan.leftovers.filter { $0.url.lastPathComponent == "Bottles" }
        #expect(bottles.count == 1, "\(paths)")
        #expect(bottles.first?.match.heldBack == .holdsVirtualMachines)
        let inside = paths.filter { path in paths.contains { $0 != path && PathComponents.isPath(path, inside: $0) } }
        #expect(inside.isEmpty, "\(inside)")
    }
}

/// Anything Peel selects on its own has to pass the guard, and the helper when it needs one, or it would be
/// offered and then refused at the last step. This suite scans every app installed on the Mac running the
/// tests, which takes minutes, so it runs only when `PEEL_TEST_THIS_MAC=1` is set. It fails when it finds no
/// app, since then nothing was checked.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["PEEL_TEST_THIS_MAC"] != nil))
struct SuggestedSelectionOnThisMacTests {
    /// Every app is scanned once, and both tests share the result.
    private static let uninstallations = Task {
        let apps = await AppCatalog.installedApps()
        var plans: [Uninstallation] = []
        for app in apps {
            plans.append(await Uninstallation.prepare(app, installedApps: apps))
        }
        return plans
    }

    @Test func everythingSelectedOnThisMacMayActuallyBeRemoved() async {
        let guardian = RemovalGuard(environment: .current)
        let plans = await Self.uninstallations.value
        #expect(!plans.isEmpty, "no app was found, so nothing was checked")

        let reach = HelperReach(environment: .current)
        for uninstallation in plans {
            let app = uninstallation.app
            let needsTheHelper = Set(uninstallation.scan.leftovers.filter(\.requiresPrivileges).map(\.url))
            for url in uninstallation.suggestedSelection(canUseHelper: true) where url != app.url {
                #expect(guardian.allowsRemoval(of: url), "\(app.name): the guard refuses \(url.path(percentEncoded: false))")
                #expect(
                    !needsTheHelper.contains(url) || !reach.isBeyond(url, leaving: app.url),
                    "\(app.name): the helper refuses \(url.path(percentEncoded: false))"
                )
            }
        }
    }

    /// The other half of the same rule: nothing shared with another installed app, or another copy of the app, is
    /// ever selected.
    @Test func nothingSharedWithAnotherAppIsSelected() async {
        for uninstallation in await Self.uninstallations.value {
            let app = uninstallation.app
            let suggested = uninstallation.suggestedSelection(canUseHelper: true)
            for leftover in uninstallation.scan.leftovers where suggested.contains(leftover.url) {
                let users =
                    leftover.match.sharedWith + leftover.match.otherCopies.map { $0.path(percentEncoded: false) }
                #expect(!leftover.match.isShared, "\(app.name): \(leftover.url.lastPathComponent) is shared with \(users)")
                #expect(leftover.match.confidence >= .likely, "\(app.name): \(leftover.url.lastPathComponent) is only a guess")
            }
        }
    }
}
