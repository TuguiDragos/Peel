import PeelCore
import SwiftUI

/// The head of an app's page: the app, its update, and what can be done to it without removing it. A view of its
/// own because what it shows of the update is read from dictionaries every app's check writes into: read in the
/// page's body, any app's answer would build the whole page again.
struct AppPageHeader: View {
    static let homebrewNeedsTerminal: LocalizedStringResource = "Homebrew needs an administrator password for this, and only Terminal can ask for it. Copy the command and run it in Terminal."

    @Environment(AppLibrary.self) private var library
    @Environment(HomebrewLibrary.self) private var homebrew
    @Environment(\.notifications) private var notifications
    @Environment(HelperModel.self) private var helper
    @Environment(RemovalHistoryStore.self) private var history
    let plan: RemovalPlan
    let privacyReset: PrivacyReset.Result?
    @Binding var isShowingReset: Bool
    @Binding var isConfirmingPrivacyReset: Bool
    let confirmUpgrade: () -> Void
    let upgradesConfirmed: Int
    @Binding var upgradeOutput: HomebrewLibrary.CommandResult?
    @Binding var receiptToForget: PackageReceipt?
    let isForgettingReceipt: Bool
    /// True while the page removes the app or waits for it to quit first, when nothing else is started from here.
    let isRemoving: Bool
    /// Whether the page had its whole total the last time, for the room the head keeps for it during the scan.
    let hadItsWholeTotal: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            AppHeader(
                app: plan.app,
                updateStatus: library.shownUpdateStatus(of: plan.app),
                isCheckingForUpdates: library.showsUpdates && library.appsCheckingForUpdates.contains(plan.app.id),
                showsUpdates: library.showsUpdates,
                hasWaitingUpdate: waitingVersion != nil,
                lastCheck: library.lastUpdateChecks[plan.app.id],
                updateFailure: library.updateFailures[plan.app.id],
                cannotCheck: library.whyItCannotCheck(plan.app),
                brew: homebrew.wordForTerminal,
                total: plan.total,
                awaitsTotal: plan.scan == nil && !plan.willOnlyBeRead,
                isTotalWhole: plan.scan == nil ? hadItsWholeTotal : plan.total.isComplete,
                sharesStorage: plan.scan == nil ? library.sharingStorage.contains(plan.app.id) : plan.appSharesStorage,
                keepsARunningCopy: plan.keepsARunningCopy
            ) {
                appActions
            }
            updatePanel
        }
        .padding(.bottom, 8)
        .onChange(of: upgradesConfirmed) { upgradeWithHomebrew() }
    }

    /// The version an update would bring. Nil when there is no update, or when the user muted this app or
    /// this version.
    private var waitingVersion: String? {
        library.hasUpdate(plan.app) ? library.updateStatuses[plan.app.id]?.version : nil
    }

    /// What can be done to the app without removing it, its update aside: open its maker's uninstaller, or reset
    /// it. Less common actions, such as the release notes or muting updates, sit in the More menu.
    private var appActions: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout {
                if let uninstaller = plan.vendorUninstaller {
                    OpenUninstallerButton(uninstaller: uninstaller, team: plan.app.teamIdentifier)
                        .buttonStyle(.bordered)
                        .disabled(plan.isExcluded)
                        .help(plan.isExcluded ? Text(.excludedApp) : Text("Run the maker’s uninstaller first: it knows what Peel can only guess at."))
                }
                // Not on Peel's own page, where the sheet could only offer to quit Peel, nor for an app in the Trash,
                // which no longer stays installed: its page offers its files.
                if plan.app.bundleIdentifier != Bundle.main.bundleIdentifier, !library.isInATrash(plan.app) {
                    Button("Reset\u{2026}") { isShowingReset = true }
                        .buttonStyle(.bordered)
                        .disabled(plan.isExcluded)
                        .help(plan.isExcluded ? Text(.excludedApp) : Text("Make \(plan.app.name) forget its settings without uninstalling it"))
                }
                moreMenu
            }
            .disabled(isRemoving)
            // An upgrade that brought the app up to date leaves no panel to say how it went.
            if waitingVersion == nil, let upgrade = library.upgrade(of: plan.app) {
                outcome(of: upgrade)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let privacyReset {
                outcome(of: privacyReset)
            }
        }
    }

    /// The update that waits, how to get it, and what is new in it. The store's page is already the App Store button,
    /// and a cask's homepage is offered as what it is.
    @ViewBuilder
    private var updatePanel: some View {
        if let version = waitingVersion, let status = library.updateStatuses[plan.app.id],
           let found = status.source, let shown = status.displayVersion {
            let source = Self.source(found, office: officeUpdate)
            UpdatePanel(
                version: shown,
                notes: library.releaseNotesStanding(of: plan.app),
                link: source == .appStore ? nil : status.releaseNotes.map {
                    ReleaseNotesLink(
                        url: $0, title: Self.linkTitle(of: status), leadsToTheNotes: Self.linkLeadsToTheNotes(status)
                    )
                }
            ) {
                if let upgrade = library.upgrade(of: plan.app) {
                    outcome(of: upgrade)
                } else {
                    SentenceLines(paragraphs: [updateExplanation(for: source)] + whatItsCommandDeletesToo(for: source))
                }
            } action: {
                updateAction(for: source, version: version)
                    .disabled(isRemoving)
            }
        }
    }

    /// What the link of a waiting update leads to: a cask's homepage, the product's page a feed names, or notes.
    private static func linkTitle(of status: UpdateStatus) -> LocalizedStringResource {
        if status.source == .homebrew { return "Homepage" }
        return linkLeadsToTheNotes(status) ? "Release Notes" : "Website"
    }

    private static func linkLeadsToTheNotes(_ status: UpdateStatus) -> Bool {
        status.source != .homebrew && !status.linkIsTheProductsPage
    }

    private var moreMenu: some View {
        Menu {
            if waitingVersion != nil, let status = library.updateStatuses[plan.app.id], status.source != .appStore,
               let notes = status.releaseNotes {
                Button(Self.linkTitle(of: status)) { NSWorkspace.shared.open(notes) }
            }
            if let version = waitingVersion {
                Button("Skip This Version") { library.skip(version: version, for: plan.app) }
            }
            if library.showsUpdates {
                Toggle("Never Check This App", isOn: Binding(
                    get: { library.isIgnored(plan.app) },
                    set: { library.setIgnored($0, for: plan.app) }
                ))
                Divider()
            }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([plan.app.url])
            }
            if PrivacyReset.isAllowed(for: plan.app), !library.isInATrash(plan.app) {
                Divider()
                Button("Reset Privacy Permissions\u{2026}") { isConfirmingPrivacyReset = true }
                    .disabled(!plan.mayResetPrivacy)
            }
            forgetReceiptItems
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .labelStyle(.iconOnly)
        .fixedSize()
        .help(Text("More options for \(plan.app.name)"))
        .accessibilityLabel(Text("More options for \(plan.app.name)"))
    }

    /// Forgetting a receipt changes what macOS and installers know of the package, which is no common step for an app
    /// the person keeps, so it waits in this menu rather than beside each receipt.
    @ViewBuilder
    private var forgetReceiptItems: some View {
        let receipts = plan.packageReceipts
        // The page promises that an excluded app's files are left alone, its receipt included.
        let mayForget = !isForgettingReceipt && helper.canAct && !plan.isExcluded && history.mayMove
        if let only = receipts.first, receipts.count == 1 {
            Divider()
            Button("Forget Receipt\u{2026}") { receiptToForget = only }
                .disabled(!mayForget)
        } else if !receipts.isEmpty {
            Divider()
            Menu("Forget Receipt") {
                ForEach(receipts) { receipt in
                    Button(receipt.identifier) { receiptToForget = receipt }
                }
            }
            .disabled(!mayForget)
        }
    }

    private func updateExplanation(for source: UpdateSource) -> LocalizedStringResource {
        switch source {
        case .appStore: "The App Store has it. Update from the App Store."
        case .homebrew where library.cask(for: plan.app) == nil:
            "Homebrew has it, but did not install this copy. Update from the app or its homepage."
        case .homebrew where upgradeRefusal != nil:
            upgradeRefusal ?? .excludedApp
        case .homebrew where library.cask(for: plan.app)?.isInstalledByHand == true:
            HomebrewDetailView.installedByHand
        case .homebrew where library.cask(for: plan.app)?.upgradeNeedsAnAdministrator == true:
            Self.homebrewNeedsTerminal
        case .homebrew where homebrew.overrides.contains(.cleansUp):
            HomebrewLibrary.cleansUp
        case .homebrew where homebrew.leavesChangesToTerminal:
            HomebrewLibrary.homebrewElsewhere
        case .homebrew: "Homebrew has it. Peel can run the upgrade for you."
        case .developer, .automatic:
            officeUpdate == .microsoftPage ? Self.withoutAutoUpdate : Self.updateFromTheMaker(plan.app)
        }
    }

    /// How an update of Office is had on this Mac.
    enum OfficeUpdate: Equatable {
        case autoUpdate(URL)
        case homebrew
        case microsoftPage
    }

    /// Microsoft AutoUpdate while it is on this Mac, else Homebrew for a copy Homebrew installed, else the page where
    /// Microsoft says how to update, for an app whose updates come from Microsoft. Nil for any other app.
    static func officeUpdate(of app: InstalledApp, autoUpdate: URL?, installedByHomebrew: Bool) -> OfficeUpdate? {
        guard case .microsoftAutoUpdate = app.updateFeed else { return nil }
        if let autoUpdate { return .autoUpdate(autoUpdate) }
        return installedByHomebrew ? .homebrew : .microsoftPage
    }

    static let withoutAutoUpdate: LocalizedStringResource =
        "Microsoft has it, but Microsoft AutoUpdate is not on this Mac."

    static let microsoftUpdatePage = URL(
        string: "https://support.microsoft.com/office/lifecycle/officeinstall/update-office-for-mac-automatically"
    )!

    /// The source whose way the box offers: Homebrew's, for an update of Office that only Homebrew can install here.
    static func source(_ found: UpdateSource, office: OfficeUpdate?) -> UpdateSource {
        office == .homebrew && (found == .developer || found == .automatic) ? .homebrew : found
    }

    private var officeUpdate: OfficeUpdate? {
        Self.officeUpdate(
            of: plan.app, autoUpdate: library.microsoftAutoUpdate,
            installedByHomebrew: library.cask(for: plan.app) != nil
        )
    }

    /// Where an update the maker of `app` has is installed from. Office updates through Microsoft AutoUpdate, which a
    /// copy Homebrew installed comes without, so its Help menu may have no Check for Updates.
    static func updateFromTheMaker(_ app: InstalledApp) -> LocalizedStringResource {
        if case .microsoftAutoUpdate = app.updateFeed {
            "Microsoft has it. Update with Microsoft AutoUpdate."
        } else {
            "The maker has it. Update from inside the app."
        }
    }

    /// Said here for an upgrade left to Terminal, where nothing asks first.
    private func whatItsCommandDeletesToo(for source: UpdateSource) -> [LocalizedStringResource] {
        let givesTheCommand = source == .homebrew && upgradeNeedsTerminal && upgradeRefusal == nil
            && library.cask(for: plan.app) != nil
        return givesTheCommand ? plan.uninstallation?.whatHomebrewDeletesToo ?? [] : []
    }

    /// Whether the cask's upgrade is left to Terminal: only Terminal can run it, or Homebrew would clean up after it.
    private var upgradeNeedsTerminal: Bool {
        library.cask(for: plan.app)?.upgradeNeedsTerminal == true || homebrew.overrides.contains(.cleansUp)
            || homebrew.leavesChangesToTerminal
    }

    private var upgradeRefusal: LocalizedStringResource? {
        library.cask(for: plan.app).flatMap(homebrew.upgradeRefusal(of:))
    }

    @ViewBuilder
    private func updateAction(for source: UpdateSource, version: String) -> some View {
        switch source {
        case .appStore:
            Button("Open App Store") {
                let page = library.updateStatuses[plan.app.id]?.releaseNotes
                NSWorkspace.shared.open(page ?? URL(string: "macappstore://showUpdatesPage")!)
            }
            .buttonStyle(.borderedProminent)
        case .homebrew where library.cask(for: plan.app) == nil:
            openAppButton
        case .homebrew where upgradeRefusal != nil:
            EmptyView()
        case .homebrew where upgradeNeedsTerminal:
            if let cask = library.cask(for: plan.app) {
                CopyButton(
                    text: homebrew.terminalCommand(Homebrew.upgradeWords(for: cask), on: cask),
                    title: HomebrewDetailView.copyUpgrade(of: cask)
                )
            }
        case .homebrew:
            Button(action: confirmUpgrade) {
                if isUpgrading {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Upgrading\u{2026}")
                    }
                } else {
                    Text(Self.homebrewUpgrade)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(homebrew.runningCommand != nil || homebrew.quittingToUpgrade.isWaiting)
        case .developer, .automatic:
            switch officeUpdate {
            case .autoUpdate(let autoUpdate):
                openButton(Self.microsoftAutoUpdate, at: autoUpdate)
            case .microsoftPage:
                Button("Instructions from \(Self.microsoft)") {
                    NSWorkspace.shared.open(Self.microsoftUpdatePage)
                }
                .buttonStyle(.borderedProminent)
            case .homebrew, nil:
                openAppButton
            }
        }
    }

    static let microsoft = "Microsoft"

    static let microsoftAutoUpdate = "Microsoft AutoUpdate"

    static let homebrewUpgrade: LocalizedStringResource = "Upgrade"

    private var openAppButton: some View {
        openButton(plan.app.name, at: plan.app.url)
    }

    private func openButton(_ name: String, at app: URL) -> some View {
        Button("Open \(name)") {
            // NSWorkspace.open on an app can make macOS ask whether Peel may modify that app, and then say that Peel
            // was prevented from modifying apps.
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
        .buttonStyle(.borderedProminent)
    }

    private var isUpgrading: Bool {
        guard let cask = library.cask(for: plan.app) else { return false }
        return homebrew.runningCommand == .upgrade(cask.id)
    }

    private func upgradeWithHomebrew() {
        guard let cask = library.cask(for: plan.app) else { return }
        let quit = QuitBeforeHomebrew([cask], library: library)
        Task {
            // Asked again once its apps have quit, since the exclusions can change meanwhile.
            guard await homebrew.quittingToUpgrade.haveQuit(quit.processes), upgradeRefusal == nil else { return }
            await upgrade(cask, reopening: quit.reopen)
        }
    }

    /// Upgrades the app with Homebrew, which can take a while. The button shows progress while it runs, the
    /// line under it shows the result, and a notification reports it too, in case the user has moved on.
    private func upgrade(_ cask: HomebrewPackage, reopening reopen: () async -> Void) async {
        let app = plan.app
        library.record(nil, of: app)
        // Nil when Homebrew is already running a command. The button is disabled then, so this is only a safeguard.
        guard let result = await homebrew.run(.upgrade(cask.id), showsResult: false, reopening: reopen) else { return }
        upgradeOutput = result.succeeded || homebrew.replacedPeel != nil ? nil : result
        guard result.ending != .notRun else {
            library.record(AppLibrary.Upgrade(app: app, ending: .notRun), of: app)
            return
        }

        // Homebrew's own answer is read again first: it is what says whether a version is behind, and the copy from
        // before the upgrade still said this one was. A new build gets a page of its own, which scans it.
        await library.refresh()
        library.loadHomebrewCasks(homebrew.caskEvidence, knowsItsOwnApps: homebrew.knowsItsOwnApps)
        let upgraded = library.apps.first { $0.id == app.id } ?? app
        library.record(AppLibrary.Upgrade(app: upgraded, ending: result.ending), of: upgraded)
        await library.checkForUpdates([upgraded], force: true)

        // A notification, so the user learns how it went even after leaving the page. A stop was theirs.
        switch result.ending {
        case .finished: notifications?.notify(appUpgraded: upgraded.name, to: upgraded.version, app: upgraded.url)
        case .failed: notifications?.notify(appUpgradeFailed: upgraded.name, app: upgraded.url)
        case .stopped, .notRun: break
        }
    }

    @ViewBuilder
    private func outcome(of upgrade: AppLibrary.Upgrade) -> some View {
        switch upgrade.ending {
        case .finished:
            StatusLabel(
                title: upgrade.app.version.map { Text("Now on \($0).") } ?? Text("Homebrew finished the upgrade."),
                systemImage: "checkmark.circle.fill",
                tint: .green
            )
        case .failed:
            StatusLabel(
                title: Text("Homebrew couldn’t finish the upgrade."),
                systemImage: "exclamationmark.triangle.fill",
                tint: .red
            )
        case .stopped:
            StatusLabel(
                title: Text("Homebrew stopped before it finished the upgrade."),
                systemImage: "stop.circle.fill",
                tint: .secondary
            )
        case .notRun:
            StatusLabel(title: Text("Peel did not run Homebrew."), systemImage: "info.circle.fill", tint: .secondary)
        }
    }

    @ViewBuilder
    private func outcome(of privacyReset: PrivacyReset.Result) -> some View {
        Group {
            if privacyReset.explanation != nil {
                StatusLabel(
                    title: Text(privacyReset.outcome(for: plan.app.name)),
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .red
                )
            } else {
                StatusLabel(
                    title: Text(privacyReset.outcome(for: plan.app.name)),
                    systemImage: "checkmark.circle.fill",
                    tint: .green
                )
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
