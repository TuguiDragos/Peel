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

    static func unreadSettingsNote(_ file: String) -> LocalizedStringResource {
        "Peel runs Homebrew without your shell settings, so Homebrew reads ~/.homebrew/brew.env and not \(file). Put what it should follow from Peel, such as a proxy, in ~/.homebrew/brew.env."
    }

    @Environment(HomebrewLibrary.self) private var homebrew
    @Environment(HelperModel.self) private var helper
    @Environment(AppLibrary.self) private var library
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(\.openSettings) private var openSettings
    @State private var searchText = ""
    @State private var isRescanning = false
    @State private var isConfirmingCleanUp = false
    /// One of the deeper clean ups, or the repair, waiting for its confirmation.
    @State private var confirming: HomebrewLibrary.Command?
    @State private var isConfirmingUpgradeAll = false
    @State private var casksToForget: [HomebrewPackage]?

    var body: some View {
        // Reading what a command or a Forget changed dims the list as a Rescan does, on the same timing.
        BusyShown(isBusy: homebrew.isReadingWhatChanged) { isReading in
            page(isReading: isReading)
        }
    }

    @ViewBuilder
    private func page(isReading: Bool) -> some View {
        @Bindable var homebrew = homebrew
        let shown = listed
        let byKind = Dictionary(grouping: shown, by: \.kind)
        let outdated = homebrew.outdated

        let asksToUpdate = searchText.isEmpty && homebrew.isInstalled
            && Self.asksToUpdateAboveTheLists(needsDefinitions: homebrew.needsDefinitions, packages: homebrew.packages)
        // While searching, the page lists only the matching packages and hides every other section.
        let showsHomebrew = searchText.isEmpty && homebrew.isInstalled && !homebrew.needsDefinitions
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
                installation(opensTheList: !asksToUpdate && cantChangeReason == nil)
                // On macOS 27 what Homebrew said, or didn't, comes right under its section, before maintenance.
                if #available(macOS 27, *) {
                    empty
                }
                overridden
                maintenance
                health
                vulnerabilities
                retired(homebrew.retired)
                updates(outdated)
                alreadyGone(homebrew.alreadyGone)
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
        .scanState(
            phase(shown), isRescanning: isRescanning || isReading, scan: homebrew.scanRun,
            rows: homebrew.packages?.map { AnyHashable($0.id) }
        ) {
            placeholder(shown)
        } skeleton: {
            HomebrewSkeleton(
                cantChange: homebrew.isInstalled && !homebrew.needsDefinitions
                    ? homebrew.whyItCantChange(isAdministrator: helper.isAdministrator) : nil
            )
        }
        .remembersSkeletonShape(of: .homebrew) { homebrew.packages.map { _ in skeletonShape } }
        // A `List` inserts a new section in one frame, with no animation, so the rows below it jump. To soften
        // that, the column fades in when a health or vulnerability report appears or is cleared.
        .fadesInColumn(on: [homebrew.findings == nil, homebrew.advisories == nil])
        .columnSearch(
            text: $searchText, prompt: "Search Homebrew",
            when: homebrew.packages?.isEmpty == false || homebrew.packages == nil && !homebrew.scanRun.wasStopped
                && SkeletonShapes.listed(3..<5, of: .homebrew)
        )
        .navigationTitle(Text(Tool.homebrew.title))
        .announcesScan(
            homebrew.isScanning,
            found: homebrew.summary,
            couldNotLook: homebrew.unrunnableChoice != nil ? "Peel Can’t Run the `brew` You Chose"
                : homebrew.refusedBrew != nil ? "Peel Doesn’t Run This Homebrew"
                : !homebrew.isInstalled ? "Homebrew Isn’t Installed"
                : !homebrew.needsDefinitions ? nil
                : homebrew.whyItCantChange(isAdministrator: helper.isAdministrator)?.title ?? "Homebrew Has to Update First",
            wasStopped: homebrew.scanRun.wasStopped
        )
        .toolbar {
            ToolbarItem {
                RescanButton(
                    isRunning: $isRescanning,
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
            HomebrewUpgradeWarning.text(deletesAnApp: homebrew.upgradable.contains { $0.kind == .cask })
        }
        .forgetCasksDialog(for: $casksToForget)
        // Clean Up is confirmed first, like Uninstall on a package's page, because Homebrew deletes these files
        // permanently and History can't put them back.
        .confirmationDialog("Clean up Homebrew?", isPresented: $isConfirmingCleanUp) {
            Button("Clean Up", role: .destructive) { start(.cleanup) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: cleanUpWarning)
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
        .task {
            // Only this page shows what Clean Up would free, so the figure is asked for here, and only while
            // it's unknown: `brew cleanup --dry-run` has to walk the cache and the Cellar to work it out.
            guard !homebrew.scanRun.isWaitedFor, !homebrew.scanRun.wasStopped,
                  homebrew.packages == nil || homebrew.reclaimable == nil
            else { return }
            await homebrew.refresh(includingReclaimable: true)
        }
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
        case .clearOlderDownloads:
            Text("Homebrew deletes for good every file in its cache older than 30 days, and what Clean Up deletes. Nothing goes to the Trash, and History cannot put it back.")
        case .clearEveryDownload:
            Text("Homebrew deletes for good every download it keeps, even for the latest versions, except those of what is installed now, and what Clean Up deletes. Nothing goes to the Trash, and History cannot put it back.")
        default:
            Text("Homebrew adds the missing links to the manual pages and shell completions of its taps, and points a tap whose main branch was renamed at the new name. It deletes nothing.")
        }
    }

    private var cleanUpWarning: String {
        Self.cleanUpWarning(
            reclaimable: homebrew.reclaimable, keepsDependencies: homebrew.overrides.contains(.keepsDependencies),
            prefix: homebrew.installation?.prefix, formulae: homebrew.autoremovable
        )
    }

    /// What Clean Up deletes for good, with the formulae it would uninstall named, since those are packages.
    static func cleanUpWarning(
        reclaimable: Int64?, keepsDependencies: Bool, prefix: URL?, formulae: [String]
    ) -> String {
        var sentences: [String] = []
        if let reclaimable, reclaimable > 0 {
            sentences.append(keepsDependencies
                ? String(localized: "Homebrew deletes these for good: about \(reclaimable.byteCount) of downloads and old versions. Nothing goes to the Trash, and History can’t put it back.")
                : String(localized: "Homebrew deletes these for good: about \(reclaimable.byteCount) of downloads and old versions, and the formulae nothing needs anymore, which that figure leaves out. Nothing goes to the Trash, and History cannot put it back."))
        } else {
            sentences.append(keepsDependencies
                ? String(localized: "Homebrew deletes these for good: the downloads and old versions it kept. Nothing goes to the Trash, and History can’t put it back.")
                : String(localized: "Homebrew deletes these for good: the downloads and old versions it kept, and the formulae nothing needs anymore. Nothing goes to the Trash, and History cannot put it back."))
        }
        if let prefix {
            sentences.append(Self.prunes(prefix))
        }
        if !formulae.isEmpty {
            sentences.append(Self.uninstalls(formulae))
        }
        return sentences.joined(separator: "\n\n")
    }

    /// What `brew cleanup` also deletes in the prefix, which on a Mac with an Intel processor other programs share.
    static func prunes(_ prefix: URL) -> String {
        String(localized: "It also deletes the broken links and empty folders it finds in \(prefix.abbreviatedPath).")
    }

    /// The formulae Clean Up uninstalls, the first ones named as an alert names them.
    static func uninstalls(_ formulae: [String]) -> String {
        String(inflecting: "Right now that is ^[\(formulae.count) formula](inflect: true): \(RemovalFailureAlert.listedFormulae(formulae)).")
    }

    private var cleanUpDetail: Text {
        Text(verbatim: Self.cleanUpNote(
            keepsDependencies: homebrew.overrides.contains(.keepsDependencies),
            prefix: homebrew.installation?.prefix,
            formulae: homebrew.autoremovable
        ))
    }

    /// What the Clean Up row's note says: what Clean Up deletes, and the formulae it would uninstall now, named as its
    /// question names them, so a note about many formulae still fits on the screen.
    static func cleanUpNote(keepsDependencies: Bool, prefix: URL?, formulae: [String]) -> String {
        var sentences = [keepsDependencies
            ? String(localized: "Deletes what Homebrew kept after installing and upgrading: cached downloads and old versions. What you installed yourself stays.")
            : String(localized: "Deletes what Homebrew kept after installing and upgrading: cached downloads, old versions, and the formulae nothing needs anymore. What you installed yourself stays.")]
        if let prefix {
            sentences.append(prunes(prefix))
        }
        if !formulae.isEmpty {
            sentences.append(uninstalls(formulae))
        }
        return sentences.joined(separator: "\n\n")
    }

    // MARK: - Homebrew itself

    /// What Homebrew's own settings undo of how Peel runs it, said before anything is run.
    @ViewBuilder
    private var overridden: some View {
        let overrides = homebrew.overrides
        if !overrides.isEmpty {
            Section {
                Notice(title: Text("Homebrew settings files change how Peel runs it"), detail: Text(verbatim: explanation(of: overrides)), kind: .caution) {}
            }
        }
        if homebrew.leavesChangesToTerminal {
            Section {
                Notice(
                    title: Text("Upgrades and uninstalls go to Terminal"),
                    detail: Text(HomebrewLibrary.homebrewElsewhere),
                    kind: .note
                ) {}
            }
        }
        if let unread = homebrew.unreadSettingsFile {
            Section {
                Notice(
                    title: Text("Homebrew run from Peel does not read one of your settings files"),
                    detail: Text(Self.unreadSettingsNote(unread.abbreviatedPath)),
                    kind: .note
                ) {}
            }
        }
    }

    private func explanation(of overrides: Homebrew.Overrides) -> String {
        var sentences: [String] = []
        if overrides.contains(.cleansUp) { sentences.append(String(localized: HomebrewLibrary.cleansUp)) }
        if overrides.contains(.sendsAnalytics) { sentences.append(String(localized: "Homebrew sends its makers analytics whenever Peel runs it.")) }
        if overrides.contains(.updatesItself) { sentences.append(String(localized: "Homebrew may download its list of packages when Peel only asks about them.")) }
        if overrides.contains(.leavesAppsThatUpdateThemselves) { sentences.append(String(localized: "When Peel runs it, Homebrew doesn’t compare the versions of apps that update themselves, so it can’t say whether they’re behind.")) }
        if overrides.contains(.keepsDependencies) { sentences.append(String(localized: "Homebrew keeps the formulae nothing needs anymore: Uninstall and Clean Up leave them where they are.")) }
        if homebrew.settingsFolders.isEmpty {
            sentences.append(String(localized: "A brew.env file sets this."))
        } else {
            let folders = homebrew.settingsFolders.map(\.abbreviatedPath).formatted(.list(type: .or))
            sentences.append(String(localized: "A brew.env file sets this, in \(folders)."))
        }
        // A line each, since Chinese and Japanese put no space between sentences.
        return sentences.joined(separator: "\n")
    }

    private func installation(opensTheList: Bool) -> some View {
        Section {
            LabeledContent("Version") {
                Text(verbatim: homebrew.installation?.version ?? String(localized: "Unknown (Homebrew version)", defaultValue: "Unknown"))
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
            }
            .listRows(lineAbove: !opensTheList)
            Group {
                LabeledContent("Location") {
                    let location =
                        homebrew.installation?.prefix.fullPath
                        ?? String(localized: "Unknown (Homebrew location)", defaultValue: "Unknown")
                    Text(verbatim: location)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .help(Text(verbatim: location))
                }
                .labeledContentStyle(.oneLine)
                if homebrew.installation?.isIntelOnAppleSilicon == true {
                    LabeledContent("Built For") {
                        Text(Rosetta.isInstalled
                            ? "Intel. Peel runs it through Rosetta."
                            : "Intel. Rosetta isn’t installed, so it can’t run.")
                    }
                }
                LabeledContent("Formulae") {
                    count(of: .formula)
                }
                LabeledContent("Casks") {
                    count(of: .cask)
                }
            }
            .listRows()
        } header: {
            heading(
                "Homebrew",
                Self.aboutHomebrew
            )
        }
    }

    private var maintenance: some View {
        Section {
            row(
                title: "Update Homebrew",
                detail: Text(Self.updateNote),
                systemImage: "arrow.triangle.2.circlepath",
                command: .update
            ) {
                Button("Update") { start(.update) }
            }
            row(
                title: "Clean Up",
                detail: cleanUpDetail,
                systemImage: "sparkles",
                command: .cleanup
            ) {
                if let reclaimable = homebrew.reclaimable, reclaimable > 0 {
                    Text(reclaimable.byteCount)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Button("Clean Up") { isConfirmingCleanUp = true }
            }
            row(
                title: "Clear Older Downloads",
                detail: Text("Deletes every file in the Homebrew cache older than 30 days, as well as what Clean Up deletes."),
                systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                command: .clearOlderDownloads
            ) {
                Button("Clear") { confirming = .clearOlderDownloads }
                    .accessibilityLabel(Text("Clear Older Downloads"))
            }
            row(
                title: "Clear Every Download",
                detail: Text("Deletes every download Homebrew keeps, even for the latest versions, as well as what Clean Up deletes. The downloads of what is installed now stay."),
                systemImage: "tray.full",
                command: .clearEveryDownload
            ) {
                Button("Clear") { confirming = .clearEveryDownload }
                    .accessibilityLabel(Text("Clear Every Download"))
            }
            row(
                title: "Repair Taps",
                detail: Text("Adds the missing links to the manual pages and shell completions of your taps, and follows a tap whose main branch was renamed. It deletes nothing."),
                systemImage: "wrench.adjustable",
                command: .repairTaps
            ) {
                Button("Repair") { confirming = .repairTaps }
            }
            row(
                title: "Check Health",
                detail: Text(Self.healthNote),
                systemImage: "stethoscope",
                command: .health
            ) {
                Button("Check") { start(.health) }
            }
            row(
                title: "Scan for Vulnerabilities",
                detail: Text("Checks the installed formulae against the OSV.dev list of known vulnerabilities. Homebrew sends the source and version of each one to api.osv.dev, and only when you click Scan. Casks aren’t covered."),
                systemImage: "shield",
                command: .vulnerabilities
            ) {
                if homebrew.installation?.checksVulnerabilities == true {
                    Button("Scan") { start(.vulnerabilities) }
                } else if homebrew.installation != nil {
                    Text("Needs Homebrew 6.0.11 or later")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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
                    Label("Homebrew found no known vulnerabilities.", systemImage: "checkmark.circle")
                        .labelStyle(.inline)
                        .foregroundStyle(.secondary)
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
                if !report.skipped.isEmpty {
                    Text("Homebrew skipped ^[\(report.skipped.count) installed package](inflect: true) with no source to check against.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !report.checkedTheCurrentFormula.isEmpty {
                    Text("For ^[\(report.checkedTheCurrentFormula.count) formula](inflect: true), Homebrew can’t tell which source the installed version came from, so it checked the current formula instead: \(RemovalFailureAlert.listedFormulae(report.checkedTheCurrentFormula)).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !report.caveats.isEmpty {
                    Text(verbatim: report.caveats)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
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
        package.upgradeNeedsAnAdministrator && !everyChangeGoesThere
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

    private func count(of kind: HomebrewPackage.Kind) -> Text {
        guard let count = homebrew.count(of: kind) else {
            return Text(verbatim: String(localized: "Unknown (Homebrew count)", defaultValue: "Unknown"))
        }
        return Text(count, format: .number).monospacedDigit()
    }

    @ViewBuilder
    private var empty: some View {
        if let failure = homebrew.couldNotRead {
            Section {
                Notice(
                    title: Text("Homebrew didn’t say what is installed"),
                    detail: failure.output.map {
                        Text(verbatim: FixedSentence.translated($0.trimmingCharacters(in: .whitespacesAndNewlines)))
                    },
                    kind: .note
                ) {}
                .listRowSeparator(.hidden)
            }
        } else if homebrew.packages?.isEmpty == true {
            Section {
                Text("Nothing is installed with Homebrew yet. Tools and apps you install with it will appear here.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Packages

    @ViewBuilder
    private func updates(_ outdated: [HomebrewPackage]) -> some View {
        if !outdated.isEmpty {
            Section {
                ForEach(outdated) { package in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: package.name)
                                .lineLimit(1)
                            if let installed = package.installedVersion, let latest = package.latestVersion {
                                Text(verbatim: "\(installed) → \(latest)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        Spacer(minLength: 4)
                        if package.isPinned {
                            Badge(title: Text("Pinned"), systemImage: "pin")
                        } else if homebrew.isExcluded(package) {
                            Badge(title: Text("Excluded in Settings"), systemImage: "hand.raised.fill")
                        } else if Self.saysItNeedsTerminal(
                            package, everyChangeGoesThere: homebrew.leavesChangesToTerminal
                        ) {
                            Badge(title: Text("Needs Terminal"), systemImage: "terminal")
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(HomebrewRow.package(package.id))
                }
                .listRows()
            } header: {
                SectionHeaderLine {
                    heading("Updates Available", Self.updatesNote)
                } actions: {
                    BusyShown(isBusy: homebrew.commandHomebrewRuns == .upgradeAll) { isShown in
                        if isShown {
                            ProgressView().controlSize(.small).transition(.opacity)
                        }
                    }
                    .motion(.step, .movement, value: homebrew.commandHomebrewRuns == .upgradeAll)
                    Button { isConfirmingUpgradeAll = true } label: {
                        Text("Upgrade All")
                            .minimumTarget()
                    }
                        .buttonStyle(.borderless)
                        .disabled(
                            homebrew.upgradable.isEmpty || isBusy || homebrew.quittingToUpgrade.isWaiting
                                || !homebrew.mayChange
                                || homebrew.upgradable.contains { $0.kind == .cask } && !library.knowsHomebrewsApps
                        )
                }
            }
        }
    }

    @ViewBuilder
    private func alreadyGone(_ casks: [HomebrewPackage]) -> some View {
        if !casks.isEmpty {
            Section {
                RemovalsHeldBanner()
                ForEach(casks) { cask in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: cask.name)
                            .lineLimit(1)
                        Text(verbatim: cask.installedVersion ?? "")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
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
                    BusyShown(isBusy: !homebrew.casksBeingForgotten.isEmpty) { isShown in
                        if isShown {
                            ProgressView().controlSize(.small).transition(.opacity)
                        }
                    }
                    .motion(.step, .movement, value: homebrew.casksBeingForgotten.isEmpty)
                    Button { casksToForget = casks } label: {
                        Text("Forget All")
                            .minimumTarget()
                    }
                        .buttonStyle(.borderless)
                        .disabled(
                            isBusy || !history.mayMove || !homebrew.mayChange || homebrew.forgettable(casks).isEmpty
                        )
                        .help(Text(verbatim: history.holdingReason?.explanation ?? ""))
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
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: package.name)
                            .lineLimit(1)
                        package.retirement?.caption(now: .now)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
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
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: package.name)
                                .lineLimit(1)
                            Text(verbatim: package.installedVersion ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        if package.waitsForAnUpgrade {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(.blue)
                                .accessibilityLabel(Text("Update available"))
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(HomebrewRow.package(package.id))
                }
            } header: {
                title
            }
        }
    }

    // MARK: - Pieces

    private func row(
        title: LocalizedStringResource,
        detail: Text,
        systemImage: String,
        command: HomebrewLibrary.Command,
        @ViewBuilder trailing: () -> some View
    ) -> some View {
        HStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Label { Text(title) } icon: { Image(systemName: systemImage) }
                InfoNote(name: String(localized: title), detail: detail)
            }
            Spacer(minLength: 8)
            BusyShown(isBusy: homebrew.commandHomebrewRuns == command) { isShown in
                if isShown {
                    ProgressView().controlSize(.small).transition(.opacity)
                }
            }
            .motion(.step, .movement, value: homebrew.commandHomebrewRuns == command)
            // Only the controls are disabled while Homebrew is busy, so the info note can still be opened.
            trailing()
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isBusy || !command.onlyLooks && !homebrew.mayChange)
        }
        .padding(.vertical, 1)
        .listRows()
    }

    private func start(_ command: HomebrewLibrary.Command) {
        Task { await homebrew.run(command) }
    }

    private func upgradeAll() {
        let quit = QuitBeforeHomebrew(homebrew.upgradableNow, library: library)
        homebrew.quittingToUpgrade.check(quit.processes) {
            Task { await homebrew.run(.upgradeAll, reopening: quit.reopen) }
        }
    }

    private var isBusy: Bool {
        homebrew.runningCommand != nil || homebrew.isForgetting || homebrew.isScanning
    }

    /// The packages for the Formulae and Casks sections. Outdated and retired packages, and casks whose apps are
    /// gone, have their own sections above, so they are left out here, except during a search, which hides those
    /// sections.
    private var listed: [HomebrewPackage] {
        guard searchText.isEmpty else { return filteredPackages }
        return (homebrew.packages ?? []).filter {
            !$0.waitsForAnUpgrade && $0.retirement == nil && !$0.isMissingWhatItInstalled
        }
    }

    /// The page's shape: whether it shows Homebrew's own sections, then the packages deprecated or disabled, the
    /// updates, each whether it says its versions and has a badge, and the formulae and casks, each whether it waits
    /// for an upgrade.
    private var skeletonShape: [[Int]] {
        let packages = homebrew.packages ?? []
        let showsHomebrew = homebrew.isInstalled && !homebrew.needsDefinitions
        return [
            showsHomebrew ? [0] : [],
            showsHomebrew ? homebrew.retired.map { _ in 0 } : [],
            showsHomebrew ? homebrew.outdated.map { package in
                (package.installedVersion != nil && package.latestVersion != nil ? HomebrewSkeleton.hasVersions : 0)
                    | (package.isPinned || homebrew.isExcluded(package)
                        || Self.saysItNeedsTerminal(package, everyChangeGoesThere: homebrew.leavesChangesToTerminal)
                        ? HomebrewSkeleton.hasBadge : 0)
            } : [],
            packages.filter { $0.kind == .formula }.map { $0.waitsForAnUpgrade ? HomebrewSkeleton.waits : 0 },
            packages.filter { $0.kind == .cask }.map { $0.waitsForAnUpgrade ? HomebrewSkeleton.waits : 0 },
            // A note for each of Homebrew's own settings that changes how Peel runs it.
            showsHomebrew ? [
                homebrew.overrides.isEmpty ? nil : 0, homebrew.leavesChangesToTerminal ? 0 : nil,
                homebrew.unreadSettingsFile == nil ? nil : 0,
            ].compactMap(\.self) : [],
        ]
    }

    private func phase(_ shown: [HomebrewPackage]) -> ScanPhase {
        if !homebrew.isInstalled { return .message }
        // With no local package definitions and no packages read, every section is hidden, so the page shows a
        // message, or a spinner while the update runs.
        if homebrew.needsDefinitions, homebrew.packages?.isEmpty != false {
            return homebrew.runningCommand == nil ? .message : .scanning(.homebrewUpdate)
        }
        if homebrew.packages == nil { return homebrew.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        if shown.isEmpty, !searchText.isEmpty { return .message }
        return .content
    }

    @ViewBuilder
    private func placeholder(_ shown: [HomebrewPackage]) -> some View {
        if let chosen = homebrew.unrunnableChoice {
            ContentUnavailableView {
                Label("Peel Can’t Run the `brew` You Chose", systemImage: "mug")
            } description: {
                VStack(spacing: 6) {
                    if let brew = chosen.brew {
                        Text("Peel runs only the `brew` you chose in Settings, \(brew.abbreviatedPath), and that one can’t be run now.")
                    }
                    chosen.refusal.explanation
                }
            } actions: {
                Button("Open Peel Settings") { SettingsPane.general.open(with: openSettings) }
            }
        } else if let refused = homebrew.refusedBrew {
            ContentUnavailableView {
                Label("Peel Doesn’t Run This Homebrew", systemImage: "mug")
            } description: {
                VStack(spacing: 6) {
                    if let brew = refused.brew {
                        Text("Homebrew’s `brew` is in \(brew.abbreviatedPath), and Peel doesn’t run it.")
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
                    CopyButton(text: command)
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
            if !result.succeeded, Homebrew.askedForAPassword(in: result.output) {
                Text("If the command needs your password, run it in Terminal.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                (result.output.isEmpty ? Text("No output.") : Text(verbatim: FixedSentence.translated(result.output)))
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 160, maxHeight: 320)
            HStack {
                Spacer()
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
}

/// Homebrew while its first scan runs: its own sections and its maintenance, with each button a shape, where they
/// showed last time, then the packages deprecated or disabled, the updates, and the formulae and casks.
/// Why this account can't change Homebrew, and the step that lets it.
private struct CantChangeNotice: View {
    let reason: HomebrewLibrary.CantChange

    var body: some View {
        // The step ends in the command to copy, so it stays on the page.
        Notice(
            title: Text(reason.noteTitle), detail: Text(reason.detail), kind: .note, step: reason.step.map { Text($0) }
        ) {
            if let command = reason.command {
                CopyButton(text: command)
            }
        }
        .padding(.vertical, 6)
        .listRowSeparator(.hidden)
    }
}

private struct HomebrewSkeleton: View {
    static let hasVersions = 1
    static let hasBadge = 2
    static let waits = 1
    /// Why this account can't change Homebrew, which Peel knows before it reads the packages.
    let cantChange: HomebrewLibrary.CantChange?

    private typealias Action = (title: LocalizedStringResource, symbol: String, button: LocalizedStringResource)

    private static let maintenance: [Action] = [
        ("Update Homebrew", "arrow.triangle.2.circlepath", "Update"),
        ("Clean Up", "sparkles", "Clean Up"),
        ("Clear Older Downloads", "clock.arrow.trianglehead.counterclockwise.rotate.90", "Clear"),
        ("Clear Every Download", "tray.full", "Clear"),
        ("Repair Taps", "wrench.adjustable", "Repair"),
        ("Check Health", "stethoscope", "Check"),
        ("Scan for Vulnerabilities", "shield", "Scan"),
    ]

    var body: some View {
        let showsHomebrew = !SkeletonShapes.part(0, of: .homebrew, fresh: [0]).isEmpty
        let retired = SkeletonShapes.part(1, of: .homebrew, fresh: [])
        let updates = SkeletonShapes.part(2, of: .homebrew, fresh: [])
        let formulae = SkeletonShapes.part(3, of: .homebrew, fresh: Array(repeating: 0, count: 8))
        let casks = SkeletonShapes.part(4, of: .homebrew, fresh: Array(repeating: 0, count: 6))
        let settingsNotes = SkeletonShapes.part(5, of: .homebrew, fresh: [])
        SkeletonList {
            if showsHomebrew {
                if let cantChange {
                    CantChangeNotice(reason: cantChange)
                }
                Section {
                    ForEach(["Version", "Location", "Formulae", "Casks"] as [LocalizedStringResource], id: \.key) { label in
                        LabeledContent {
                            SkeletonText(label.key == "Location" ? "/opt/homebrew" : "7.0.18")
                                .font(.callout.monospaced())
                        } label: {
                            SkeletonText(String(localized: label))
                        }
                        .listRows(lineAbove: label.key != "Version" || cantChange != nil)
                    }
                } header: {
                    heading("Homebrew", HomebrewList.aboutHomebrew)
                }
                ForEach(settingsNotes) { _ in
                    Section {
                        SkeletonNotice(kind: SkeletonNotice.kind(buttons: 0, isPadded: false))
                    }
                }
                Section {
                    ForEach(Self.maintenance, id: \.symbol) { action in
                        HStack(spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Label {
                                    SkeletonText(String(localized: action.title))
                                } icon: {
                                    Image(systemName: action.symbol)
                                        .drawnInSkeleton(cornerRadius: 4)
                                }
                                InfoNote(name: String(localized: action.title), detail: Text(verbatim: ""))
                            }
                            Spacer(minLength: 8)
                            Button {} label: {
                                Text(action.button)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .drawnInSkeleton(cornerRadius: .infinity)
                        }
                        .padding(.vertical, 1)
                        .listRows()
                    }
                } header: {
                    heading("Maintenance", HomebrewList.maintenanceNote)
                }
                if !retired.isEmpty {
                    Section {
                        ForEach(retired) { row in
                            VStack(alignment: .leading, spacing: 1) {
                                SkeletonText(SkeletonWords.name(row.id))
                                    .lineLimit(1)
                                SkeletonText("Deprecated")
                                    .font(.caption)
                            }
                            .padding(.vertical, 2)
                        }
                        .listRows()
                    } header: {
                        SectionHeaderLine {
                            heading("Deprecated or Disabled", HomebrewList.retiredNote)
                        } actions: {}
                    }
                }
                if !updates.isEmpty {
                    Section {
                        ForEach(updates) { row in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    SkeletonText(SkeletonWords.name(row.id))
                                        .lineLimit(1)
                                    if row.kind & Self.hasVersions != 0 {
                                        SkeletonText("3.1.1 → 3.1.2")
                                            .font(.caption)
                                    }
                                }
                                Spacer(minLength: 4)
                                if row.kind & Self.hasBadge != 0 {
                                    Badge(title: Text("Pinned"), systemImage: "pin")
                                        .drawnInSkeleton(cornerRadius: .infinity)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .listRows()
                    } header: {
                        SectionHeaderLine {
                            heading("Updates Available", HomebrewList.updatesNote)
                        } actions: {
                            SkeletonText(String(localized: "Upgrade All"))
                                .minimumTarget()
                        }
                    }
                }
            }
            packages("Formulae", formulae, opensTheList: !showsHomebrew)
            packages("Casks", casks, opensTheList: !showsHomebrew && formulae.isEmpty)
        }
        .scrollBarBelowSectionHeaders(true)
    }

    @ViewBuilder
    private func packages(_ title: LocalizedStringResource, _ rows: [SkeletonRow], opensTheList: Bool) -> some View {
        if !rows.isEmpty {
            Section {
                SectionRows(data: rows, opensTheList: opensTheList) { row in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            SkeletonText(SkeletonWords.name(row.id))
                                .lineLimit(1)
                            SkeletonText("7.0.18")
                                .font(.caption)
                        }
                        Spacer(minLength: 4)
                        if row.kind & Self.waits != 0 {
                            Image(systemName: "arrow.down.circle.fill")
                                .drawnInSkeleton(cornerRadius: .infinity)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                SkeletonText(String(localized: title))
            }
        }
    }
}
