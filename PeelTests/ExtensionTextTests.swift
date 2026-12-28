import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct ExtensionTextTests {
    private func part(
        name: String, owner: String?, point: String?, election: AppExtension.Election = .on
    ) -> AppExtension {
        AppExtension(
            identifier: "org.example.app.part", name: name, kind: .appExtension, point: point, owner: owner,
            url: URL(filePath: "/Applications/Example.app/Contents/PlugIns/Part.appex"), election: election,
            teamIdentifier: nil, reportedState: nil
        )
    }

    @Test func aRowNamedLikeItsAppSaysWhatItPlugsInto() throws {
        let widget = part(name: "Example", owner: "Example", point: "com.apple.widgetkit-extension")
        let share = part(name: "Example", owner: "Example", point: "com.apple.share-services")

        #expect(widget.rowDetail == widget.pointName)
        #expect(widget.rowDetail != share.rowDetail, "two parts of one app read apart")
        #expect(part(name: "Example Widget", owner: "Example", point: "com.apple.widgetkit-extension").rowDetail == "Example")
        #expect(part(name: "Example", owner: nil, point: "com.apple.FinderSync").rowDetail == part(
            name: "Example", owner: nil, point: "com.apple.FinderSync"
        ).pointName)
    }

    @Test func namesThePointsAppleDocumentsAsSystemSettingsDoes() {
        let blocker = part(name: "Blocker", owner: "Example", point: "com.apple.Safari.content-blocker")
        let passwords = part(
            name: "AutoFill", owner: "Example", point: "com.apple.authentication-services-credential-provider-ui"
        )

        #expect(blocker.pointName == String(localized: "Safari"))
        #expect(passwords.pointName == String(localized: "Password AutoFill"))
        for (point, word) in [
            ("com.apple.FinderSync", String(localized: "Finder")),
            ("com.apple.fileprovider-nonui", String(localized: "File Providers")),
            ("com.apple.fileprovider-actionsui", String(localized: "File Providers")),
            ("com.apple.share-services", String(localized: "Sharing")),
            ("com.apple.photo-editing", String(localized: "Photos Editing")),
            ("com.apple.ui-services", String(localized: "Actions")),
            ("com.apple.email.extension", String(localized: "Mail")),
            ("com.apple.fskit.fsmodule", String(localized: "File System Extensions")),
            ("com.apple.mediaextension.formatreader", String(localized: "Media Extensions")),
        ] {
            #expect(part(name: "Part", owner: "Example", point: point).pointName == word)
        }
    }

    @Test func saysWhichCategorySystemSettingsListsASystemExtensionUnder() throws {
        func system(_ category: String?) -> AppExtension {
            AppExtension(
                identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: "Example",
                url: nil, election: .on, teamIdentifier: nil, reportedState: nil, category: category
            )
        }

        #expect(system("com.apple.system_extension.network_extension").categoryName == String(localized: "Network Extensions"))
        #expect(system("com.apple.system_extension.cmio").categoryName == String(localized: "Camera Extensions"))
        #expect(system("com.apple.system_extension.driver_extension").categoryName == String(localized: "Driver Extensions"))
        #expect(
            system("com.apple.system_extension.endpoint_security").categoryName
                == String(localized: "Endpoint Security Extensions")
        )
        #expect(system("org.example.unknown").categoryName == nil)
        #expect(system(nil).categoryName == nil)
        let word = try #require(system("com.apple.system_extension.cmio").categoryName)
        #expect(system("com.apple.system_extension.cmio").matches(word))
    }

    @Test func aSystemExtensionWhoseAppIsGoneHasNothingToAllow() {
        func system(goneApp: String?) -> AppExtension {
            AppExtension(
                identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: nil,
                url: nil, election: .waitingForApproval, teamIdentifier: nil, reportedState: nil, goneApp: goneApp
            )
        }

        #expect(system(goneApp: nil).stateExplanation.key == AppExtension.Election.waitingForApproval.explanation.key)
        #expect(system(goneApp: "/Applications/Example.app").stateExplanation.key != system(goneApp: nil).stateExplanation.key)
    }

    @Test func aFinderExtensionNobodyChoseIsOff() {
        let finder = part(name: "Part", owner: "Example", point: "com.apple.FinderSync", election: .asItCame)

        #expect(finder.shownElection == .off)
        #expect(finder.stateExplanation.key == AppExtension.Election.off.explanation.key)
    }

    @Test func theShapeOfTheListKeepsTheStateEachRowShows() throws {
        let finder = part(name: "Part", owner: "Example", point: "com.apple.FinderSync", election: .asItCame)
        let widget = part(name: "Part", owner: "Example", point: "com.apple.widgetkit-extension")
        let off = try #require(AppExtension.Election.allCases.firstIndex(of: .off))

        #expect(ExtensionList.shape(of: [finder, widget])[0].map { $0 >> 1 } == [off + 1, 0])
    }

    /// `pluginkit` prints the same `+` for what macOS or an app turned on.
    @Test func noStateSaysThatSomeoneChoseIt() {
        for election in [AppExtension.Election.on, .off] {
            #expect(!election.explanation.key.hasPrefix("Someone"), "\(election)")
        }
    }

    @Test func theNoteLeadsWhereTheExtensionIsTurnedOnAndOff() {
        func note(_ point: String) -> String {
            String(localized: part(name: "Part", owner: "Example", point: point).appExtensionNote)
        }

        #expect(note("com.apple.authentication-services-credential-provider-ui")
            .contains("System Settings > General > AutoFill & Passwords"))
        #expect(note("com.apple.email.extension").contains("Mail > Settings > Extensions"))
        #expect(note("com.apple.widgetkit-extension").contains("Edit Controls"))
        #expect(note("com.apple.fskit.fsmodule").contains("which also shows whether it is on"))
        #expect(!note("com.apple.share-services").contains("which also shows whether it is on"))
        for point in ["com.apple.usernotifications.service", "org.example.point"] {
            #expect(!note(point).contains("Settings"), "\(point)")
        }
    }

    @Test func aRowOfOneVersionAmongTwoKeepsItsAppBesideItsVersion() {
        func version(goneApp: String?, owner: String?) -> AppExtension {
            AppExtension(
                identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: owner,
                url: nil, election: .on, teamIdentifier: nil, reportedState: nil, goneApp: goneApp, version: "2.0/200"
            )
        }
        let installed = version(goneApp: nil, owner: "Example")
        let gone = version(goneApp: "/Applications/Example.app", owner: "Example")
        let words = String(localized: "Version \("2.0 (200)")")

        #expect(installed.rowDetail(showingVersion: false) == "Example")
        #expect(installed.rowDetail(showingVersion: true) == "Example · \(words)")
        #expect(gone.rowDetail(showingVersion: true) == "\(String(localized: "\("Example"), no longer installed")) · \(words)")
    }

    @Test func aSystemExtensionSaysWhenItsAppIsNotKnown() {
        func system(owner: String?) -> AppExtension {
            AppExtension(
                identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: owner,
                url: nil, election: .on, teamIdentifier: nil, reportedState: nil
            )
        }

        #expect(system(owner: "Example").comesWith == "Example")
        #expect(system(owner: nil).comesWith == String(localized: "Unknown"))
        #expect(part(name: "Part", owner: nil, point: "com.apple.FinderSync").comesWith == nil)
    }

    @Test func aSystemExtensionOfAnAppInsideAnotherNeverPromisesFindersMove() {
        let inside = AppExtension(
            identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: "Example",
            url: nil, election: .on, teamIdentifier: nil, reportedState: nil,
            installedFor: "/Applications/Example.app/Contents/Resources/Inner.app"
        )
        let note = String(localized: inside.systemExtensionNote(systemSettingsDeletesIt: false))
        #expect(!note.contains("Trash in Finder"))
        #expect(note.contains("Login Items & Extensions"))
    }

    @Test func anInnerAppsSystemExtensionIsToldToBeTurnedOffOnlyWhileItMayRun() {
        func inner(_ election: AppExtension.Election) -> String {
            AppExtension(
                identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: "Example",
                url: nil, election: election, teamIdentifier: nil, reportedState: nil,
                installedFor: "/Applications/Example.app/Contents/Resources/Inner.app"
            ).systemExtensionNote(systemSettingsDeletesIt: false).key
        }

        for election in [AppExtension.Election.off, .waitingForApproval] {
            #expect(inner(election) == "macOS keeps this for an app inside another, and it is not running, so Peel can move that app now. Moving that app does not remove it.")
        }
        #expect(inner(.on) == "macOS runs this for an app inside another, and moving that app does not remove it. Turn it off in System Settings > General > Login Items & Extensions, and Peel then moves the app.")
    }

    @Test func aSystemExtensionsNoteSaysWhatIsLeftToDoWithIt() {
        func system(
            election: AppExtension.Election = .on, goneApp: String? = nil, replacedBy: String? = nil
        ) -> AppExtension {
            var item = AppExtension(
                identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: "Example",
                url: nil, election: election, teamIdentifier: nil, reportedState: nil, goneApp: goneApp
            )
            item.replacedBy = replacedBy
            return item
        }
        let gone = system(goneApp: "/Applications/Example.app")
        #expect(system(goneApp: "/Applications/Example.app").systemExtensionNote(systemSettingsDeletesIt: false).key
            == gone.leftAlone?.explanation.key)
        let goingWithANewerVersion = system(election: .beingRemoved, replacedBy: "2.20.2 (2629)")
        #expect(goingWithANewerVersion.systemExtensionNote(systemSettingsDeletesIt: false).key
            == "Version %@ replaced this one, which macOS is removing. Some removals finish only when the Mac restarts.")
        let going = system(election: .beingRemoved)
        #expect(going.systemExtensionNote(systemSettingsDeletesIt: true).key
            == AppExtension.Election.beingRemoved.explanation.key)
        #expect(system().systemExtensionNote(systemSettingsDeletesIt: false).key == "macOS keeps its own copy of this and removes it when the app goes to the Trash in Finder, sometimes at the next restart, so Peel leaves the app to Finder.")
        #expect(system().systemExtensionNote(systemSettingsDeletesIt: true).key == "macOS keeps its own copy of this, so Peel leaves the app to Finder, which asks macOS to remove it. If it stays, delete it in System Settings > General > Login Items & Extensions > By Category > Network Extensions.")
    }

    @Test func aSystemExtensionItsAppHasNotAskedForAgainSaysToOpenTheAppFirst() {
        func system(isAskedFor: Bool, goneApp: String? = nil) -> AppExtension {
            AppExtension(
                identifier: "org.example.camera", name: "Camera", kind: .systemExtension, point: nil, owner: "Example",
                url: nil, election: .on, teamIdentifier: nil, reportedState: nil,
                installedFor: "/Applications/Example.app", goneApp: goneApp, isAskedFor: isAskedFor
            )
        }

        #expect(system(isAskedFor: false).askFirstNote(among: [], whoRemoves: [:]) != nil)
        #expect(system(isAskedFor: true).askFirstNote(among: [], whoRemoves: [:]) == nil)
        #expect(system(isAskedFor: false).askFirstNote(among: nil, whoRemoves: [:]) == nil)
        let gone = system(isAskedFor: false, goneApp: "/Applications/Example.app")
        #expect(gone.askFirstNote(among: [], whoRemoves: [:]) == nil)
    }

    @Test func aSystemExtensionGivesNoStepBeforeTheAppsAreRead() {
        let filter = AppExtension(
            identifier: "org.example.filter", name: "Filter", kind: .systemExtension, point: nil, owner: "Example",
            url: nil, election: .on, teamIdentifier: nil, reportedState: nil, installedFor: "/Applications/Example.app"
        )

        #expect(filter.systemExtensionNote(among: nil, whoRemoves: [:]).key == filter.kind.note.key)
        #expect(filter.systemExtensionNote(among: [], whoRemoves: [:]).key != filter.kind.note.key)
    }

    @Test func aSystemExtensionOfAnInstalledAppSaysWhatIsKnownOfWhoRemovesTheApp() throws {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app", name: "Example"
        )
        let filter = AppExtension(
            identifier: "org.example.filter", name: "Filter", kind: .systemExtension, point: nil, owner: "Example",
            url: nil, election: .on, teamIdentifier: nil, reportedState: nil,
            installedFor: "/Applications/Example.app", isAskedFor: false
        )
        let page = try #require(URL(string: "https://example.com/uninstall"))
        let maker = RemovedElsewhere.byItsMaker(
            MakersUninstaller(maker: "Example", step: .inTheApp(app.url), instructions: page, removes: nil)
        )
        let finder = RemovedElsewhere.byFinder(systemExtensions: CarriedSystemExtensions(names: ["Filter"]))
        func note(_ who: WhoRemoves?) -> String {
            filter.systemExtensionNote(among: [app], whoRemoves: who.map { [app.id: $0] } ?? [:]).key
        }
        func asksFirst(_ who: WhoRemoves?) -> Bool {
            filter.askFirstNote(among: [app], whoRemoves: who.map { [app.id: $0] } ?? [:]) != nil
        }

        #expect(note(nil) == filter.kind.note.key && !asksFirst(nil))
        #expect(note(.elsewhere(maker)) == maker.explanation.key && !asksFirst(.elsewhere(maker)))
        #expect(note(.itsPage) != filter.kind.note.key && asksFirst(.itsPage))
        #expect(note(.elsewhere(finder)) == note(.itsPage) && asksFirst(.elsewhere(finder)))
    }

    @Test func findsAPartByTheWordItsPageShows() throws {
        let widget = part(name: "Example", owner: "Example", point: "com.apple.widgetkit-extension")
        let word = try #require(widget.pointName)

        #expect(widget.matches(word))
        #expect(!part(name: "Example", owner: "Example", point: "com.apple.share-services").matches(word))
    }

    @Test func aSystemExtensionOfAnAppItsMakerRemovesSaysWhatTheAppsPageSays() throws {
        let uninstaller = URL(filePath: "/Applications/Example.app/Contents/Resources/Uninstall.app")
        let page = try #require(URL(string: "https://example.com/uninstall"))
        let removed = RemovedElsewhere.byItsMaker(
            MakersUninstaller(maker: "Example", step: .uninstaller(uninstaller), instructions: page, removes: nil)
        )
        let part = AppExtension(
            identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: "Example",
            url: nil, election: .on, teamIdentifier: nil, reportedState: "activated enabled",
            installedFor: "/Applications/Example.app/Contents/MacOS/Inner.app"
        )

        #expect(part.systemExtensionNote(systemSettingsDeletesIt: false, removedElsewhere: removed).key
            == removed.explanation.key)
    }

    @Test func aSystemExtensionOfAnOrganizationsAgentSaysWhatTheAgentsPageSays() throws {
        let agent = try #require(ManagedAgent.of(team: "X9E956P446", identifier: "com.crowdstrike.falcon.Agent"))
        let removed = RemovedElsewhere.byYourOrganization(agent)
        let part = AppExtension(
            identifier: "com.crowdstrike.falcon.Agent", name: "Falcon", kind: .systemExtension, point: nil,
            owner: "Falcon", url: nil, election: .on, teamIdentifier: "X9E956P446", reportedState: "activated enabled"
        )

        #expect(part.systemExtensionNote(systemSettingsDeletesIt: false, removedElsewhere: removed).key
            == removed.explanation.key)
    }

    @Test func theNoteOfAnAgentAPersonCanAlsoInstallSaysWhoeverInstalledItRemovesIt() throws {
        let elastic = try #require(ManagedAgent.of(team: "2BT3HPN62Z", identifier: "co.elastic.endpoint"))
        let falcon = try #require(ManagedAgent.of(team: "X9E956P446", identifier: "com.crowdstrike.falcon.App"))

        #expect(String(localized: ManagedAgentNotice.title(of: elastic)) == "Elastic Agent is removed by whoever installed it")
        #expect(String(localized: ManagedAgentNotice.detail(of: elastic))
            == "On a Mac an organization manages, its IT administrator removes it. Otherwise, follow the instructions from Elastic Agent.")
        #expect(String(localized: RemovedElsewhere.byYourOrganization(elastic).explanation)
            == "Left alone: Elastic Agent is removed by whoever installed it.")
        #expect(String(localized: ManagedAgentNotice.title(of: falcon)) == "Your organization manages this Mac with \(falcon.name)")
        #expect(String(localized: ManagedAgentNotice.detail(of: falcon)) == "Your IT administrator removes it.")
        #expect(String(localized: RemovedElsewhere.byYourOrganization(falcon).explanation)
            == "Left alone: your organization manages this Mac with \(falcon.name).")
    }

    @Test func theCategorySaysItInAFewWords() {
        #expect(ExtensionDetailView.categoryHelp("Network Extensions").key == "macOS keeps it under %@, as By Category in System Settings > General > Login Items & Extensions shows.")
    }
}
