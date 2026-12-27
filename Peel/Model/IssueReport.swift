import Foundation
import PeelCore

/// What Report an Issue fills in under What happened: a table of what Peel read on this Mac and how Peel is set, in
/// fixed English words whatever language Peel runs in, never a path, a name, or an identifier. PRIVACY.md names each
/// row, so a new one goes there too.
struct IssueReport {
    /// What Home read (`HomeModel.whatPeelRead`), nil for what it does not know.
    struct Mac {
        var hasAppleSilicon: Bool
        var hasFullDiskAccess: Bool?
        var hasAppManagement: Bool?
        var helper: Helper
        var isAdministrator: Bool
        var homeIsOnTheStartupDisk: Bool?
        var finderExtensionIsOn: Bool?
    }

    enum Helper: String, CaseIterable {
        case notChecked = "Not checked"
        case ready = "Ready"
        case waitingToBeAllowed = "Waiting to be allowed"
        case notAnswering = "Not answering"
        case ofAnotherCopy = "Installed by another copy of Peel"
        case notInstalled = "Not installed"
        case tooOld = "Needs a newer Peel"
    }

    var mac: Mac
    /// Nil while the main window is closed.
    var page: SidebarDestination?
    /// Nil while the list of them cannot be read.
    var extraAppFolders: Int?
    var checksForAppUpdates: Bool
    var tweaksTurnedOn: Int
    var applicationsSettingsChanged: Bool

    /// The text of the field: room for the person to write, then a line GitHub shows only while they do, and the table.
    var whatHappened: String {
        let head = [
            "", "", "<!-- Write what happened above this line. Peel filled in the table below. -->", "",
            "| Read by Peel | On this Mac |", "| --- | --- |",
        ]
        return (head + rows.map { "| \($0.name) | \($0.value) |" }).joined(separator: "\n")
    }

    var rows: [(name: String, value: String)] {
        [
            ("Page open in Peel", page?.englishName ?? "No window"),
            ("Mac", mac.hasAppleSilicon ? "Apple silicon" : "Intel"),
            ("Full Disk Access", Self.word(mac.hasFullDiskAccess)),
            ("App Management", Self.word(mac.hasAppManagement)),
            ("Helper", mac.helper.rawValue),
            ("Account", mac.isAdministrator ? "Administrator" : "Standard"),
            ("Home folder on the startup disk", Self.word(mac.homeIsOnTheStartupDisk, "Yes", "No")),
            ("Extra app folders set in Peel", extraAppFolders.map(String.init) ?? Self.notKnown),
            ("Finder extension", Self.word(mac.finderExtensionIsOn)),
            ("Check for app updates", Self.word(checksForAppUpdates)),
            ("Tweaks turned on in Peel", String(tweaksTurnedOn)),
            ("Settings > Applications", applicationsSettingsChanged ? "Changed" : "Not changed"),
        ]
    }

    private static let notKnown = "Not known"

    private static func word(_ answer: Bool?, _ yes: String = "On", _ no: String = "Off") -> String {
        answer.map { $0 ? yes : no } ?? notKnown
    }
}

extension IssueReport {
    /// Each fact from the model that holds it.
    init(page: SidebarDestination?, home: HomeModel, library: AppLibrary, tweaks: TweakLibrary) {
        // System Settings may have put back what Peel changed while the page of Tweaks was closed.
        tweaks.refresh()
        self.init(
            mac: home.whatPeelRead,
            page: page,
            extraAppFolders: library.foldersAdded,
            checksForAppUpdates: library.showsUpdates,
            tweaksTurnedOn: tweaks.peelsChanges.count,
            applicationsSettingsChanged: !ApplicationsSetting.areAtTheirDefaults
        )
    }
}

extension IssueReport.Helper {
    init(_ helper: HelperModel) {
        self = switch (helper.hasChecked, helper.standing) {
        case (false, _), (_, nil): .notChecked
        case (_, .ready): .ready
        case (_, .waitingForApproval): .waitingToBeAllowed
        case (_, .notAnswering): .notAnswering
        case (_, .notInstalled): helper.isRegisteredByAnotherCopy ? .ofAnotherCopy : .notInstalled
        case (_, .tooOld): .tooOld
        }
    }
}

private extension SidebarDestination {
    /// The key of a title is its English.
    var englishName: String {
        switch self {
        case .tool(let tool): tool.title.key
        case .settings: "Settings"
        case .about: "About Peel"
        }
    }
}
