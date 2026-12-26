import Foundation
@testable import PeelCore
import Testing

struct MicrosoftAutoUpdateTests {
    private static func entry(_ version: String, title: String? = nil, minimum: String = "15.0", filter: String = "")
        -> String
    {
        let title = title ?? "Microsoft Excel Update \(version)"
        return """
            <dict><key>Title</key><string>\(title)</string><key>Update Version</key><string>\(version)</string>
            <key>Minimum OS</key><string>\(minimum)</string><key>Max OS</key><string>0x0</string>\(filter)</dict>
            """
    }

    private static func licenses(_ names: String...) -> String {
        "<key>app specific update filter</key><dict><key>OfficeActivationLicense</key><array>"
            + names.map { "<string>\($0)</string>" }.joined() + "</array></dict>"
    }

    private static func forBuilds(from oldest: String) -> String {
        triggers("Registered File", file: "(Registered File)", versions: "&gt;= \(oldest)")
            + condition("and", "Registered File")
    }

    private static func condition(_ words: String...) -> String {
        "<key>Trigger Condition</key><array>" + words.map { "<string>\($0)</string>" }.joined() + "</array>"
    }

    private static func triggers(_ name: String, file: String, versions: String) -> String {
        "<key>Triggers</key><dict><key>\(name)</key><dict><key>File</key><string>\(file)</string>"
            + "<key>VersionsRelative</key><array><string>\(versions)</string></array></dict></dict>"
    }

    private static func catalog(_ entries: String...) -> Data {
        Data(("<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><array>" + entries.joined()
            + "</array></plist>").utf8)
    }

    /// The catalog of Excel, cut down: one update for a subscription and the 2024 edition, another for the 2021
    /// edition, and the old ones for every Mac.
    private static let excel = catalog(
        entry("16.115.26112915", title: "Microsoft Excel Update 16.115.3 (26112915)",
              filter: licenses("Subscription", "2024-Commercial", "2024-Consumer", "2024-Unknown")),
        entry("16.114.26102720", title: "Microsoft Excel Update 16.114.3 (26102720)",
              filter: licenses("2021-Commercial", "2021-Consumer", "2021-Unknown")),
        entry("16.79.23112723", title: "Microsoft Excel Update 16.79 (23112723)", filter: licenses("2021")),
        entry("16.78.23100802", title: "Microsoft Excel Update 16.78 (23100802)")
    )

    @Test func saysAnUpdateOnlyWhenEveryLicenseThatCanRunTheBuildGetsOne() {
        let answer = { (build: String) in MicrosoftAutoUpdate.answer(in: Self.excel, build: build, system: "26.7.3") }
        #expect(answer("16.113.26091740") == .newer("16.114.3"))
        #expect(answer("16.114.26102720") == .dependsOnTheLicense)
        #expect(answer("16.115.26110837") == .newer("16.115.3"))
        #expect(answer("16.115.26112915") == .current)
        #expect(answer("16.116.26120101") == .current)
        #expect(MicrosoftAutoUpdate.answer(in: Data("not a catalog".utf8), build: "16.1", system: "26.7.3") == .unreadable)
    }

    @Test func aCatalogThatListsNothingSaysNothing() {
        #expect(MicrosoftAutoUpdate.answer(in: Self.catalog(), build: "16.115.26112915", system: "26.7.3") == .unreadable)
    }

    @Test func leavesOutAnUpdateThisMacOSCannotRun() {
        let catalog = Self.catalog(Self.entry("16.116.26120101", minimum: "27.0"), Self.entry("16.115.26112915"))
        #expect(MicrosoftAutoUpdate.answer(in: catalog, build: "16.115.26112915", system: "26.7.3") == .current)
        #expect(
            MicrosoftAutoUpdate.answer(in: catalog, build: "16.115.26112915", system: "27.3.0") == .newer("16.116.26120101")
        )
    }

    @Test func offersAnUpdateOnlyToTheBuildsItIsFor() {
        let delta = "<key>Baseline Version</key><string>16.115.26112915</string>"
        let subscription = Self.licenses("Subscription", "2024-Commercial")
        let catalog = Self.catalog(
            Self.entry("16.118.26121929", filter: subscription + delta + Self.forBuilds(from: "16.80")),
            Self.entry("16.118.26121929", filter: subscription + Self.forBuilds(from: "16.80")),
            Self.entry("16.114.26102720", filter: Self.licenses("2021-Commercial") + Self.forBuilds(from: "16.80")),
            Self.entry("16.78.23100802", filter: "<key>Triggers</key><dict/>"),
            Self.entry("16.114.26102720", filter: Self.forBuilds(from: "16.114"))
        )
        let answer = { (build: String) in MicrosoftAutoUpdate.answer(in: catalog, build: build, system: "26.7.3") }

        #expect(answer("16.66.22101101") == .newer("16.78.23100802"))
        #expect(answer("16.78.23100802") == .dependsOnTheLicense)
        #expect(answer("16.101.25091314") == .newer("16.114.26102720"))
        #expect(answer("16.114.26102720") == .dependsOnTheLicense)
        #expect(answer("16.118.26121929") == .current)
    }

    @Test(arguments: [
        triggers("Registered File", file: "(Registered File)", versions: "&lt; 16.80"),
        triggers("Registered File", file: "/Library/Another.plist", versions: "&gt;= 16.80"),
        triggers("Another Condition", file: "(Registered File)", versions: "&gt;= 16.80"),
        "<key>Triggers</key><string>x</string>",
        condition("or", "Registered File"),
        condition("and", "Another Condition"),
    ])
    func refusesAConditionItCannotRead(_ condition: String) {
        let catalog = Self.catalog(Self.entry("16.115.26112915", filter: condition), Self.entry("16.78.23100802"))
        #expect(MicrosoftAutoUpdate.answer(in: catalog, build: "16.66.1", system: "26.7.3") == .unreadable)
    }

    @Test func namesTheBuildWhenTheTitleNamesAnother() {
        let catalog = Self.catalog(Self.entry("16.115.26112915", title: "Microsoft Excel Update 16.115.3 (26112914)"))
        #expect(MicrosoftAutoUpdate.answer(in: catalog, build: "16.114.1", system: "26.7.3") == .newer("16.115.26112915"))
    }

    @Test func countsAFilterOfAnotherKindAndRefusesOneItCannotRead() {
        let free = "<key>app specific update filter</key><dict><key>Freenix</key><array><string>active</string></array></dict>"
        let outlook = Self.catalog(
            Self.entry("16.115.26112915", filter: Self.licenses("Subscription")),
            Self.entry("16.114.26102720", filter: free)
        )
        #expect(MicrosoftAutoUpdate.answer(in: outlook, build: "16.114.26102720", system: "26.7.3") == .dependsOnTheLicense)

        let odd = Self.catalog(Self.entry("16.115.26112915", filter: "<key>app specific update filter</key><string>x</string>"))
        #expect(MicrosoftAutoUpdate.answer(in: odd, build: "16.114.1", system: "26.7.3") == .unreadable)
    }

    @Test func knowsOnlyTheAppsMicrosoftAutoUpdateKeepsCurrentByTheirTeam() {
        let excel = MicrosoftAutoUpdate.manifest(identifier: "com.microsoft.Excel", team: "UBF8T346G9")
        #expect(excel?.absoluteString
            == "https://res.public.onecdn.static.microsoft/mro1cdnstorage/C1297A47-86C4-4C1F-97FA-950631F94777/MacAutoupdate/0409XCEL2019.xml")
        #expect(MicrosoftAutoUpdate.manifest(identifier: "com.microsoft.Excel", team: "ABCDE12345") == nil)
        #expect(MicrosoftAutoUpdate.manifest(identifier: "com.microsoft.OneDrive", team: "UBF8T346G9") == nil)
    }
}
