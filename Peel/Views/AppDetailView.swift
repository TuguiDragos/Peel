import PeelCore
import SwiftUI

struct AppDetailView: View {
    static let recommendedNote: LocalizedStringResource = "Everything selected here goes to the Trash together. History can put it back while it is in the Trash."
    static let reviewNote: LocalizedStringResource = "Peel is less sure about these, another app uses them too, or a row says why Peel held it back. Nothing here is selected for you."
    static let removesItselfNote: LocalizedStringResource = "Remove Peel, in Settings > General, also removes its helper and login item, which a move from here would leave behind."

    static func webAppNote(_ browser: String) -> LocalizedStringResource {
        "Moving it to the Trash takes away only this shortcut, and the app stays in \(browser). To remove the app itself, uninstall it in \(browser)."
    }

    @Environment(AppLibrary.self) private var library
    @Environment(HelperModel.self) private var helper
    @Environment(HomeModel.self) private var home
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(HomebrewLibrary.self) private var homebrew
    @State private var plan: RemovalPlan
    @State private var quitting = QuitBeforeRemoving()
    @Environment(RemovalOutcome.self) private var outcome
    @State private var progress = MoveProgress()
    @State private var isConfirmingPrivacyReset = false
    @State private var isConfirmingUpgrade = false
    /// Counts the upgrades confirmed, which the header starts: the question sits on the page, not in its list.
    @State private var upgradesConfirmed = 0
    @State private var moreAboutOpen: Set<MoreAboutSection.Row> = []
    /// The result of the last privacy reset started from the More menu, shown under the buttons.
    @State private var privacyReset: PrivacyReset.Result?
    @State private var upgradeOutput: HomebrewLibrary.CommandResult?
    @Environment(\.openSettings) private var openSettings
    @State private var isShowingReset = false
    @State private var receiptToForget: PackageReceipt?
    @State private var isForgettingReceipt = false
    /// The row the keyboard stands on, which the arrow keys move and Space checks.
    @State private var keyboardRow: URL?
    @State private var resetChangedFiles = false

    init(app: InstalledApp, choicesByHand: ChoicesByHand) {
        self.init(plan: RemovalPlan(app: app, choicesByHand: choicesByHand))
    }

    init(plan: RemovalPlan) {
        _plan = State(initialValue: plan)
    }

    var body: some View {
        page
        .uninstallQuestion(plan.question, content: questionContent) { request in
            Task { await remove(request) }
        }
        .confirmationDialog(Text("Reset privacy permissions for \(plan.app.name)?"), isPresented: $isConfirmingPrivacyReset) {
            Button("Reset", role: .destructive) {
                guard plan.mayResetPrivacy else { return }
                Task { privacyReset = await plan.resetPrivacy() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("macOS forgets what \(plan.app.name) was allowed to access, such as the camera, the microphone, or your files, and the app asks you again the next time it needs them. History can’t undo this.")
        }
        .onChange(of: plan.mayResetPrivacy) { _, may in
            if !may { isConfirmingPrivacyReset = false }
        }
        .confirmationDialog(Text("Upgrade \(plan.app.name)?"), isPresented: $isConfirmingUpgrade) {
            Button("Upgrade") { upgradesConfirmed += 1 }
            Button("Cancel", role: .cancel) {}
        } message: {
            HomebrewUpgradeWarning.text(deletesAnApp: true, on: .appPage)
        }
        .alert(quitTitle, isPresented: Bindable(quitting).isAsking) {
            Button("Quit \(plan.app.name)") { quitting.quit() }
            Button("Cancel", role: .cancel) { quitting.giveUp() }
        } message: {
            Text(verbatim: quitting.names)
        }
        .forceQuitOffer(quitting)
        .selectCommandsOfApps(
            list: plan.selectableRows(recommendedRows + plan.needsReview.map(\.url)),
            place: Text(verbatim: plan.app.name), selection: plan
        )
        .onDisappear { quitting.giveUp() }
        .sheet(isPresented: $isShowingReset, onDismiss: {
            guard resetChangedFiles else { return }
            resetChangedFiles = false
            Task { await rescan() }
        }) {
            ResetSheet(app: plan.app, changedFiles: $resetChangedFiles)
        }
        .sheet(item: $upgradeOutput) { result in
            HomebrewOutputView(result: result)
        }
        // On the page, never in the List: a question attached to rows the List hasn't built yet doesn't show.
        .forgetReceiptDialog(for: $receiptToForget, forget: forgetReceipt)
        // Keyed to what Homebrew knows: evidence that arrives after the page opened is a reason to look again.
        .task(id: [homebrew.evidenceRevision, homebrew.hasLookedForEvidence ? 1 : 0]) {
            // As Peel starts, the page waits until Homebrew was asked what it installed, or it would say one total
            // and then another.
            guard homebrew.hasLookedForEvidence else { return }
            // Arrowing down the list puts a page on screen for every row passed. The wait means a row left
            // this quickly never starts its scan.
            try? await Task.sleep(for: .milliseconds(150))
            // A scan stopped with nothing found waits for Scan Again, whatever arrives meanwhile.
            guard !Task.isCancelled, !(plan.scan == nil && plan.scanRun.wasStopped) else { return }
            await rescan()
        }
        .rescanOnExclusionChange(scannedUnder: plan.exclusionsRevision) { await rescan() }
        .rescanAfterPutBack(.applications) { await rescan() }
        // A system extension is turned on and off in System Settings, so the page asks again when Peel comes back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await plan.followSystemExtensions() }
        }
        .onChange(of: helper.canAct) { _, canAct in
            plan.follow(canUseHelper: canAct)
        }
        .onChange(of: plan.selectedURLs) { _, selected in
            plan.question.selectionChanged(to: selected)
        }
        .onChange(of: plan.question.isAsking) {
            if plan.question.hasWaitingScan {
                Task { await rescan() }
            }
        }
    }

    private var phase: ScanPhase {
        if plan.scan != nil { return .content }
        return plan.scanRun.wasStopped ? .stopped : .scanning(.walk)
    }

    private var page: some View {
        let isOnlyToRead = Self.isOnlyToRead(plan)
        return List(selection: $keyboardRow) {
            AppPageHeader(
                plan: plan,
                privacyReset: privacyReset,
                isShowingReset: $isShowingReset,
                isConfirmingPrivacyReset: $isConfirmingPrivacyReset,
                isConfirmingUpgrade: $isConfirmingUpgrade,
                upgradesConfirmed: upgradesConfirmed,
                upgradeOutput: $upgradeOutput,
                receiptToForget: $receiptToForget,
                isForgettingReceipt: isForgettingReceipt,
                isRemoving: plan.isRemoving || quitting.isWaiting,
                hadItsWholeTotal: SkeletonShapes.hadItsWholeTotal(4, of: AppPageSkeleton.pages(of: plan.app))
            )
            .listRowSeparator(.hidden)

            RemovalsHeldBanner()
            if plan.isExcluded {
                Notice(
                    title: Text(Self.excludedTitle),
                    detail: Text("Peel leaves it and its files alone. Change that in Settings."),
                    kind: .note
                ) {
                    Button("Open Peel Settings") { SettingsPane.exclusions.open(with: openSettings) }
                }
                .listRowSeparator(.hidden)
            }
            if plan.removedElsewhere == .byRemovePeel {
                Notice(
                    title: Text(Self.removesItselfTitle),
                    detail: Text(Self.removesItselfNote),
                    kind: .note
                ) {
                    Button("Open Peel Settings") { SettingsPane.general.open(with: openSettings) }
                }
                .listRowSeparator(.hidden)
            }
            if case .byItsMaker(let uninstaller) = plan.removedElsewhere {
                MakersUninstallerNotice(app: plan.app.name, uninstaller: uninstaller)
            }
            if case .byYourOrganization(let agent) = plan.removedElsewhere {
                ManagedAgentNotice(agent: agent)
                    .listRowSeparator(.hidden)
            }
            if let discontinued = DiscontinuedApp.of(plan.app) {
                Notice(
                    title: Text("\(discontinued.maker) recommends uninstalling \(plan.app.name)"),
                    detail: Text("It has known security flaws, and \(discontinued.maker) no longer updates it."),
                    kind: .caution
                ) {
                    Link("Advisory from \(discontinued.maker)", destination: discontinued.advisory)
                }
                .listRowSeparator(.hidden)
            }
            if case .byFinder(let extensions) = plan.removedElsewhere {
                SystemExtensionNotice(app: plan.app, extensions: extensions)
                    .listRowSeparator(.hidden)
            }
            if case .onceItsSystemExtensionsAreOff(let extensions) = plan.removedElsewhere {
                SystemExtensionInsideNotice(app: plan.app, extensions: extensions)
                    .listRowSeparator(.hidden)
            }
            if case .browser(let identifier) = plan.app.webApp {
                let browser = library.name(forReference: identifier)
                Notice(
                    title: Text("A web app of \(browser)"),
                    detail: Text(Self.webAppNote(browser)),
                    kind: .note
                ) {}
                .listRowSeparator(.hidden)
            }
            if let change = plan.app.bundleIdentifier.flatMap({ library.teamChanges[$0] }) {
                Notice(
                    title: change.current.isEmpty ? Text("No developer signs this app anymore") : Text("This app is signed by someone else now"),
                    detail: Text(verbatim: change.explanation(named: library.developer(of: plan.app))),
                    kind: .caution,
                    systemImage: "exclamationmark.shield.fill"
                ) {
                    Button("Got It") { Task { await library.acknowledgeTeamChange(for: plan.app) } }
                }
                .listRowSeparator(.hidden)
            }
            ScanResults(skeleton: { AppPageSkeleton.Rows(knowing: skeletonFacts) }) {
                if let scan = plan.scan {
                    if !isOnlyToRead {
                        UnreadableFoldersNotice(
                            folders: scan.unreadableLocations.map(\.url), needsFullDiskAccess: scan.needsFullDiskAccess
                        )
                    }
                    SkippedFolderNotices(
                        crowded: scan.crowdedFoldersOfTheApp, cutShort: scan.cutShortLocations.map(\.url), subject: .app
                    )
                    if !helper.canAct, let use = plan.helperUse {
                        switch use {
                        case .moving(let rows): HelperRequiredBanner(need: .moving(rows))
                        case .forgettingAReceipt: HelperRequiredBanner(need: .forgettingThisReceipt)
                        }
                    }

                    Group {
                        CommandsToRunSection(commands: commands(moving: plan.selectedURLs))
                        if isOnlyToRead {
                            foundSection
                        } else {
                            recommendedSection
                            reviewSection
                        }
                        MoreAboutSection(
                            app: plan.app,
                            files: DefaultApps.handOvers(plan.defaultRoles, of: .fileKind),
                            links: DefaultApps.handOvers(plan.defaultRoles, of: .link),
                            receipts: plan.packageReceipts,
                            filesOutside: plan.filesOutside,
                            open: $moreAboutOpen
                        )
                    }
                    .dimmed(whileRescanning: plan.scanRun)
                    .dimmedWhileBusy(plan.isRemoving)
                    .rests(while: plan.isRemoving)
                }
            }
        }
        .scrollBarBelowSectionHeaders()
        .onKeyPress(.space) { plan.takesSpace(on: keyboardRow, among: plan.selectable) ? .handled : .ignored }
        .scanState(keepingHeader: phase, scan: plan.scanRun) {
            EmptyView()
        } skeleton: {
            AppPageSkeleton(knowing: skeletonFacts)
        }
        .remembersSkeletonShape(of: AppPageSkeleton.page(of: plan.app), kind: AppPageSkeleton.page) { skeletonShape }
        .announcesScan(
            plan.isScanning,
            found: plan.total.spoken,
            couldNotLook: whyNothingMoves,
            wasStopped: plan.scanRun.wasStopped
        )
        .edgeBar(.bottom) {
            if plan.scan != nil, !isOnlyToRead {
                let selected = plan.request.total
                RemovalBar(
                    selectedSize: selected.known,
                    isSelectionMeasured: selected.isComplete,
                    hasSelection: !plan.selectedURLs.isEmpty,
                    isScanning: isBusy,
                    scan: plan.scanRun,
                    isEnabled: !plan.selectedURLs.isEmpty && !plan.isRemoving && !quitting.isWaiting,
                    onRemove: { requestRemoval() },
                    progress: progress,
                    waitingToQuit: quitting.isWaiting ? quitting.names : nil
                )
            } else if phase.work != nil, !plan.willOnlyBeRead {
                FloatingBarRoom()
            }
        }
        .navigationTitle(plan.app.name)
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem {
                RescanButton(isDisabled: plan.isRemoving, scan: plan.scanRun) {
                    await plan.refresh(
                        installedApps: library.apps,
                        canUseHelper: helper.canAct,
                        casks: homebrew.caskEvidence,
                        receipts: homebrew.receipts
                    )
                    // In a task of its own, so the page isn't dimmed during the update check, which can take
                    // half a minute. The badge in the header shows that the check is running.
                    let app = plan.app
                    Task { await library.checkForUpdates([app], force: true) }
                }
            }
        }
    }

    /// The page's shape, as its skeleton keeps it: the notices over its tables that come from its scan, the rows of
    /// its first table and of Review Before Removing, and the rows of More About.
    private var skeletonShape: [[Int]]? {
        guard let scan = plan.scan else { return nil }
        let isOnlyToRead = Self.isOnlyToRead(plan)
        let notices = SkeletonNotice.kinds(
            unread: isOnlyToRead ? [] : scan.unreadableLocations.map(\.url),
            needsFullDiskAccess: scan.needsFullDiskAccess, crowded: scan.crowdedFoldersOfTheApp.count,
            cutShort: scan.cutShortLocations.count
        )
        let kinds = { (leftovers: [Leftover]) in
            leftovers.map { row(for: $0, isReadOnly: isOnlyToRead).skeletonKind }
        }
        let files = [appRow(isReadOnly: isOnlyToRead).skeletonKind] + kinds(plan.recommended)
        let review = kinds(plan.needsReview)
        let moreAbout = MoreAboutSection.rows(
            files: DefaultApps.handOvers(plan.defaultRoles, of: .fileKind),
            links: DefaultApps.handOvers(plan.defaultRoles, of: .link),
            receipts: plan.packageReceipts
        )
        return (isOnlyToRead ? [notices, files + review, []] : [notices, files, review])
            + SkeletonShapes.counted([moreAbout]) + [SkeletonShapes.total(plan.total)]
    }

    /// What the page's skeleton knows before the scan, from the app itself.
    private var skeletonFacts: AppPageSkeleton.Facts {
        let readsOnly = plan.willOnlyBeRead
        return AppPageSkeleton.Facts(
            pages: AppPageSkeleton.pages(of: plan.app),
            readsOnly: readsOnly,
            needsHelper: !readsOnly && !helper.canAct && FileAccess.requiresPrivilegesToRemove(plan.app.url),
            // The commands the app's own files name; Homebrew's record of the app usually goes with it.
            commands: makersCommands ?? (readsOnly ? [] : CommandToRun.of(
                plan.app, first: CommandToRunFirst.of(plan.app), leftInTheSystem: LeftInTheSystem.of(plan.app),
                cask: nil, brew: homebrew.wordForTerminal, isAdministrator: helper.isAdministrator
            ))
        )
    }

    /// True once the scan is in and a click can select none of the page's rows: the page is then a list to read.
    static func isOnlyToRead(_ plan: RemovalPlan) -> Bool {
        plan.scan != nil && plan.selectableRows(
            [plan.app.url] + plan.recommended.map(\.url) + plan.needsReview.map(\.url)
        ).selectable.isEmpty
    }

    private var foundSection: some View {
        let leftovers = plan.recommended + plan.needsReview
        return FoundOnThisMacSection(count: 1 + leftovers.count, size: plan.foundSize) {
            RemovalColumnHeaders()
            appRow(isReadOnly: true)
                .tag(plan.app.url)
                .listRowSeparator(.hidden)
            ForEach(leftovers) { leftover in
                row(for: leftover, isReadOnly: true)
            }
            .listRowSeparator(.hidden)
        }
    }

    private func appRow(isReadOnly: Bool = false) -> RemovalRow {
        RemovalRow(
            url: plan.app.url,
            insideListed: plan.itemsInsideOthers.holder(of: plan.app.url)?.abbreviatedPath,
            icon: .file(plan.app.url),
            detail: "The app itself. Everything under it is what Peel found for this app elsewhere on this Mac.",
            kind: "Application",
            warning: appWarning,
            size: plan.appSize,
            isMeasured: plan.isAppMeasured,
            isLocked: plan.appRequiresPrivileges && !helper.canAct,
            isExcluded: plan.isExcluded,
            isLeftAlone: plan.app.isSystemProtected || plan.app.enclosingPackage != nil || plan.isAppBeyondTheHelper
                || plan.isAppOnAReadOnlyDisk || plan.isAppInTheTrash || plan.removedElsewhere != nil,
            appIdentifier: plan.app.bundleIdentifier,
            isReadOnly: isReadOnly,
            selection: plan, isSelected: plan.isSelected(plan.app.url)
        )
    }

    private var recommendedSection: some View {
        Section {
            RemovalColumnHeaders()
            appRow()
                .tag(plan.app.url)
                .listRowSeparator(.hidden)
            ForEach(plan.recommended) { leftover in
                row(for: leftover)
            }
            .listRowSeparator(.hidden)
        } header: {
            let table = Self.firstTable(appStays: plan.appStays)
            sectionHeader(
                heading(table.title, table.note),
                movable: plan.recommendedMovable,
                list: plan.selectableRows(recommendedRows),
                place: Text(table.title)
            )
        }
    }

    /// The title and note of the table that holds the app and its own files. While the app stays, nothing there is
    /// recommended.
    static func firstTable(appStays: Bool) -> (title: LocalizedStringResource, note: LocalizedStringResource) {
        appStays
            ? ("Found with the App", "The app stays on this Mac, so these files are not leftovers, and Peel recommends none of them.")
            : ("Recommended", recommendedNote)
    }

    private var recommendedRows: [URL] {
        [plan.app.url] + plan.recommended.map(\.url)
    }

    @ViewBuilder
    private var reviewSection: some View {
        if !plan.needsReview.isEmpty {
            Section {
                RemovalColumnHeaders()
                ForEach(plan.needsReview) { leftover in
                    row(for: leftover)
                }
                .listRowSeparator(.hidden)
            } header: {
                sectionHeader(
                    heading("Review Before Removing", Self.reviewNote),
                    movable: plan.reviewMovable,
                    list: plan.selectableRows(plan.needsReview.map(\.url)),
                    place: Text("Review Before Removing")
                )
            }
        }
    }

    private static let excludedTitle: LocalizedStringResource = "This app is excluded"
    private static let removesItselfTitle: LocalizedStringResource = "Peel removes itself in Settings"

    /// What VoiceOver hears when the scan ends with nothing here to move: the title of the page's own note, as on
    /// every other page, since the app and its files are still listed.
    private var whyNothingMoves: LocalizedStringResource {
        if plan.isExcluded { return Self.excludedTitle }
        switch plan.removedElsewhere {
        case .byRemovePeel?: return Self.removesItselfTitle
        case .byItsMaker(let uninstaller)?:
            return MakersUninstallerNotice.title(of: uninstaller, isForWhatIsLeft: false)
        case .byYourOrganization(let agent)?: return ManagedAgentNotice.title(of: agent)
        case .byFinder?: return SystemExtensionNotice.title
        case .onceItsSystemExtensionsAreOff(let extensions)?: return SystemExtensionInsideNotice.title(of: extensions)
        case nil: return "Nothing here can be moved. Each file’s note says why."
        }
    }

    private var appWarning: String? {
        if let removedElsewhere = plan.removedElsewhere {
            return String(localized: removedElsewhere.explanation)
        }
        if plan.app.isSystemProtected {
            return String(localized: "macOS keeps this app, so it stays where it is.")
        }
        if let package = plan.app.enclosingPackage {
            let name = AppInspector.displayName(of: package)
            return String(localized: "Part of \(name), so it stays where it is.")
        }
        if plan.isAppInTheTrash {
            return String(localized: Self.inTheTrash(plan.app, otherCopies: plan.otherCopies, stays: plan.appStays))
        }
        if plan.isAppOnAReadOnlyDisk {
            return String(localized: HoldBack.onAReadOnlyDisk.explanation)
        }
        return plan.isAppBeyondTheHelper ? String(localized: HoldBack.beyondTheHelper.explanation) : nil
    }

    /// What the row of an app already in the Trash says. Where uninstalling it in its place would reset its privacy
    /// permissions, as the uninstall question decides, it says how, since macOS resets them only for an app there.
    static func inTheTrash(_ app: InstalledApp?, otherCopies: [URL], stays: Bool) -> LocalizedStringResource {
        if let app, !stays, !PrivacyReset.apps(among: [app], moving: [app.url], copies: { _ in otherCopies }).isEmpty {
            "Already in the Trash. What it left behind can still go. To reset its privacy permissions, put the app back and uninstall it with Peel."
        } else {
            "Already in the Trash. What it left behind can still go."
        }
    }

    /// A section heading with, at its other end, how many of its items can move and their total size, so the
    /// user sees how much is about to move without adding up the rows.
    private func sectionHeader(
        _ title: some View, movable: (count: Int, size: SizeTotal), list: SelectableRows<URL>? = nil, place: Text? = nil
    ) -> some View {
        SectionHeaderLine {
            title
        } count: {
            Text("^[\(movable.count) item](inflect: true) · \(movable.size.text)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        } actions: {
            if let list, let place {
                SelectMenuOfApps(list: list, place: place, selection: plan)
            }
        }
    }

    /// A reset moves files to the Trash, and an exclusion changes what may be listed at all, so after either
    /// one the tables are out of date. A scan asked for while the question is up or a removal runs waits for them.
    private func rescan() async {
        guard plan.question.mayScan() else { return }
        await plan.refresh(
            installedApps: library.apps,
            canUseHelper: helper.canAct,
            casks: homebrew.caskEvidence,
            receipts: homebrew.receipts
        )
    }

    /// Forgets a receipt chosen from the More menu, then scans again, so the receipt leaves the page's lists.
    private func forgetReceipt(
        _ receipt: PackageReceipt, recording record: (TrashResult) async -> Void
    ) async -> TrashResult {
        isForgettingReceipt = true
        defer { isForgettingReceipt = false }
        let result = await QuitGuard.shared.run {
            let result = await PackageActions.forget(receipt, exclusions: ExclusionsStore.shared.exclusions)
            await record(result)
            return result
        }
        await rescan()
        return result
    }

    private func row(for leftover: Leftover, isReadOnly: Bool = false) -> RemovalRow {
        RemovalRow(
            url: leftover.url,
            insideListed: plan.itemsInsideOthers.holder(of: leftover.url)?.abbreviatedPath,
            icon: .symbol(leftover.kind.symbolName),
            detail: leftover.match.reason.title,
            kind: leftover.kind.title,
            warning: warning(for: leftover),
            size: leftover.size,
            isMeasured: leftover.isMeasured,
            isLocked: leftover.requiresPrivileges && !helper.canAct,
            isLeftAlone: leftover.match.heldBack?.cannotBeMoved == true || plan.removedElsewhere != nil,
            isReadOnly: isReadOnly,
            selection: plan, isSelected: plan.isSelected(leftover.url)
        )
    }

    /// What the row has to say for itself beyond the match: who else uses it, and why Peel left the checkmark off.
    private func warning(for leftover: Leftover) -> String? {
        var lines: [String] = []
        if plan.appStays, plan.removedElsewhere == nil, leftover.match.heldBack != .holdsAnExclusion {
            let isSelected = plan.isSelected(leftover.url)
            lines.append(plan.app.isSystemProtected && !isSelected
                ? String(localized: "Not selected: it belongs to an app macOS keeps, so it is in use.")
                : Leftover.staysNote(with: plan.app.name, isSelected: isSelected))
        }
        if leftover.match.isShared {
            let users = leftover.match.sharedWith.map(library.name(forReference:))
                + leftover.match.otherCopies.map(\.abbreviatedPath)
            lines.append(String(localized: "Also used by \(users.formatted(.list(type: .and)))."))
        }
        if let heldBack = leftover.match.heldBack {
            lines.append(String(localized: heldBack.explanation(
                mayNeedFullDiskAccess: home.fullDiskAccessMayBeMissing, keptInStepBy: leftover.syncedBy
            )))
        }
        if leftover.holdsDamagedSettings {
            lines.append(String(localized: "This settings file is damaged, so no app can read it."))
        }
        if let leadsTo = leftover.leadsTo {
            lines.append(Leftover.linkNote(leadingTo: leadsTo))
        }
        if leftover.isALoadedJob {
            lines.append(Leftover.loadedJobNote)
        }
        if let removedElsewhere = plan.removedElsewhere {
            lines.append(String(localized: removedElsewhere.explanation))
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n\n")
    }

    private var isBusy: Bool {
        plan.isScanning && plan.scan != nil
    }

    /// The app, when the removal resets its privacy permissions.
    private func resetting(_ request: RemovalRequest) -> [InstalledApp] {
        guard !request.urls.isEmpty, request.resetsPrivacy else { return [] }
        return PrivacyReset.apps(among: [plan.app], moving: request.urls) { _ in plan.otherCopies }
    }

    /// The content of the question. An option shows only where the question offers them and it acts on what moves.
    private func questionContent() -> UninstallQuestion.Content {
        let request = plan.question.request
        let urls = request?.urls ?? []
        let total = request?.total ?? SizeTotal([])
        let movesTheApp = urls.contains(plan.app.url)
        let offers = plan.question.offersOptions
        let resets = !PrivacyReset.apps(among: [plan.app], moving: urls) { _ in plan.otherCopies }.isEmpty
        let takesOutItsTile = plan.hasDockTile && (movesTheApp || plan.isAppInTheTrash && !urls.isEmpty)
        return UninstallQuestion.Content(
            words: movesTheApp
                ? UninstallQuestion.words(app: plan.app.name, files: urls.count - 1, total: total)
                : UninstallQuestion.words(items: urls.count, total: total),
            icon: movesTheApp ? IconCache.icon(for: plan.app.url) : nil,
            privacy: offers && resets ? Bindable(plan.question).resetsPrivacy : nil,
            dock: offers && takesOutItsTile ? Bindable(plan.question).removesFromTheDock : nil,
            notes: notes(moving: urls)
        )
    }

    /// What the person should know before `urls` move.
    private func notes(moving urls: Set<URL>) -> [Text] {
        var lines: [Text] = []
        if let uninstallsItself = plan.uninstallation?.uninstallsItself, urls.contains(uninstallsItself.app.url) {
            lines.append(uninstallsItself.warning)
        }
        if urls.contains(plan.app.url), let root = TrustedRoot.of(plan.app) {
            lines.append(Text("\(plan.app.name)’s root certificate stays trusted on this Mac after the app goes."))
            lines.append(root.step(in: plan.app.name))
        }
        if urls.contains(plan.app.url), let first = plan.uninstallation?.commandToRunFirst {
            lines.append(first.note(for: plan.app.name))
        }
        if urls.contains(plan.app.url), let left = plan.uninstallation?.leftInTheSystem {
            lines.append(left.whatStays(after: plan.app.name))
            lines.append(left.step)
            if AdministratorCommand.needsAnAdministrator(left.command, isAdministrator: helper.isAdministrator) {
                lines.append(AdministratorCommand.note)
            }
        }
        if urls.contains(plan.app.url), let cask = caskStillListing(after: urls) {
            lines.append(CommandToRun.takingOffHomebrewsList(cask, brew: homebrew.wordForTerminal).said)
        }
        if let leftEmpty = UninstallQuestion.leftEmpty(plan.uninstallation?.foldersLeftEmpty(by: urls) ?? []) {
            lines.append(Text(verbatim: leftEmpty))
        }
        return lines
    }

    /// The cask Homebrew keeps listing the app under once `urls` move, unless its record of the app is among them.
    private func caskStillListing(after urls: Set<URL>) -> HomebrewPackage? {
        let movesItsReceipt = plan.uninstallation?.scan.leftovers.contains {
            $0.kind == .homebrewReceipt && urls.contains($0.url)
        } == true
        return movesItsReceipt ? nil : library.cask(for: plan.app)
    }

    /// The commands the app's going leaves to the person, while the app is among `urls`.
    private func commands(moving urls: Set<URL>) -> [CommandToRun] {
        if let makersCommands { return makersCommands }
        guard urls.contains(plan.app.url) else { return [] }
        return CommandToRun.of(
            plan.app, first: plan.uninstallation?.commandToRunFirst,
            leftInTheSystem: plan.uninstallation?.leftInTheSystem, cask: caskStillListing(after: urls),
            brew: homebrew.wordForTerminal, isAdministrator: helper.isAdministrator,
            uninstallsItself: plan.uninstallation?.uninstallsItself
        )
    }

    /// What the uninstaller of the maker leaves in the system, for an app left to it, or nil for any other app.
    private var makersCommands: [CommandToRun]? {
        guard case .byItsMaker(let uninstaller) = plan.removedElsewhere else { return nil }
        return CommandToRun.of(plan.app, removedBy: uninstaller, isAdministrator: helper.isAdministrator)
    }

    private func requestRemoval(again: Bool = false) {
        plan.requestRemoval(quitting: quitting, again: again) { await rescan() } move: { request in
            await remove(request, unasked: true)
        }
    }

    /// Quitting the app before removing it, or only its files when it stays.
    private var quitTitle: Text {
        plan.selectedURLs.contains(plan.app.url)
            ? Text("Quit \(plan.app.name) before removing it.")
            : Text("Quit \(plan.app.name) before removing its files.")
    }

    /// One removal, from the privacy reset before the move to the scan after it, with the page busy throughout.
    /// An app opened since the press moves nothing, and quits first, as at the press.
    private func remove(_ request: RemovalRequest, unasked: Bool = false) async {
        let plan = plan
        defer { plan.question.finish() }
        guard await plan.processesToQuit().isEmpty else { return requestRemoval(again: true) }
        let result = await library.whileRemovingApps { await progress.run(toMove: request.urls.count) {
            await QuitGuard.shared.run {
                // The one step that goes before the move: `tccutil` only finds an app that is still in its place.
                let service = TrashService(exclusions: ExclusionsStore.shared.exclusions)
                let privacy = await PrivacyReset.reset(resetting(request), beforeMovingWith: service)
                let result = await history.moving(
                    tool: .applications, source: plan.app.name, sizes: request.sizes,
                    sharingStorage: request.sharingStorage
                ) {
                    await plan.move(request, using: service)
                }
                let movedTheApp = result.trashed.contains(where: { $0.originalURL == plan.app.url })
                await history.record(
                    result, tool: .applications, source: plan.app.name, sizes: request.sizes,
                    sharingStorage: request.sharingStorage, unasked: unasked && movedTheApp ? [plan.app.name] : []
                )
                let keptItsFiles = plan.uninstallation?.keptItsFiles(after: result, selection: request.urls) == true
                let left = plan.uninstallation?.leftForAnAdministrator(after: result) ?? []
                await LeftForAnAdministrator().record(left)
                var dockIcons: RemovalOutcome.DockIcons?
                if request.removesFromTheDock, movedTheApp || plan.isAppInTheTrash && !result.trashed.isEmpty {
                    let forgotten: Set<URL> = plan.isAppInTheTrash ? [plan.app.url] : []
                    let stayed = await DockTiles()
                        .takeOut([plan.app.url], foundAt: result.trashedAt, forgetting: forgotten)
                    dockIcons = RemovalOutcome.DockIcons(stayed) { _ in plan.app.name }
                }
                outcome.report(
                    result,
                    privacy: privacy,
                    keptTheirFiles: keptItsFiles ? [plan.app.name] : [],
                    startingFromTheTrash: result.startsFromTheTrash.contains(plan.app.url) ? [plan.app.name] : [],
                    leftForAnAdministrator: left.count,
                    shellReferences: await ShellReferences.find(naming: result.trashed.map(\.originalURL)),
                    dockIcons: dockIcons,
                    commandsLeft: commands(moving: Set(result.trashed.map(\.originalURL))).filter(\.isForAfterwards)
                        .map { RemovalOutcome.CommandLeft(app: $0.app, command: $0.command) }
                )
                if let state = await AppManagement.state(
                    after: result,
                    appBundles: [plan.app.url],
                    movedByTheHelper: plan.privilegedURLs
                ) {
                    home.record(appManagement: state, refusedApp: plan.app.name)
                }
                return result
            }
        } }

        if result.trashed.contains(where: { $0.originalURL == plan.app.url }) {
            await library.refresh()
        } else {
            await plan.refresh(
                installedApps: library.apps,
                canUseHelper: helper.canAct,
                casks: homebrew.caskEvidence,
                receipts: homebrew.receipts
            )
        }
    }
}

/// An app's page while it looks for what the app left: under the page's header, the table of what Peel recommends
/// and the table to review, as long as they were on the last app's page.
private struct AppPageSkeleton: View {
    static let page = "appPage"

    static func page(of app: InstalledApp) -> String {
        SkeletonShapes.page(page, ofApp: app.reference)
    }

    /// The page of the app itself, then that of the last app.
    static func pages(of app: InstalledApp) -> [String] { [page(of: app), page] }

    static let file = SkeletonRemovalRow.kind(note: true)

    static func table(files: Int) -> [Int] {
        [SkeletonRemovalRow.kind(fileIcon: true, note: true)] + Array(repeating: file, count: files)
    }

    /// What the skeleton knows before the scan: whether the page will be a list to read, with Found on This Mac in
    /// place of its two tables, whether moving the app needs the helper while it can't act, and the commands its going
    /// leaves to the person.
    struct Facts {
        /// The app's own page, then the last app's, whose shape the skeleton takes.
        let pages: [String]
        let readsOnly: Bool
        let needsHelper: Bool
        let commands: [CommandToRun]
    }

    let knowing: Facts

    var body: some View {
        SkeletonList { Rows(knowing: knowing) }
            .scrollBarBelowSectionHeaders(true)
    }

    struct Rows: View {
        let knowing: Facts

        var body: some View {
            let helper = knowing.needsHelper ? [SkeletonNotice.needsTheHelper.rawValue] : []
            // A page that is only a list to read says nothing of the folders Peel did not read.
            let kept = SkeletonShapes.part(0, of: knowing.pages, fresh: []).map(\.kind).filter {
                !knowing.readsOnly || SkeletonNotice.of($0).notice?.isAboutUnreadFolders != true
            }
            let notices = SkeletonRow.rows(kept + helper)
            let first = SkeletonShapes.part(1, of: knowing.pages, fresh: table(files: 8))
            let review = SkeletonShapes.part(2, of: knowing.pages, fresh: Array(repeating: file, count: 6))
            let moreAbout = SkeletonShapes.part(3, of: knowing.pages, fresh: [0])
            SkeletonNotices(rows: notices, begins: true)
            CommandsToRunSection(commands: knowing.commands)
            if knowing.readsOnly {
                SkeletonTable(rows: first, selects: false, linesItsHeadings: true, begins: notices.isEmpty) {
                    SkeletonText(String(localized: "Found on This Mac"))
                }
            } else {
                SkeletonTable(rows: first, linesItsHeadings: true, begins: notices.isEmpty) {
                    heading("Recommended", AppDetailView.recommendedNote)
                }
                if !review.isEmpty {
                    SkeletonTable(rows: review, linesItsHeadings: true) {
                        heading("Review Before Removing", AppDetailView.reviewNote)
                    }
                }
            }
            if !moreAbout.isEmpty {
                MoreAboutSkeleton(rows: moreAbout)
            }
        }
    }
}
