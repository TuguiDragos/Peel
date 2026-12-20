import Foundation
@testable import Peel
import PeelCore
import Testing

struct ReportFormTests {
    private let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    @Test @MainActor func theReportSaysWhatPeelReadInFixedWordsWithNoPath() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let reading = HelperModel.Reading(
            status: .requiresApproval, isAdministrator: false, isResponding: nil, isRegisteredByAnotherCopy: false
        )
        let waiting = HelperModel(status: .requiresApproval, reading: { reading })
        let home = HomeModel(
            helper: waiting, defaults: madeUp.defaults, frontmost: FrontmostApp(observing: false),
            readsFullDiskAccess: { .missing }, readsModelName: { nil }
        )
        await home.refresh()
        let disk = try #require(home.device?.homeIsOnTheStartupDisk as Bool?)

        let read = home.whatPeelRead(appFoldersAdded: 2)
        #expect(read == """
            Full Disk Access: Off
            App Management: Not known
            Helper: Waiting to be allowed
            Account: standard
            Home folder on the startup disk: \(disk ? "yes" : "no")
            App folders added: 2
            """)
        let address = Links.report(read: read)
        let items = try #require(URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "peel-read" }?.value == read)
    }

    @Test func privacyNamesEveryLineTheReportFillsIn() throws {
        let privacy = try String(contentsOf: repository.appending(path: "PRIVACY.md"), encoding: .utf8)
        let paragraph = try #require(privacy.components(separatedBy: "\n\n").first { $0.hasPrefix("Report an Issue") })
        for words in ["Full Disk Access", "App Management", "helper", "administrator", "startup disk", "app folders"] {
            #expect(paragraph.contains(words), "PRIVACY.md does not name \(words)")
        }
        let row = try #require(PrivacySettingsView.whatPeelSends.first { $0.what.key == "Report an Issue" })
        for words in ["The address it opens", "what Peel read", "no path or name", "before you send it"] {
            #expect(row.detail.key.contains(words), "Settings > Privacy does not say \(words)")
        }
    }

    /// Help > Report an Issue fills in fields by the form's ids, so a renamed id would leave its field empty.
    @Test func everyFieldTheReportLinkFillsIsOnTheForm() throws {
        let items = try #require(URLComponents(url: Links.report(read: ""), resolvingAgainstBaseURL: false)?.queryItems)
        let template = try #require(items.first { $0.name == "template" }?.value)
        let form = repository.appending(path: ".github/ISSUE_TEMPLATE").appending(path: template)
        let text = try String(contentsOf: form, encoding: .utf8)
        let ids = Set(text.split(separator: "\n").compactMap { line -> String? in
            let words = line.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1)
            return words.first == "id:" ? words.last.map(String.init) : nil
        })

        let filled = items.map(\.name).filter { $0 != "template" }
        #expect(!filled.isEmpty)
        for name in filled {
            #expect(ids.contains(name), "\(name) is not an id of \(template)")
        }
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
