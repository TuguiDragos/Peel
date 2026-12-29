import PeelCore
import SwiftUI

struct HomebrewList: View {
    static let aboutHomebrew: LocalizedStringResource = "Homebrew installs command-line tools as formulae and apps as casks. Peel runs Homebrew commands here and shows what they report. Forget is done by Peel itself: it moves the Homebrew receipt of a cask to the Trash."
    static let updateNote: LocalizedStringResource = "Gets the newest Homebrew and its list of packages, so run it before looking for updates. It upgrades nothing, though Homebrew may rename a package, reinstall pkgconf, or delete an old copy of its core taps."
    static let healthNote: LocalizedStringResource = "Asks Homebrew to check itself and report anything out of place, such as a broken link. It changes nothing, and it cannot see the PATH your Terminal uses."
    static let alreadyGoneNote: LocalizedStringResource = "Homebrew still lists these casks, but their apps are no longer where Homebrew put them, or macOS has no receipt left for their packages. Forgetting a cask moves its Homebrew receipt to the Trash, so Homebrew stops listing it, and History can put it back."
    static let maintenanceNote: LocalizedStringResource =
        "Homebrew’s own housekeeping, run by Homebrew. Peel adds nothing of its own."
    static let updatesNote: LocalizedStringResource =
        "Homebrew has a newer version of these. A pinned package is held on purpose, so it is listed and left alone."
    static let retiredNote: LocalizedStringResource = "Homebrew deprecates a package before it stops offering it, then disables it: no new installs and no more upgrades. What is installed stays until you uninstall it."
    static let needsDefinitionsNote: LocalizedStringResource = "Asking Homebrew would download its list of packages again, which Peel does not start on its own."
    static let didNotAnswer: LocalizedStringResource = "Homebrew Did Not Answer"
    static let oldListNote: LocalizedStringResource = "Homebrew did not say what is installed when Peel asked again, so this is what it said before."

    @Environment(HomebrewLibrary.self) private var homebrew
    @Environment(HelperModel.self) private var helper
    @Environment(AppLibrary.self) private var library
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(\.openSettings) private var openSettings
    @State private var searchText = ""
    @State private var isConfirmingCleanUp = false
    /// One of the deeper clean ups, or the repair, waiting for its confirmation.
    @State private var confirming: HomebrewLibrary.Command?
    @State private var isConfirmingUpgradeAll = false
    @State private var whatAnUpgradeDeletesToo: [LocalizedStringResource] = []
    @State private var casksToForget: [HomebrewPackage]?

    var body: some View {
        // Until Peel reads what a command or a Forget changed, the rows say what was there before it, so they dim.
        BusyShown(isBusy: homebrew.isReadingWhatChanged) { isReading in
            page(isReading: isReading)
        }
        .focusedSceneValue(\.upgradeAllPackages, upgradeAllCommand)
        .focusedSceneValue(\.forgetAllCasks, forgetAllCommand)
    }

    /// Whether the page shows the sections Homebrew fills above the packages; a search lists only matching packages.
    private var showsHomebrew: Bool {
        searchText.isEmpty && !homebrew.needsDefinitions && phase(listed) == .content
    }

    private var saysChangesGoToTerminal: Bool {
        homebrew.leavesChangesToTerminal && homebrew.packages?.isEmpty == false
    }

    /// Upgrade All and Forget All sit in the headings of lists, where Tab never goes, so File offers them too, while
    /// their sections show and by the rule of their buttons.
    private var upgradeAllCommand: MenuCommand? {
        guard showsHomebrew, !homebrew.outdated.isEmpty else { return nil }
        let waitsForTheApps = homebrew.upgradable.contains { $0.kind == .cask } && !library.knowsHomebrewsApps
        return MenuCommand(
            title: "Upgrade All Packages…",
            isEnabled: !homebrew.upgradable.isEmpty && !isBusy && !homebrew.quittingToUpgrade.isWaiting
                && homebrew.mayChange && !waitsForTheApps
        ) { confirmUpgradeAll() }
    }

    private func confirmUpgradeAll() {
        Task {
            whatAnUpgradeDeletesToo = await HomebrewUpgradeWarning
                .whatGoesToo(with: homebrew.upgradable, apps: library.apps)
            isConfirmingUpgradeAll = true
        }
    }

    private var forgetAllCommand: MenuCommand? {
        let gone = homebrew.alreadyGone
        guard showsHomebrew, !gone.isEmpty else { return nil }
        return MenuCommand(
            title: "Forget All Casks Not Found on This Mac…",
            isEnabled: !isBusy && history.mayMove && homebrew.mayChange && !homebrew.forgettable(gone).isEmpty
        ) { casksToForget = gone }
    }

    @ViewBuilder
    private func page(isReading: Bool) -> some View {
        @Bindable var homebrew = homebrew
        let shown = listed
        let phase = phase(shown)
        // A message stands in the middle of the list, so nothing is listed behind it.
        let byKind = phase == .content ? Dictionary(grouping: shown, by: \.kind) : [:]
        let outdated = homebrew.outdated

        let asksToUpdate = searchText.isEmpty && homebrew.isInstalled
            && Self.asksToUpdateAboveTheLists(needsDefinitions: homebrew.needsDefinitions, packages: homebrew.packages)
        let cantChangeReason = showsHomebrew ? homebrew.whyItCantChange(isAdministrator: helper.isAdministrator) : nil
        let formulae = byKind[.formula] ?? []
        List(selection: $homebrew.selection) {
            if asksToUpdate {
                updateFirst
            }
            if showsHomebrew {
                if let reason = cantChangeReason {
                    cantChange(reason)
                }
                if let installation = homebrew.installation {
                    InstallationSection(
                        version: installation.version, location: installation.prefix.fullPath,
                        isIntel: installation.isIntelOnAppleSilicon,
                        formulae: homebrew.count(of: .formula), casks: homebrew.count(of: .cask),
                        opensTheList: !asksToUpdate && cantChangeReason == nil
                    )
                }
                // On macOS 27 what Homebrew said, or didn't, comes right under its section, before maintenance.
                if #available(macOS 27, *) {
                    empty
                }
                HomebrewSettingsNotes(
                    overrides: homebrew.overrides, settingsFolders: homebrew.settingsFolders,
                    leavesChangesToTerminal: saysChangesGoToTerminal,
                    unreadSettingsFile: homebrew.unreadSettingsFile
                )
                maintenance
                health
                vulnerabilities
                retired(homebrew.retired)
                updates(outdated, upgradeAll: upgradeAllCommand)
                alreadyGone(homebrew.alreadyGone, forgetAll: forgetAllCommand)
                if #unavailable(macOS 27) {
                    empty
                }
            }
            section(Text("Formulae"), packages: formulae, opensTheList: !asksToUpdate && !showsHomebrew)
            section(
                Text("Casks"), packages: byKind[.cask] ?? [],
                opensTheList: !asksToUpdate && !showsHomebrew && formulae.isEmpty
            )
        }
        .accessibilityLabel(Text(Tool.homebrew.title))
        .scrollBarBelowSectionHeaders()
        .animation(Motion.step.animation) { $0.opacity(isReading ? Busy.dimmed : 1) }
        .scanState(
            phase, scan: homebrew.scanRun,
            rows: homebrew.packages?.map { AnyHashable($0.id) }
        ) {
            placeholder(shown)
        } skeleton: {
            HomebrewSkeleton(
                cantChange: homebrew.isInstalled && !homebrew.needsDefinitions
                    ? homebrew.whyItCantChange(isAdministrator: helper.isAdministrator) : nil,
                showsUpgrades: homebrew.showsUpgrades
            )
        }
        .remembersSkeletonShape(of: .homebrew) { homebrew.packages.map { _ in skeletonShape } }
        // A `List` inserts a new section in one frame, with no animation, so the rows below it jump. To soften
        // that, the column fades in when a health or vulnerability report appears or is cleared.
        .fadesInColumn(on: [homebrew.findings == nil, homebrew.advisories == nil])
        .columnSearch(text: $searchText, prompt: "Search Homebrew", when: Self.offersSearch(in: homebrew))
        .navigationTitle(Text(Tool.homebrew.title))
        .announcesScan(
            homebrew.isScanning,
            found: homebrew.summary,
            couldNotLook: couldNotLook,
            wasStopped: homebrew.scanRun.wasStopped
        )
        .toolbar {
            ToolbarItem {
                RescanButton(
                    isDisabled: !homebrew.isInstalled || homebrew.runningCommand != nil || homebrew.isForgetting,
                    scan: homebrew.scanRun
                ) {
                    await homebrew.refresh(includingReclaimable: true)
                }
            }
        }
        .sheet(item: $homebrew.result) { result in
            HomebrewOutputView(result: result)
        }
        .confirmationDialog(
            Text(verbatim: String(inflecting: "Upgrade ^[\(homebrew.upgradable.count) package](inflect: true)?")),
            isPresented: $isConfirmingUpgradeAll
        ) {
            Button("Upgrade All") { upgradeAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            HomebrewUpgradeWarning.text(
                deletesAnApp: homebrew.upgradable.contains { $0.kind == .cask }, and: whatAnUpgradeDeletesToo
            )
        }
        .forgetCasksDialog(for: $casksToForget)
        // Clean Up is confirmed first, like Uninstall on a package's page, because Homebrew deletes these files
        // permanently and History can't put them back.
        .confirmationDialog("Clean up Homebrew?", isPresented: $isConfirmingCleanUp) {
            Button("Clean Up", role: .destructive) { start(.cleanup) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: cleanUpWarning(before: .cleanup))
        }
        .confirmationDialog(
            confirming.map(confirmationTitle) ?? Text(verbatim: ""),
            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            presenting: confirming
        ) { command in
            Button(command == .repairTaps ? "Repair" : "Clear", role: command == .repairTaps ? nil : .destructive) {
                start(command)
            }
            Button("Cancel", role: .cancel) {}
        } message: { command in
            confirmationMessage(command)
        }
        .task { await homebrew.keepAskingWhatCleanUpDeletes() }
        .rescanAfterPutBack(.homebrew) { await homebrew.refresh(includingReclaimable: true) }
    }

    private func confirmationTitle(_ command: HomebrewLibrary.Command) -> Text {
        switch command {
        case .clearOlderDownloads: Text("Clear Homebrew’s downloads older than 30 days?")
        case .clearEveryDownload: Text("Clear every Homebrew download?")
        default: Text("Repair Homebrew’s taps?")
        }
    }

    private func confirmationMessage(_ command: HomebrewLibrary.Command) -> Text {
        switch command {
        case .clearOlderDownloads, .clearEveryDownload:
            Text(verbatim: cleanUpWarning(before: command))
        default:
            Text("Homebrew adds the missing links to the manual pages and shell completions of its taps, and points a tap whose main branch was renamed at the new name. It deletes nothing.")
        }
    }

    private var keepsDependencies: Bool { homebrew.overrides.contains(.keepsDependencies) }

    private func cleanUpWarning(before command: HomebrewLibrary.Command) -> String {
        Self.cleanUpWarning(
            before: command, reclaimable: homebrew.reclaimable, keepsDependencies: keepsDependencies,
            prefix: homebrew.installation?.prefix, formulae: homebrew.autoremovable, brew: homebrew.wordForTerminal
        )
    }

    /// What `command`, one of the three cleanups, deletes for good, with the formulae it would uninstall named, since
    /// those are packages.
    static func cleanUpWarning(
        before command: HomebrewLibrary.Command, reclaimable: Int64?, keepsDependencies: Bool, prefix: URL?,
        formulae: [String], brew: String = "brew"
    ) -> String {
        let deleted: String
        switch (command, reclaimable) {
        case (.clearOlderDownloads, _):
            deleted = keepsDependencies
                ? String(localized: "Homebrew deletes these for good: every file in its cache older than 30 days, and the old versions it kept. Nothing goes to the Trash, and History cannot put it back.")
                : String(localized: "Homebrew deletes these for good: every file in its cache older than 30 days, the old versions it kept, and the formulae nothing needs anymore. Nothing goes to the Trash, and History cannot put it back.")
        case (.clearEveryDownload, _):
            deleted = keepsDependencies
                ? String(localized: "Homebrew deletes for good every download it keeps, even for the latest versions, but not those of what is installed now. It also deletes the old versions it kept. Nothing goes to the Trash, and History cannot put it back.")
                : String(localized: "Homebrew deletes for good every download it keeps, even for the latest versions, but not those of what is installed now. It also deletes the old versions it kept and the formulae nothing needs anymore. Nothing goes to the Trash, and History cannot put it back.")
        case (_, let reclaimable?) where reclaimable > 0:
            deleted = keepsDependencies
                ? String(localized: "Homebrew deletes these for good: about \(reclaimable.byteCount) of downloads and old versions. Nothing goes to the Trash, and History can’t put it back.")
                : String(localized: "Homebrew deletes these for good: about \(reclaimable.byteCount) of downloads and old versions, and the formulae nothing needs anymore, which that figure leaves out. Nothing goes to the Trash, and History cannot put it back.")
        default:
            deleted = keepsDependencies
                ? String(localized: "Homebrew deletes these for good: the downloads and old versions it kept. Nothing goes to the Trash, and History can’t put it back.")
                : String(localized: "Homebrew deletes these for good: the downloads and old versions it kept, and the formulae nothing needs anymore. Nothing goes to the Trash, and History cannot put it back.")
        }
        return ([deleted] + besideTheDownloads(prefix: prefix, formulae: formulae, brew: brew))
            .joined(separator: "\n\n")
    }

    private static func besideTheDownloads(prefix: URL?, formulae: [String], brew: String) -> [String] {
        (formulae.isEmpty ? [] : [uninstalls(formulae, brew: brew)]) + (prefix.map { [prunes($0)] } ?? [])
    }

    /// What `brew cleanup` also deletes in the prefix, which on a Mac with an Intel processor other programs share.
    static func prunes(_ prefix: URL) -> String {
        String(localized: "It also deletes the broken links and empty folders it finds in \(prefix.abbreviatedPath).")
    }

    /// The formulae a cleanup uninstalls, the first ones named as an alert names them, and how to see the others.
    static func uninstalls(_ formulae: [String], brew: String = "brew") -> String {
        let named = String(inflecting: "Homebrew would uninstall ^[\(formulae.count) formula](inflect: true) now: \(RemovalFailureAlert.listedFormulae(formulae)).")
        guard formulae.count > RemovalFailureAlert.mostListed else { return named }
        let command = brew + " autoremove --dry-run"
        return [named, String(localized: "To see them all, run this in Terminal: \(command)")].joinedAsSentences()
    }

    private var cleanUpDetail: Text {
        Text(verbatim: Self.cleanUpNote(
            keepsDependencies: keepsDependencies,
            prefix: homebrew.installation?.prefix,
            formulae: homebrew.autoremovable,
            brew: homebrew.wordForTerminal
        ))
    }

    /// What the Clean Up row's note says: what Clean Up deletes, and the formulae it would uninstall now, named as its
    /// question names them, so a note about many formulae still fits on the screen.
    static func cleanUpNote(
        keepsDependencies: Bool, prefix: URL?, formulae: [String], brew: String = "brew"
    ) -> String {
        let deleted = keepsDependencies
            ? String(localized: "Deletes what Homebrew kept after installing and upgrading: cached downloads and old versions. What you installed yourself stays.")
            : String(localized: "Deletes what Homebrew kept after installing and upgrading: cached downloads, old versions, and the formulae nothing needs anymore. What you installed yourself stays.")
        return ([deleted] + besideTheDownloads(prefix: prefix, formulae: formulae, brew: brew))
            .joined(separator: "\n\n")
    }

    static func olderDownloadsNote(keepsDependencies: Bool) -> LocalizedStringResource {
        keepsDependencies
            ? "Deletes every file in the Homebrew cache older than 30 days, as well as what Clean Up deletes."
            : "Deletes every file in the Homebrew cache older than 30 days, as well as what Clean Up deletes, the formulae nothing needs anymore included."
    }

    static func everyDownloadNote(keepsDependencies: Bool) -> LocalizedStringResource {
        keepsDependencies
            ? "Deletes every download Homebrew keeps, even for the latest versions, as well as what Clean Up deletes. The downloads of what is installed now stay."
            : "Deletes every download Homebrew keeps, even for the latest versions, as well as what Clean Up deletes, the formulae nothing needs anymore included. The downloads of what is installed now stay."
    }

    // MARK: - Homebrew itself

    private var maintenance: some View {
        Section {
            if homebrew.showsUpgrades {
                row(.update, detail: Text(Self.updateNote), command: .update) {
                    button(.update) { start(.update) }
                }
            }
            row(.cleanUp, detail: cleanUpDetail, command: .cleanup) {
                if let reclaimable = homebrew.reclaimable, reclaimable > 0 {
                    Reclaimable(size: reclaimable)
                }
                button(.cleanUp) { isConfirmingCleanUp = true }
            }
            row(
                .clearOlderDownloads,
                detail: Text(Self.olderDownloadsNote(keepsDependencies: keepsDependencies)),
                command: .clearOlderDownloads
            ) {
                button(.clearOlderDownloads) { confirming = .clearOlderDownloads }
                    .accessibilityLabel(Text("Clear Older Downloads"))
            }
            row(
                .clearEveryDownload,
                detail: Text(Self.everyDownloadNote(keepsDependencies: keepsDependencies)),
                command: .clearEveryDownload
            ) {
                button(.clearEveryDownload) { confirming = .clearEveryDownload }
                    .accessibilityLabel(Text("Clear Every Download"))
            }
            row(
                .repairTaps,
                detail: Text("Adds the missing links to the manual pages and shell completions of your taps, and follows a tap whose main branch was renamed. It deletes nothing."),
                command: .repairTaps
            ) {
                button(.repairTaps) { confirming = .repairTaps }
            }
            row(.checkHealth, detail: Text(Self.healthNote), command: .health) {
                button(.checkHealth) { start(.health) }
            }
            row(
                .vulnerabilities,
                detail: Text("Checks the installed formulae against the OSV.dev list of known vulnerabilities. Homebrew sends the source and version of each one to api.osv.dev, and only when you click Scan. Casks aren’t covered."),
                command: .vulnerabilities, isOffered: homebrew.installation?.checksVulnerabilities == true
            ) {
                button(.vulnerabilities) { start(.vulnerabilities) }
            }
        } header: {
            heading("Maintenance", Self.maintenanceNote)
        }
    }

    @ViewBuilder
    private var health: some View {
        if let findings = homebrew.findings {
            Section {
                if findings.isEmpty {
                    StatusLabel(
                        title: Text("Homebrew found nothing out of place."), systemImage: "checkmark.circle", tint: .green
                    )
                    .listRows()
                } else {
                    // Findings can't be selected, since the detail pane shows only packages.
                    ForEach(findings) { finding in
                        HomebrewFindingRow(finding: finding)
                            .selectionDisabled()
                    }
                    .listRows()
                }
            } header: {
                HStack(spacing: 8) {
                    heading("What Homebrew Found", "Homebrew’s own report, in its own words. Peel changes none of it: copy a command and run it in Terminal, where you can see what it does.")
                    Spacer(minLength: 8)
                    if !findings.isEmpty {
                        Text("^[\(findings.count) finding](inflect: true)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var vulnerabilities: some View {
        if let report = homebrew.advisories {
            Section {
                if report.advisories.isEmpty {
                    StatusLabel(
                        title: Text("Homebrew found no known vulnerabilities."), systemImage: "checkmark.circle",
                        tint: .green
                    )
                    .listRows()
                } else {
                    ForEach(report.advisories) { advisory in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: advisory.formula)
                                    .lineLimit(1)
                                Group {
                                    if advisory.checkedTheCurrentFormula {
                                        Text("^[\(advisory.vulnerabilities.count) vulnerability](inflect: true)")
                                    } else {
                                        Text("\(advisory.version) · ^[\(advisory.vulnerabilities.count) vulnerability](inflect: true)")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Badge(
                                title: Text(advisory.highestSeverity.title),
                                systemImage: advisory.highestSeverity.symbol,
                                tint: advisory.highestSeverity.color
                            )
                        }
                        .padding(.vertical, 2)
                        .tag(HomebrewRow.vulnerabilities(formula: advisory.formula))
                    }
                    .listRows()
                }
                Group {
                    if !report.skipped.isEmpty {
                        Text("Homebrew skipped ^[\(report.skipped.count) installed package](inflect: true) with no source to check against.")
                    }
                    if !report.checkedTheCurrentFormula.isEmpty {
                        Text("For ^[\(report.checkedTheCurrentFormula.count) formula](inflect: true), Homebrew can’t tell which source the installed version came from, so it checked the current formula instead: \(RemovalFailureAlert.listedFormulae(report.checkedTheCurrentFormula)).")
                    }
                    if !report.caveats.isEmpty {
                        Text(verbatim: HomebrewFindingRow.words(report.caveats))
                            .textSelection(.enabled)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .listRows()
            } header: {
                SectionHeaderLine {
                    heading(
                        "Known Vulnerabilities",
                        "Homebrew’s own scan, as it reported it. Peel changes nothing here. A vulnerability clears once Homebrew offers a version with the fix and the package is upgraded to it."
                    )
                } count: {
                    if !report.advisories.isEmpty {
                        Text("^[\(report.advisories.map(\.vulnerabilities.count).reduce(0, +)) vulnerability](inflect: true)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } actions: {}
            }
        }
    }

    /// Whether the page asks for Update Homebrew above lists it read before Homebrew's own definitions went: with no
    /// list read, the page holds only that question.
    static func asksToUpdateAboveTheLists(needsDefinitions: Bool, packages: [HomebrewPackage]?) -> Bool {
        needsDefinitions && packages?.isEmpty == false
    }

    /// Whether an update's row says it needs Terminal: only a package that does on its own, and none while the note
    /// above the lists says every upgrade and uninstall goes there.
    static func saysItNeedsTerminal(_ package: HomebrewPackage, everyChangeGoesThere: Bool) -> Bool {
        package.upgradeNeedsTerminal && !everyChangeGoesThere
    }

    @ViewBuilder
    private var updateFirst: some View {
        if let reason = homebrew.whyItCantChange(isAdministrator: helper.isAdministrator) {
            cantChange(reason)
        } else {
            Notice(
                title: Text("Homebrew has to update first"),
                detail: Text(Self.needsDefinitionsNote),
                kind: .note
            ) {
                Button("Update Homebrew") { start(.update) }
                    .disabled(isBusy)
            }
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)
        }
    }

    private func cantChange(_ reason: HomebrewLibrary.CantChange) -> some View {
        CantChangeNotice(reason: reason)
    }

    @ViewBuilder
    private var empty: some View {
        if let failure = homebrew.couldNotRead {
            let listsWhatItSaidBefore = homebrew.packages?.isEmpty == false
            let lines = [listsWhatItSaidBefore ? String(localized: Self.oldListNote) : nil, failure.said]
                .compactMap(\.self)
            Section {
                Notice(
                    title: Text(listsWhatItSaidBefore
                        ? "This list may be out of date" : "Homebrew didn’t say what is installed"),
                    detail: lines.isEmpty ? nil : Text(verbatim: lines.joined(separator: "\n\n")),
                    kind: .note
                ) {}
                .listRowSeparator(.hidden)
            }
        } else if homebrew.packages?.isEmpty == true {
            Section {
                Text("Nothing is installed with Homebrew yet. Tools and apps you install with it will appear here.")
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
        }
    }

    // MARK: - Packages

    @ViewBuilder
    private func updates(_ outdated: [HomebrewPackage], upgradeAll: MenuCommand?) -> some View {
        if !outdated.isEmpty {
            Section {
                ForEach(outdated) { package in
                    UpdateRow(name: package.name, versions: versions(of: package), held: held(package))
                        .tag(HomebrewRow.package(package.id))
                }
                .listRows()
            } header: {
                SectionHeaderLine {
                    heading("Updates Available", Self.updatesNote)
                } actions: {
                    SpinnerBefore(isBusy: homebrew.commandHomebrewRuns == .upgradeAll) {
                        Button { upgradeAll?.perform() } label: {
                            Text("Upgrade All")
                                .minimumTarget()
                        }
                        .buttonStyle(.borderless)
                        .disabled(upgradeAll?.isEnabled != true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func alreadyGone(_ casks: [HomebrewPackage], forgetAll: MenuCommand?) -> some View {
        if !casks.isEmpty {
            Section {
                RemovalsHeldBanner()
                ForEach(casks) { cask in
                    PackageNames(name: cask.name, caption: Text(verbatim: cask.installedVersion ?? ""))
                        .padding(.vertical, 2)
                        .tag(HomebrewRow.package(cask.id))
                }
                .listRows()
            } header: {
                SectionHeaderLine {
                    heading(
                        "Not Found on This Mac",
                        Self.alreadyGoneNote
                    )
                } count: {
                    Text("^[\(casks.count) cask](inflect: true)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } actions: {
                    SpinnerBefore(isBusy: !homebrew.casksBeingForgotten.isEmpty) {
                        Button { forgetAll?.perform() } label: {
                            Text("Forget All")
                                .minimumTarget()
                        }
                        .buttonStyle(.borderless)
                        .disabled(forgetAll?.isEnabled != true)
                        .help(Text(verbatim: history.holdingReason?.explanation ?? ""))
                    }
                }
            }
        }
    }

    /// The section of packages Homebrew has deprecated or disabled. It comes above the updates, since an
    /// upgrade can't fix either state.
    @ViewBuilder
    private func retired(_ packages: [HomebrewPackage]) -> some View {
        if !packages.isEmpty {
            Section {
                ForEach(packages) { package in
                    PackageNames(name: package.name, caption: package.retirement?.caption(now: .now))
                        .padding(.vertical, 2)
                        .tag(HomebrewRow.package(package.id))
                }
                .listRows()
            } header: {
                // `SectionHeaderLine` lets the heading wrap to a second line, which some translations need.
                SectionHeaderLine {
                    heading(
                        "Deprecated or Disabled",
                        Self.retiredNote
                    )
                } actions: {}
            }
        }
    }

    @ViewBuilder
    private func section(_ title: Text, packages: [HomebrewPackage], opensTheList: Bool) -> some View {
        if !packages.isEmpty {
            Section {
                SectionRows(data: packages, opensTheList: opensTheList) { package in
                    InstalledRow(
                        name: package.name, version: package.installedVersion ?? "",
                        waits: homebrew.waitsForAnUpgrade(package)
                    )
                    .tag(HomebrewRow.package(package.id))
                }
            } header: {
                title
            }
        }
    }

    // MARK: - Pieces

    private func row(
        _ upkeep: Upkeep,
        detail: Text,
        command: HomebrewLibrary.Command,
        isOffered: Bool = true,
        @ViewBuilder trailing: () -> some View
    ) -> some View {
        UpkeepRow(
            upkeep: upkeep, detail: detail, isRunning: homebrew.commandHomebrewRuns == command, isOffered: isOffered
        ) {
            // Only the controls are disabled while Homebrew is busy, so the info note can still be opened.
            trailing()
                .disabled(isBusy || !command.onlyLooks && !homebrew.mayChange)
        }
        .listRows()
    }

    private func button(_ upkeep: Upkeep, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(upkeep.button) }
    }

    private func versions(of package: HomebrewPackage) -> String? {
        guard let installed = package.outdatedFrom, let latest = package.latestVersion else { return nil }
        return "\(installed) → \(latest)"
    }

    private func held(_ package: HomebrewPackage) -> UpdateRow.Held? {
        if package.isPinned { return .pinned }
        if homebrew.isExcluded(package) { return .excluded }
        return Self.saysItNeedsTerminal(package, everyChangeGoesThere: homebrew.leavesChangesToTerminal)
            ? .needsTerminal : nil
    }

    private func start(_ command: HomebrewLibrary.Command) {
        Task { await homebrew.run(command) }
    }

    private func upgradeAll() {
        homebrew.run(.upgradeAll, afterQuitting: QuitBeforeHomebrew(homebrew.upgradableNow, library: library))
    }

    private var isBusy: Bool {
        homebrew.runningCommand != nil || homebrew.isForgetting || homebrew.isScanning
    }

    /// The packages under Formulae and Casks. Those a section above lists, outdated, retired, or gone, are left out
    /// unless those sections are hidden: during a search, and until Homebrew has its own definitions.
    private var listed: [HomebrewPackage] {
        guard searchText.isEmpty, !homebrew.needsDefinitions else { return filteredPackages }
        return (homebrew.packages ?? []).filter {
            !homebrew.waitsForAnUpgrade($0) && $0.retirement == nil && !$0.isMissingWhatItInstalled
        }
    }

    /// The shape of the page: what it says of Homebrew itself, then a part for each section of packages, one for its
    /// notes, and the casks not found on this Mac last.
    private var skeletonShape: [[Int]] {
        let packages = searchText.isEmpty ? listed : []
        let showsHomebrew = homebrew.isInstalled && !homebrew.needsDefinitions
        return [
            showsHomebrew ? [
                (homebrew.installation?.isIntelOnAppleSilicon == true ? HomebrewSkeleton.isIntel : 0)
                    | (homebrew.installation?.checksVulnerabilities == true ? HomebrewSkeleton.scans : 0),
                SkeletonFigure.kept(homebrew.reclaimable.map { SizeTotal(known: $0, isComplete: true) }),
            ] : [],
            showsHomebrew ? homebrew.retired.map { _ in 0 } : [],
            showsHomebrew ? homebrew.outdated.map { package in
                (versions(of: package) == nil ? 0 : HomebrewSkeleton.hasVersions)
                    | (held(package).map(\.rawValue) ?? 0) << 1
            } : [],
            packages.filter { $0.kind == .formula }.map { homebrew.waitsForAnUpgrade($0) ? HomebrewSkeleton.waits : 0 },
            packages.filter { $0.kind == .cask }.map { homebrew.waitsForAnUpgrade($0) ? HomebrewSkeleton.waits : 0 },
            // A note for each of Homebrew's own settings that changes how Peel runs it.
            showsHomebrew ? [
                homebrew.overrides.isEmpty ? nil : HomebrewSkeleton.overrides,
                saysChangesGoToTerminal ? HomebrewSkeleton.leavesChangesToTerminal : nil,
                homebrew.unreadSettingsFile == nil ? nil : HomebrewSkeleton.unreadSettingsFile,
            ].compactMap(\.self) : [],
            showsHomebrew ? homebrew.alreadyGone.map { _ in 0 } : [],
        ]
    }

    private var couldNotLook: LocalizedStringResource? {
        if homebrew.brew.unrunnableChoice != nil { return "Peel Can’t Run the `brew` You Chose" }
        if homebrew.brew.refused != nil { return "Peel Doesn’t Run This Homebrew" }
        if !homebrew.isInstalled { return "Homebrew Isn’t Installed" }
        if homebrew.didNotAnswer { return Self.didNotAnswer }
        guard homebrew.needsDefinitions else { return nil }
        return homebrew.whyItCantChange(isAdministrator: helper.isAdministrator)?.title
            ?? "Homebrew Has to Update First"
    }

    /// True over a list, and while the first reading runs on a page that listed something the last time.
    static func offersSearch(in homebrew: HomebrewLibrary, defaults: UserDefaults = PeelPreferences.store) -> Bool {
        homebrew.packages.map { !$0.isEmpty }
            ?? (homebrew.isInstalled && !homebrew.scanRun.wasStopped
                && SkeletonShapes.listed(3..<5, of: .homebrew, in: defaults))
    }

    private func phase(_ shown: [HomebrewPackage]) -> ScanPhase {
        if !homebrew.isInstalled { return .message }
        // With no local package definitions and no packages read, every section is hidden, so the page shows a
        // message, or what goes on once the person updates Homebrew.
        if homebrew.needsDefinitions, homebrew.packages?.isEmpty != false {
            if homebrew.commandHomebrewRuns != nil { return .scanning(.homebrewUpdate) }
            return homebrew.isReadingWhatChanged ? .scanning(.walk) : .message
        }
        if homebrew.packages == nil { return homebrew.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        if homebrew.didNotAnswer || shown.isEmpty && !searchText.isEmpty { return .message }
        return .content
    }

    @ViewBuilder
    private func placeholder(_ shown: [HomebrewPackage]) -> some View {
        if let chosen = homebrew.brew.unrunnableChoice {
            ContentUnavailableView {
                Label("Peel Can’t Run the `brew` You Chose", systemImage: "mug")
            } description: {
                VStack(spacing: 6) {
                    if let brew = chosen.brew {
                        Text("In Settings you chose \(brew.abbreviatedPath).")
                    }
                    chosen.refusal.explanation
                }
            } actions: {
                Button("Open Peel Settings") { SettingsPane.general.open(with: openSettings) }
            }
        } else if let refused = homebrew.brew.refused {
            ContentUnavailableView {
                Label("Peel Doesn’t Run This Homebrew", systemImage: "mug")
            } description: {
                VStack(spacing: 6) {
                    if let brew = refused.brew {
                        Text("Its `brew` is \(brew.abbreviatedPath).")
                    }
                    refused.refusal.explanation
                }
            } actions: {
                Button("Choose Homebrew in Settings…") { SettingsPane.general.open(with: openSettings) }
            }
        } else if !homebrew.isInstalled {
            ContentUnavailableView {
                Label("Homebrew Isn’t Installed", systemImage: "mug")
            } description: {
                Text("Install Homebrew to manage command-line tools and apps from Peel.")
            } actions: {
                EmptyStateActions {
                    if let url = URL(string: "https://brew.sh") {
                        Link(destination: url) {
                            Text("Open brew.sh")
                                .minimumTarget()
                        }
                    }
                    Button("Choose Homebrew in Settings…") { SettingsPane.general.open(with: openSettings) }
                }
            }
        } else if homebrew.didNotAnswer {
            HomebrewDidNotAnswer()
        } else if homebrew.needsDefinitions, homebrew.packages?.isEmpty != false, homebrew.runningCommand == nil,
                  let reason = homebrew.whyItCantChange(isAdministrator: helper.isAdministrator) {
            ContentUnavailableView {
                Label(reason.title, systemImage: "person.crop.circle.badge.exclamationmark")
            } description: {
                if let step = reason.step {
                    Text("\(Text(reason.detail))\n\n\(Text(step))")
                } else {
                    Text(reason.detail)
                }
            } actions: {
                if let command = reason.command {
                    CopyableLines(caption: nil, lines: [command])
                        .modifier(NoticePanel(isAlbum: false, isDrawn: true))
                }
            }
        } else if homebrew.needsDefinitions, homebrew.packages?.isEmpty != false, homebrew.runningCommand == nil {
            ContentUnavailableView {
                Label("Homebrew Has to Update First", systemImage: "arrow.down.circle")
            } description: {
                Text(Self.needsDefinitionsNote)
            } actions: {
                Button("Update Homebrew") { start(.update) }
            }
        } else if shown.isEmpty, !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private var filteredPackages: [HomebrewPackage] {
        let packages = homebrew.packages ?? []
        guard !searchText.isEmpty else { return packages }
        return packages.filter {
            SearchText.matches($0.name, searchText)
                || $0.summary.map { summary in SearchText.matches(summary, searchText) } == true
        }
    }
}

struct HomebrewOutputView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(HomeModel.self) private var home
    @Environment(HelperModel.self) private var helper
    let result: HomebrewLibrary.CommandResult
    /// True when the command replaced Peel, so the only way on is the new copy.
    var replacedPeel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                switch result.ending {
                case .finished: Text("Homebrew finished").font(.headline)
                case .failed: Text("Homebrew couldn’t finish").font(.headline)
                case .stopped: Text("Homebrew stopped").font(.headline)
                case .notRun: Text("Peel did not run Homebrew").font(.headline)
                }
            } icon: {
                switch result.ending {
                case .finished: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                case .stopped: Image(systemName: "stop.circle.fill").foregroundStyle(.secondary)
                case .notRun: Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
                }
            }
            .labelStyle(.inline)
            if replacedPeel {
                Text("Homebrew updated Peel while it was open. Reopen Peel to finish.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if !result.succeeded, let note = Self.sudoNote(on: result.output, isAdministrator: helper.isAdministrator) {
                Text(note)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let refusal {
                VStack(alignment: .leading, spacing: 4) {
                    Text(refusal.title).fontWeight(.semibold)
                    if let line = refusal.line(on: home.release) { Text(line).foregroundStyle(.secondary) }
                }
                .font(.callout)
            }
            ScrollView { HomebrewOutputText(output: result.output, isHomebrews: result.ending != .notRun) }
                .frame(maxHeight: 320)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                if let button = refusal?.button {
                    Button(button) { home.openAppManagementSettings() }
                }
                if replacedPeel {
                    Button("Reopen Peel") {
                        dismiss()
                        home.relaunch()
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 560)
        .interactiveDismissDisabled(replacedPeel)
    }

    private var refusal: PermissionStep? {
        result.keptApp.map { .refused(app: $0, on: home.release) }
    }

    /// Nil on an account that may use `sudo` when the settings of Homebrew turn it off, which the output says.
    static func sudoNote(on output: String, isAdministrator: Bool) -> LocalizedStringResource? {
        switch Homebrew.stoppedBySudo(in: output) {
        case nil: nil
        case _ where !isAdministrator: HomebrewDetailView.sudoRefusesThisAccount
        case .hadNoTerminalToAskIn: "If the command needs your password, run it in Terminal."
        case .unavailable: nil
        }
    }
}

/// What Homebrew wrote, without the blank lines around it, or the words of Peel in its place.
struct HomebrewOutputText: View {
    let output: String
    var isHomebrews = true

    var body: some View {
        let written = output.trimmingCharacters(in: .newlines)
        (written.isEmpty ? Text("No output.") : Text(verbatim: FixedSentence.translated(written)))
            .font(.system(.callout, design: isHomebrews && !written.isEmpty ? .monospaced : .default))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Why this account can't change Homebrew, and the step that lets it.
private struct CantChangeNotice: View {
    let reason: HomebrewLibrary.CantChange

    var body: some View {
        Notice(
            title: Text(reason.noteTitle), detail: Text(reason.detail), kind: .note, step: reason.step,
            commandLines: reason.command.map { [$0] } ?? []
        ) {}
        .padding(.vertical, 6)
        .listRowSeparator(.hidden)
    }
}

private extension Homebrew.CommandFailure {
    /// What Homebrew, or macOS when it did not run Homebrew, wrote about it.
    @MainActor var said: String? {
        output.map { FixedSentence.translated($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}

/// The page while nothing at all is known of Homebrew: which `brew` Peel ran and what came of it.
private struct HomebrewDidNotAnswer: View {
    @Environment(HomebrewLibrary.self) private var homebrew
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ContentUnavailableView {
            Label(HomebrewList.didNotAnswer, systemImage: "mug")
        } description: {
            VStack(spacing: 6) {
                if let brew = homebrew.brew.executable {
                    Text("Peel ran \(brew.abbreviatedPath), and it did not say what is installed.")
                }
                if let said = homebrew.couldNotRead?.said {
                    Text(verbatim: said)
                        .font(.caption)
                        .lineLimit(8)
                        .textSelection(.enabled)
                }
            }
        } actions: {
            EmptyStateActions {
                ScanAgainButton()
                if homebrew.leavesChangesToTerminal {
                    Button("Open Peel Settings") { SettingsPane.general.open(with: openSettings) }
                }
            }
        }
    }
}

private struct InstallationSection: View {
    let version: String
    let location: String
    let isIntel: Bool
    let formulae: Int?
    let casks: Int?
    let opensTheList: Bool

    var body: some View {
        Section {
            LabeledContent {
                Text(verbatim: version)
                    .barInSkeleton()
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
            } label: {
                Text("Version").barInSkeleton()
            }
            .listRows(lineAbove: !opensTheList)
            Group {
                LabeledContent {
                    Text(verbatim: location)
                        .barInSkeleton()
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .helpWhereCut(Text(verbatim: location))
                } label: {
                    Text("Location").barInSkeleton()
                }
                .labeledContentStyle(.oneLine)
                if isIntel {
                    LabeledContent {
                        Text(Rosetta.isInstalled
                            ? "Intel. Peel runs it through Rosetta."
                            : "Intel. Rosetta isn’t installed, so it can’t run.")
                            .barInSkeleton()
                    } label: {
                        Text("Built For").barInSkeleton()
                    }
                }
                if let formulae { row("Formulae", formulae) }
                if let casks { row("Casks", casks) }
            }
            .listRows()
        } header: {
            heading("Homebrew", HomebrewList.aboutHomebrew)
        }
    }

    private func row(_ title: LocalizedStringResource, _ count: Int) -> some View {
        LabeledContent {
            Text(count, format: .number).monospacedDigit().barInSkeleton()
        } label: {
            Text(title).barInSkeleton()
        }
    }
}

/// What Homebrew does for itself when asked, as the page names it.
private struct Upkeep {
    let title: LocalizedStringResource
    let systemImage: String
    let button: LocalizedStringResource

    static let update = Self(title: "Update Homebrew", systemImage: "arrow.triangle.2.circlepath", button: "Update")
    static let cleanUp = Self(title: "Clean Up", systemImage: "sparkles", button: "Clean Up")
    static let clearOlderDownloads = Self(
        title: "Clear Older Downloads", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90", button: "Clear"
    )
    static let clearEveryDownload = Self(title: "Clear Every Download", systemImage: "tray.full", button: "Clear")
    static let repairTaps = Self(title: "Repair Taps", systemImage: "wrench.adjustable", button: "Repair")
    static let checkHealth = Self(title: "Check Health", systemImage: "stethoscope", button: "Check")
    static let vulnerabilities = Self(title: "Scan for Vulnerabilities", systemImage: "shield", button: "Scan")
}

private struct UpkeepRow<Trailing: View>: View {
    let upkeep: Upkeep
    let detail: Text
    var isRunning = false
    /// False for a Homebrew too old to know the command.
    var isOffered = true
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Label {
                    Text(upkeep.title).barInSkeleton()
                } icon: {
                    Image(systemName: upkeep.systemImage).drawnInSkeleton(cornerRadius: 4)
                }
                InfoNote(name: String(localized: upkeep.title), detail: detail)
            }
            Spacer(minLength: 8)
            if isOffered {
                SpinnerBefore(isBusy: isRunning, spacing: 6) {
                    trailing
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            } else {
                // Its words take the room the title leaves, so the title keeps to one line.
                Text("Needs Homebrew 6.0.11 or later")
                    .barInSkeleton()
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .layoutPriority(-1)
            }
        }
        .padding(.vertical, 1)
    }
}

private struct Reclaimable: View {
    let size: Int64

    var body: some View {
        Text(size.byteCount)
            .monospacedDigit()
            .barInSkeleton()
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

private struct PackageNames: View {
    let name: String
    let caption: Text?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: name)
                .barInSkeleton()
                .lineLimit(1)
            caption?
                .barInSkeleton()
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct UpdateRow: View {
    /// What keeps the upgrade from Peel.
    enum Held: Int {
        case pinned = 1, excluded, needsTerminal

        var badge: Badge {
            switch self {
            case .pinned: Badge(title: Text("Pinned"), systemImage: "pin")
            case .excluded: Badge(title: Text("Excluded in Settings"), systemImage: "hand.raised.fill")
            case .needsTerminal: Badge(title: Text("Needs Terminal"), systemImage: "terminal")
            }
        }
    }

    let name: String
    let versions: String?
    let held: Held?

    var body: some View {
        HStack(spacing: 8) {
            PackageNames(name: name, caption: versions.map { Text(verbatim: $0).monospacedDigit() })
            Spacer(minLength: 4)
            if let held {
                held.badge
                    .drawnInSkeleton(cornerRadius: .infinity)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct InstalledRow: View {
    let name: String
    let version: String
    let waits: Bool

    var body: some View {
        HStack(spacing: 8) {
            PackageNames(name: name, caption: Text(verbatim: version))
            Spacer(minLength: 4)
            if waits {
                Image(systemName: "arrow.down.circle.fill")
                    .rowTint(.accentColor)
                    .drawnInSkeleton(as: .circle)
                    .accessibilityLabel(Text("Update available"))
            }
        }
        .padding(.vertical, 2)
    }
}

/// Homebrew while its first scan runs: the sections it showed last time, each with as many rows as it had.
private struct HomebrewSkeleton: View {
    static let isIntel = 1
    static let scans = 2
    static let hasVersions = 1
    static let waits = 1
    static let overrides = 1
    static let leavesChangesToTerminal = 2
    static let unreadSettingsFile = 3
    /// Why this account can't change Homebrew, which Peel knows before it reads the packages.
    let cantChange: HomebrewLibrary.CantChange?
    let showsUpgrades: Bool

    var body: some View {
        let homebrew = SkeletonShapes.part(0, of: .homebrew, fresh: [Self.scans, 0]).map(\.kind)
        let retired = SkeletonShapes.part(1, of: .homebrew, fresh: [])
        let updates = SkeletonShapes.part(2, of: .homebrew, fresh: [])
        let formulae = SkeletonShapes.part(3, of: .homebrew, fresh: Array(repeating: 0, count: 8))
        let casks = SkeletonShapes.part(4, of: .homebrew, fresh: Array(repeating: 0, count: 6))
        let settingsNotes = SkeletonShapes.part(5, of: .homebrew, fresh: []).map(\.kind)
        let alreadyGone = SkeletonShapes.part(6, of: .homebrew, fresh: [])
        SkeletonList {
            if let itself = homebrew.first {
                if let cantChange {
                    CantChangeNotice(reason: cantChange)
                }
                InstallationSection(
                    version: "7.0.18", location: "/opt/homebrew", isIntel: itself & Self.isIntel != 0,
                    formulae: 88, casks: 88, opensTheList: cantChange == nil
                )
                HomebrewSettingsNotes(
                    overrides: settingsNotes.contains(Self.overrides) ? .cleansUp : [], settingsFolders: [],
                    leavesChangesToTerminal: settingsNotes.contains(Self.leavesChangesToTerminal),
                    unreadSettingsFile: settingsNotes.contains(Self.unreadSettingsFile) ? SkeletonWords.folder : nil
                )
                Section {
                    if showsUpgrades { row(.update) }
                    row(.cleanUp, reclaimable: SkeletonFigure.of(homebrew.last ?? 0)?.known)
                    row(.clearOlderDownloads)
                    row(.clearEveryDownload)
                    row(.repairTaps)
                    row(.checkHealth)
                    row(.vulnerabilities, isOffered: itself & Self.scans != 0)
                } header: {
                    heading("Maintenance", HomebrewList.maintenanceNote)
                }
                named("Deprecated or Disabled", HomebrewList.retiredNote, retired) { row in
                    PackageNames(name: SkeletonWords.name(row.index), caption: HomebrewRetirement.deprecated)
                        .padding(.vertical, 2)
                }
                named("Updates Available", HomebrewList.updatesNote, updates, action: "Upgrade All") { row in
                    UpdateRow(
                        name: SkeletonWords.name(row.index),
                        versions: row.kind & Self.hasVersions == 0 ? nil : "3.1.1 → 3.1.2",
                        held: UpdateRow.Held(rawValue: row.kind >> 1)
                    )
                }
                named("Not Found on This Mac", HomebrewList.alreadyGoneNote, alreadyGone, action: "Forget All") { row in
                    PackageNames(name: SkeletonWords.name(row.index), caption: Text(verbatim: "7.0.18"))
                        .padding(.vertical, 2)
                }
            }
            packages("Formulae", formulae, opensTheList: homebrew.isEmpty)
            packages("Casks", casks, opensTheList: homebrew.isEmpty && formulae.isEmpty)
        }
        .scrollBarBelowSectionHeaders(true)
    }

    private func row(_ upkeep: Upkeep, reclaimable: Int64? = nil, isOffered: Bool = true) -> some View {
        UpkeepRow(upkeep: upkeep, detail: Text(verbatim: ""), isOffered: isOffered) {
            if let reclaimable {
                Reclaimable(size: reclaimable)
            }
            Button {} label: { Text(upkeep.button) }
                .drawnInSkeleton(cornerRadius: .infinity)
        }
        .listRows()
    }

    @ViewBuilder
    private func named(
        _ title: LocalizedStringResource, _ note: LocalizedStringResource, _ rows: [SkeletonRow],
        action: LocalizedStringResource? = nil, @ViewBuilder row: @escaping (SkeletonRow) -> some View
    ) -> some View {
        if !rows.isEmpty {
            Section {
                ForEach(rows, content: row)
                    .listRows()
            } header: {
                SectionHeaderLine {
                    heading(title, note)
                } actions: {
                    if let action {
                        SkeletonText(String(localized: action))
                            .minimumTarget()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func packages(_ title: LocalizedStringResource, _ rows: [SkeletonRow], opensTheList: Bool) -> some View {
        if !rows.isEmpty {
            Section {
                SectionRows(data: rows, opensTheList: opensTheList) { row in
                    InstalledRow(
                        name: SkeletonWords.name(row.index), version: "7.0.18", waits: row.kind & Self.waits != 0
                    )
                }
            } header: {
                SkeletonText(String(localized: title))
            }
        }
    }
}
