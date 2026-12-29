import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import Testing

/// Each made-up updater is laid out as GoogleUpdater is on a Mac, its job as `chrome/updater/mac/setup/wake_task.mm`
/// in Chromium writes it, and the older updater it carries as `keystone.mm` there installs it.
struct SharedUpdaterTests {
    private static let updater = "org.example.HarborUpdater"
    private static let olderUpdater = "org.example.Anchor"
    private static let itsFolder = "Application Support/Example/HarborUpdater"
    private static let itsJob = "home/Library/LaunchAgents/\(updater).wake.plist"
    private static let whatItKeeps = [
        "home/Library/\(itsFolder)", "home/Library/Caches/\(updater)", "home/Library/Example/HarborSoftwareUpdate",
        "home/Library/LaunchAgents/\(olderUpdater).agent.plist", itsJob, "home/Library/Preferences/\(updater).plist",
    ]

    private struct Installed: ~Copyable {
        let directory: TemporaryDirectory
        let environment: SearchEnvironment
        let browser: InstalledApp

        func rows(_ scan: LeftoverScan) -> [String: LeftoverMatch] {
            let here = directory.url.path(percentEncoded: false)
            return Dictionary(uniqueKeysWithValues: scan.leftovers.map {
                (PathPattern.comparablePath(of: $0.url).replacing(here, with: ""), $0.match)
            })
        }
    }

    private func installed(
        job: Bool = true, arguments: [String] = ["--wake-all", "--enable-logging"],
        programDeclares: String? = updater, in folder: String = itsFolder
    ) throws -> Installed {
        let directory = try TemporaryDirectory()
        try addAnUpdater(
            to: directory, job: job ? Self.itsJob : nil, arguments: arguments, programDeclares: programDeclares,
            in: "home/Library/\(folder)"
        )
        try directory.file("home/Library/LaunchAgents/\(Self.olderUpdater).agent.plist", contents: plist([:]))
        try directory.file("home/Library/Example/HarborSoftwareUpdate/HarborSoftwareUpdate.bundle/a", bytes: 4_096)
        try directory.file("home/Library/Caches/\(Self.updater)/a", bytes: 4_096)
        try directory.file("home/Library/Preferences/\(Self.updater).plist", contents: plist(["a": 1]))
        try directory.file("home/Library/Caches/org.example.Browser/a", bytes: 4_096)
        try directory.file("home/Library/Application Support/Example/Harbor Browser/Default/History", bytes: 4_096)
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let browser = InstalledApp(
            url: URL(filePath: "/Applications/Harbor Browser.app"), bundleIdentifier: "org.example.Browser",
            name: "Harbor Browser", embeddedBundleIdentifiers: [Self.updater]
        )
        return Installed(directory: directory, environment: environment, browser: browser)
    }

    private func addAnUpdater(
        to directory: borrowing TemporaryDirectory, job: String?, arguments: [String] = ["--wake-all"],
        programDeclares: String? = updater, in folder: String
    ) throws {
        let bundle = "\(folder)/160.0/HarborUpdater.app/Contents"
        if let programDeclares {
            try directory.file("\(bundle)/MacOS/HarborUpdater")
            try directory.file("\(bundle)/Info.plist", contents: plist(["CFBundleIdentifier": programDeclares]))
            try directory.file(
                "\(bundle)/Helpers/HarborSoftwareUpdate.bundle/Contents/Info.plist",
                contents: plist(["CFBundleIdentifier": Self.olderUpdater])
            )
        }
        try directory.file("\(folder)/updater.log")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "\(folder)/Current", directoryHint: .notDirectory),
            withDestinationURL: directory.url.appending(path: "\(folder)/160.0")
        )
        guard let job else { return }
        let label = URL(filePath: job).deletingPathExtension().lastPathComponent
        let program = directory.url.appending(path: "\(folder)/Current/HarborUpdater.app/Contents/MacOS/HarborUpdater")
        try directory.file(job, contents: plist([
            "Label": label, "ProgramArguments": [program.path(percentEncoded: false)] + arguments,
            "StartInterval": 3_600, "AssociatedBundleIdentifiers": [Self.updater],
        ]))
    }

    private func plist(_ values: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
    }

    private func uninstallation(_ installed: borrowing Installed) async -> Uninstallation {
        let cask = HomebrewPackage(
            name: "harbor-browser", kind: .cask, appNames: ["Harbor Browser.app"],
            leftoverPatterns: ["~/Library/Example/HarborSoftwareUpdate"]
        )
        return await Uninstallation.prepare(
            installed.browser, installedApps: [installed.browser], casks: [cask], environment: installed.environment
        )
    }

    @Test func whatTheUpdaterOfAMakerKeepsStaysWhenABrowserGoes() async throws {
        let installed = try installed()

        let uninstallation = await uninstallation(installed)

        let rows = installed.rows(uninstallation.scan)
        #expect(Self.whatItKeeps.filter { rows[$0]?.heldBack != .sharedUpdater } == [])
        #expect(uninstallation.suggestedSelection(canUseHelper: false).map(\.lastPathComponent).sorted()
            == ["Harbor Browser", "Harbor Browser.app", "org.example.Browser"])
        #expect(!HoldBack.sharedUpdater.cannotBeMoved)
        #expect(UninstallPlan.make(uninstallation, keepLeftovers: false) { _ in nil }.needsReview == 0)
    }

    @Test func theFolderOfItsMakerStaysWhileTheUpdaterIsInside() async throws {
        let installed = try installed()

        let scan = await uninstallation(installed).scan

        #expect(installed.rows(scan)["home/Library/Example"]?.heldBack == .sharedUpdater)
    }

    /// An updater whose installation failed can leave its job with no program, and nothing that would remove it.
    @Test func theUpdaterOfTheMacKeepsNothingOfAnAccountWhoseOwnIsGone() async throws {
        let installed = try installed(programDeclares: nil)
        let job = "root/Library/LaunchDaemons/\(Self.updater).wake.system.plist"
        try addAnUpdater(to: installed.directory, job: job, in: "root/Library/\(Self.itsFolder)")

        let rows = await installed.rows(uninstallation(installed).scan)

        #expect(rows[job]?.heldBack == .sharedUpdater)
        #expect(rows[Self.itsJob]?.isRecommended == true)
    }

    @Test(arguments: [
        (job: false, arguments: ["--wake-all"], program: updater, folder: itsFolder),
        (job: true, arguments: ["--update"], program: updater, folder: itsFolder),
        (job: true, arguments: ["--wake-all"], program: "org.example.other", folder: itsFolder),
        (job: true, arguments: ["--wake-all"], program: updater, folder: "HarborUpdater"),
    ])
    func onlyAnInstalledUpdaterOfThatKindKeepsAnything(
        job: Bool, arguments: [String], program: String, folder: String
    ) async throws {
        let installed = try installed(job: job, arguments: arguments, programDeclares: program, in: folder)

        let leftovers = await uninstallation(installed).scan.leftovers

        #expect(!leftovers.contains { $0.match.heldBack == .sharedUpdater })
        #expect(leftovers.contains { $0.url.lastPathComponent == Self.updater && $0.match.isRecommended })
    }

    @Test func aResetOfTheBrowserLeavesTheUpdaterItsSettings() async throws {
        let installed = try installed()

        let reset = await AppReset.prepare(
            installed.browser, installedApps: [installed.browser], environment: installed.environment
        )

        #expect(reset.items.map(\.url.lastPathComponent) == ["org.example.Browser"])
    }
}
