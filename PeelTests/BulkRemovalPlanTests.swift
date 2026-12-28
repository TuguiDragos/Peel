import Foundation
@testable import Peel
import PeelCore
import Synchronization
import Testing

@MainActor
struct BulkRemovalPlanTests {
    @Test func scansAgainOnceWhoRemovesAnAppChangedWhilePeelWasAway() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "BulkRemovalPlanTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "Example.app", directoryHint: .isDirectory)
        let helper = url.appending(path: "Contents/MacOS/Helper.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: helper, withIntermediateDirectories: true)
        let app = InstalledApp(url: url, bundleIdentifier: "org.example.app", name: "Example", teamIdentifier: "ABCDE12345")
        let election = Mutex(AppExtension.Election.on)
        let madeUp = SearchEnvironment(homeDirectory: root.appending(path: "home"), rootDirectory: root)
        let plan = BulkRemovalPlan(apps: [app], environment: madeUp) {
            [AppExtension(
                identifier: "org.example.guard", name: "Example Guard", kind: .systemExtension, point: nil, owner: nil,
                url: nil, election: election.withLock { $0 }, teamIdentifier: "ABCDE12345", reportedState: nil,
                installedFor: helper.path(percentEncoded: false)
            )]
        }
        await plan.refresh(installedApps: [app], canUseHelper: false)
        #expect(plan.items.first { $0.url == url }?.removedElsewhere != nil)
        #expect(!plan.selectedURLs.contains(url))
        #expect(await !plan.whoRemovesTheAppsChanged())

        election.withLock { $0 = .off }
        #expect(await plan.whoRemovesTheAppsChanged())
        await plan.refresh(installedApps: [app], canUseHelper: false)

        #expect(plan.items.first { $0.url == url }?.removedElsewhere == nil)
        #expect(plan.selectedURLs.contains(url))
    }

    @Test func saysHowToResetThePermissionsOfAnAppInTheTrashOnlyForOneItWouldMove() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "BulkRemovalPlanTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let gone = InstalledApp(
            url: root.appending(path: "Gone.app", directoryHint: .isDirectory), bundleIdentifier: "org.example.gone",
            name: "Gone"
        )
        // Its maker removes it with a step of its own, so Peel leaves it where it is.
        let vpn = InstalledApp(
            url: root.appending(path: "ExpressVPN.app", directoryHint: .isDirectory), bundleIdentifier: "com.express.vpn",
            name: "ExpressVPN", teamIdentifier: "TC292Y5427"
        )
        for app in [gone, vpn] {
            try FileManager.default.createDirectory(at: app.url.appending(path: "Contents"), withIntermediateDirectories: true)
        }
        let madeUp = SearchEnvironment(homeDirectory: root.appending(path: "home"), rootDirectory: root)
        let plan = BulkRemovalPlan(apps: [gone, vpn], environment: madeUp) { [] }
        await plan.refresh(installedApps: [gone, vpn], canUseHelper: false)
        let said = { (app: InstalledApp) in
            AppDetailView.inTheTrash(app, otherCopies: plan.otherCopies(of: app), stays: plan.appStays(app)).key
        }

        #expect(said(vpn) == "Already in the Trash. What it left behind can still go.")
        #expect(said(gone) == "Already in the Trash. What it left behind can still go. To reset its privacy permissions, put the app back and uninstall it with Peel.")
    }
}
