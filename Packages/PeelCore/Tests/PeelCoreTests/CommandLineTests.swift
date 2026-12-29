import ArgumentParser
import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import Synchronization
import Testing

struct CommandLineTests {
    /// A Brewfile is written from Homebrew's own list, and Homebrew is not asked when it has no copy of its
    /// definitions on this Mac. Telling someone without Homebrew to run `brew update` names a command they
    /// can't run.
    @Test func saysWhyHomebrewHasNoListInTheWayThatFits() {
        #expect(InventoryCommand.noDefinitions(Homebrew.BrewToRun()) == "Homebrew isn't installed.")
        let runs = Homebrew.BrewToRun(executable: URL(filePath: "/opt/brew/bin/brew"))
        #expect(InventoryCommand.noDefinitions(runs, inTerminal: "brew") == "Homebrew has no list of packages on this Mac. Run `brew update` first.")
        #expect(InventoryCommand.noDefinitions(runs, inTerminal: "/opt/brew/bin/brew").hasSuffix("Run `/opt/brew/bin/brew update` first."))
        let chosen = HomebrewChoice.Unrunnable(brew: URL(filePath: "/opt/brew/bin/brew"), refusal: .notAProgram)
        #expect(InventoryCommand.noDefinitions(Homebrew.BrewToRun(unrunnableChoice: chosen)) == "Peel runs only the brew chosen in its Settings, /opt/brew/bin/brew, and that one can't be run.")
        let theirs = HomebrewChoice.Unrunnable(
            brew: URL(filePath: "/opt/homebrew/bin/brew"), refusal: .ownedByAnotherAccount(owner: "admin")
        )
        #expect(InventoryCommand.noDefinitions(Homebrew.BrewToRun(refused: theirs)) == "Peel doesn't run the brew in /opt/homebrew/bin/brew: the account admin owns it.")
        let unnamed = HomebrewChoice.Unrunnable(
            brew: URL(filePath: "/opt/homebrew/bin/brew"), refusal: .ownedByAnotherAccount(owner: nil)
        )
        #expect(InventoryCommand.noDefinitions(Homebrew.BrewToRun(refused: unnamed)) == "Peel doesn't run the brew in /opt/homebrew/bin/brew: another account owns it.")
    }

    /// A list of apps says nothing of Homebrew on a Mac without it, and says why when Homebrew is there and did
    /// not answer.
    @Test func speaksOfHomebrewOnlyWhereItIsInstalled() {
        #expect(InventoryCommand.homebrewNote(isInstalled: false, why: "Homebrew isn't installed.") == nil)
        #expect(
            InventoryCommand.homebrewNote(isInstalled: true, why: "Error: no network")
                == "Homebrew didn't answer, so no app is marked as installed by it.\nError: no network"
        )
    }

    @Test func addsNothingAfterItsOwnSentenceWhenHomebrewPrintedNothing() {
        let silent = Homebrew.CommandFailure(output: "")
        #expect(
            InventoryCommand.homebrewNote(isInstalled: true, why: silent.output)
                == "Homebrew didn't answer, so no app is marked as installed by it."
        )
        #expect(CaskLookup.Answer(failure: silent).note == "Homebrew didn't answer, so what only its casks know is missing.")
    }

    @Test func aListOfAppsSaysWhatItCouldNotRead() {
        let studio = URL(filePath: "/Volumes/Studio/Apps", directoryHint: .isDirectory)

        #expect(Output.unreadableNote(for: AppScan(apps: [], unreadable: [], needsFullDiskAccess: false)) == nil)
        #expect(
            Output.unreadableNote(for: AppScan(apps: [], unreadable: [studio], needsFullDiskAccess: false))
                == "Peel couldn't look inside /Volumes/Studio/Apps, so something may be there that isn't listed."
        )
        let leftOut = AppScan(apps: [], foldersLeftOut: [
            AppFolders.LeftOut(folder: URL(filePath: "/Volumes/Backup"), refusal: .tooBroad),
        ])
        #expect(Output.unreadableNote(for: leftOut)?.contains("no longer looks in /Volumes/Backup") == true)
        let listUnread = AppScan(apps: [], unreadable: [], needsFullDiskAccess: false, chosenFolders: nil)
        #expect(Output.unreadableNote(for: listUnread) == "Peel can't read its list of app folders, so the apps in them aren't listed. Start it over in Settings > General > App Folders.")
        let damaged = AppScan(apps: [], chosenFolders: nil, whyListOfFoldersUnreadable: .damaged)
        #expect(Output.unreadableNote(for: damaged)?.hasSuffix("App Folders. The file's contents aren't in a form Peel can read.") == true)
    }

    /// An app the terminal can't move for want of App Management needs no administrator, so the command names the
    /// permission to give instead.
    @Test func saysWhichPermissionKeepsAnAppInPlace() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "org.example.app", name: "Example"
        )
        func why(privacy: Bool, beyond: Bool) -> String {
            UninstallCommand.whyItCannotMove(app, isProtectedByPrivacy: privacy, isBeyondTheHelper: beyond).description
        }
        #expect(why(privacy: true, beyond: false).contains("App Management"))
        #expect(!why(privacy: true, beyond: false).contains("administrator"))
        #expect(why(privacy: false, beyond: false).contains("administrator"))
        let beyond = why(privacy: false, beyond: true)
        #expect(beyond.contains("in Finder") && !beyond.contains("Peel app"), "the app would send it back here")
        #expect(beyond.hasSuffix(Output.finderCanDelete))
    }

    @Test func anAppTheAccountCanMoveIsNeverRefusedForWantOfAppManagement() {
        let editor = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.editor", name: "Editor"
        )
        func why(needsAnAdministrator: Bool, isProtected: Bool) -> String? {
            UninstallCommand.whyItStays(
                uninstallation(app: editor, leftovers: [], appRequiresPrivileges: needsAnAdministrator),
                isProtectedByPrivacy: { _ in isProtected }
            )?.description
        }

        #expect(why(needsAnAdministrator: false, isProtected: true) == nil)
        #expect(why(needsAnAdministrator: true, isProtected: true)?.contains("App Management") == true)
        #expect(why(needsAnAdministrator: true, isProtected: false)?.contains("administrator access") == true)
    }

    @Test func theMoveRefusesNothingToAnAppAlreadyInTheTrash() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("home/.Trash/Editor.app")
        let service = TrashService(environment: SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )) { $0 }
        let editor = InstalledApp(url: bundle, bundleIdentifier: "org.example.editor", name: "Editor")
        var plan = uninstallation(app: editor, leftovers: [])
        #expect(await UninstallCommand.refusalOfTheMove(of: plan, by: service) == .guarded(.protectedLocation))

        plan.isAppInTheTrash = true

        #expect(await UninstallCommand.refusalOfTheMove(of: plan, by: service) == nil)
    }

    @Test func anAppPeelNeverMovesIsNotToldToQuitFirst() {
        func app(_ name: String, isSystemProtected: Bool = false) -> InstalledApp {
            InstalledApp(
                url: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory),
                bundleIdentifier: "org.example.\(name.lowercased())", name: name, isSystemProtected: isSystemProtected
            )
        }
        func reasons(_ app: InstalledApp, needsAnAdministrator: Bool = false) -> [String] {
            UninstallCommand.reasonsItStays(
                Uninstallation(
                    app: app, appSize: 1, appRequiresPrivileges: needsAnAdministrator,
                    scan: LeftoverScan(leftovers: [], unreadableLocations: [])
                ),
                excluded: "Excluded.", running: "Quit it first."
            )
        }

        #expect(reasons(app("Notes", isSystemProtected: true)) == ["macOS protects Notes, so it can't be removed."])
        #expect(reasons(app("Editor")) == ["Excluded.", "Quit it first."])
        let inOrder = reasons(app("Admin"), needsAnAdministrator: true)
        #expect(inOrder.count == 3 && inOrder.prefix(2) == ["Excluded.", "Quit it first."])
    }

    @Test func leftoversSaysWhyTheAppItselfWouldStay() throws {
        let editor = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.editor", name: "Editor"
        )
        let notes = InstalledApp(
            url: URL(filePath: "/System/Applications/Notes.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.notes", name: "Notes", isSystemProtected: true
        )
        let cache = leftover(URL(filePath: "/Users/me/Library/Caches/com.example.editor"))
        let scan = LeftoverScan(leftovers: [cache], unreadableLocations: [])
        let needsAnAdministrator = Uninstallation(app: editor, appSize: 1, appRequiresPrivileges: true, scan: scan)
        var beyondTheHelper = needsAnAdministrator
        beyondTheHelper.isAppBeyondTheHelper = true

        #expect(UninstallCommand.whyItStays(uninstallation(app: editor, leftovers: [cache])) == nil)
        let protected = UninstallCommand.whyItStays(uninstallation(app: notes, leftovers: [cache]))?.description
        #expect(protected == "macOS protects Notes, so it can't be removed.")
        #expect(UninstallCommand.whyItStays(needsAnAdministrator)?.description.contains("with the Peel app") == true)
        #expect(UninstallCommand.whyItStays(beyondTheHelper)?.description.contains("in Finder") == true)

        let report = { (stays: String?) throws -> [String: Any] in
            let leftovers = LeftoversCommand.Report(
                app: notes, appSize: nil, leftovers: [cache],
                scan: LeftoverScan(leftovers: [], unreadableLocations: []), appStays: stays
            )
            let json = try Output.jsonText(leftovers)
            return try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        }
        #expect(try report(protected)["appStays"] as? String == protected)
        #expect(try report(nil)["appStays"] is NSNull, "a script always finds the key")
    }

    @Test func saysHomebrewKeepsListingAnAppWhoseCaskroomRecordStays() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.editor", name: "Editor"
        )
        let cask = HomebrewPackage(
            name: "editor", kind: .cask, installedVersion: "1.0", appNames: ["Editor.app"],
            appTargets: ["/Applications/Editor.app"]
        )
        let record = Leftover(
            url: URL(filePath: "/opt/homebrew/Caskroom/editor", directoryHint: .isDirectory),
            kind: .homebrewReceipt,
            match: LeftoverMatch(reason: .homebrewReceipt, confidence: .certain, sharedWith: []),
            size: 10,
            isMeasured: true,
            requiresPrivileges: false
        )
        let scan = LeftoverScan(leftovers: [record], unreadableLocations: [])
        let editor = Uninstallation(app: app, appSize: 1, appRequiresPrivileges: false, scan: scan)
        let homebrew = CaskLookup.Answer(casks: [cask])

        let keepingIt = UninstallPlan.make(editor, keepLeftovers: true) { _ in nil }
        #expect(UninstallCommand.whatStays(keepingIt, app: app, homebrew: homebrew, scan: scan) == [
            "Homebrew installed Editor and will keep listing it as installed. To take it off that list, run `brew uninstall --cask editor`: Homebrew then carries out the cask's own uninstall steps, which can delete files for good.",
        ])
        let movingIt = UninstallPlan.make(editor, keepLeftovers: false) { _ in nil }
        #expect(UninstallCommand.whatStays(movingIt, app: app, homebrew: homebrew, scan: scan).isEmpty)
        let folder = URL(filePath: "/Applications/Editor 2", directoryHint: .isDirectory)
        let said = [["Themes/Mine", "a", "b", "c", "d", "e"], nil].map { added in
            UninstallCommand.whatStays(
                keepingIt, app: app, homebrew: homebrew, scan: scan,
                foldersHomebrewDeletes: [FolderHomebrewDeletes(folder: folder, added: added)]
            ).last
        }
        #expect(said == [
            "Homebrew then deletes the whole folder /Applications/Editor 2, with what was added to it or changed in it since it was installed: Themes/Mine, a, b, c, and 2 more items. Copy what you want to keep somewhere else first.",
            "Homebrew then deletes the whole folder /Applications/Editor 2, with anything you added to it or changed in it. Copy what you want to keep somewhere else first.",
        ])
        let elsewhere = CaskLookup.Answer(casks: [cask], brew: "'/opt/my brew/bin/brew'")
        #expect(UninstallCommand.whatStays(keepingIt, app: app, homebrew: elsewhere, scan: scan).first?
            .contains("run `'/opt/my brew/bin/brew' uninstall --cask editor`:") == true)
    }

    /// What the Trash can't bring back is said before the question in every output: with `--json` on standard error.
    @Test(.launchdHasEveryJob) func warnsOfWhatTheTrashCantBringBack() async throws {
        let directory = try TemporaryDirectory()
        let mullvad = InstalledApp(
            url: try directory.directory("root/Applications/Mullvad VPN.app"),
            bundleIdentifier: "net.mullvad.vpn", name: "Mullvad VPN"
        )
        try directory.file(
            "root/Library/LaunchDaemons/net.mullvad.daemon.plist",
            contents: PropertyListSerialization.data(
                fromPropertyList: ["Label": "net.mullvad.daemon"], format: .xml, options: 0
            )
        )
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let uninstallsItself = await UninstallsItself.of(mullvad, environment: environment)
        let warnings = UninstallCommand.warnings(
            moving: [mullvad.url], of: mullvad,
            uninstallsItself: uninstallsItself, leftInTheSystem: nil, commandToRunFirst: nil, resettingPrivacy: true
        )
        #expect(warnings.count == 2)
        #expect(warnings.contains { $0.contains("privacy permissions") })
        #expect(warnings.contains { $0.contains("logs this Mac out") })
        #expect(UninstallCommand.warnings(
            moving: [], of: mullvad, uninstallsItself: uninstallsItself,
            leftInTheSystem: nil, commandToRunFirst: nil, resettingPrivacy: false
        ).isEmpty)
    }

    @Test func saysWhatRootCertificateStaysTrustedOnceTheAppGoes() {
        let proxyman = InstalledApp(
            url: URL(filePath: "/Applications/Proxyman.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.proxyman.NSProxy", name: "Proxyman", teamIdentifier: "3X57WP8E8V"
        )
        let charles = InstalledApp(
            url: URL(filePath: "/Applications/Charles.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.xk72.Charles", name: "Charles", teamIdentifier: "9A5PCU4FSD"
        )

        #expect(UninstallCommand.warnings(
            moving: [proxyman.url], of: proxyman, uninstallsItself: nil, trustedRoot: TrustedRoot.of(proxyman),
            leftInTheSystem: nil, commandToRunFirst: nil, resettingPrivacy: false
        ) == [
            "Proxyman's root certificate stays trusted on this Mac after the app goes. To stop trusting it, choose Certificate > Reset all Proxyman Certificates in Proxyman first.",
        ])
        #expect(UninstallCommand.warnings(
            moving: [charles.url], of: charles, uninstallsItself: nil, trustedRoot: TrustedRoot.of(charles),
            leftInTheSystem: nil, commandToRunFirst: nil, resettingPrivacy: false
        ) == [
            "Charles's root certificate stays trusted on this Mac after the app goes. To stop trusting it, open the certificate whose name begins with Charles Proxy in Keychain Access and change its trust settings.",
        ])
        #expect(
            UninstallCommand.warnings(
                moving: [], of: proxyman, uninstallsItself: nil, trustedRoot: TrustedRoot.of(proxyman),
                leftInTheSystem: nil, commandToRunFirst: nil, resettingPrivacy: false
            ).isEmpty
        )
    }

    @Test func theUninstallPlanSaysWhichEmptiedFoldersGoToo() {
        let one = URL(filePath: "/Users/someone/Library/Application Support/Example")
        let two = URL(filePath: "/Users/someone/Library/Logs/Example")
        #expect(UninstallCommand.leftEmptyNote([]) == nil)
        #expect(UninstallCommand.leftEmptyNote([one])
            == "/Users/someone/Library/Application Support/Example goes too, since nothing else is in it.")
        #expect(UninstallCommand.leftEmptyNote([one, two])
            == "/Users/someone/Library/Application Support/Example, /Users/someone/Library/Logs/Example go too, since nothing else is in them.")
    }

    @Test func takesTheAppsIconOutOfTheDockOnceItIsInTheTrash() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app", name: "Example"
        )
        let trashed = URL(filePath: "/Users/me/.Trash/Example.app")
        let moved = TrashResult(trashed: [TrashedItem(originalURL: app.url, trashedURL: trashed, date: .now)])

        #expect(UninstallCommand.takesOutDockIcon(of: app, after: moved, keeping: false))
        #expect(!UninstallCommand.takesOutDockIcon(of: app, after: moved, keeping: true))
        #expect(!UninstallCommand.takesOutDockIcon(of: app, after: TrashResult(), keeping: false))
        let note = UninstallCommand.dockNote(for: app, isInTheDock: true, keeping: false)
        #expect(note?.contains("--keep-in-dock") == true)
        #expect(note?.contains("restarts the Dock, which brings minimized windows back") == true)
        #expect(UninstallCommand.dockNote(for: app, isInTheDock: false, keeping: false) == nil)
        #expect(UninstallCommand.dockNote(for: app, isInTheDock: true, keeping: true) == nil)
    }

    @Test func saysWhatMacOSStillStartsFromTheTrash() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app", name: "Example"
        )
        let trashed = URL(filePath: "/Users/me/.Trash/Example.app")
        var noted = TrashResult(trashed: [TrashedItem(originalURL: app.url, trashedURL: trashed, date: .now)])
        noted.startsFromTheTrash = [app.url]

        let note = UninstallCommand.startsFromTheTrashNote(for: app, after: noted)
        #expect(note?.hasPrefix("macOS still starts the background items of Example from the Trash") == true)
        #expect(note?.contains("Login Items & Extensions") == true)
        #expect(UninstallCommand.startsFromTheTrashNote(for: app, after: TrashResult()) == nil)
    }

    /// A line that runs what moved fails in every new shell, so the note says what the person can do about it.
    @Test func theShellNoteSaysWhatToDoWithTheLines() {
        let references = [
            ShellReferences.Reference(file: URL(filePath: "/Users/me/.zshrc"), line: 12),
            ShellReferences.Reference(file: URL(filePath: "/Users/me/.zprofile"), line: 3),
        ]

        #expect(UninstallCommand.shellNote(for: references) == "Your shell startup files still name what moved, at /Users/me/.zshrc:12, /Users/me/.zprofile:3. If a new shell shows an error, remove or change those lines: Peel reads them and never changes them.")
    }

    @Test func anAgentAPersonCanAlsoInstallIsSaidToGoWithWhoeverInstalledIt() throws {
        let elastic = try #require(ManagedAgent.of(team: "2BT3HPN62Z", identifier: "co.elastic.endpoint"))
        let falcon = try #require(ManagedAgent.of(team: "X9E956P446", identifier: "com.crowdstrike.falcon.App"))
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "com.example.app", name: "Example"
        )

        let byAPerson = UninstallCommand.said(.byYourOrganization(elastic), of: app, isAdministrator: true)
        let byAnOrganization = UninstallCommand.said(.byYourOrganization(falcon), of: app, isAdministrator: true)

        #expect(byAPerson?.description.hasPrefix(
            "Elastic Agent is removed by whoever installed it: on a Mac an organization manages, its IT administrator, otherwise the instructions from its maker."
        ) == true)
        #expect(byAnOrganization?.description.hasPrefix(
            "Your organization manages this Mac with \(falcon.name), and your IT administrator removes Example."
        ) == true)
    }

    @Test func aJobStoppedForTheMoveThatDidNotStartAgainIsToldWhyAndHowToStartIt() throws {
        let answered = JobNotStarted(label: "org.example.server", reason: .answered("Input/output error"))
        let notAsked = JobNotStarted(label: "org.example.agent", reason: .mayRunNotKnown)
        var result = TrashResult()
        result.jobsNotStarted = [answered, notAsked]
        let app = URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory)
        let json = try Output.jsonText(UninstallCommand.report(
            app: InstalledApp(url: app, bundleIdentifier: "com.example.editor", name: "Editor"),
            plan: UninstallPlan(app: app, items: [], needsAdministrator: 0, needsReview: 0), result: result,
            privacy: nil, scan: LeftoverScan(leftovers: [], unreadableLocations: [])
        ))
        let report = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let jobs = try #require(report["jobsNotStarted"] as? [[String: Any]])

        #expect(UninstallCommand.jobNote(for: answered)
            == "org.example.server was stopped so its app could move, but launchd did not start it again: Input/output error")
        #expect(UninstallCommand.jobNote(for: notAsked)
            == "org.example.agent was stopped so its app could move, but Peel did not start it again, because macOS did not say whether System Settings allows it to run. To start it, open Peel, choose View > Background Items, select it, and click Load.")
        #expect(jobs.map { $0["label"] as? String } == ["org.example.server", "org.example.agent"])
        #expect(jobs.map { $0["reason"] as? String } == ["answered", "mayRunNotKnown"])
        #expect(jobs.first?["answer"] as? String == "Input/output error")
        #expect(jobs.last?["answer"] is NSNull)
    }

    /// A dry run moves nothing, so what would stop the move now, an app still running or a permission missing, is
    /// said beside the plan instead of standing in for it.
    @Test func aDryRunShowsThePlanAndSaysWhatWouldStopTheMove() throws {
        let failure = CommandFailure("Quit Example first. Still running: org.example.app.")
        #expect(try UninstallCommand.note(for: failure, dryRun: true) == failure.description)
        #expect(throws: CommandFailure.self) { try UninstallCommand.note(for: failure, dryRun: false) }
        #expect(try UninstallCommand.note(for: nil, dryRun: false) == nil)
    }

    /// Moving a browser's web app takes away only its shortcut, so the plan says where the app itself is removed.
    @Test func saysAWebAppStaysInItsBrowser() {
        let music = InstalledApp(
            url: URL(filePath: "/Users/me/Applications/Chrome Apps.localized/Music.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.Browser.app.abcdefghijklmnop", name: "Music",
            webApp: .browser(identifier: "org.example.Browser")
        )
        let note = UninstallCommand.webAppNote(for: music, browserName: "Example Browser")
        #expect(note?.contains("uninstall it in Example Browser") == true)
        let wiki = InstalledApp(
            url: URL(filePath: "/Users/me/Applications/Wiki.app"), bundleIdentifier: "com.apple.Safari.WebApp.X",
            name: "Wiki", webApp: .safari
        )
        #expect(UninstallCommand.webAppNote(for: wiki, browserName: "Safari") == nil)
    }

    @Test func parsesByteSizes() {
        #expect(ByteSize(argument: "2048")?.bytes == 2_048)
        #expect(ByteSize(argument: "500KB")?.bytes == 500_000)
        #expect(ByteSize(argument: "1.5gb")?.bytes == 1_500_000_000)
        #expect(ByteSize(argument: "10 M")?.bytes == 10_000_000)
        #expect(ByteSize(argument: "3T")?.bytes == 3_000_000_000_000)
        #expect(ByteSize(argument: "-1MB") == nil)
        #expect(ByteSize(argument: "big") == nil)
        #expect(ByteSize(argument: "MB") == nil)
    }

    /// A terminal gives an emoji and a wide East Asian character two cells, and a combining mark none.
    @Test func alignsColumnsByTerminalCells() {
        #expect(Output.paddedCells([["📷 Photos", "1 kB", "x"], ["Café", "10 kB", "y"]]) == ["📷 Photos  1 kB   x", "Café       10 kB  y"])
        #expect(Output.paddedCells([["日本語", "a"], ["abc", "b"], ["e\u{301}", "c"], ["🇷🇴❤️", "d"]]) == [
            "日本語  a", "abc     b", "e\u{301}       c", "🇷🇴❤️    d",
        ])
    }

    /// `man peel` reads `Support/peel.1`, which `Scripts/generate_manual.py` writes again when a command is added.
    @Test func theManualPageNamesEveryCommand() throws {
        let page = try String(contentsOf: StringCatalogTests.repository.appending(path: "Support/peel.1"), encoding: .utf8)
        func names(of command: any ParsableCommand.Type) -> [String] {
            command.configuration.subcommands.flatMap { [$0.configuration.commandName ?? ""] + names(of: $0) }
        }

        let missing = names(of: PeelCommand.self).filter { !page.contains(".It Em \($0)\n") }

        #expect(missing.isEmpty, "Missing from Support/peel.1: \(missing). Run Scripts/generate_manual.py after a Debug build.")
    }

    /// A table is written at once, rather than a row at a time: a search lists up to 2,000 rows.
    @Test func writesATableAtOnce() {
        let collected = Output.Collected()
        Output.$collected.withValue(collected) {
            Output.table([["1 kB", "/a"], ["2 kB", "/b"], ["3 kB", "/c"]], indent: "  ")
        }

        #expect(collected.writes == 1)
        #expect(collected.output == "  1 kB  /a\n  2 kB  /b\n  3 kB  /c\n")
    }

    @Test func aBundleThatIsNoAppIsNotTakenForOne() throws {
        let directory = try TemporaryDirectory()
        let pane = try directory.directory("PreferencePanes/Fake.prefPane")
        _ = try directory.file("PreferencePanes/Fake.prefPane/Contents/Info.plist", contents: Data(
            #"<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.example.pane</string></dict></plist>"#.utf8
        ))

        #expect(throws: AppLookup.Failure.unreadable(pane.path(percentEncoded: false), .notAnApp)) {
            try AppLookup.app(matching: pane.path(percentEncoded: false), in: [])
        }
    }

    @Test func anAppThatCantBeReadIsSaidWhy() throws {
        let directory = try TemporaryDirectory()
        _ = try directory.file("Debug-iphonesimulator/Pocket.app/Info.plist", contents: Data(
            #"<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.example.pocket</string></dict></plist>"#.utf8
        ))
        let pocket = directory.url.appending(path: "Debug-iphonesimulator/Pocket.app").path(percentEncoded: false)
        let empty = try directory.directory("Mac/Empty.app/Contents").deletingLastPathComponent().path(percentEncoded: false)

        #expect(throws: AppLookup.Failure.unreadable(pocket, .builtForAnotherPlatform)) {
            try AppLookup.app(matching: pocket, in: [])
        }
        #expect(throws: AppLookup.Failure.unreadable(empty, .noInfo)) {
            try AppLookup.app(matching: empty, in: [])
        }
    }

    /// A link to an app that isn't listed finds that app too, never the link, whose identity is the app's own.
    @Test func aLinkFindsTheAppItLeadsToWhenItIsNotListed() throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Elsewhere/Example.app")
        _ = try directory.file("Elsewhere/Example.app/Contents/Info.plist", contents: Data(
            #"<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.example.linked</string></dict></plist>"#.utf8
        ))
        let link = directory.url.appending(path: "Example.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: bundle)

        let found = try AppLookup.app(matching: link.path(percentEncoded: false), in: [])
        #expect(found.bundleIdentifier == "org.example.linked")
        #expect(found.url.deletingLastPathComponent().lastPathComponent == "Elsewhere")
    }

    /// `peel uninstall /applications/example.app`, or a link to the app, finds the installed app itself: never
    /// the link, and never a second record of the same bundle, which would share every file with the first.
    @Test func findsAnInstalledAppUnderAnotherSpelling() throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/Example.app")
        let link = directory.url.appending(path: "Example Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: bundle)
        let installed = InstalledApp(url: bundle, bundleIdentifier: "com.example.app", name: "Example")

        #expect(try AppLookup.app(matching: link.path(percentEncoded: false), in: [installed]) == installed)
        #expect(
            try AppLookup.app(
                matching: directory.url.appending(path: "applications/example.app").path(percentEncoded: false),
                in: [installed]
            ) == installed
        )
    }

    /// `peel` runs with the user's locale, and under Turkish rules `iina` does not match `IINA`. App names are
    /// compared without the locale's rules.
    @Test func findsAnAppByNameWhateverTheLocalesRules() throws {
        #expect("IINA".compare("iina", options: .caseInsensitive, range: nil, locale: Locale(identifier: "tr_TR")) != .orderedSame)
        let iina = InstalledApp(url: URL(filePath: "/Applications/IINA.app", directoryHint: .isDirectory), bundleIdentifier: "com.colliderli.iina", name: "IINA")
        let firefox = InstalledApp(url: URL(filePath: "/Applications/Firefox.app", directoryHint: .isDirectory), bundleIdentifier: "org.mozilla.firefox", name: "Firefox")
        #expect(try AppLookup.app(matching: "iina", in: [iina, firefox]) == iina)
        #expect(try AppLookup.app(matching: "FIREFOX", in: [iina, firefox]) == firefox)
    }

    @Test func findsAppsByPathIdentifierAndName() throws {
        let notes = InstalledApp(url: URL(filePath: "/Applications/Notes Pro.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.NotesPro", name: "Notes Pro")
        let editor = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")
        let otherEditor = InstalledApp(url: URL(filePath: "/Users/me/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "org.example.editor", name: "Editor")
        let apps = [notes, editor, otherEditor]

        #expect(try AppLookup.app(matching: "/Applications/Notes Pro.app/", in: apps) == notes)
        #expect(try AppLookup.app(matching: "COM.EXAMPLE.NOTESPRO", in: apps) == notes)
        #expect(try AppLookup.app(matching: "notes pro", in: apps) == notes)
        #expect(try AppLookup.app(matching: "com.example.editor", in: apps) == editor)
        #expect(throws: AppLookup.Failure.ambiguous("editor", ["/Applications/Editor.app", "/Users/me/Applications/Editor.app"])) {
            try AppLookup.app(matching: "editor", in: apps)
        }
        #expect(throws: AppLookup.Failure.notFound("Missing")) {
            try AppLookup.app(matching: "Missing", in: apps)
        }

        // One identifier on two bundles, such as a copy kept beside the one in use. The lookup refuses to guess:
        // whichever sorts first may be the app the user wants to keep.
        let copy = InstalledApp(
            url: URL(filePath: "/Users/me/Applications/Editor copy.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.editor",
            name: "Editor copy"
        )
        #expect(throws: AppLookup.Failure.ambiguous("com.example.editor", ["/Applications/Editor.app", "/Users/me/Applications/Editor copy.app"])) {
            try AppLookup.app(matching: "com.example.editor", in: apps + [copy])
        }
    }

    /// `cd ~/Downloads && peel uninstall Editor.app` could mean the installed Editor or the bundle in the current
    /// folder, so neither is picked for the person; `./Editor.app` names the one there.
    @Test func aBundleInTheCurrentFolderBesideAnInstalledOneIsNamedByItsPath() throws {
        let directory = try TemporaryDirectory()
        let local = try directory.directory("Downloads/Editor.app")
        let downloads = directory.url.appending(path: "Downloads", directoryHint: .isDirectory)
        let editor = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.editor", name: "Editor"
        )
        let copy = InstalledApp(url: local, bundleIdentifier: "org.example.editor", name: "Editor")
        let paths = ["/Applications/Editor.app", PathPattern.comparablePath(of: local)]

        #expect(throws: AppLookup.Failure.ambiguous("Editor.app", paths)) {
            try AppLookup.app(matching: "Editor.app", in: [editor], from: downloads)
        }
        #expect(try AppLookup.app(matching: "Editor", in: [editor], from: downloads) == editor)
        #expect(try AppLookup.app(matching: "./Editor.app", in: [editor], from: downloads) { _ in copy } == copy)
    }

    @Test func refusesAnAppExcludedInSettings() throws {
        let editor = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")

        try AppLookup.refuseIfExcluded(editor, by: .none)
        for exclusions in [Exclusions(bundleIdentifiers: ["com.example.editor"]), Exclusions(paths: [editor.url])] {
            #expect(throws: AppLookup.Failure.excluded("Editor")) {
                try AppLookup.refuseIfExcluded(editor, by: exclusions)
            }
        }
        #expect(throws: AppLookup.Failure.exclusionsUnreadable("/tmp/exclusions.json", nil)) {
            try AppLookup.refuseIfExcluded(editor, by: .unreadable(because: nil), savedAt: URL(filePath: "/tmp/exclusions.json"))
        }
    }

    /// A listing still runs while the exclusions can't be read, since nothing moves meanwhile, but it warns
    /// that it may show what the user excluded.
    @Test func aListingSaysWhenTheExclusionsCannotBeRead() throws {
        #expect(UnreadableExclusions.note(for: .none) == nil)
        #expect(UnreadableExclusions.note(for: Exclusions(bundleIdentifiers: ["com.example.editor"])) == nil)
        let note = try #require(UnreadableExclusions.note(for: .unreadable(because: nil), savedAt: URL(filePath: "/tmp/exclusions.json")))
        #expect(note.contains("/tmp/exclusions.json"))
        let damaged = UnreadableExclusions.note(for: .unreadable(because: .damaged))
        #expect(damaged?.hasSuffix("Settings > Exclusions. The file's contents aren't in a form Peel can read.") == true)
    }

    @Test func aSearchDoesNotSayItListsWhatItLeavesOut() throws {
        let saved = URL(filePath: "/tmp/exclusions.json")
        let unreadable = Exclusions.unreadable(because: nil)
        let note = try #require(UnreadableExclusions.note(for: unreadable, savedAt: saved, listsEverything: false))
        #expect(note.contains("/tmp/exclusions.json"))
        #expect(note.contains("Start Over"))
        #expect(!note.contains("may list"))
    }

    @Test func findsAppsByTheirBundleName() throws {
        let notes = InstalledApp(url: URL(filePath: "/Applications/Notes Pro.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.NotesPro", name: "Notes Pro")
        let code = InstalledApp(url: URL(filePath: "/Applications/Visual Studio Code.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.code", name: "Code")
        let editor = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")
        let otherEditor = InstalledApp(url: URL(filePath: "/Users/me/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "org.example.editor", name: "Editor")
        let apps = [notes, code, editor, otherEditor]

        // Nothing is read from the disk, so a `Missing.app` in the folder the tests run from cannot change the result.
        func lookUp(_ query: String) throws(AppLookup.Failure) -> InstalledApp {
            try AppLookup.app(matching: query, in: apps, inspect: { _ in nil })
        }

        #expect(try lookUp("Notes Pro.app") == notes)
        #expect(try lookUp("NOTES PRO.APP") == notes)
        #expect(try lookUp("Visual Studio Code.app") == code)
        #expect(try lookUp("Visual Studio Code") == code)
        #expect(try lookUp("Code") == code)
        #expect(throws: AppLookup.Failure.ambiguous("Editor.app", ["/Applications/Editor.app", "/Users/me/Applications/Editor.app"])) {
            try lookUp("Editor.app")
        }
        #expect(throws: AppLookup.Failure.notFound("Missing.app")) {
            try lookUp("Missing.app")
        }
    }

    /// A name or a version comes from someone else's bundle, so the text and CSV inventory show it plain: an escape
    /// sequence there would change the terminal's title or clear its screen, and a line end would split a row. JSON
    /// escapes both by itself.
    @Test func writesTheInventoryWithoutControlCharacters() throws {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Evil.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.evil",
            name: "Evil\u{1B}]0;pwned\u{07}\nApp",
            version: "1\u{1B}[2J"
        )
        let inventory = Inventory.build(apps: [app])
        for format in [Inventory.Format.text, .csv] {
            let written = try inventory.written(as: format)
            #expect(!written.unicodeScalars.contains { $0.value == 0x1B || $0.value == 0x07 }, "\(format)")
            #expect(written.contains("Evil?]0;pwned??App"), "\(format)")
        }
        #expect(try inventory.written(as: .json).contains("\\u001b"))
    }

    /// An error names apps and paths from other people's bundles, and reaches the terminal as a note does: every
    /// control character is shown as `?`.
    @Test func writesAnErrorWithoutControlCharacters() {
        let collected = Output.Collected()
        Output.$collected.withValue(collected) {
            PeelCommand.report(CommandFailure("Quit Evil\u{1B}[2J first."))
        }
        #expect(collected.notes == "Error: Quit Evil?[2J first.\n")
        #expect(PeelCommand.report(ValidationError("not ours")) == false)
    }

    /// A line end the message writes stays, while one inside a path it names is shown as `?`, so each path the
    /// reader is offered is one line.
    @Test func keepsAnErrorsOwnLinesButNotThoseOfAPath() {
        let collected = Output.Collected()
        Output.$collected.withValue(collected) {
            PeelCommand.report(AppLookup.Failure.ambiguous("Evil", ["/Applications/Evil\n.app", "/Applications/Evil.app"]))
        }
        let expected = "Error: Several apps match \"Evil\". Use one of these paths:\n  /Applications/Evil?.app\n  /Applications/Evil.app\n"
        #expect(collected.notes == expected)
    }

    @Test func spellsAPathTheSameWayAsTheInventory() {
        let app = InstalledApp(
            url: URL(filePath: NSHomeDirectory() + "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.editor",
            name: "Editor"
        )
        let inventoried = Inventory.build(apps: [app]).entries[0].path

        #expect(Output.path(app.url) == inventoried)
        #expect(AppRecord(app).path == inventoried)
        #expect(Output.path(URL(filePath: "/Applications/Editor.app/", directoryHint: .isDirectory)) == "/Applications/Editor.app")
    }

    @Test func writesEveryKeyOfEveryRecord() throws {
        let known = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.editor",
            name: "Editor",
            version: "1.0"
        )
        let unknown = InstalledApp(url: URL(filePath: "/Applications/Widget.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.widget", name: "Widget")
        let json = try Output.jsonText([AppRecord(known), AppRecord(unknown)])
        let records = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])

        #expect(records.count == 2)
        #expect(Set(records[0].keys) == Set(records[1].keys))
        #expect(records[1]["version"] is NSNull)
    }

    /// What `peel uninstall` moves is in the same History the app shows, as one batch that can be put back.
    @Test func recordsWhatItMovedInTheAppsHistory() async throws {
        let directory = try TemporaryDirectory()
        let log = RemovalLog(url: directory.url.appending(path: "Peel/removals.json"))
        let app = URL(filePath: "/Applications/Editor.app")
        let cache = URL(filePath: "/Users/me/Library/Caches/com.example.editor")
        let result = TrashResult(trashed: [
            TrashedItem(originalURL: cache, trashedURL: URL(filePath: "/Users/me/.Trash/com.example.editor"), date: .now),
            TrashedItem(originalURL: app, trashedURL: URL(filePath: "/Users/me/.Trash/Editor.app"), date: .now),
        ])

        #expect(await Removals.record(result, from: "Editor", sizes: [app: 9_000, cache: 100], tool: "applications", in: log))

        let records = try #require(await RemovalLog(url: log.url).load().records)
        #expect(records.count == 2)
        #expect(Set(records.map(\.batch)).count == 1)
        #expect(records.allSatisfy { $0.source == "Editor" && $0.tool == "applications" })
        #expect(Set(records.map(\.size)) == [9_000, 100])
        #expect(await Removals.record(TrashResult(), from: "Editor", sizes: [:], tool: "applications", in: log))
    }

    /// A folder that did not answer in time has no known size, so it is written as `null`. A script would add up
    /// a zero as if it were real.
    @Test func writesAnUnknownSizeAsNull() throws {
        let match = LeftoverMatch(reason: .bundleIdentifier, confidence: .certain, sharedWith: [])
        let folder = URL(filePath: "/Users/me/Library/Application Support/Editor")
        let measured = Leftover(
            url: folder,
            kind: .applicationSupport,
            match: match,
            size: 4_096,
            isMeasured: true,
            requiresPrivileges: false
        )
        let unmeasured = Leftover(
            url: folder,
            kind: .applicationSupport,
            match: match.forReview(.notMeasured),
            size: 0,
            isMeasured: false,
            requiresPrivileges: false
        )

        let json = try Output.jsonText([LeftoverRecord(measured), LeftoverRecord(unmeasured)])
        let records = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
        #expect(records[0]["size"] as? Int == 4_096)
        #expect(records[1]["size"] is NSNull)
        #expect(Set(records[0].keys) == Set(records[1].keys))
    }

    /// Another copy of the app shares its identifier, so the JSON names it by its place.
    @Test func namesAnotherCopyByItsPlace() throws {
        let match = LeftoverMatch(
            reason: .bundleIdentifier,
            confidence: .certain,
            sharedWith: [],
            otherCopies: [URL(filePath: "/Volumes/Disk/Editor.app")]
        )
        let folder = URL(filePath: "/Users/me/Library/Application Support/Editor")
        let leftover = Leftover(
            url: folder,
            kind: .applicationSupport,
            match: match,
            size: 4_096,
            isMeasured: true,
            requiresPrivileges: false
        )

        let json = try Output.jsonText([LeftoverRecord(leftover)])
        let records = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
        #expect(records[0]["otherCopies"] as? [String] == ["/Volumes/Disk/Editor.app"])
        #expect(records[0]["isRecommended"] as? Bool == false)
    }

    @Test func aLeftoverThatIsALinkSaysWhereItLeads() throws {
        let match = LeftoverMatch(reason: .name, confidence: .likely, sharedWith: [])
        var leftover = Leftover(
            url: URL(filePath: "/Users/me/Library/Application Support/Tide"), kind: .applicationSupport, match: match,
            size: 0, isMeasured: true, requiresPrivileges: false
        )
        leftover.leadsTo = URL(filePath: "/Volumes/Archive/TideData")

        let json = try Output.jsonText([LeftoverRecord(leftover)])
        let records = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])

        #expect(records[0]["leadsTo"] as? String == "/Volumes/Archive/TideData")
        #expect(LeftoversCommand.summary(of: leftover).hasSuffix(", a link to /Volumes/Archive/TideData"))
    }

    @Test func aLeftoverWhoseJobLaunchdHasLoadedSaysSo() throws {
        let match = LeftoverMatch(reason: .bundleIdentifierPrefix, confidence: .possible, sharedWith: [])
        var leftover = Leftover(
            url: URL(filePath: "/Library/LaunchDaemons/org.example.tide.daemon.plist"), kind: .launchDaemons,
            match: match, size: 512, isMeasured: true, requiresPrivileges: true
        )
        leftover.isALoadedJob = true

        let json = try Output.jsonText([LeftoverRecord(leftover)])
        let records = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])

        #expect(records[0]["loaded"] as? Bool == true)
        #expect(LeftoversCommand.summary(of: leftover).hasSuffix(", loaded in launchd"))
    }

    @Test func aLeftoverWhoseSettingsAreDamagedSaysSo() throws {
        let match = LeftoverMatch(reason: .bundleIdentifier, confidence: .certain, sharedWith: [])
        var leftover = Leftover(
            url: URL(filePath: "/Users/me/Library/Preferences/org.example.tide.plist"), kind: .preferences,
            match: match, size: 12, isMeasured: true, requiresPrivileges: false
        )
        leftover.holdsDamagedSettings = true

        let json = try Output.jsonText([LeftoverRecord(leftover)])
        let records = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])

        #expect(records[0]["damaged"] as? Bool == true)
        #expect(LeftoversCommand.summary(of: leftover).hasSuffix(", settings file is damaged"))
    }

    @Test func aPathReadsTheSameWhetherOrNotAnythingIsThere() throws {
        let directory = try TemporaryDirectory()
        let there = try directory.file("there.txt")
        let real = PathPattern.located(there.path(percentEncoded: false)) ?? ""
        #expect(real.hasPrefix("/private/"), "the temporary folder is under /private")
        let gone = real + ".gone"

        #expect(Output.path(URL(filePath: real)) == String(real.dropFirst("/private".count)))
        #expect(Output.path(URL(filePath: gone)) == String(gone.dropFirst("/private".count)))
        #expect(Output.path(URL(filePath: "/private/tmp/org.example/gone")) == "/tmp/org.example/gone")
        #expect(Output.path(URL(filePath: "/private/etc/org.example")) == "/etc/org.example")
        #expect(Output.path(URL(filePath: "/private/other/gone")) == "/private/other/gone")
    }

    @Test func saysWhatIsHiddenWhenNothingIsSuggested() {
        #expect(LeftoversCommand.whenNothingIsShown(hidden: 0) == "No leftovers found.")
        #expect(LeftoversCommand.whenNothingIsShown(hidden: 1)
            == "No leftovers Peel suggests. 1 file needs review. Add --all to see it.")
        #expect(LeftoversCommand.whenNothingIsShown(hidden: 11)
            == "No leftovers Peel suggests. 11 files need review. Add --all to see them.")
    }

    @Test func textHidesWhatCouldReorderANameAndJSONKeepsItWhole() throws {
        let name = "Notes\u{202E}.app"

        #expect(Output.plain(name) == "Notes?.app")
        #expect(try Output.jsonText(["name": name]).contains(name))
    }

    @Test func withoutASubcommandItShowsTheHelpAndFails() async throws {
        let command = try #require(try PeelCommand.parseAsRoot([]) as? PeelCommand)
        let collected = Output.Collected()

        let failure = await Output.$collected.withValue(collected) { () async -> (any Error)? in
            do {
                try await command.run()
                return nil
            } catch {
                return error
            }
        }

        #expect((failure as? ExitCode)?.rawValue == 64)
        #expect(collected.notes.contains("USAGE: peel"))
        #expect(collected.output.isEmpty, "a script reading standard output finds no list there")
    }

    @Test(arguments: [
        ("search --name report --older-than -1", "--older-than can't be negative."),
        ("search --min-size -5KB", "The value '-5KB' is invalid for '--min-size <min-size>'"),
        ("duplicates --min-size -5", "The value '-5' is invalid for '--min-size <min-size>'"),
        ("history --limit -3", "--limit has to be at least 1."),
    ])
    func aNegativeNumberIsReadAsTheValueItIs(command: String, answer: String) throws {
        let failure = #expect(throws: (any Error).self) {
            try PeelCommand.parseAsRoot(command.split(separator: " ").map(String.init))
        }

        #expect(PeelCommand.message(for: try #require(failure)).contains(answer))
    }

    @Test func leftoversAndUninstallSayWhichAppFoldersCouldNotBeRead() {
        let folder = URL(filePath: "/Volumes/org.example.Sleeping/Apps")
        let scan = AppScan(apps: [], unreadable: [folder], needsFullDiskAccess: false)
        let collected = Output.Collected()

        let apps = Output.$collected.withValue(collected) { AppLookup.apps(from: scan) }

        #expect(apps.isEmpty)
        #expect(collected.notes.contains(folder.path(percentEncoded: false)))
    }

    @Test func theLeftoversReportCountsWhatNeedsReviewWhetherOrNotItIsListed() throws {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.editor", name: "Editor"
        )
        let review = leftover(URL(filePath: "/Users/me/Library/Caches/review"), heldBack: .namedLikeTheApp)
        let scan = LeftoverScan(leftovers: [review], unreadableLocations: [])

        for listed in [[], [review]] {
            let report = LeftoversCommand.Report(
                app: app, appSize: nil, leftovers: listed, scan: scan, appStays: nil
            )
            let json = try #require(
                JSONSerialization.jsonObject(with: Data(try Output.jsonText(report).utf8)) as? [String: Any]
            )
            #expect(json["needsReview"] as? Int == 1)
        }
    }

    /// `peel leftovers --json` names the folders macOS kept Peel out of, where the app may have left more.
    @Test func theLeftoversReportSaysWhereItCouldNotLook() throws {
        let app = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")
        let unread = SearchLocation(kind: .containers, url: URL(filePath: "/Users/me/Library/Containers", directoryHint: .isDirectory))

        let scan = LeftoverScan(
            leftovers: [], unreadableLocations: [unread], cutShortLocations: [unread], needsFullDiskAccess: true
        )
        let report = LeftoversCommand.Report(
            app: app, appSize: nil, leftovers: [], scan: scan, appStays: nil
        )

        let json = try #require(
            JSONSerialization.jsonObject(with: Data(try Output.jsonText(report).utf8)) as? [String: Any]
        )
        #expect(json["unreadableLocations"] as? [String] == ["/Users/me/Library/Containers"])
        #expect(json["cutShortLocations"] as? [String] == ["/Users/me/Library/Containers"])
        #expect(json["needsFullDiskAccess"] as? Bool == true)
        #expect(json["appSize"] is NSNull)
    }

    /// What `peel uninstall` says it frees counts an item inside another moving item once: it goes with that one.
    @Test func theUninstallTotalCountsAnItemInsideAnotherOnce() {
        let app = URL(filePath: "/Applications/Steam.app", directoryHint: .isDirectory)
        let support = URL(filePath: "/Users/me/Library/Application Support/Steam", directoryHint: .isDirectory)
        let bundle = support.appending(path: "Steam.AppBundle", directoryHint: .isDirectory)
        let items = [
            UninstallPlan.Item(url: app, size: 7, refusal: nil),
            UninstallPlan.Item(url: support, size: 800, refusal: nil),
            UninstallPlan.Item(url: bundle, size: 700, refusal: nil),
        ]
        let plan = UninstallPlan(app: app, items: items, needsAdministrator: 0, needsReview: 0)

        #expect(plan.total == SizeTotal(known: 807, isComplete: true))
        #expect(plan.movingInsideOthers.holder(of: bundle) == support)
        #expect(plan.movingInsideOthers.holder(of: support) == nil)
        let kept = UninstallPlan(app: app, items: [
            items[0], UninstallPlan.Item(url: support, size: 800, refusal: .guarded(.excluded)), items[2],
        ], needsAdministrator: 0, needsReview: 0)
        #expect(kept.movingInsideOthers.holder(of: bundle) == nil)
        let inner = UninstallPlan.Item(url: bundle.appending(path: "Steam"), size: 600, refusal: nil)
        let between = UninstallPlan(app: app, items: [
            items[0], items[1], UninstallPlan.Item(url: bundle, size: 700, refusal: .guarded(.excluded)), inner,
        ], needsAdministrator: 0, needsReview: 0)
        #expect(between.movingInsideOthers.holder(of: inner.url) == support)
        #expect(between.itemsInsideOthers.holder(of: inner.url) == bundle)
    }

    @Test func anAppRecordSaysTheVersionTheAppRuns() throws {
        let obsidian = InstalledApp(
            url: URL(filePath: "/Applications/Obsidian.app"), bundleIdentifier: "md.obsidian", name: "Obsidian",
            version: "1.15.0", runningVersion: "1.15.1"
        )
        let plain = InstalledApp(
            url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "com.example.app", name: "Example",
            version: "1.0"
        )

        let json = try Output.jsonText([AppRecord(obsidian), AppRecord(plain)])
        let records = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])

        #expect(records[0]["version"] as? String == "1.15.0")
        #expect(records[0]["runningVersion"] as? String == "1.15.1")
        #expect(records[1]["runningVersion"] is NSNull)
    }

    @Test func aLeftoverInsideAnotherListedOneSaysWhichHoldsIt() throws {
        let folder = URL(filePath: "/Users/me/Library/Application Support/Tide", directoryHint: .isDirectory)
        let leftover = Leftover(
            url: folder.appending(path: "Tide.AppBundle", directoryHint: .isDirectory),
            kind: .applicationSupport,
            match: LeftoverMatch(reason: .homebrewCask, confidence: .likely, sharedWith: []),
            size: 512,
            isMeasured: true,
            requiresPrivileges: false
        )

        let json = try Output.jsonText([LeftoverRecord(leftover, inside: folder), LeftoverRecord(leftover)])
        let records = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])

        #expect(records[0]["inside"] as? String == "/Users/me/Library/Application Support/Tide")
        #expect(records[1]["inside"] is NSNull)
        #expect(LeftoversCommand.summary(of: leftover, inside: folder)
            .hasSuffix(", inside /Users/me/Library/Application Support/Tide, also listed"))
        #expect(!LeftoversCommand.summary(of: leftover).contains("inside"))
    }

    @Test func saysWhyAnAppsIconStayedInTheDock() throws {
        let app = URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory)
        let editor = InstalledApp(url: app, bundleIdentifier: "com.example.editor", name: "Editor")
        let plan = UninstallPlan(
            app: app, items: [UninstallPlan.Item(url: app, size: 4_096, refusal: nil)], needsAdministrator: 0,
            needsReview: 0
        )
        let trashed = URL(filePath: "/Users/me/.Trash/Editor.app")
        let moved = TrashResult(trashed: [TrashedItem(originalURL: app, trashedURL: trashed, date: .now)])

        let nothing = LeftoverScan(leftovers: [], unreadableLocations: [])
        let json = try Output.jsonText(UninstallCommand.report(
            app: editor, plan: plan, result: moved, privacy: nil, scan: nothing, dockIconStayed: .notRemembered
        ))
        let report = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])

        #expect(report["dockIconStayed"] as? String == "notRemembered")
        #expect(UninstallCommand.dockStayedNote(for: editor, reason: .notRemembered)
            == "The Dock still shows Editor: Peel takes an icon out only once it has saved where to put it back, and it could not save that.")
        #expect(UninstallCommand.dockStayedNote(for: editor, reason: .notSaved)
            == "The Dock still shows Editor: macOS did not save the change to the Dock.")
    }

    /// `peel uninstall --json` says what stays and why, what moved and what failed, with every key in every record.
    @Test func theUninstallReportSaysWhatMovedWhatStayedAndWhy() throws {
        let app = URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory)
        let support = URL(filePath: "/Users/me/Library/Application Support/Editor", directoryHint: .isDirectory)
        let caches = URL(filePath: "/Users/me/Library/Caches/com.example.editor", directoryHint: .isDirectory)
        let plan = UninstallPlan(app: app, items: [
            UninstallPlan.Item(url: app, size: 4_096, refusal: nil),
            UninstallPlan.Item(url: support, size: nil, refusal: nil),
            UninstallPlan.Item(url: caches, size: 10, refusal: .guarded(.excluded)),
        ], needsAdministrator: 1, needsReview: 2)
        let result = TrashResult(trashed: [], failures: [TrashFailure(url: support, reason: .failed("disk full"))])
        let editor = InstalledApp(url: app, bundleIdentifier: "com.example.editor", name: "Editor")
        let nothing = LeftoverScan(leftovers: [], unreadableLocations: [])

        let json = try Output.jsonText(
            UninstallCommand.report(app: editor, plan: plan, result: result, privacy: .reset, scan: nothing)
        )

        let report = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let items = try #require(report["items"] as? [[String: Any]])
        #expect(items.map { $0["stays"] as? String } == [nil, nil, "excluded"])
        #expect(items[0]["stays"] is NSNull)
        #expect(items.allSatisfy { $0["inside"] is NSNull })
        #expect(items[1]["size"] is NSNull)
        let failed = try #require(report["failed"] as? [[String: Any]])
        #expect(failed.first?["reason"] as? String == "failed")
        #expect(failed.first?["detail"] as? String == "disk full")
        #expect(report["dryRun"] as? Bool == false)
        #expect(report["privacyReset"] as? Bool == true)
        #expect(report["appMoved"] as? Bool == false)
        #expect(report["needsAdministrator"] as? Int == 1)
        #expect(report["needsReview"] as? Int == 2)
        #expect(report["unreadableLocations"] as? [String] == [])
        #expect(report["needsFullDiskAccess"] as? Bool == false)
        #expect(report["cutShortLocations"] as? [String] == [])
        #expect((report["shellReferences"] as? [Any])?.isEmpty == true)
        #expect(report["dockIconStayed"] is NSNull)
        #expect((report["jobsNotStarted"] as? [Any])?.isEmpty == true)

        let named = try Output.jsonText(UninstallCommand.report(
            app: editor, plan: plan, result: result, privacy: nil, scan: nothing,
            shellReferences: [ShellReferences.Reference(file: URL(filePath: "/Users/me/.zshrc"), line: 12)]
        ))
        let shell = try #require(JSONSerialization.jsonObject(with: Data(named.utf8)) as? [String: Any])
        let references = try #require(shell["shellReferences"] as? [[String: Any]])
        #expect(references.map { $0["file"] as? String } == ["/Users/me/.zshrc"])
        #expect(references.map { $0["line"] as? Int } == [12])

        let containers = SearchLocation(kind: .containers, url: URL(filePath: "/Users/me/Library/Containers"))
        let cutShort = LeftoverScan(
            leftovers: [], unreadableLocations: [containers], cutShortLocations: [containers], needsFullDiskAccess: true
        )
        let dryRun = try Output.jsonText(
            UninstallCommand.report(app: editor, plan: plan, result: nil, privacy: nil, scan: cutShort)
        )
        let planned = try #require(JSONSerialization.jsonObject(with: Data(dryRun.utf8)) as? [String: Any])
        #expect(planned["needsFullDiskAccess"] as? Bool == true)
        #expect(planned["closedEvenWithFullDiskAccess"] as? Bool == false)
        #expect(planned["cutShortLocations"] as? [String] == ["/Users/me/Library/Containers"])
        #expect(planned["dryRun"] as? Bool == true)
        #expect(planned["moved"] as? [String] == [])
        #expect(planned["privacyReset"] is NSNull)
        #expect(planned["appMoved"] is NSNull)
    }

    /// A script adds sizes up, so an unknown size is `null` under the same key: never zero, and never a missing
    /// key. In JSON a total with an unknown part is `null` too, and in text it reads "over" the known part.
    @Test func writesASizeNobodyKnowsAsNull() throws {
        struct Row: Encodable {
            let size: MeasuredSize
        }
        let rows = [
            Row(size: MeasuredSize(4_096)), Row(size: MeasuredSize(nil)),
            Row(size: MeasuredSize(SizeTotal([10, nil]))),
        ]
        let records = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(rows)) as? [[String: Any]])

        #expect(records[0]["size"] as? Int == 4_096)
        #expect(records[1]["size"] is NSNull)
        #expect(records[2]["size"] is NSNull)
        #expect(Output.size(Int64?.none) == "unknown")
        #expect(Output.size(SizeTotal([13_400_000, nil])) == "over 13.4 MB")
        #expect(Output.size(SizeTotal([nil])) == "unknown")
        #expect(Output.size(SizeTotal([13_400_000])) == "13.4 MB")
    }

    @Test func writesNumbersAndDaysTheSameWayInEveryRegion() {
        #expect(Output.size(13_400_000) == "13.4 MB")
        #expect(Output.number(2_000) == "2000")
        #expect(Output.count(1_500, "file", "files") == "1500 files")
        // The time zone is passed in, since the same moment falls on different days in UTC and in New Zealand.
        let noon = Date(timeIntervalSince1970: 1_789_646_400)
        #expect(Output.day(noon, timeZone: TimeZone(identifier: "UTC")!) == "2026-09-17")
        #expect(Output.day(noon, timeZone: TimeZone(identifier: "Pacific/Auckland")!) == "2026-09-18")
        #expect(Output.day(noon, timeZone: .current) == Inventory.day(noon))
        // Zero is written as a number: with `spellsOutZero` on, its default, it would read "Zero kB".
        #expect(Output.size(0) == "0 bytes")
    }

    @Test func theNoteOnWhatWasNotReadDoesNotWaitForADiskThatDoesNotAnswer() {
        let disk = DispatchSemaphore(value: 0)
        defer { disk.signal() }
        let answered = Mutex(false)
        let silent = URL(filePath: "/nowhere/Silent")

        let why = Output.whyNotRead([silent, URL(filePath: "/nowhere/Closed")], within: 3) {
            guard $0 == silent else { return true }
            _ = disk.wait(timeout: .now() + 3_600)
            answered.withLock { $0 = true }
            return true
        }

        #expect(why == "The permissions of some of them don't let your account read them.")
        #expect(!answered.withLock { $0 }, "the note waited for a disk that does not answer")
    }

    @Test func theNoteOnWhatWasNotReadSaysWhichDiskDidNotAnswer() {
        let nas = URL(filePath: "/Volumes/org.example.Silent"), other = URL(filePath: "/nowhere/Closed")
        let why = { (items: [URL]) in Output.whyNotRead(items, within: 60) { _ in true } }

        UnansweringDisk.mounted(at: [nas]) {
            #expect(why([nas]) == "The disk there did not answer.")
            #expect(why([nas, other]) == """
                The disk of /Volumes/org.example.Silent did not answer. \
                The permissions of some of them don't let your account read them.
                """)
        }
        #expect(why([other]) == "Its permissions don't let your account read it.")
    }

    /// Names and paths come from other developers' bundles. A newline would split a row into two for a script
    /// reading it, and an escape sequence could rewrite the line above the list the user is asked to confirm.
    @Test func printsNamesWithoutTheControlCharactersInThem() {
        #expect(Output.plain("Editor\u{1B}[2K\nPro\u{7F}\u{9B}") == "Editor?[2K?Pro??")
        #expect(Output.plain("Café 📷") == "Café 📷")
        #expect(Output.quoted("Notes Pro") == "'Notes Pro'")
        #expect(Output.quoted("Editor") == "Editor")
        #expect(Output.quoted("Sam's Apps") == "'Sam'\\''s Apps'")
        let breaking = [
            "Q&A", "Tools;Kit", "A|B", "(Beta)", "Cost$", "Back`tick", "Star*", "What?", "Wow!", "No#1", "=Equal",
        ]
        for name in breaking + ["Sam's"] {
            #expect(Output.quoted(name).hasPrefix("'"), "\(name) would break the command it is pasted into")
        }
        #expect(Output.quoted("Café-2.0_x86/64+@%:=,") == "Café-2.0_x86/64+@%:=,")
    }

    // MARK: peel uninstall

    private func uninstallation(
        app: InstalledApp,
        leftovers: [Leftover],
        appSize: Int64 = 12_000,
        isAppMeasured: Bool = true,
        appRequiresPrivileges: Bool = false
    ) -> Uninstallation {
        Uninstallation(
            app: app,
            appSize: appSize,
            appRequiresPrivileges: appRequiresPrivileges,
            scan: LeftoverScan(leftovers: leftovers, unreadableLocations: []),
            isAppMeasured: isAppMeasured
        )
    }

    private func removedElsewhere(
        _ app: InstalledApp, installedSystemExtensions: CarriedSystemExtensions = .none, isAdministrator: Bool = true
    ) -> CommandFailure? {
        UninstallCommand.said(
            RemovedElsewhere.of(app, installedSystemExtensions: installedSystemExtensions), of: app,
            isAdministrator: isAdministrator
        )
    }

    private func leftover(
        _ url: URL,
        confidence: MatchConfidence = .certain,
        sharedWith: [String] = [],
        heldBack: HoldBack? = nil,
        size: Int64 = 400,
        requiresPrivileges: Bool = false
    ) -> Leftover {
        var match = LeftoverMatch(reason: .bundleIdentifier, confidence: confidence, sharedWith: sharedWith)
        if let heldBack { match = match.forReview(heldBack) }
        return Leftover(
            url: url,
            kind: .caches,
            match: match,
            size: size,
            isMeasured: true,
            requiresPrivileges: requiresPrivileges
        )
    }

    @Test(.permissionsHold) func saysWhenPermissionsKeptItOutOfTheFolders() throws {
        let directory = try TemporaryDirectory()
        let closed = try directory.directory("Closed")
        let alsoClosed = try directory.directory("AlsoClosed")
        let open = try directory.directory("Open")
        try directory.setPermissions(0o000, of: "Closed")
        try directory.setPermissions(0o000, of: "AlsoClosed")
        defer {
            try? directory.setPermissions(0o755, of: "Closed")
            try? directory.setPermissions(0o755, of: "AlsoClosed")
        }

        #expect(
            Output.unreadableNote(for: [closed], needsFullDiskAccess: false)
                .hasSuffix(" Its permissions don't let your account read it.")
        )
        #expect(
            Output.unreadableNote(for: [closed, alsoClosed], needsFullDiskAccess: false)
                .hasSuffix(" Their permissions don't let your account read them.")
        )
        #expect(
            Output.unreadableNote(for: [closed, open], needsFullDiskAccess: false)
                .hasSuffix(" The permissions of some of them don't let your account read them.")
        )
        #expect(!Output.unreadableNote(for: [open], needsFullDiskAccess: false).contains("permissions"))
    }

    @Test func namesTheFoldersItCouldNotReadAndWhenFullDiskAccessHelps() {
        let locked = URL(filePath: "/Library/Application Support/Vendor")
        let said = "Peel couldn't look inside /Library/Application Support/Vendor, so something may be there"
            + " that isn't listed."

        #expect(Output.unreadableNote(for: [locked], needsFullDiskAccess: false) == said)
        #expect(
            Output.unreadableNote(for: [locked], needsFullDiskAccess: true)
                == said + " Give your terminal app Full Disk Access in System Settings to read the folders macOS protects."
        )
        let many = (1...60).map { URL(filePath: "/Volumes/Old/f\($0)x") }
        let note = Output.unreadableNote(for: many, needsFullDiskAccess: false)
        #expect(note.contains("/Volumes/Old/f4x, and 56 more folders, so") && !note.contains("f5x"))
    }

    @Test func saysWhenMacOSKeepsFoldersClosedEvenWithFullDiskAccess() throws {
        let containers = URL(filePath: "/Users/me/Library/Containers", directoryHint: .isDirectory)
        let safari = URL(filePath: "/Users/me/Library/Safari", directoryHint: .isDirectory)
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.editor", name: "Editor"
        )
        func with<Said>(_ access: AccessState, closing closed: [URL], _ say: () throws -> Said) rethrows -> Said {
            try FullDiskAccess.$listing.withValue(
                FullDiskAccess.keeping(closed, closedWith: access), operation: say
            )
        }
        func note(_ access: AccessState, closing closed: [URL], among folders: [URL]) -> String {
            with(access, closing: closed) { Output.unreadableNote(for: folders, needsFullDiskAccess: false) }
        }
        func reports(_ access: AccessState) throws -> [Bool?] {
            let unread = [SearchLocation(kind: .containers, url: containers)]
            return try with(access, closing: [containers]) {
                let leftovers = LeftoverScan(leftovers: [], unreadableLocations: unread)
                return try [
                    Output.jsonText(LeftoversCommand.Report(
                        app: app, appSize: nil, leftovers: [], scan: leftovers, appStays: nil
                    )),
                    Output.jsonText(OrphansCommand.report(for: OrphanScan(groups: [], unreadableLocations: unread))),
                ].map { json in
                    let report = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
                    return report?["closedEvenWithFullDiskAccess"] as? Bool
                }
            }
        }

        #expect(note(.granted, closing: [containers], among: [containers])
            .hasSuffix(" macOS keeps it closed to your terminal app even with Full Disk Access."))
        #expect(note(.granted, closing: [containers, safari], among: [containers, safari])
            .hasSuffix(" macOS keeps them closed to your terminal app even with Full Disk Access."))
        #expect(note(.granted, closing: [containers], among: [containers, safari])
            .hasSuffix(" macOS keeps some of them closed to your terminal app even with Full Disk Access."))
        #expect(!note(.missing, closing: [containers], among: [containers]).contains("Full Disk Access"))
        #expect(try reports(.granted) == [true, true])
        #expect(try reports(.missing) == [false, false])
    }

    /// The notes shown before the user agrees to a removal. Each one names something that will still be on
    /// the disk afterwards, so leaving one out would promise more than the removal does.
    @Test func saysWhatWillStayBeforeItAsks() {
        let app = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")
        let cache = URL(filePath: "/Users/me/Library/Caches/com.example.editor")
        let caches = SearchLocation(kind: .caches, url: URL(filePath: "/Users/me/Library/Caches", directoryHint: .isDirectory))
        let plan = UninstallPlan.make(
            uninstallation(app: app, leftovers: [
                leftover(cache, requiresPrivileges: true),
                leftover(URL(filePath: "/Users/me/Library/Caches/review"), heldBack: .namedLikeTheApp),
            ]),
            keepLeftovers: false,
            refusal: { _ in nil }
        )
        let scan = LeftoverScan(
            leftovers: [], unreadableLocations: [caches], cutShortLocations: [caches], needsFullDiskAccess: true
        )

        let notes = UninstallCommand.whatStays(
            plan, app: app, homebrew: CaskLookup.Answer(failure: Homebrew.CommandFailure(output: "brew is not installed")),
            scan: scan
        )

        #expect(notes.count == 5)
        #expect(notes[0].hasPrefix("Homebrew didn't answer, so what only its casks know is missing."))
        #expect(notes[1] == "Peel couldn't look inside /Users/me/Library/Caches, so something may be there that isn't listed. Give your terminal app Full Disk Access in System Settings to read the folders macOS protects.")
        #expect(notes[2] == "Peel looked inside only part of /Users/me/Library/Caches. It holds more folders than Peel looks through. Everything listed here can still go to the Trash. Anything this app left in the folders Peel skipped stays where it is.")
        #expect(notes[3] == "1 item needs administrator access and will stay. Remove it with the Peel app.")
        #expect(notes[4] == "1 file needs review and will stay. See it with `peel leftovers --all /Applications/Editor.app`.")
    }

    /// A job launchd has loaded runs until its file moves, which the plan says beside it, as `peel leftovers` does.
    @Test func thePlanSaysWhichFileIsAJobLaunchdHasLoaded() throws {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.editor", name: "Editor"
        )
        var agent = leftover(URL(filePath: "/Users/me/Library/LaunchAgents/com.example.editor.agent.plist"))
        agent.isALoadedJob = true
        let plan = UninstallPlan.make(uninstallation(app: app, leftovers: [agent]), keepLeftovers: false) { _ in nil }
        let item = try #require(plan.items.first { $0.url == agent.url })

        #expect(plan.saysMoreThanSizeAndPath)
        #expect(plan.fate(of: item, goingWith: plan.movingInsideOthers).hasSuffix(", loaded in launchd"))
    }

    @Test func offersACommandThatNamesTheAppByItsPlaceSinceTwoAppsCanShareAName() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Beta Tools/-Dash.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.dash", name: "-Dash"
        )
        let review = leftover(URL(filePath: "/Users/me/Library/Caches/review"), heldBack: .namedLikeTheApp)
        let plan = UninstallPlan.make(uninstallation(app: app, leftovers: [review]), keepLeftovers: false) { _ in nil }

        let notes = UninstallCommand.whatStays(
            plan, app: app, homebrew: CaskLookup.Answer(), scan: LeftoverScan(leftovers: [], unreadableLocations: [])
        )

        #expect(notes == ["1 file needs review and will stay. See it with `peel leftovers --all '/Applications/Beta Tools/-Dash.app'`."])
    }

    @Test func writesDownTheAppThatLeftAndWhatItLeftForAnAdministrator() async throws {
        let directory = try TemporaryDirectory()
        let peel = directory.url.appending(path: "Peel", directoryHint: .isDirectory)
        let app = InstalledApp(
            url: directory.url.appending(path: "Applications/Tide.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.tide", name: "Tide"
        )
        var driver = leftover(
            try directory.directory("Library/Tide"), heldBack: .beyondTheHelper, requiresPrivileges: true
        )
        driver.isLeftForAnAdministrator = true
        let tide = uninstallation(app: app, leftovers: [driver])
        let plan = UninstallPlan.make(tide, keepLeftovers: false, refusal: { _ in nil })
        let log = RemovalLog(url: peel.appending(path: "removals.json"))
        let left = LeftForAnAdministrator(url: peel.appending(path: "left.json"))
        let memory = AppMemory(url: peel.appending(path: "apps.json"))
        let writeDown = { (result: TrashResult) in
            await UninstallCommand.writeDown(
                result, of: tide, as: plan, in: log,
                refusals: RefusalLog(url: peel.appending(path: "refusals.json")), left: left, memory: memory
            )
        }

        #expect(await writeDown(TrashResult(failures: [TrashFailure(url: app.url, reason: .failed("disk full"))])))
        #expect(await memory.load().isEmpty)
        #expect(await left.load().isEmpty)

        let trashed = URL(filePath: "/Users/me/.Trash/Tide.app")
        #expect(await writeDown(TrashResult(trashed: [
            TrashedItem(originalURL: app.url, trashedURL: trashed, date: .now),
        ])))
        #expect(await log.load().records?.map(\.trashedURL) == [trashed])
        #expect(await memory.load().map(\.bundleIdentifier) == ["org.example.tide"])
        #expect(await memory.load().first?.goneSince != nil)
        #expect(await left.load().map(\.path) == [PathPattern.comparablePath(of: driver.url)])
    }

    @Test func saysWhereWhatOnlyAnAdministratorCanMoveIsListed() throws {
        let app = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")
        func beyond(_ path: String, sharedWith: [String] = []) -> Leftover {
            var item = leftover(
                URL(filePath: path), sharedWith: sharedWith, heldBack: .beyondTheHelper, requiresPrivileges: true
            )
            item.isLeftForAnAdministrator = true
            return item
        }
        let editor = uninstallation(app: app, leftovers: [beyond("/Library/Editor"), beyond("/Library/Acme", sharedWith: ["com.acme.other"])])
        let plan = UninstallPlan.make(editor, keepLeftovers: false, refusal: { _ in nil })

        #expect(plan.leftForAnAdministrator == 1)
        #expect(plan.needsReview == 1)
        let notes = UninstallCommand.whatStays(
            plan, app: app, homebrew: CaskLookup.Answer(), scan: LeftoverScan(leftovers: [], unreadableLocations: [])
        )
        #expect(notes == [
            "1 item needs an administrator, and Peel's helper can't move it. Once Editor is in the Trash, Orphaned Files in the Peel app lists it under Needs an Administrator, with how to remove it.",
            "1 file needs review and will stay. See it with `peel leftovers --all /Applications/Editor.app`.",
        ])
        #expect(UninstallPlan.make(editor, keepLeftovers: true, refusal: { _ in nil }).leftForAnAdministrator == 1)
        let json = try Output.jsonText(
            UninstallCommand.report(
                app: app, plan: plan, result: nil, privacy: nil,
                scan: LeftoverScan(leftovers: [], unreadableLocations: [])
            )
        )
        let report = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(report["leftForAnAdministrator"] as? Int == 1)
    }

    @Test func sendsNothingToTheAppOrToOrphanedFilesWhileTheAppItselfStays() {
        let place = URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory)
        var beyond = leftover(URL(filePath: "/Library/Editor"), heldBack: .beyondTheHelper, requiresPrivileges: true)
        beyond.isLeftForAnAdministrator = true
        let leftovers = [leftover(URL(filePath: "/Library/Caches/com.example.editor"), requiresPrivileges: true), beyond]
        let kept = InstalledApp(url: place, bundleIdentifier: "com.example.editor", name: "Editor", isSystemProtected: true)
        let refused = InstalledApp(url: place, bundleIdentifier: "com.example.editor", name: "Editor")
        let plans = [
            UninstallPlan.make(uninstallation(app: kept, leftovers: leftovers), keepLeftovers: false) { _ in nil },
            UninstallPlan.make(uninstallation(app: refused, leftovers: leftovers), keepLeftovers: false) {
                $0 == place ? .guarded(.protectedLocation) : nil
            },
        ]

        for plan in plans {
            let scan = LeftoverScan(leftovers: [], unreadableLocations: [])
            let notes = UninstallCommand.whatStays(plan, app: refused, homebrew: CaskLookup.Answer(), scan: scan)
            #expect(plan.needsAdministrator == 0 && plan.leftForAnAdministrator == 0)
            #expect(!notes.contains { $0.contains("the Peel app") })
        }
    }

    @Test func saysNothingWhenNothingWillStay() {
        let app = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")
        let plan = UninstallPlan.make(
            uninstallation(app: app, leftovers: [leftover(URL(filePath: "/Users/me/Library/Caches/com.example.editor"))]),
            keepLeftovers: false,
            refusal: { _ in nil }
        )

        let notes = UninstallCommand.whatStays(
            plan,
            app: app,
            homebrew: CaskLookup.Answer(),
            scan: LeftoverScan(leftovers: [], unreadableLocations: [])
        )

        #expect(notes.isEmpty)
    }

    /// When the app itself stays, the message says its files stayed too. Every refusal is named.
    @Test func saysWhyARemovalDidNotFinish() async {
        let app = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")
        let cache = URL(filePath: "/Users/me/Library/Caches/com.example.editor")
        let plan = UninstallPlan.make(
            uninstallation(app: app, leftovers: [leftover(cache)]),
            keepLeftovers: false,
            refusal: { _ in nil }
        )
        let refused = TrashResult(failures: [TrashFailure(url: app.url, reason: .notPermitted)])
        let partly = TrashResult(
            trashed: [TrashedItem(originalURL: app.url, trashedURL: URL(filePath: "/Users/me/.Trash/Editor.app"), date: .now)],
            failures: [TrashFailure(url: cache, reason: .changedSinceScan)]
        )

        var inTheTrash = uninstallation(
            app: app, leftovers: [leftover(cache), leftover(URL(filePath: "/Users/me/Library/Logs/com.example.editor"))]
        )
        inTheTrash.isAppInTheTrash = true
        let locked = await UninstallCommand.whatFailed(
            TrashResult(failures: [TrashFailure(url: cache, reason: .notPermitted)]),
            plan: UninstallPlan.make(inTheTrash, keepLeftovers: false, refusal: { _ in nil }), app: app
        )
        #expect(locked == ["Couldn't move /Users/me/Library/Caches/com.example.editor: macOS did not allow it and did not say why; drag it to the Trash in Finder"])

        let nothingMoved = await UninstallCommand.whatFailed(refused, plan: plan, app: app)
        let appWentAndOneFileStayed = await UninstallCommand.whatFailed(partly, plan: plan, app: app)

        #expect(nothingMoved[0] == "Couldn't move /Applications/Editor.app: macOS did not allow it and did not say why; drag it to the Trash in Finder")
        #expect(nothingMoved.contains("Editor stayed, so its files were left where they are."))
        // The app did move, so the only thing to say is which file did not.
        #expect(appWentAndOneFileStayed == ["Couldn't move /Users/me/Library/Caches/com.example.editor: changed since the scan"])
    }

    /// The app bundle moves first. macOS refuses to move another developer's app without App Management, and if
    /// that refusal came last, the app would stay installed with its settings already in the Trash.
    @Test func movesTheBundleBeforeAnythingOfItsOwn() {
        let app = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")
        let cache = URL(filePath: "/Users/me/Library/Caches/com.example.editor")
        let support = URL(filePath: "/Users/me/Library/Application Support/Editor")
        let plan = UninstallPlan.make(
            uninstallation(app: app, leftovers: [leftover(cache), leftover(support, size: 600)]),
            keepLeftovers: false,
            refusal: { _ in nil }
        )

        #expect(plan.items.map(\.url) == [app.url, cache, support])
        #expect(plan.total == SizeTotal(known: 13_000, isComplete: true))
        #expect(plan.staying.isEmpty)

        let alone = UninstallPlan.make(
            uninstallation(app: app, leftovers: [leftover(cache)]),
            keepLeftovers: true,
            refusal: { _ in nil }
        )
        #expect(alone.items.map(\.url) == [app.url])
        #expect(alone.needsReview == 0)
    }

    @Test func leavesAnAppAlreadyInTheTrashWhereItIsAndMovesWhatItLeft() throws {
        let directory = try TemporaryDirectory()
        let bundle = directory.url.appending(path: "home/.Trash/Editor.app", directoryHint: .isDirectory)
        let app = InstalledApp(url: bundle, bundleIdentifier: "org.example.editor", name: "Editor")
        let cache = URL(filePath: "/Users/me/Library/Caches/org.example.editor")
        var inTheTrash = uninstallation(app: app, leftovers: [leftover(cache)])
        inTheTrash.isAppInTheTrash = true

        let plan = UninstallPlan.make(inTheTrash, keepLeftovers: false, refusal: { _ in nil })
        #expect(plan.items.map(\.url) == [cache])
        #expect(plan.appStays == nil)

        #expect(UninstallPlan.make(inTheTrash, keepLeftovers: true, refusal: { _ in nil }).items.isEmpty)
    }

    /// The list is drawn from the guard's own answer, so `--dry-run` can't promise what the real run refuses.
    @Test func saysWhatWouldStayInsteadOfListingItAsMoving() {
        let app = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")
        let cache = URL(filePath: "/Users/me/Library/Caches/com.example.editor")
        let plan = UninstallPlan.make(
            uninstallation(app: app, leftovers: [leftover(cache)]),
            keepLeftovers: false,
            refusal: { $0 == cache ? .guarded(.protectedLocation) : nil }
        )

        #expect(plan.moving.map(\.url) == [app.url])
        #expect(plan.staying.map(\.url) == [cache])
        #expect(plan.total == SizeTotal(known: 12_000, isComplete: true))
        #expect(plan.appStays == nil)

        let refused = UninstallPlan.make(
            uninstallation(app: app, leftovers: [leftover(cache)]),
            keepLeftovers: false,
            refusal: { $0 == app.url ? .guarded(.protectedLocation) : nil }
        )
        #expect(refused.appStays == .guarded(.protectedLocation))
        #expect(refused.moving.isEmpty)
        #expect(refused.items.compactMap { refused.whyItStays($0)?.word } == ["protected-place", "app-stays"])
        #expect(refused.items.compactMap { refused.whyItStays($0)?.summary }.last == "its app stays")
    }

    @Test func listsNothingAsMovingForAnAppThatStaysHoweverItIsAsked() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Admin.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.admin", name: "Admin"
        )
        let kept = Uninstallation(
            app: app, appSize: 0, appRequiresPrivileges: true,
            scan: LeftoverScan(leftovers: [], unreadableLocations: [])
        )

        #expect(UninstallPlan.make(kept, keepLeftovers: true, refusal: { _ in nil }).items.isEmpty)
        #expect(UninstallPlan.make(kept, keepLeftovers: false, refusal: { _ in nil }).items.isEmpty)
    }

    @Test(.everySyncAppOnThisMac) func aDryRunWritesThePlanAndWhyWhenTheAppItselfWouldStay() async throws {
        let directory = try TemporaryDirectory()
        _ = try directory.directory("Synced/.stfolder")
        let info: [String: Any] = ["CFBundleIdentifier": "org.example.kept", "CFBundleName": "Kept"]
        _ = try directory.file(
            "Synced/Kept.app/Contents/Info.plist",
            contents: try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        )
        let bundle = directory.url.appending(path: "Synced/Kept.app").path(percentEncoded: false)
        let command = try #require(
            try PeelCommand.parseAsRoot(["uninstall", bundle, "--dry-run", "--json"]) as? UninstallCommand
        )
        let collected = Output.Collected()

        try await Homebrew.$standIn.withValue(directory.url.appending(path: "no-brew")) {
            try await Output.$collected.withValue(collected) { try await command.run() }
        }

        let report = try #require(JSONSerialization.jsonObject(with: Data(collected.output.utf8)) as? [String: Any])
        #expect(report["dryRun"] as? Bool == true)
        #expect((report["appStays"] as? String)?.hasPrefix("Peel won't move") == true)
        let items = try #require(report["items"] as? [[String: Any]])
        #expect(items.map { $0["stays"] as? String } == ["in-the-cloud"])
        #expect(collected.notes.contains("While it stays, none of its files moves."))
    }

    @Test func aDryRunAndTheLeftoversSayTheAppStaysWhileAProgramFromItRuns() async throws {
        let directory = try TemporaryDirectory()
        let info: [String: Any] = ["CFBundleIdentifier": "org.example.busy", "CFBundleName": "Busy"]
        _ = try directory.file(
            "Busy.app/Contents/Info.plist",
            contents: try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        )
        let program = try directory.runningProgram("Busy.app/Contents/MacOS/Busy")
        defer { program.terminate() }
        let bundle = directory.url.appending(path: "Busy.app").path(percentEncoded: false)
        let uninstall = try #require(
            try PeelCommand.parseAsRoot(["uninstall", bundle, "--dry-run", "--json"]) as? UninstallCommand
        )
        let leftovers = try #require(try PeelCommand.parseAsRoot(["leftovers", bundle, "--json"]) as? LeftoversCommand)
        let plan = Output.Collected()
        let listed = Output.Collected()

        try await Homebrew.$standIn.withValue(directory.url.appending(path: "no-brew")) {
            try await Output.$collected.withValue(plan) { try await uninstall.run() }
            try await Output.$collected.withValue(listed) { try await leftovers.run() }
        }

        let report = try #require(JSONSerialization.jsonObject(with: Data(plan.output.utf8)) as? [String: Any])
        let items = try #require(report["items"] as? [[String: Any]])
        #expect((report["appStays"] as? String)?.hasPrefix("Peel won't move") == true)
        #expect(items.first?["stays"] as? String == "held-open")
        let list = try #require(JSONSerialization.jsonObject(with: Data(listed.output.utf8)) as? [String: Any])
        #expect((list["appStays"] as? String)?.hasPrefix("Peel won't move") == true)
    }

    @Test func aDryRunAndTheLeftoversNameWhatTheMakerOrThePersonKeepsInTheApp() async throws {
        let directory = try TemporaryDirectory()
        func app(_ name: String, identifier: String? = nil) throws -> String {
            let info: [String: Any] = [
                "CFBundleIdentifier": identifier ?? "org.example.\(name.lowercased())", "CFBundleName": name,
            ]
            _ = try directory.file(
                "\(name).app/Contents/Info.plist",
                contents: try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            )
            return directory.url.appending(path: "\(name).app").path(percentEncoded: false)
        }
        let carrier = try app("Carrier")
        _ = try directory.directory("Carrier.app/Contents/Resources/Uninstall Carrier.app/Contents")
        let keeper = try app("Keeper", identifier: "org.ryujinx.Ryujinx")
        try directory.file("Keeper.app/Contents/MacOS/portable/Config.json")
        let plain = try app("Plain")
        func run(_ arguments: [String]) async throws -> (report: [String: Any], notes: String) {
            let collected = Output.Collected()
            try await Homebrew.$standIn.withValue(directory.url.appending(path: "no-brew")) {
                try await Output.$collected.withValue(collected) {
                    switch try PeelCommand.parseAsRoot(arguments) {
                    case let command as UninstallCommand: try await command.run()
                    case let command as LeftoversCommand: try await command.run()
                    default: Issue.record("Not a command this test runs")
                    }
                }
            }
            let report = try #require(JSONSerialization.jsonObject(with: Data(collected.output.utf8)) as? [String: Any])
            return (report, collected.notes)
        }

        let uninstaller = Output.path(directory.url.appending(path: "Carrier.app/Contents/Resources/Uninstall Carrier.app"))
        for command in [["uninstall", "--dry-run"], ["leftovers"]] {
            let carried = try await run(command + [carrier, "--json"])
            #expect(carried.report["uninstallerOnThisMac"] as? String == uninstaller)
            #expect(carried.report["makersUninstaller"] == nil)
            #expect(carried.notes.contains("\(uninstaller): run it first"))
            let alone = try await run(command + [plain, "--json"])
            #expect(alone.report["uninstallerOnThisMac"] is NSNull)
            #expect(alone.report["dataInsideTheApp"] is NSNull)
            #expect(!alone.notes.contains("run it first"))
            let kept = try await run(command + [keeper, "--json"])
            #expect(kept.report["dataInsideTheApp"] as? String
                == Output.path(directory.url.appending(path: "Keeper.app/Contents/MacOS/portable")))
        }
    }

    @Test func anExcludedAppIsNotAdvisedToRunTheUninstallerOfItsMaker() async throws {
        let directory = try TemporaryDirectory()
        _ = try directory.directory("Carrier.app/Contents/Resources/Uninstall Carrier.app/Contents")
        let app = InstalledApp(
            url: directory.url.appending(path: "Carrier.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.carrier", name: "Carrier"
        )

        let excluded = await UninstallCommand.uninstallerOnThisMac(
            of: app, exclusions: Exclusions(bundleIdentifiers: ["org.example.carrier"])
        )
        let kept = await UninstallCommand.uninstallerOnThisMac(of: app, exclusions: Exclusions())
        #expect(excluded?.url != nil)
        #expect(excluded?.url == kept?.url)
        #expect(excluded?.advice == nil)
        #expect(kept?.advice?.contains("run it first") == true)
    }

    /// What stays is counted where the user can see it, and a size nobody knows is never added up as zero.
    @Test func countsWhatItKeepsForReviewAndWhatItCouldNotMeasure() {
        let app = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")
        let cache = URL(filePath: "/Users/me/Library/Caches/com.example.editor")
        let shared = URL(filePath: "/Users/me/Library/Application Support/Acme")
        let unmeasured = URL(filePath: "/Users/me/Library/Containers/com.example.editor")
        let admin = URL(filePath: "/Library/Application Support/Editor")
        let plan = UninstallPlan.make(
            uninstallation(
                app: app,
                leftovers: [
                    leftover(cache),
                    leftover(shared, sharedWith: ["com.acme.other"]),
                    leftover(unmeasured, heldBack: .notMeasured, size: 0),
                    leftover(admin, requiresPrivileges: true),
                ],
                isAppMeasured: false
            ),
            keepLeftovers: false,
            refusal: { _ in nil }
        )

        #expect(plan.items.map(\.url) == [app.url, cache])
        #expect(plan.items[0].size == nil)
        #expect(!plan.total.isComplete)
        #expect(plan.needsAdministrator == 1)
        #expect(plan.needsReview == 2)
    }

    /// When the bundle is refused, nothing else of the app moves: the files of an app that is still installed
    /// are not leftovers.
    @Test func leavesTheLeftoversWhereTheyAreWhenTheAppItselfCannotMove() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let bundle = try directory.directory("Applications/Editor.app")
        let cache = try directory.file("home/Library/Caches/com.example.editor/data.bin")
        let trash = try directory.directory("FakeTrash")
        let app = InstalledApp(url: bundle, bundleIdentifier: "com.example.editor", name: "Editor")

        let service = TrashService(environment: environment, teamOf: { _ in "OTHERTEAM1" }) { url in
            // What macOS answers without App Management for another developer's app.
            guard url.pathExtension != "app" else {
                throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
            }
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        let plan = UninstallPlan.make(
            uninstallation(app: app, leftovers: [leftover(cache.deletingLastPathComponent())]),
            keepLeftovers: false,
            refusal: service.refusal(of:)
        )
        let result = await plan.move(using: service)

        #expect(result.trashed.isEmpty)
        #expect(result.failures.map(\.url) == [bundle])
        #expect(result.failures.map(\.reason) == [.needsAPermission])
        #expect(FileManager.default.fileExists(atPath: cache.path(percentEncoded: false)), "a leftover moved although the app stayed")
        #expect(await onMacOS26 { await AppManagement.state(after: result, appBundles: [bundle]) } == .missing)
    }

    /// Peel's own removal unregisters the helper and the login item first, which only the app does.
    @Test func refusesToUninstallPeelItself() throws {
        let peel = InstalledApp(url: URL(filePath: "/Applications/Peel.app", directoryHint: .isDirectory), bundleIdentifier: "com.tuguidragos.Peel", name: "Peel")
        let other = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")

        #expect(peel.isPeelItself)
        #expect(!other.isPeelItself)
        #expect(removedElsewhere(peel) != nil)
        #expect(removedElsewhere(other) == nil)
    }

    /// A management or security agent goes by its maker's uninstaller, which `peel` names instead of moving it.
    @Test func refusesToUninstallAnAgentAndNamesItsMakersUninstaller() throws {
        let directory = try TemporaryDirectory()
        _ = try directory.file("GlobalProtect.app/Contents/Resources/uninstall_gp.sh", bytes: 0)
        let agent = InstalledApp(
            url: try directory.directory("GlobalProtect.app"), bundleIdentifier: "com.paloaltonetworks.GlobalProtect.client",
            name: "GlobalProtect", teamIdentifier: "PXPZ95SK77", isSealIntact: true
        )
        let withoutItsScript = InstalledApp(
            url: try directory.directory("Old/GlobalProtect.app"), bundleIdentifier: "com.paloaltonetworks.GlobalProtect.client",
            name: "GlobalProtect", teamIdentifier: "PXPZ95SK77"
        )

        #expect(removedElsewhere(agent)?.description.contains("/GlobalProtect.app/Contents/Resources/uninstall_gp.sh`") == true)
        let standard = removedElsewhere(agent, isAdministrator: false)?.description
        #expect(standard?.contains(UninstallCommand.administratorRunsIt) == true)
        let said = removedElsewhere(withoutItsScript)?.description
        #expect(said?.contains("follow Palo Alto Networks's instructions, since the uninstaller they name isn't on this Mac.") == true)
        #expect(said?.contains("uninstall_gp.sh") == false)
    }

    /// What `peel` says of an uninstaller ESET signed, which no test can make.
    private func esetsUninstaller(_ uninstaller: URL, for app: InstalledApp) -> String? {
        let page = URL(string: "https://support.eset.com/en/kb3239-how-do-i-uninstall-eset-cyber-security")
        let step = MakersUninstaller(maker: "ESET", step: .uninstaller(uninstaller), instructions: page!, removes: nil)
        return UninstallCommand.said(.byItsMaker(step), of: app, isAdministrator: true)?.description
    }

    @Test(.withoutHomebrew) func saysWhatTheMakersStepLeavesOnTheMac() throws {
        let token = InstalledApp(
            url: URL(filePath: "/Applications/Utilities/OpenSCTokenApp.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.opensc-project.mac.opensctoken.OpenSCTokenApp", name: "OpenSCTokenApp",
            teamIdentifier: "L7897KTAHV", isSealIntact: true
        )
        let step = try #require(MakersUninstaller.of(token, isOnTheMac: { _ in true }, isOnlyRoots: { _ in true }))

        let said = UninstallCommand.said(.byItsMaker(step), of: token, isAdministrator: true)?.description

        #expect(said?.contains("`sudo /usr/local/bin/opensc-uninstall`. OpenSCTokenApp leaves /opt/homebrew/etc/pkcs11/modules/opensc.module on this Mac after it goes, which only an administrator can remove. To remove it, run `sudo rm /opt/homebrew/etc/pkcs11/modules/opensc.module`. See ") == true, "\(said ?? "")")
    }

    @Test func saysPeelCantVouchForAnUninstallerThatIsOnTheMac() {
        let page = URL(string: "https://example.org/uninstall")!
        let step = MakersUninstaller(maker: "Example", step: .notTrusted, instructions: page, removes: nil)
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Agent.app"), bundleIdentifier: "org.example.agent", name: "Agent"
        )

        let said = UninstallCommand.said(.byItsMaker(step), of: app, isAdministrator: true)?.description

        #expect(said?.contains("Peel cannot vouch for the uninstaller on this Mac") == true, "\(said ?? "")")
        #expect(said?.contains("isn't on this Mac") == false)
    }

    @Test func namesTheMakersUninstallerWithoutASlashAtTheEnd() throws {
        let directory = try TemporaryDirectory()
        let uninstaller = try directory.directory("ESET Cyber Security.app/Contents/Helpers/Uninstaller.app")
        let eset = InstalledApp(
            url: try directory.directory("ESET Cyber Security.app"), bundleIdentifier: "com.eset.ecs",
            name: "ESET Cyber Security", teamIdentifier: "P8DQRXPVLP"
        )

        let said = esetsUninstaller(uninstaller, for: eset)
        #expect(said?.contains("/ESET Cyber Security.app/Contents/Helpers/Uninstaller.app. See https://support.eset.com/en/kb3239-how-do-i-uninstall-eset-cyber-security") == true, "\(said ?? "")")
    }

    @Test func namesAnUninstallerInsideTheAppAsPlainText() throws {
        let directory = try TemporaryDirectory()
        let uninstaller = try directory.directory(
            "Security\u{1B}[2J/ESET Endpoint Security.app/Contents/Helpers/Uninstaller.app"
        )
        let eset = InstalledApp(
            url: try directory.directory("Security\u{1B}[2J/ESET Endpoint Security.app"), bundleIdentifier: "com.eset.ees",
            name: "ESET Endpoint Security", teamIdentifier: "P8DQRXPVLP"
        )

        let said = esetsUninstaller(uninstaller, for: eset)

        #expect(said?.contains("/Security?[2J/ESET Endpoint Security.app/Contents/Helpers/Uninstaller.app.") == true, "\(said ?? "")")
    }

    @Test(.withoutHomebrew) func saysToDownloadTheUninstallerAMakersPageOffers() {
        let webex = InstalledApp(
            url: URL(filePath: "/Applications/Webex.app", directoryHint: .isDirectory),
            bundleIdentifier: "Cisco-Systems.Spark", name: "Webex", teamIdentifier: "DE8Y96K9QP"
        )

        #expect(removedElsewhere(webex)?.description == "Webex is removed with Cisco's own uninstaller, which also takes what it keeps in the system: download its uninstaller from Cisco's page. See https://help.webex.com/en-us/article/136hu4/Uninstall-Webex-App-on-macOS")
    }

    @Test func saysTheUninstallCommandOfHomebrewIsHomebrewsAndNamesThePageOfTheMakerAsSuch() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app", name: "Example"
        )
        var made = MakersUninstaller(
            maker: "Example", step: .command("brew uninstall --cask example"),
            instructions: URL(string: "https://example.org/uninstall")!, removes: nil
        )
        made.removedByHomebrew = true
        made.deletesForGood = ["/opt/example"]

        #expect(UninstallCommand.said(.byItsMaker(made), of: app, isAdministrator: true)?.description == "Uninstalling it with Homebrew deletes everything in /opt/example for good, so back up what you keep there first. Homebrew installed Example and removes it together with what came with it: run `brew uninstall --cask example`. Instructions from Example: https://example.org/uninstall")
    }

    @Test(.withoutHomebrew) func saysWhichSettingOfTimeMachineToChooseAgainWithoutTimeMachineEditor() {
        let editor = InstalledApp(
            url: URL(filePath: "/Applications/TimeMachineEditor.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.tclementdev.timemachineeditor.application", name: "TimeMachineEditor",
            teamIdentifier: "68GTH78H6S"
        )

        #expect(removedElsewhere(editor)?.description == "TimeMachineEditor is removed with Thomas Clement's own uninstaller, which also takes what it keeps in the system: use the uninstall command in TimeMachineEditor. If you set Time Machine to back up manually, as the app asks, it backs up only when you ask once the app is gone. To have it back up on its own again, choose a Backup Frequency in System Settings > General > Time Machine > Options. See https://tclementdev.com/timemachineeditor/")
    }

    @Test func saysToOpenAnAppFirstWhenItHasYetToAskForItsSystemExtension() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app", name: "Example"
        )
        func said(appHasYetToAsk: Bool) -> String? {
            let carried = CarriedSystemExtensions(names: ["Example Camera"], appHasYetToAsk: appHasYetToAsk)
            return removedElsewhere(app, installedSystemExtensions: carried)?.description
        }

        #expect(said(appHasYetToAsk: false) == "macOS installed a system extension that came with Example (Example Camera), and only macOS can remove it. Move the app to the Trash in Finder, which asks macOS to remove it.")
        #expect(said(appHasYetToAsk: true) == "macOS installed a system extension that came with Example (Example Camera), and only macOS can remove it. First open Example and use what needs it: until then, macOS keeps it even when Finder moves the app. Then move the app to the Trash in Finder, which asks macOS to remove it.")
    }

    @Test func saysAnExtensionInstalledForAnAppInsideStaysWhoeverMovesTheApp() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app", name: "Example"
        )
        let carried = CarriedSystemExtensions(names: ["Example Guard"], inAnAppInside: ["Example Guard"])

        #expect(removedElsewhere(app, installedSystemExtensions: carried)?.description == "macOS runs a system extension for an app inside Example (Example Guard), and no move of the app removes it: Finder asks macOS to remove only the extensions in the app's own folder. Turn it off first in System Settings > General > Login Items & Extensions, then run this again.")
    }

    @Test func saysPrivilegesMovesOnceItsExtensionIsOff() {
        let privileges = InstalledApp(
            url: URL(filePath: "/Applications/Privileges.app", directoryHint: .isDirectory),
            bundleIdentifier: "corp.sap.privileges", name: "Privileges", teamIdentifier: "7R5ZEU67FQ"
        )
        let carried = CarriedSystemExtensions(
            names: ["Privileges System Extension"], inAnAppInside: ["Privileges System Extension"],
            keepsTheAppInPlace: true
        )

        #expect(removedElsewhere(privileges, installedSystemExtensions: carried)?.description == "While Privileges System Extension runs, it keeps Privileges from being moved, by Finder, by peel, or by an administrator. Turn it off first in System Settings > General > Login Items & Extensions, then run this again.")
        #expect(removedElsewhere(privileges) == nil)
    }

    @Test func refusesToUninstallAVPNAndSaysWhereItsOwnUninstallIs() throws {
        func refusal(_ identifier: String, team: String, name: String) -> String? {
            let app = InstalledApp(
                url: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory),
                bundleIdentifier: identifier, name: name, teamIdentifier: team
            )
            return removedElsewhere(app)?.description
        }

        #expect(refusal("com.express.vpn", team: "TC292Y5427", name: "ExpressVPN")?
            .contains("use the uninstall command in ExpressVPN") == true)
        #expect(refusal("com.electron.ivpn-ui", team: "WQXXM75BYN", name: "IVPN")?
            .contains("use the uninstaller on the disk image it came on") == true)
    }

    @Test func saysWhereInMurusItsBootScriptsAreRemovedBeforePeelMovesIt() throws {
        let murus = InstalledApp(
            url: URL(filePath: "/Applications/Murus.app", directoryHint: .isDirectory),
            bundleIdentifier: "it.murus.Murus-Menulet", name: "Murus", teamIdentifier: "RNLG254GCK"
        )
        let uninstaller = try #require(MakersUninstaller.of(
            murus, isOnTheMac: { $0 == "/Library/LaunchDaemons/it.murus.pfstartup.plist" },
            isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }
        ))

        #expect(
            UninstallCommand.step(of: uninstaller, app: "Murus")
                == "choose Status in Murus and remove the scripts it runs when the Mac starts up; Peel then moves it like any other app"
        )
    }

    @Test(.withoutHomebrew) func refusesToMoveAMakersUninstallerAloneAndSaysToOpenIt() throws {
        let uninstaller = InstalledApp(
            url: URL(filePath: "/Applications/Chrome Remote Desktop Host Uninstaller.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.google.chromeremotedesktop.me2me-host-uninstaller",
            name: "Chrome Remote Desktop Host Uninstaller", teamIdentifier: "EQHXZ8M8AV"
        )

        let failure = removedElsewhere(uninstaller)
        #expect(failure?.description == "Chrome Remote Desktop Host Uninstaller is Google's uninstaller for Chrome Remote Desktop Host: open it, and it removes Chrome Remote Desktop Host and then itself. See https://support.google.com/chrome/answer/1649523")
    }

    @Test func aMakersUninstallerHomebrewMayHaveInstalledSaysHowToTakeItOffItsList() throws {
        let page = try #require(URL(string: "https://example.org/uninstall"))
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example Uninstaller.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.uninstaller", name: "Example Uninstaller", teamIdentifier: "ABCDE12345"
        )
        var step = MakersUninstaller(maker: "Example", step: .uninstaller(app.url), instructions: page, removes: "Example")
        step.thenTakingOffHomebrew = "brew uninstall --cask example"

        let said = UninstallCommand.said(.byItsMaker(step), of: app, isAdministrator: true)?.description

        #expect(said == "Example Uninstaller is Example's uninstaller for Example: open it, and it removes Example and then itself. Homebrew installed it, so once that is done, run `brew uninstall --cask example` to take it off the list of what Homebrew installed. See https://example.org/uninstall")
    }

    @Test func aMakersStepThatDeletesForGoodSaysSoBeforeTheStep() throws {
        let page = try #require(URL(string: "https://example.org/uninstall"))
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app", name: "Example", teamIdentifier: "ABCDE12345"
        )
        var step = MakersUninstaller(
            maker: "Example", step: .command("sudo /opt/example/uninstall"), instructions: page, removes: nil
        )
        step.deletesForGood = ["/opt/example/store"]

        let said = UninstallCommand.said(.byItsMaker(step), of: app, isAdministrator: true)?.description

        #expect(said == "The step from Example deletes everything in /opt/example/store for good, so back up what you keep there first. Example is removed with Example's own uninstaller, which also takes what it keeps in the system: run `sudo /opt/example/uninstall`. See https://example.org/uninstall")
    }

    @Test func refusesToUninstallAnAppWhoseSystemExtensionOnlyFinderRemoves() throws {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app", name: "Example"
        )

        let failure = removedElsewhere(
            app, installedSystemExtensions: CarriedSystemExtensions(names: ["Example Filter"])
        )
        let deletable = removedElsewhere(
            app,
            installedSystemExtensions: CarriedSystemExtensions(names: ["Example Filter"], systemSettingsDeletesThem: true)
        )
        let several = removedElsewhere(
            app,
            installedSystemExtensions: CarriedSystemExtensions(
                names: ["Example Filter", "Example Proxy"], systemSettingsDeletesThem: true
            )
        )
        #expect(failure?.description.contains("Trash in Finder") == true)
        #expect(failure?.description.contains("System Settings") == false, "a step System Settings isn't proved to take")
        #expect(deletable?.description.contains("Trash in Finder") == true)
        #expect(deletable?.description.contains(
            "System Settings > General > Login Items & Extensions, choose By Category"
        ) == true)
        #expect(deletable?.description.contains("the More button beside it and choose Delete Extension.") == true)
        #expect(several?.description.contains("the More button beside each and choose Delete Extension.") == true)
        #expect(removedElsewhere(app) == nil)
    }

    @Test func refusesToUninstallAnAppInsideAnotherApp() throws {
        let outer = URL(filePath: "/Applications/Outer.app", directoryHint: .isDirectory)
        let inner = InstalledApp(
            url: outer.appending(path: "Contents/Applications/Inner.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.outer.inner", name: "Inner", enclosingPackage: outer
        )
        let alone = InstalledApp(url: outer, bundleIdentifier: "org.example.outer", name: "Outer")

        #expect(UninstallCommand.partOfAnotherPackage(inner) != nil)
        #expect(UninstallCommand.partOfAnotherPackage(alone) == nil)
    }

    /// A privacy reset that was asked for but can never happen is refused before anything is listed. If it were
    /// skipped quietly, the app would go while its privacy permissions stayed on record.
    @Test func refusesAPrivacyResetItCannotDoBeforeAnythingMoves() throws {
        let signal = InstalledApp(url: URL(filePath: "/Applications/Signal.app", directoryHint: .isDirectory), bundleIdentifier: "Signal", name: "Signal")
        let editor = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")

        #expect(throws: CommandFailure.self) { try UninstallCommand.refuseIfPrivacyCannotBeReset(signal) }
        try UninstallCommand.refuseIfPrivacyCannotBeReset(editor)
        let kept = URL(filePath: "/Users/me/Applications/Editor.app", directoryHint: .isDirectory)
        let shared = #expect(throws: CommandFailure.self) {
            try UninstallCommand.refuseIfPrivacyIsShared(of: editor, withCopies: [kept])
        }
        #expect(shared?.description.contains("/Users/me/Applications/Editor.app") == true)
        try UninstallCommand.refuseIfPrivacyIsShared(of: editor, withCopies: [])
        let command = try #require(try PeelCommand.parseAsRoot(["uninstall", "Editor", "--reset-privacy", "--yes"]) as? UninstallCommand)
        #expect(command.resetPrivacy)
    }

    /// Each help reads once through: the verb comes early, every code of the exit status has its meaning beside it,
    /// and no pronoun is left without its noun.
    @Test func theHelpReadsOnceThrough() {
        func discussion(_ command: any ParsableCommand.Type) -> String { command.configuration.discussion }

        #expect(discussion(PeelCommand.self).contains("Exit status: 0, it did what was asked; 1,"))
        #expect(discussion(UninstallCommand.self).contains("The app moves first, and if it can't move, none of its files do."))
        #expect(discussion(HistoryCommand.self).hasSuffix("Nothing else keeps that record."))
        #expect(discussion(OrphansCommand.self).contains("Three kinds of item stay:"))
        #expect(discussion(ProjectsCommand.self).contains("--remove moves only what Peel suggests. Listed but never suggested:"))
        #expect(discussion(DuplicatesCommand.self).contains("A copy that stays still holds the same contents"))
    }

    @Test func saysAModelMadeOrImportedMayExistOnlyHere() {
        #expect(
            HoldBack.holdsModels.summary
                == "holds model weights or datasets, a long download to get back, and any made or imported may exist only on this Mac"
        )
    }

    @Test func aFolderTooFullIsSaidToBeTheAppsToLookThrough() {
        let words = "a folder inside holds too many items for a quick look; the app looks through it whole when you move it there"
        #expect(GuardRefusal.tooManyToLookThrough.summary == words)
        #expect(HoldBack.tooManyToLookThrough.summary == words)
    }

    @Test func namesStartingOverAsOneWayOnAndNotTheOnlyOne() {
        let said = [
            RemovalLogProblem.unreadable(nil).summary, RefusalLogProblem.unreadable(nil).summary,
            HomebrewDeletionLog.Problem.unreadable(nil).summary,
        ]

        #expect(said.allSatisfy { $0.contains("until it can be read") }, "\(said)")
    }

    @Test func aRefusalForAProgramUsingTheItemSaysWhatToQuitOrStop() {
        #expect(TrashFailure.Reason.heldOpen(by: ["node", "java"]).summary == "in use by node, java; quit them, then try again")
        #expect(TrashFailure.Reason.heldOpenByAJob(by: ["FigmaAgent"]).summary == "in use by FigmaAgent; quit it, or stop it in the Peel app's Background Items if it has no window, then try again")
        #expect(TrashFailure.Reason.heldOpenByAJob(by: ["FigmaAgent", "java"]).summary == "in use by FigmaAgent, java; quit them, or stop them in the Peel app's Background Items if they have no window, then try again")
        #expect(TrashFailure.Reason.heldOpenWithoutADockIcon(by: ["jetbrainsd"]).summary == "in use by jetbrainsd, which has no icon in the Dock; quit it in Activity Monitor, then try again")
        #expect(TrashFailure.Reason.heldByAnotherAccount(by: ["CtxHelper", "updater"]).summary == "in use by CtxHelper, updater, running as another account or as the system, which Peel can't quit; stop them in the Peel app's Background Items or with the app's own uninstaller, then try again")
        #expect(TrashFailure.Reason.inUseByMacOS(by: ["geod", "appleaccountd"]).summary == "in use by macOS (geod, appleaccountd)")
        #expect(TrashFailure.Reason.openForAnotherUser(by: ["Spotify"]).summary == "in use by Spotify in another user's account on this Mac; quit it in that account, then try again")
        #expect(TrashFailure.Reason.heldByABuildTool(by: ["Gradle", "Kotlin"]).summary == "in use by Gradle, Kotlin; run `gradle --stop`, then try again")
        #expect(TrashFailure.Reason.stillLeadsTo("/Applications/Example.app").summary == "is a link that still leads to /Applications/Example.app, and from this folder Peel's helper removes only links that lead nowhere")
    }

    /// The line printed about the privacy reset after the move, and whether it makes the command fail.
    @Test func saysWhatCameOfThePrivacyReset() {
        let editor = InstalledApp(url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.editor", name: "Editor")

        let trashed = TrashedItem(originalURL: editor.url, trashedURL: editor.url, date: .now)
        let moved = TrashResult(trashed: [trashed], failures: [])
        let stayed = TrashResult(trashed: [], failures: [TrashFailure(url: editor.url, reason: .notPermitted)])

        #expect(UninstallCommand.privacyOutcome(.reset, app: editor, after: moved) == ("Reset Editor's privacy permissions.", false))
        #expect(UninstallCommand.privacyOutcome(.reset, app: editor, after: stayed) == ("Reset Editor's privacy permissions, but Editor stayed where it is, so it will ask for them again.", true))
        #expect(UninstallCommand.privacyOutcome(.notKnownToTheSystem, app: editor, after: moved) == ("Editor's privacy permissions weren't reset: macOS didn't recognize the app.", true))
        #expect(UninstallCommand.privacyOutcome(.failed(""), app: editor, after: moved) == ("Editor's privacy permissions weren't reset: macOS didn't say why.", true))
        #expect(UninstallCommand.privacyOutcome(.failed("Failed to reset All"), app: editor, after: moved) == ("Editor's privacy permissions weren't reset: macOS reported: Failed to reset All.", true))
        #expect(UninstallCommand.privacyOutcome(.couldNotAsk("tccutil didn't answer in time"), app: editor, after: moved) == ("Editor's privacy permissions weren't reset: tccutil didn't answer in time.", true))
    }

    /// Nothing moves without an answer. Where `peel` cannot ask, it needs `--yes` or `--dry-run`, which leave
    /// nothing to ask.
    @Test func asksBeforeMovingAnythingUnlessItIsToldNotTo() throws {
        // Checked once the app is known, so an app Peel refuses anyway says so before `--yes` is asked for.
        let asking = try #require(try PeelCommand.parseAsRoot(["uninstall", "Editor"]) as? UninstallCommand)
        if Output.canAsk {
            #expect(throws: Never.self) { try asking.requireAnAnswer() }
        } else {
            #expect(throws: (any Error).self) { try asking.requireAnAnswer() }
        }
        let yes = try #require(try PeelCommand.parseAsRoot(["uninstall", "Editor", "--yes"]) as? UninstallCommand)
        let dryRun = try #require(try PeelCommand.parseAsRoot(["uninstall", "Editor", "--dry-run"]) as? UninstallCommand)
        #expect(throws: Never.self) { try yes.requireAnAnswer() }
        #expect(throws: Never.self) { try dryRun.requireAnAnswer() }
        // Answering no is not success: with `CleanExit`, `peel uninstall Foo && next-step` would run `next-step`.
        #expect(Output.declined != ExitCode.success)
    }

    @Test func asksForYesWhenTheJSONLeavesNoPlanToAnswer() throws {
        let json = try #require(try PeelCommand.parseAsRoot(["uninstall", "Editor", "--json"]) as? UninstallCommand)
        #expect {
            try json.requireAnAnswer()
        } throws: { error in
            PeelCommand.message(for: error).contains("--json")
        }
        _ = try #require(try PeelCommand.parseAsRoot(["uninstall", "Editor", "--json", "--yes"]) as? UninstallCommand)
        _ = try #require(try PeelCommand.parseAsRoot(["uninstall", "Editor", "--json", "--dry-run"]) as? UninstallCommand)
    }

    // MARK: peel updates

    /// A check that failed is listed, in the table and in `--json`, so the report never reads as "every app is up to
    /// date", which a script would take as the all clear, while some apps did not answer.
    @Test func doesNotCallAFailedCheckAnAllClear() {
        let editor = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.editor",
            name: "Editor",
            version: "1.0"
        )
        let notes = InstalledApp(
            url: URL(filePath: "/Applications/Notes.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.notes",
            name: "Notes",
            version: "2.0"
        )
        let widget = InstalledApp(url: URL(filePath: "/Applications/Widget.app", directoryHint: .isDirectory), bundleIdentifier: "com.example.widget", name: "Widget")
        let apps = [editor, notes, widget]

        let nothing = UpdatesCommand.report(
            apps: apps,
            statuses: [editor.id: .failed, notes.id: .failed, widget.id: .unsupported],
            preferences: UpdatePreferences(),
            all: false
        )
        #expect(nothing.rows.map(\.app.name) == ["Editor", "Notes"])
        #expect(nothing.failed == 2)
        #expect(nothing.withAFeed == 2)
        #expect(nothing.nothingAnswered)

        let some = UpdatesCommand.report(
            apps: apps,
            statuses: [editor.id: .failed, notes.id: .upToDate, widget.id: .unsupported],
            preferences: UpdatePreferences(),
            all: false
        )
        #expect(some.rows.map(\.app.name) == ["Editor"])
        #expect(some.failed == 1)
        #expect(!some.nothingAnswered)
    }

    /// A web app updates with its site, so the app shows no update badge for it, and `peel updates` leaves it out too.
    @Test func leavesOutAWebAppAsTheAppDoes() {
        let site = InstalledApp(
            url: URL(filePath: "/Users/me/Applications/Example Domain.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.apple.Safari.WebApp.X", name: "Example Domain", version: "1.0", webApp: .safari
        )
        let widget = InstalledApp(
            url: URL(filePath: "/Applications/Widget.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.widget", name: "Widget", version: "1.0"
        )

        let report = UpdatesCommand.report(
            apps: [site, widget], statuses: [site.id: .unsupported, widget.id: .upToDate],
            preferences: UpdatePreferences(), all: true
        )

        #expect(report.rows.map(\.app.name) == ["Widget"])
    }

    @Test func saysWhyEachCheckFailed() {
        let app = { (name: String) in
            InstalledApp(
                url: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory),
                bundleIdentifier: "com.example.\(name.lowercased())", name: name, version: "1.0"
            )
        }
        let feed = UpdateFailure.Asked.server("feed.example.com")
        let failures: [(String, UpdateFailure?)] = [
            ("Gone", UpdateFailure(asked: feed, cause: .answered(404))),
            ("Closed", UpdateFailure(asked: feed, cause: .answered(403))),
            ("Busy", UpdateFailure(asked: .appStore, cause: .answered(429))),
            ("Broken", UpdateFailure(asked: feed, cause: .answered(503))),
            ("Empty", UpdateFailure(asked: feed, cause: .answered(204))),
            ("Far", UpdateFailure(asked: feed, cause: .noAnswer("The request timed out."))),
            ("Moved", UpdateFailure(asked: feed, cause: .sentOnTo("http://feed.example.com/a.xml"))),
            ("Big", UpdateFailure(asked: feed, cause: .tooLarge)),
            ("Page", UpdateFailure(asked: feed, cause: .unreadable(type: "text/html"))),
            ("Odd", UpdateFailure(asked: .appStore, cause: .unreadable(type: nil))),
            ("Behind", UpdateFailure(asked: .appStore, cause: .olderThanFound(version: "1.1", found: "1.2"))),
            ("Unlisted", UpdateFailure(asked: .appStore, cause: .unlistedAfterAnUpdate)),
            ("Unknown", nil),
        ]
        let apps = failures.map { app($0.0) }
        let fine = app("Fine")
        let report = UpdatesCommand.report(
            apps: apps + [fine],
            statuses: Dictionary(
                uniqueKeysWithValues: apps.map { ($0.id, UpdateStatus.failed) } + [(fine.id, .upToDate)]
            ),
            failures: Dictionary(uniqueKeysWithValues: zip(apps, failures).compactMap { app, failure in
                failure.1.map { (app.id, $0) }
            }),
            preferences: UpdatePreferences(),
            all: false
        )

        #expect(UpdatesCommand.notes(aboutFailed: report) == [
            "Couldn't check Gone. feed.example.com answered 404: nothing is at that address.",
            "Couldn't check Closed. feed.example.com answered 403: access is refused.",
            "Couldn't check Busy. The App Store answered 429: it limits how often it answers, and asks Peel to wait.",
            "Couldn't check Broken. feed.example.com answered 503, an error on the server's side.",
            "Couldn't check Empty. feed.example.com answered with HTTP status 204 instead of what Peel asked for.",
            "Couldn't check Far. feed.example.com gave no answer: The request timed out.",
            "Couldn't check Moved. feed.example.com sent the check on to http://feed.example.com/a.xml, which isn't https, so Peel didn't follow.",
            "Couldn't check Big. feed.example.com sent more than any update feed holds, so Peel stopped reading.",
            "Couldn't check Page. What feed.example.com sent, marked as text/html, isn't an answer Peel can read.",
            "Couldn't check Odd. What the App Store sent isn't an answer Peel can read.",
            "Couldn't check Behind. The App Store answered 1.1, older than the update to 1.2 it offered before, so its catalog isn't up to date yet.",
            "Couldn't check Unlisted. The App Store answered that it doesn't list the app, right after it offered an update, so Peel waits for a second answer.",
            "Couldn't check Unknown.",
        ])

        let far = UpdateFailure(asked: feed, cause: .noAnswer("The request timed out."))
        let gone = UpdateFailure(asked: feed, cause: .answered(404))
        let alone = { (failures: [UpdateFailure]) in
            let apps = failures.indices.map { app("App\($0)") }
            return UpdatesCommand.notes(aboutFailed: UpdatesCommand.report(
                apps: apps,
                statuses: Dictionary(uniqueKeysWithValues: apps.map { ($0.id, UpdateStatus.failed) }),
                failures: Dictionary(uniqueKeysWithValues: zip(apps.map(\.id), failures)),
                preferences: UpdatePreferences(),
                all: false
            ))
        }
        #expect(alone([far, far]) == ["Couldn't check any of the 2 apps with an update feed. Check your connection and try again."])
        #expect(alone([gone, far]) == [
            "Couldn't check App0. feed.example.com answered 404: nothing is at that address.",
            "Couldn't check App1. feed.example.com gave no answer: The request timed out.",
            "Couldn't check any of the 2 apps with an update feed.",
        ])
    }

    @Test func saysWhyAppsOnlyHomebrewCanAnswerForGotNoAnswer() {
        let cask = HomebrewPackage(name: "example", kind: .cask, installedVersion: "1.0")
        let checked = cask.noting(lastUpdateCheck: Date(timeIntervalSince1970: 1_792_315_250))
        let utc = TimeZone(identifier: "UTC")!

        let notChecked = { (cask: HomebrewPackage) in HomebrewCannotTell(cask: cask, reason: .notCheckedRecently) }

        #expect(UpdatesCommand.notes(about: [], brew: "brew", timeZone: utc).isEmpty)
        #expect(UpdatesCommand.notes(about: [notChecked(checked)], brew: "brew", timeZone: utc) == ["Homebrew last checked for new versions on 2026-10-18, so whether 1 app only Homebrew can answer for is up to date isn't known. Run `brew update`, then check again."])
        #expect(UpdatesCommand.notes(about: [notChecked(cask), notChecked(cask)], brew: "brew", timeZone: utc) == ["Homebrew doesn't say when it last checked for new versions, so whether 2 apps only Homebrew can answer for are up to date isn't known."])
        let reasons: [HomebrewCannotTell.Reason] = [.installsTheNewest, .leftToTheApp, .leftToTheApp, .disabled]
        let others = reasons.map { HomebrewCannotTell(cask: cask, reason: $0) }
        #expect(UpdatesCommand.notes(about: others, brew: "brew", timeZone: utc) == [
            "Homebrew's cask of 1 app installs whatever is newest each time, so Homebrew has no version to compare, and whether it is up to date isn't known.",
            "Homebrew leaves 2 apps that update themselves to their own updates, so it doesn't compare their versions, and whether they are up to date isn't known.",
            "Homebrew has disabled the cask of 1 app, so whether it is up to date isn't known.",
        ])
        let disabled = HomebrewCannotTell(cask: cask, reason: .disabled)
        #expect(UpdatesCommand.notes(about: [disabled, disabled], brew: "brew", timeZone: utc) == [
            "Homebrew has disabled the casks of 2 apps, so whether they are up to date isn't known.",
        ])
    }

    /// `--all` lists an app Peel can't check as the app does. "No update feed" was wrong for an app that came with
    /// macOS, an App Store app with no Mac version to read, and an app whose bundle names no version.
    @Test func saysAnAppItCannotCheckCannotBeChecked() {
        #expect(UpdatesCommand.summary(.unsupported, isWaiting: false) == "can't check")
    }

    /// The version reads as the app shows it, without what Homebrew adds for the download after a comma, and a
    /// version skipped in the app reads as skipped, never as available.
    @Test func showsTheVersionAsTheAppDoesAndASkippedOneAsSkipped() {
        let update = UpdateStatus.updateAvailable(version: "26.10.22,802", source: .homebrew, releaseNotes: nil)
        #expect(UpdatesCommand.summary(update, isWaiting: true) == "26.10.22 available")
        #expect(UpdatesCommand.summary(update, isWaiting: false) == "26.10.22 skipped")
    }

    /// The same rule the app follows: an app the user told Peel to leave alone is not checked, and a skipped
    /// version is not an update waiting.
    @Test func readsTheSameUpdateSettingsTheAppDoes() {
        let editor = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.editor",
            name: "Editor",
            version: "1.0"
        )
        let notes = InstalledApp(
            url: URL(filePath: "/Applications/Notes.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.notes",
            name: "Notes",
            version: "2.0"
        )
        let waiting = UpdateStatus.updateAvailable(version: "3.0", source: .developer, releaseNotes: nil)
        let preferences = UpdatePreferences(
            source: .homebrew,
            ignoredApps: ["com.example.notes"],
            skippedVersions: ["com.example.editor": "3.0"]
        )

        let report = UpdatesCommand.report(
            apps: [editor, notes],
            statuses: [editor.id: waiting, notes.id: waiting],
            preferences: preferences,
            all: false
        )
        #expect(report.rows.isEmpty, "a skipped version or an ignored app was listed as an update waiting")
        #expect(report.ignored == 1)
        #expect(report.withAFeed == 1)

        #expect(!preferences.isWaiting(waiting, for: editor))
        #expect(!preferences.isWaiting(waiting, for: notes))
        #expect(preferences.isWaiting(.updateAvailable(version: "4.0", source: .developer, releaseNotes: nil), for: editor))
        #expect(
            UpdatesCommand.report(apps: [editor, notes], statuses: [:], preferences: preferences, all: true).rows.count
                == 1
        )
    }

    @Test func readsTheUpdateSettingsFromTheAppsOwnKeys() throws {
        // The values are registered, which keeps them in memory only. A value set in a suite leaves a file in the
        // real `~/Library/Preferences`, even if it is removed afterwards.
        let defaults = try #require(UserDefaults(suiteName: "com.tuguidragos.Peel.CommandLineTests"))
        defaults.register(defaults: [
            UpdatePreferences.Key.source: "homebrew",
            UpdatePreferences.Key.ignoredApps: ["com.example.notes"],
            UpdatePreferences.Key.skippedVersions: ["com.example.editor": "3.0"],
        ])

        let preferences = UpdatePreferences.read(from: defaults)
        #expect(preferences.source == .homebrew)
        #expect(preferences.ignoredApps == ["com.example.notes"])
        #expect(preferences.skippedVersions == ["com.example.editor": "3.0"])
    }

    /// A row that is not selected says why: the reason it was held back, who else claims the file, or that the
    /// match is only possible.
    @Test func saysWhyARowIsOnlyShown() {
        let folder = URL(filePath: "/Users/me/Library/Application Support/Editor")
        func row(
            _ confidence: MatchConfidence,
            sharedWith: [String] = [],
            otherCopies: [URL] = [],
            heldBack: HoldBack? = nil
        ) -> String {
            var match = LeftoverMatch(
                reason: .bundleIdentifier,
                confidence: confidence,
                sharedWith: sharedWith,
                otherCopies: otherCopies
            )
            if let heldBack { match = match.forReview(heldBack) }
            return LeftoversCommand.summary(
                of: Leftover(
                    url: folder,
                    kind: .applicationSupport,
                    match: match,
                    size: 1,
                    isMeasured: true,
                    requiresPrivileges: false
                )
            )
        }

        #expect(row(.certain) == "bundle identifier")
        #expect(row(.certain, heldBack: .holdsRepository) == "bundle identifier, review: holds a repository")
        #expect(row(.certain, sharedWith: ["com.acme.other"]) == "bundle identifier, review: shared with com.acme.other")
        #expect(row(.certain, otherCopies: [URL(filePath: "/Volumes/Disk/Editor.app")])
            == "bundle identifier, review: shared with /Volumes/Disk/Editor.app")
        #expect(row(.possible) == "bundle identifier, review: possible match")
        #expect(row(.likely, heldBack: .insideAnotherAppsFolder)
            == "bundle identifier, review: inside a folder that belongs to macOS or to another installed app")
    }

    /// Nothing in Orphaned Files is selected for you, so its `--remove` says what it moves instead: the group named.
    @Test func removeSaysWhatEachCommandMoves() {
        let orphans = OrphansCommand.helpMessage(columns: 200)
        #expect(orphans.contains("Move the named group to the Trash, leaving out what Peel holds back."))
        #expect(!orphans.contains("Move what Peel suggests"))
        for help in [
            CachesCommand.helpMessage(columns: 200), ProjectsCommand.helpMessage(columns: 200),
            DuplicatesCommand.helpMessage(columns: 200),
        ] {
            #expect(help.contains("Move what Peel suggests to the Trash."))
        }
    }

    /// The manual page drops what `--help` marks as a default, so each default is said in words both show.
    @Test func eachDefaultIsSaidWhereTheManualPageShowsIt() throws {
        func commands(under command: any ParsableCommand.Type) -> [any ParsableCommand.Type] {
            [command] + command.configuration.subcommands.flatMap { commands(under: $0) }
        }
        for command in commands(under: PeelCommand.self) {
            #expect(!command.helpMessage(columns: 300).contains("(default:"), "\(command)")
            if command.configuration.defaultSubcommand != nil {
                #expect(command.configuration.discussion.contains("Without a subcommand,"), "\(command)")
            }
        }
        #expect(HistoryCommand.helpMessage(columns: 300).contains("Show at most this many removals. Without it, 20."))
        #expect(InventoryCommand.helpMessage(columns: 300).contains("What to write. Without it, text."))
        #expect(try #require(try PeelCommand.parseAsRoot(["inventory"]) as? InventoryCommand).chosen == .text)
        #expect(ExclusionsCommand.configuration.discussion.hasSuffix("Without a subcommand, it shows the list."))
    }

    /// Scripts read the exit status, so the help and the manual page name each code, and each is the one the tool
    /// really uses: ArgumentParser's own for a usage error, and Peel's for a "no" and a failure.
    @Test func namesTheExitCodesItUses() {
        let help = PeelCommand.helpMessage(columns: 200)
        #expect(PeelCommand.exitCode(for: ValidationError("wrong")) == ExitCode(64))
        #expect(PeelCommand.exitCode(for: Output.declined) == ExitCode(2))
        #expect(PeelCommand.exitCode(for: ExitCode.failure) == ExitCode(1))
        for phrase in ["0, it did what was asked", "1, something failed", "2, you answered no", "64, the command"] {
            #expect(help.contains(phrase))
        }
    }

    @Test func showsTheUsageOfTheSubcommandThatFailed() throws {
        let error = #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["inventory", "--format", "bogus"]) }
        let message = PeelCommand.fullMessage(for: try #require(error), columns: 200)

        // The format is an enum, so ArgumentParser writes this message itself and lists the four values it takes.
        #expect(message.contains("'bogus' is invalid for '--format <format>'"))
        #expect(message.contains("'text', 'json', 'csv' or 'brewfile'"))
        #expect(message.contains("Usage: peel inventory"))
        #expect(message.contains("See 'peel inventory --help'"))
    }

    @Test func putBackSaysWhyAnItemStays() {
        #expect(RestoreFailure.notAllowed(.excluded).summary.contains("your exclusions"))
        #expect(RestoreFailure.notAllowed(.protectedLocation).summary.contains("Finder"))
        #expect(RestoreFailure.notInATrash.summary == "it isn't in the Trash where Peel put it")
    }

    @Test func searchSaysItLeavesNetworkVolumesOut() {
        let help = SearchCommand.helpMessage(columns: 1_000)

        #expect(help.contains("Search every disk on this Mac, not only your home folder. Network volumes aren't searched."))
        #expect(help.contains("yours first, then those an app keeps in a Library folder, each largest first"))
        #expect(help.contains("not folders, apps, or documents Finder shows as one file but keeps as a folder"))
    }

    @Test func searchSaysWhichFilesItShowsWhenItCutsTheList() throws {
        var results = FileSearchResults()
        results.isTruncated = true
        let search = try #require(try PeelCommand.parseAsRoot(["search", "--name", "report"]) as? SearchCommand)
        let collected = Output.Collected()

        try Output.$collected.withValue(collected) { try search.report(results) }

        #expect(collected.notes == "Only the first 2000 files are shown, yours before those an app keeps in a Library folder, each largest first. Narrow the search to see the rest.\n")
    }

    @Test func searchSaysThatFilesMayBeMissingWithoutFullDiskAccess() throws {
        let search = try #require(try PeelCommand.parseAsRoot(["search", "--name", "report"]) as? SearchCommand)
        func notes(needsFullDiskAccess: Bool) throws -> String {
            var results = FileSearchResults()
            results.needsFullDiskAccess = needsFullDiskAccess
            let collected = Output.Collected()
            try Output.$collected.withValue(collected) { try search.report(results) }
            return collected.notes
        }

        #expect(try notes(needsFullDiskAccess: true) == "Files in folders such as Documents may be missing here. Give your terminal app Full Disk Access in System Settings to read the folders macOS protects.\n")
        #expect(try notes(needsFullDiskAccess: false) == "")
    }

    /// The disks Spotlight leaves out are named as an English list, as File Search names them.
    @Test func searchNamesTheDisksSpotlightLeavesOutAsAList() throws {
        var results = FileSearchResults()
        results.unindexedDisks = ["Guest", "PrivProbe"]
        results.staleDisks = ["One", "Two", "Three"]
        let search = try #require(try PeelCommand.parseAsRoot(["search", "--name", "report"]) as? SearchCommand)
        let collected = Output.Collected()

        try Output.$collected.withValue(collected) { try search.report(results) }

        #expect(collected.notes.contains("Spotlight isn't indexing Guest and PrivProbe, so nothing there was searched."))
        #expect(collected.notes.contains("One, Two, and Three"))
    }

    @Test func searchSaysALengthBesideASizeThatFreesLess() throws {
        var results = FileSearchResults()
        results.files = [FoundFile(
            url: URL(filePath: "/Users/me/Documents/one.bin"), size: 0, length: 400_000, modificationDate: .now,
            requiresPrivileges: false
        )]
        let search = try #require(try PeelCommand.parseAsRoot(["search", "--name", "one"]) as? SearchCommand)
        let collected = Output.Collected()

        try Output.$collected.withValue(collected) { try search.report(results) }

        #expect(collected.output.hasPrefix("\(Output.size(0)) of \(Output.size(400_000))"))
        #expect(collected.notes.contains("A size is what moving the file would free, which can be less than its length."))
    }

    @Test func searchSaysWhatItLeftOutAndWhy() throws {
        var results = FileSearchResults()
        results.leftOut = [.syncs: 52, .excluded: 1]
        let text = try #require(try PeelCommand.parseAsRoot(["search", "--name", "report"]) as? SearchCommand)
        let json = try #require(try PeelCommand.parseAsRoot(["search", "--name", "report", "--json"]) as? SearchCommand)
        let notes = "Left out: 52 files in iCloud or another place that syncs to your other devices. Peel never moves what syncs.\nLeft out: 1 file among what you excluded.\n"

        for (search, output) in [(text, "No files listed.\n"), (json, "[\n\n]\n")] {
            let collected = Output.Collected()
            try Output.$collected.withValue(collected) { try search.report(results) }
            #expect(collected.output == output)
            #expect(collected.notes == notes)
        }
    }

    @Test func parsesCommandsAndRejectsUnboundedSearches() throws {
        let duplicates = try PeelCommand.parseAsRoot(["duplicates", "~/Pictures", "--kind", "disk-images", "--min-size", "1.5GB", "--json"])
        let parsed = try #require(duplicates as? DuplicatesCommand)
        #expect(parsed.folders == ["~/Pictures"])
        #expect(parsed.kind == .diskImages)
        #expect(parsed.minimumSize == ByteSize(bytes: 1_500_000_000))
        #expect(parsed.output.json)

        let search = try #require(try PeelCommand.parseAsRoot(["search", "--name", "invoice", "--older-than", "30", "--everywhere"]) as? SearchCommand)
        #expect(search.criteria.name == "invoice")
        #expect(search.criteria.unmodifiedDays == 30)
        #expect(search.criteria.scope == .computer)

        #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["search", "--older-than", "30"]) }
        #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["uninstall"]) }
        let uninstall = try #require(try PeelCommand.parseAsRoot(["uninstall", "Editor", "--json", "--dry-run"]) as? UninstallCommand)
        #expect(uninstall.output.json)
    }

    private func record(_ batch: UUID, _ path: String, at date: Date) -> RemovalRecord {
        RemovalRecord(
            batch: batch,
            item: TrashedItem(originalURL: URL(filePath: path), trashedURL: URL(filePath: "/Users/me/.Trash/x"), date: date),
            size: 10,
            source: "Example",
            tool: "applications"
        )
    }

    /// Everything removed in one go is one entry, newest first, and its size is what the whole batch took.
    @Test func groupsHistoryIntoRemovalsNewestFirst() {
        let old = UUID(), recent = UUID()
        let records = [
            record(old, "/Applications/Old.app", at: Date(timeIntervalSince1970: 1_000)),
            record(recent, "/Applications/New.app", at: Date(timeIntervalSince1970: 9_000)),
            record(old, "/Users/me/Library/Caches/old", at: Date(timeIntervalSince1970: 1_100)),
        ]

        let batches = Batch.all(in: records)

        #expect(batches.map(\.id) == [recent, old])
        #expect(batches[1].records.count == 2)
        #expect(batches[1].size == SizeTotal(known: 20, isComplete: true))
        #expect(batches[0].shortID == String(recent.uuidString.prefix(8)).lowercased())
    }

    @Test func datesARemovalAsTheAppDoesByItsFirstItem() {
        let removal = UUID()
        let records = [
            record(removal, "/Users/me/Library/Caches/one", at: Date(timeIntervalSince1970: 1_000)),
            record(removal, "/Users/me/Library/Caches/two", at: Date(timeIntervalSince1970: 1_005)),
        ]

        let batch = Batch.all(in: records)[0]

        #expect(batch.date == RemovalRecord.grouped(records)[0].date)
        #expect(batch.date == Date(timeIntervalSince1970: 1_000))
    }

    /// The first characters are enough, and an ID that fits two removals is refused rather than guessed at.
    @Test func findsARemovalByTheStartOfItsIdentifier() throws {
        let first = try #require(UUID(uuidString: "A955E2E4-0000-4000-8000-000000000001"))
        let second = try #require(UUID(uuidString: "A955E2E4-0000-4000-8000-000000000002"))
        let other = try #require(UUID(uuidString: "0B0B0B0B-0000-4000-8000-000000000003"))
        let batches = Batch.all(in: [
            record(first, "/Applications/One.app", at: .distantPast),
            record(second, "/Applications/Two.app", at: .distantPast),
            record(other, "/Applications/Three.app", at: .distantPast),
        ])

        #expect(try RestoreCommand.batch(matching: "0b0b", in: batches).id == other)
        #expect(try RestoreCommand.batch(matching: "0B0B0B0B", in: batches).id == other)
        #expect(throws: (any Error).self) { try RestoreCommand.batch(matching: "a955", in: batches) }
        #expect(throws: (any Error).self) { try RestoreCommand.batch(matching: "nothing", in: batches) }
    }

    /// A flag that only makes sense with `--remove` is refused without it, rather than quietly ignored. With `--json` a
    /// removal shows no plan to answer, so it goes with `--yes` or `--dry-run`.
    @Test func removalFlagsOnlyGoWithARemoval() throws {
        #expect(try (PeelCommand.parseAsRoot(["caches", "--remove", "--dry-run"]) as? CachesCommand)?.remove == true)
        for arguments in [["caches", "--dry-run"], ["caches", "-y"], ["projects", "~/x", "--dry-run"], ["duplicates", "--yes"]] {
            #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(arguments) }
        }
        #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["caches", "--remove", "--json"]) }
        #expect(try (PeelCommand.parseAsRoot(["caches", "--remove", "--json", "-y"]) as? CachesCommand)?.remove == true)
        #expect(try (PeelCommand.parseAsRoot(["duplicates", "--remove", "--json", "--dry-run"]) as? DuplicatesCommand)?
            .remove == true)
    }

    /// Nothing in Orphaned Files is selected for you, so `peel orphans --remove` has to name one group.
    @Test func removingOrphansNamesOneGroup() throws {
        let named = try #require(try PeelCommand.parseAsRoot(["orphans", "--remove", "com.example.app", "-y"]) as? OrphansCommand)

        #expect(named.group == "com.example.app")
        #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["orphans", "--remove", "-y"]) }
        #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["orphans", "com.example.app"]) }
    }

    /// `--clear` only forgets the refusals. What moved is forgotten from History in the Peel app.
    @Test func forgettingOnlyGoesWithTheRefusals() throws {
        let refused = try #require(try PeelCommand.parseAsRoot(["history", "--refused", "--clear", "-y"]) as? HistoryCommand)

        #expect(refused.refused && refused.clear)
        #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["history", "--clear", "-y"]) }
        #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["history", "--refused", "--limit", "0"]) }
    }

    @Test func projectsCannotRunWithoutAFolder() {
        for arguments in [["projects"], ["projects", "--json"]] {
            do {
                _ = try PeelCommand.parseAsRoot(arguments)
                Issue.record("parsed without a folder")
            } catch {
                #expect(PeelCommand.message(for: error).contains("Missing expected argument"))
            }
        }
    }

    @Test func everyFormatOfTheToolNamesItsLanguage() throws {
        let folder = LineLengthTests.repository.appending(path: "Packages/PeelCore/Sources/PeelCommandLine")
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let formats = try files.flatMap { file in
            try String(contentsOf: file, encoding: .utf8).split(separator: "\n").filter { $0.contains(".formatted(") }
        }
        #expect(!formats.isEmpty)
        #expect(formats.filter { !$0.contains(".locale(") } == [])
    }

    @Test func aScanAndItsMoveReadTheExclusionsOnce() throws {
        let source = try String(
            contentsOf: LineLengthTests.repository.appending(path: "Packages/PeelCore/Sources/PeelCommandLine/Commands/FileCommands.swift"),
            encoding: .utf8
        )
        #expect(source.components(separatedBy: "ExclusionStore().load()").count == 1)
    }
}

/// Fails every request as a server that can't be reached does, and sends nothing anywhere.
private final class Unreachable: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
    }
}

struct UpdatesCommandTests {
    @Test func keepsAnUpdateThePeelAppFoundWhenItsCheckFails() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Unreachable.self]
        let checker = UpdateChecker(session: URLSession(configuration: configuration))
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Fed.app"), bundleIdentifier: "org.example.fed", name: "Fed",
            version: "1.0", updateFeed: .sparkle(try #require(URL(string: "https://feed.example.com/appcast.xml")))
        )
        let found = UpdateStatus.updateAvailable(version: "2.0", source: .developer)
        var memory = UpdateMemories()
        memory.keep(
            UpdateMemory(status: found, schedule: .next(after: found, following: nil), checked: .now, describing: app),
            for: app
        )

        let statuses = await UpdatesCommand.statuses(
            for: [app], checker: checker, preference: .automatic, casks: [], memory: memory
        ) { _ in }

        #expect(statuses.statuses[app.id] == found, "peel said the check failed where the app shows the update it found")
    }

    @Test func saysWhatItLeavesOutWithoutAll() {
        let discussion = UpdatesCommand.configuration.discussion
        #expect(discussion.contains("Only apps with an update or a check that failed are listed unless --all is given."))
    }
}
