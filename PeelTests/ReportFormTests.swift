import Foundation
@testable import Peel
import PeelCore
import Testing

struct ReportFormTests {
    private let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private let report = IssueReport(
        mac: IssueReport.Mac(
            hasAppleSilicon: true, hasFullDiskAccess: true, hasAppManagement: false, helper: .waitingToBeAllowed,
            isAdministrator: true, homeIsOnTheStartupDisk: true, finderExtensionIsOn: true
        ),
        page: .tool(.applications), extraAppFolders: 2, checksForAppUpdates: true, tweaksTurnedOn: 2,
        applicationsSettingsChanged: false
    )

    private func value(of row: String, _ change: (inout IssueReport) -> Void) -> String? {
        var changed = report
        change(&changed)
        return changed.rows.first { $0.name == row }?.value
    }

    @Test func theTableStandsUnderTheRoomWhereThePersonWrites() {
        #expect(report.whatHappened == """


            <!-- Write what happened above this line. Peel filled in the table below. -->

            | Read by Peel | On this Mac |
            | --- | --- |
            | Page open in Peel | Applications |
            | Mac | Apple silicon |
            | Full Disk Access | On |
            | App Management | Off |
            | Helper | Waiting to be allowed |
            | Account | Administrator |
            | Home folder on the startup disk | Yes |
            | Extra app folders set in Peel | 2 |
            | Finder extension | On |
            | Check for app updates | On |
            | Tweaks turned on in Peel | 2 |
            | Settings > Applications | Not changed |
            """)
    }

    @Test func eachRowSaysEachOfItsValues() {
        #expect(value(of: "Page open in Peel") { $0.page = nil } == "No window")
        #expect(value(of: "Mac") { $0.mac.hasAppleSilicon = false } == "Intel")
        for (isOn, word) in [(true, "On"), (false, "Off"), (nil, "Not known")] as [(Bool?, String)] {
            #expect(value(of: "Full Disk Access") { $0.mac.hasFullDiskAccess = isOn } == word)
            #expect(value(of: "App Management") { $0.mac.hasAppManagement = isOn } == word)
            #expect(value(of: "Finder extension") { $0.mac.finderExtensionIsOn = isOn } == word)
        }
        #expect(IssueReport.Helper.allCases.map { helper in value(of: "Helper") { $0.mac.helper = helper } } == [
            "Not checked", "Ready", "Waiting to be allowed", "Not answering", "Installed by another copy of Peel",
            "Not installed", "Needs a newer Peel",
        ])
        #expect(value(of: "Account") { $0.mac.isAdministrator = false } == "Standard")
        #expect(value(of: "Home folder on the startup disk") { $0.mac.homeIsOnTheStartupDisk = false } == "No")
        #expect(value(of: "Home folder on the startup disk") { $0.mac.homeIsOnTheStartupDisk = nil } == "Not known")
        #expect(value(of: "Extra app folders set in Peel") { $0.extraAppFolders = 0 } == "0")
        #expect(value(of: "Extra app folders set in Peel") { $0.extraAppFolders = nil } == "Not known")
        #expect(value(of: "Check for app updates") { $0.checksForAppUpdates = false } == "Off")
        #expect(value(of: "Tweaks turned on in Peel") { $0.tweaksTurnedOn = 1_234 } == "1234")
        #expect(value(of: "Settings > Applications") { $0.applicationsSettingsChanged = true } == "Changed")
    }

    /// In English whatever language the tests run in, as the rest of the form.
    @Test func eachPageIsNamedInEnglish() {
        let pages = Tool.allCases.map(SidebarDestination.tool) + [.settings, .about]
        #expect(pages.map { page in value(of: "Page open in Peel") { $0.page = page } } == [
            "Home", "Applications", "Orphaned Files", "Intel Software", "Package Receipts", "Homebrew", "Space",
            "Developer", "Build Artifacts", "Installers and Backups", "Duplicates", "iCloud Drive", "File Search",
            "Background Items", "Extensions", "Plug-ins", "Tweaks", "Terminal", "History", "Settings", "About Peel",
        ])
    }

    /// A bar or a new line would break the table, and GitHub reads a plus sign in an address as a space.
    @Test func noWordOfTheTableBreaksItOrTheAddress() {
        var reports = (Tool.allCases.map(SidebarDestination.tool) + [.settings, .about, nil]).map { page in
            var one = report
            one.page = page
            return one
        }
        reports += IssueReport.Helper.allCases.map { helper in
            var one = report
            one.mac.helper = helper
            return one
        }
        var other = report
        (other.mac.hasAppleSilicon, other.mac.hasFullDiskAccess, other.mac.isAdministrator) = (false, nil, false)
        (other.mac.homeIsOnTheStartupDisk, other.extraAppFolders, other.applicationsSettingsChanged) = (nil, nil, true)
        for words in (reports + [other]).flatMap(\.rows).flatMap({ [$0.name, $0.value] }) {
            #expect(!words.isEmpty && !words.contains { "|+\n".contains($0) }, "\(words)")
        }
        let longest = reports.map { Links.report(whatHappened: $0.whatHappened).absoluteString.count }.max()
        #expect(longest! < 2_000, "an address this long can be cut on the way to GitHub")
    }

    @Test func theLinkFillsInTheVersionsAndWhatHappened() throws {
        let address = Links.report(whatHappened: report.whatHappened)
        let items = try #require(URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.map(\.name) == ["template", "version", "macos", "what-happened"])
        #expect(items.last?.value == report.whatHappened)
    }

    @Test @MainActor func theReportTakesEachFactFromTheModelThatHoldsIt() async throws {
        let models = try Models()
        defer { models.forget() }
        models.defaults.set(false, forKey: SettingsKey.checksForAppUpdates)

        let before = models.report().mac
        #expect(before.hasFullDiskAccess == nil && before.finderExtensionIsOn == nil && before.helper == .notChecked)

        await models.home.refresh()
        let changed = TweakCatalog.all.filter { $0.restart == .dock && $0.empties.isEmpty }.prefix(2)
        for tweak in changed { await models.tweaks.set(tweak, on: true).value }
        let after = models.report(page: .tool(.space))
        let mac = after.mac
        #expect(mac.hasAppleSilicon == HostArchitecture.isAppleSilicon)
        #expect(mac.hasFullDiskAccess == false && mac.hasAppManagement == nil && mac.finderExtensionIsOn == false)
        #expect(mac.helper == .waitingToBeAllowed && !mac.isAdministrator)
        #expect(mac.homeIsOnTheStartupDisk == models.home.device?.homeIsOnTheStartupDisk)
        #expect(after.page == .tool(.space) && after.extraAppFolders == 0)
        #expect(!after.checksForAppUpdates && after.tweaksTurnedOn == 2)

        // Put back in System Settings, with the page of Tweaks closed.
        models.store.values[try #require(changed.first).id] = nil
        models.home.record(appManagement: .missing)
        models.defaults.set(true, forKey: SettingsKey.checksForAppUpdates)
        let later = models.report()
        #expect(later.tweaksTurnedOn == 1 && later.mac.hasAppManagement == false && later.checksForAppUpdates)
    }

    /// Changes the preferences of the whole run, so it never waits in between.
    @Test(arguments: ApplicationsSetting.allCases)
    @MainActor func theReportSaysThatASettingOfApplicationsIsNotAsPeelComesWithIt(setting: ApplicationsSetting) throws {
        let models = try Models()
        defer { models.forget() }
        defer { ApplicationsSetting.restoreDefaults() }

        #expect(!models.report().applicationsSettingsChanged)
        PeelPreferences.store.set(!setting.isOnByDefault, forKey: setting.key)
        #expect(models.report().applicationsSettingsChanged)
        PeelPreferences.store.set(setting.isOnByDefault, forKey: setting.key)
        #expect(!models.report().applicationsSettingsChanged, "set by hand to how Peel comes")
    }

    @Test func privacyNamesEveryRowOfTheTable() throws {
        let privacy = try String(contentsOf: repository.appending(path: "PRIVACY.md"), encoding: .utf8)
        let paragraph = try #require(privacy.components(separatedBy: "\n\n").first { $0.hasPrefix("Report an Issue") })
            .replacing("\n", with: " ")
        let words = [
            "the page that was open in Peel", "Apple silicon or Intel", "Full Disk Access", "App Management",
            "the state of the helper", "administrator", "startup disk", "how many app folders you added",
            "the Finder extension", "Check for app updates", "how many tweaks are turned on in Peel",
            "Settings > Applications",
        ]
        #expect(words.count == report.rows.count)
        for words in words {
            #expect(paragraph.contains(words), "PRIVACY.md does not name \(words)")
        }
        let row = try #require(PrivacySettingsView.whatPeelSends.first { $0.what.key == "Report an Issue" })
        for words in ["The address it opens", "a table of what Peel read", "no path or name", "before you send it"] {
            #expect(row.detail.key.contains(words), "Settings > Privacy does not say \(words)")
        }
    }

    /// Help > Report an Issue fills in fields by the form's ids, so a renamed id would leave its field empty.
    @Test func theFormAsksFourThingsAndTheLinkFillsInOnlyThose() throws {
        let form = repository.appending(path: ".github/ISSUE_TEMPLATE/bug_report.yml")
        let fields = try String(contentsOf: form, encoding: .utf8).components(separatedBy: "\n  - type: ").dropFirst()
            .filter { !$0.hasPrefix("markdown") }
        let ids = fields.compactMap { $0.firstMatch(of: /\n    id: (\S+)/)?.output.1 }.map(String.init)
        #expect(ids == ["what-happened", "screenshots", "version", "macos"])
        #expect(fields.map { $0.contains("\n      description:") } == [true, false, false, false])
        #expect(fields.map { $0.contains("\n      required: true") } == [true, false, true, true])

        let items = try #require(
            URLComponents(url: Links.report(whatHappened: ""), resolvingAgainstBaseURL: false)?.queryItems
        )
        #expect(items.first == URLQueryItem(name: "template", value: form.lastPathComponent))
        #expect(items.dropFirst().allSatisfy { ids.contains($0.name) })
    }

    @Test func theReviewLinkOpensTheFormOfItsCategoryAsTheIssuePageDoes() throws {
        let items = try #require(URLComponents(url: Links.review, resolvingAgainstBaseURL: false)?.queryItems)
        let category = try #require(items.first { $0.name == "category" }?.value)
        let form = repository.appending(path: ".github/DISCUSSION_TEMPLATE/\(category).yml")
        #expect(FileManager.default.fileExists(atPath: form.path(percentEncoded: false)), "no form for \(category)")

        let chooser = try String(
            contentsOf: repository.appending(path: ".github/ISSUE_TEMPLATE/config.yml"), encoding: .utf8
        )
        #expect(chooser.contains(Links.review.absoluteString))
    }
}

/// What a report is made from, with a helper that waits to be allowed, on a standard account without Full Disk Access.
@MainActor
private struct Models {
    private let madeUp: MadeUpDefaults
    private let folder: URL
    let home: HomeModel
    let store = FakeTweakStore()
    let tweaks: TweakLibrary
    private let library: AppLibrary
    var defaults: UserDefaults { madeUp.defaults }

    init() throws {
        madeUp = try MadeUpDefaults()
        folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let reading = HelperModel.Reading(
            status: .requiresApproval, isAdministrator: false, isResponding: nil, isRegisteredByAnotherCopy: false
        )
        home = HomeModel(
            helper: HelperModel(status: .requiresApproval, reading: { reading }), defaults: madeUp.defaults,
            frontmost: FrontmostApp(observing: false),
            readsFinderExtension: (isEnabled: { false }, runsFromAnotherCopy: { false }),
            readsFullDiskAccess: { .missing }, readsModelName: { nil }
        )
        library = AppLibrary(
            defaults: madeUp.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        tweaks = TweakLibrary.overStandIns(store: store, keepingIn: madeUp)
    }

    func forget() {
        madeUp.forget()
        try? FileManager.default.removeItem(at: folder)
    }

    func report(page: SidebarDestination? = nil) -> IssueReport {
        IssueReport(page: page, home: home, library: library, tweaks: tweaks)
    }
}
