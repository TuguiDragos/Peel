import PeelCore
import SwiftUI

struct MultipleAppsView: View {
    @Environment(AppLibrary.self) private var library
    @Environment(HelperModel.self) private var helper
    @Environment(HomeModel.self) private var home
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(HomebrewLibrary.self) private var homebrew
    @State private var plan: BulkRemovalPlan
    @State private var quitting = QuitBeforeRemoving()
    @State private var progress = MoveProgress()
    @Environment(RemovalOutcome.self) private var outcome

    init(apps: [InstalledApp], choicesByHand: ChoicesByHand) {
        self.init(plan: BulkRemovalPlan(apps: apps, choicesByHand: choicesByHand))
    }

    init(plan: BulkRemovalPlan) {
        _plan = State(initialValue: plan)
    }

    var body: some View {
        let isOnlyToRead = Self.isOnlyToRead(plan)
        return ScrollViewReader { proxy in
            CheckboxList(
                rows: (plan.applications + plan.recommendedFiles + plan.filesToReview).map(\.url),
                press: { plan.takesSpace(on: $0, among: plan.selectable) }
            ) {
                header(proxy, isOnlyToRead: isOnlyToRead)
                    .listRowSeparator(.hidden)
                RemovalsHeldBanner()

                ScanResults(skeleton: { skeletonRows }) {
                    if plan.bulk != nil {
                        if !isOnlyToRead {
                            UnreadableFoldersNotice(
                                folders: plan.unreadableLocations.map(\.url),
                                needsFullDiskAccess: plan.bulk?.needsFullDiskAccess == true
                            )
                        }
                        SkippedFolderNotices(
                            crowded: plan.crowdedFolders, cutShort: plan.cutShortLocations.map(\.url), subject: .apps
                        )
                        if plan.rowsWaitingForTheHelper > 0, !helper.canAct {
                            HelperRequiredBanner(need: .moving(plan.rowsWaitingForTheHelper))
                        }
                        Group {
                            if isOnlyToRead {
                                foundSection
                            } else {
                                choices(proxy)
                            }
                        }
                        .dimmed(whileRescanning: plan.scanRun)
                    }
                }
            }
            .accessibilityLabel(Text("^[\(plan.apps.count) app](inflect: true)"))
        }
        .scrollBarBelowSectionHeaders()
        .selectCommandsOfApps(
            list: list(of: plan.applications + plan.recommendedFiles + plan.filesToReview), place: Text("Apps"),
            selection: plan
        )
        .dimmedWhileBusy(plan.isRemoving)
        .rests(while: plan.isRemoving)
        .scanState(keepingHeader: phase, scan: plan.scanRun) {
            EmptyView()
        } skeleton: {
            SeveralAppsSkeleton(rows: skeletonRows)
        }
        // The apps, the files they leave behind, and what to review.
        .remembersSkeletonShape(of: SeveralAppsSkeleton.page) { skeletonShape }
        .announcesScan(
            plan.isScanning,
            found: plan.total.spoken,
            couldNotLook: "Nothing here can be moved. Each file’s note says why.",
            wasStopped: plan.scanRun.wasStopped
        )
        .edgeBar(.bottom) {
            VStack(spacing: 0) {
                if plan.bulk != nil, !isOnlyToRead {
                    let selected = plan.request.total
                    RemovalBar(
                        selectedSize: selected.known,
                        isSelectionMeasured: selected.isComplete,
                        hasSelection: !plan.selectedURLs.isEmpty,
                        isScanning: plan.isScanning,
                        isWorking: plan.question.waitsForHomebrew,
                        work: AppPageHeader.upgrading,
                        scan: plan.scanRun,
                        isEnabled: !plan.selectedURLs.isEmpty && !plan.isRemoving && !quitting.isWaiting,
                        onRemove: { requestRemoval() },
                        progress: progress,
                        waitingToQuit: quitting.isWaiting ? quitting.names : nil
                    )
                } else if phase.work != nil, !SeveralAppsSkeleton.readsOnly {
                    FloatingBarRoom()
                }
                MovedUnaskedBar(isOnAPageOfApps: true)
            }
        }
        .navigationTitle(Text("^[\(plan.apps.count) app](inflect: true)"))
        .toolbar(removing: .title)
        // Like an app's own page, this page has Rescan, which turns into Stop while a scan runs: scanning
        // several apps can take a while.
        .toolbar {
            ToolbarItem {
                RescanButton(isDisabled: plan.isRemoving, scan: plan.scanRun) {
                    await plan.refresh(
                        installedApps: library.apps,
                        canUseHelper: helper.canAct,
                        casks: homebrew.caskEvidence,
                        receipts: homebrew.receipts
                    )
                }
            }
        }
        // Worked out once, when the question appears: its notes compare every chosen app with every other.
        .uninstallQuestion(plan.question, content: questionContent) { request in
            Task { await remove(request) }
        }
        .alert(Text(plan.quitTitle), isPresented: Bindable(quitting).isAsking) {
            Button(quitting.namesSeveral ? "Quit Apps" : "Quit \(quitting.names)") { quitting.quit() }
            Button("Cancel", role: .cancel) { quitting.giveUp() }
        } message: {
            Text(verbatim: quitting.names)
        }
        .forceQuitOffer(quitting)
        .onDisappear { quitting.giveUp() }
        .onChange(of: isBeingUpgraded, initial: true) { plan.question.waitsForHomebrew = isBeingUpgraded }
        // Keyed to what Homebrew knows: evidence that arrives after the page opened is a reason to look again.
        .task(id: [homebrew.evidenceRevision, homebrew.hasLookedForEvidence ? 1 : 0]) {
            // As Peel starts, the page waits until Homebrew was asked what it installed, or it would say one total
            // and then another.
            guard homebrew.hasLookedForEvidence else { return }
            // Selecting apps one by one rebuilds this page after each change, and each build scans every selected
            // app. The short wait lets the selection settle: a newer change cancels this task before it scans.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, !(plan.bulk == nil && plan.scanRun.wasStopped) else { return }
            await rescan()
        }
        .rescanOnExclusionChange(scannedUnder: plan.exclusionsRevision) { await rescan() }
        .rescanAfterPutBack(.applications) { await rescan() }
        // System Settings and the uninstaller of a maker change who removes an app while Peel is behind them.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { if await plan.whoRemovesTheAppsChanged() { await rescan() } }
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

    /// Whether moving one of the apps needs the helper while it can't act, which the skeleton knows before the scan.
    private var skeletonNeedsHelper: Bool {
        !helper.canAct && plan.apps.contains(where: \.requiresPrivileges)
    }

    private var skeletonRows: SeveralAppsSkeleton.Rows {
        SeveralAppsSkeleton.Rows(
            needsHelper: skeletonNeedsHelper, toKnowFirst: Self.rootCertificates(of: plan.apps),
            commands: skeletonCommands
        )
    }

    /// The commands the apps' own files name, which the skeleton knows before the scan.
    private var skeletonCommands: [CommandToRun] {
        plan.apps.flatMap { app in
            CommandToRun.of(
                app, first: CommandToRunFirst.of(app), leftInTheSystem: LeftInTheSystem.of(app), cask: nil,
                brew: homebrew.wordForTerminal, isAdministrator: helper.isAdministrator, naming: list([app])
            )
        }
    }

    /// The page's shape, as its skeleton keeps it: the notices over its tables that come from its scan, the rows of
    /// its apps, of the files they leave behind and of what to review, and whether the page was a list to read.
    private var skeletonShape: [[Int]]? {
        guard plan.bulk != nil else { return nil }
        let isOnlyToRead = Self.isOnlyToRead(plan)
        let notices = SkeletonNotice.kinds(
            unread: isOnlyToRead ? [] : plan.unreadableLocations.map(\.url),
            needsFullDiskAccess: plan.bulk?.needsFullDiskAccess == true, crowded: plan.crowdedFolders.count,
            cutShort: plan.cutShortLocations.count
        )
        let tables = [plan.applications, plan.recommendedFiles, plan.filesToReview].map { items in
            items.map { row($0, isFirst: false, isReadOnly: isOnlyToRead).skeletonKind }
        }
        return [notices] + tables + [isOnlyToRead ? [1] : [], SkeletonShapes.total(plan.total)]
    }

    /// True once the scan is in and a click can select none of its rows: the page is then a list to read.
    static func isOnlyToRead(_ plan: BulkRemovalPlan) -> Bool {
        let rows = plan.applications + plan.recommendedFiles + plan.filesToReview
        return plan.bulk != nil && !rows.contains { plan.selectable.contains($0.url) }
    }

    private var foundSection: some View {
        let items = plan.applications + plan.recommendedFiles + plan.filesToReview
        return FoundOnThisMacSection(count: items.count, size: plan.foundSize) {
            RemovalColumnHeaders()
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item, isFirst: index == 0, isReadOnly: true)
            }
            .listRowSeparator(.hidden)
        }
    }

    /// The page while something can be selected: a list for each part.
    @ViewBuilder
    private func choices(_ proxy: ScrollViewProxy) -> some View {
        ToKnowFirstSection(notes: toKnowFirst(moving: plan.selectedURLs))
        CommandsToRunSection(commands: commands(moving: plan.selectedURLs))

        Section {
            RemovalColumnHeaders()
            ForEach(Array(plan.applications.enumerated()), id: \.element.id) { index, item in
                row(item, isFirst: index == 0)
            }
            .listRowSeparator(.hidden)
        } header: {
            SectionHeaderLine {
                Text("Apps")
            } actions: {
                SelectMenuOfApps(list: list(of: plan.applications), place: Text("Apps"), selection: plan)
            }
        }

        if !plan.recommendedFiles.isEmpty {
            JumpSection(jump: ListJump.files) {
                RemovalColumnHeaders()
                ForEach(Array(plan.recommendedFiles.enumerated()), id: \.element.id) { index, item in
                    row(item, isFirst: index == 0)
                }
                .listRowSeparator(.hidden)
            } header: {
                SectionHeaderLine {
                    Text("Files They Leave Behind")
                } actions: {
                    SelectMenuOfApps(
                        list: list(of: plan.recommendedFiles), place: Text("Files They Leave Behind"), selection: plan
                    )
                }
            }
        }

        if !plan.filesToReview.isEmpty {
            JumpSection(jump: ListJump.review) {
                RemovalColumnHeaders()
                ForEach(Array(plan.filesToReview.enumerated()), id: \.element.id) { index, item in
                    row(item, isFirst: index == 0)
                }
                .listRowSeparator(.hidden)
            } header: {
                SectionHeaderLine {
                    heading(
                        "Review Before Removing",
                        AppDetailView.reviewNote
                    )
                } actions: {
                    SelectMenuOfApps(
                        list: list(of: plan.filesToReview), place: Text("Review Before Removing"), selection: plan
                    )
                }
            }
        }
    }

    /// A scan asked for while the question is up or a removal runs waits for them.
    private func rescan() async {
        guard plan.question.mayScan() else { return }
        await plan.refresh(
            installedApps: library.apps,
            canUseHelper: helper.canAct,
            casks: homebrew.caskEvidence,
            receipts: homebrew.receipts
        )
    }

    private var isBeingUpgraded: Bool {
        !homebrew.appsBeingUpgraded.isDisjoint(with: plan.apps.map(\.id))
    }

    private var phase: ScanPhase {
        if plan.bulk != nil { return .content }
        return plan.scanRun.wasStopped ? .stopped : .scanning(.walk)
    }

    /// The apps' icons, how many apps and items, and the badges that scroll to the lists further down. The apps' names
    /// are left to the list beside the page, where they are selected.
    private func header(_ proxy: ScrollViewProxy, isOnlyToRead: Bool) -> some View {
        HStack(alignment: .center, spacing: 18) {
            AppStack(apps: plan.apps)
            VStack(alignment: .leading, spacing: 8) {
                // Laid out unseen until the scan answers, as the page last was, so the title stands still.
                let awaitsTheScan = plan.bulk == nil
                let files = awaitsTheScan ? SeveralAppsSkeleton.files.count : plan.recommendedFiles.count
                let review = awaitsTheScan ? SeveralAppsSkeleton.review.count : plan.filesToReview.count
                TitleWithCount(
                    count: awaitsTheScan ? plan.apps.count + files + review : plan.items.count,
                    systemImage: "doc.on.doc", awaitsCount: awaitsTheScan
                ) {
                    Text("^[\(plan.apps.count) app](inflect: true)")
                        .pageHeading()
                }
                if !(awaitsTheScan ? SeveralAppsSkeleton.readsOnly : isOnlyToRead), files + review > 0 {
                    FlowLayout(spacing: 6) {
                        if files > 0 {
                            ListJumpBadge(to: .files, title: "Files They Leave Behind", count: files, proxy: proxy)
                        }
                        if review > 0 {
                            ListJumpBadge(to: .review, title: "Review Before Removing", count: review, proxy: proxy)
                        }
                    }
                    .opacity(awaitsTheScan ? 0 : 1)
                    .disabled(awaitsTheScan)
                    .accessibilityHidden(awaitsTheScan)
                }
            }
            Spacer(minLength: 8)
            if plan.bulk == nil && !SeveralAppsSkeleton.readsOnly || !plan.total.isNothing {
                ScanResults {
                    if !plan.total.isNothing {
                        TotalLabel(total: plan.total, caption: Text("to remove"))
                            .accessibilityLabel(Text("\(plan.total.text) can be moved to the Trash"))
                    }
                }
                .inTheRoomOfATotal(
                    isComplete: plan.bulk == nil
                        ? SkeletonShapes.hadItsWholeTotal(5, of: [SeveralAppsSkeleton.page]) : plan.total.isComplete,
                    Text("to remove")
                )
            }
        }
        .padding(.vertical, 8)
    }

    private func list(of items: [BulkUninstallation.Item]) -> SelectableRows<URL> {
        let rows = items.map(\.url)
        return SelectableRows(
            rows: rows,
            selectable: rows.filter(plan.selectable.contains),
            recommended: rows.filter(plan.suggested.contains)
        )
    }

    private func row(_ item: BulkUninstallation.Item, isFirst: Bool, isReadOnly: Bool = false) -> RemovalRow {
        RemovalRow(
            url: item.url,
            insideListed: plan.itemsInsideOthers.holder(of: item.url)?.abbreviatedPath,
            icon: item.isApplication ? .file(item.url) : .symbol(item.kind?.symbolName ?? "doc"),
            detail: item.isApplication ? nil : item.match?.reason.title,
            kind: item.isApplication ? "Application" : item.kind?.title,
            warning: warning(for: item),
            foundFor: item.isApplication ? nil : names(of: item.apps),
            size: plan.size(of: item),
            isMeasured: item.isMeasured,
            isLocked: item.requiresPrivileges && !helper.canAct,
            isExcluded: item.isApplication && item.isExcluded,
            isLeftAlone: item.match?.heldBack?.cannotBeMoved == true || item.isBeyondTheHelper
                || item.whyNobodyCanMoveTheApp != nil
                || (item.isApplication && item.isKeptByMacOS)
                || item.removedElsewhere != nil || item.isInTheTrash || item.enclosingPackage != nil,
            appIdentifier: item.isApplication ? item.apps.first : nil,
            isFirst: isFirst,
            isReadOnly: isReadOnly,
            selection: plan, isSelected: plan.isSelected(item.url)
        )
    }

    /// The names of the apps with these bundle identifiers, as a list.
    private func names(of identifiers: [String]) -> String {
        identifiers.map(library.name(forReference:)).formatted(.list(type: .and))
    }

    /// The warning in a row's note, in the same words an app's own page uses: which other apps use the item,
    /// and why Peel did not select it or leaves it where it is.
    private func warning(for item: BulkUninstallation.Item) -> String? {
        var lines: [String] = []
        let keptBy = item.apps.filter(plan.staying.contains)
        if !item.isApplication, !keptBy.isEmpty, !item.isKeptByMacOS, item.removedElsewhere == nil, !item.isExcluded {
            lines.append(Leftover.staysNote(with: names(of: keptBy), isSelected: plan.isSelected(item.url)))
        }
        let users =
            item.sharedWithOthers.map(library.name(forReference:)) + item.otherCopies.map(\.abbreviatedPath)
        if !users.isEmpty {
            lines.append(String(localized: "Also used by \(users.formatted(.list(type: .and)))."))
        }
        if let heldBack = item.match?.heldBack {
            lines.append(String(localized: heldBack.explanation(
                mayNeedFullDiskAccess: home.fullDiskAccessMayBeMissing, keptInStepBy: item.syncedBy
            )))
        }
        if item.holdsDamagedSettings {
            lines.append(String(localized: "This settings file is damaged, so no app can read it."))
        }
        if let leadsTo = item.leadsTo {
            lines.append(Leftover.linkNote(leadingTo: leadsTo))
        }
        if item.isALoadedJob {
            lines.append(Leftover.loadedJobNote)
        }
        if item.isApplication, item.isBeyondTheHelper {
            lines.append(String(localized: HoldBack.beyondTheHelper.explanation))
        }
        if let nobody = item.whyNobodyCanMoveTheApp {
            lines.append(String(localized: nobody.explanation))
        }
        if let removedElsewhere = item.removedElsewhere {
            lines.append(String(localized: removedElsewhere.explanation))
        }
        if item.isInTheTrash {
            let app = plan.apps.first { $0.url == item.url }
            lines.append(String(localized: AppDetailView.inTheTrash(
                app, otherCopies: app.map(plan.otherCopies(of:)) ?? [], stays: app.map(plan.appStays) ?? true
            )))
        }
        if let package = item.enclosingPackage {
            let name = AppInspector.displayName(of: package)
            lines.append(String(localized: "Part of \(name), so it stays where it is."))
        }
        if item.isKeptByMacOS {
            // Two literals, so the string catalog finds both.
            lines.append(item.isApplication
                ? String(localized: "macOS keeps this app, so it stays where it is.")
                : String(localized: "Not selected: it belongs to an app macOS keeps, so it is in use."))
        }
        if item.isApplication, let app = plan.apps.first(where: { $0.url == item.url }) {
            if !plan.appStays(app), let data = keepingDataInside(moving: [app.url]).first {
                lines += data.whatTheMoveDoes.map { String(localized: $0) }
            }
            if case .browser(let identifier) = app.webApp {
                let browser = library.name(forReference: identifier)
                lines.append(String(localized: AppDetailView.webAppNote(browser)))
            }
            if let change = app.bundleIdentifier.flatMap({ library.teamChanges[$0] }) {
                if change.current.isEmpty {
                    lines.append(String(localized: "No developer signs this app anymore."))
                }
                lines.append(change.explanation(named: library.developer(of: app)))
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n\n")
    }

    /// The content of the question. An option shows only where the question offers them and it acts on what moves.
    private func questionContent() -> UninstallQuestion.Content {
        let request = plan.question.request
        let urls = request?.urls ?? []
        let total = request?.total ?? SizeTotal([])
        let going = plan.apps.filter { urls.contains($0.url) }
        let files = plan.bulk?.files(among: urls) ?? (withTheirApp: 0, withoutIt: 0)
        let words = switch going.count {
        case 0: UninstallQuestion.words(items: urls.count, total: total)
        case 1: UninstallQuestion.words(app: names(going)[0], files: files.withTheirApp, total: total)
        default: UninstallQuestion.words(apps: names(going), files: files.withTheirApp, total: total)
        }
        let offers = plan.question.offersOptions
        let resets = !PrivacyReset.apps(among: plan.apps, moving: urls, copies: plan.otherCopies(of:)).isEmpty
        let takesOutTiles = !plan.appsInTheDock.isDisjoint(with: urls)
            || plan.appsInTheTrash(withFilesAmong: urls).contains { plan.appsInTheDock.contains($0.url) }
        return UninstallQuestion.Content(
            words: words,
            icon: going.count == 1 ? IconCache.icon(for: going[0].url) : nil,
            privacy: offers && resets ? Bindable(plan.question).resetsPrivacy : nil,
            dock: offers && takesOutTiles ? Bindable(plan.question).removesFromTheDock : nil,
            // With no app going, the title counts every file.
            notes: notes(about: urls, filesWithoutTheirApp: going.isEmpty ? 0 : files.withoutIt)
        )
    }

    /// What the person should know before `urls` move: the chosen apps that stay, and what the others do or leave.
    private func notes(about urls: Set<URL>, filesWithoutTheirApp: Int) -> [Text] {
        UninstallQuestion.SeveralApps(
            staying: names(plan.apps.filter { !urls.contains($0.url) && !plan.appsInTheTrash.contains($0.url) }),
            filesWithoutTheirApp: filesWithoutTheirApp,
            uninstallingThemselves: names(uninstallingThemselves(moving: urls).map(\.app)),
            leavingARootCertificate: names(leavingARootCertificate(moving: urls)),
            keepingDataInside: names(plan.apps.filter { app in
                keepingDataInside(moving: urls).contains { $0.app == app.url }
            }),
            commands: commands(moving: urls),
            leftEmpty: plan.bulk?.foldersLeftEmpty(by: urls) ?? []
        ).lines.map { Text($0) }
    }

    private func uninstallingThemselves(moving urls: Set<URL>) -> [UninstallsItself] {
        (plan.bulk?.uninstallations ?? []).compactMap(\.uninstallsItself).filter { urls.contains($0.app.url) }
    }

    /// An app that has a command to run instead of the move says all this beside the command.
    private func toKnowFirst(moving urls: Set<URL>) -> [Text] {
        uninstallingThemselves(moving: urls)
            .filter { if case .logsOut(_?) = $0.uninstaller { false } else { true } }.map(\.warning)
            + Self.rootCertificates(of: leavingARootCertificate(moving: urls))
            + keepingDataInside(moving: urls).map { data in
                Text(data.whatTheMoveDoes.map { AttributedString(localized: $0) }.joinedAsSentences())
            }
    }

    private func keepingDataInside(moving urls: Set<URL>) -> [DataInsideTheApp] {
        (plan.bulk?.uninstallations ?? []).compactMap { $0.dataInsideTheApp(moving: urls) }
    }

    /// The apps whose certificate stays trusted once `urls` move, one for all the copies of an app that go together.
    private func leavingARootCertificate(moving urls: Set<URL>) -> [InstalledApp] {
        var said: Set<String> = []
        return (plan.bulk?.uninstallations ?? []).filter { $0.trustedRoot(moving: urls) != nil }.map(\.app)
            .filter { said.insert($0.reference).inserted }
    }

    private static func rootCertificates(of apps: [InstalledApp]) -> [Text] {
        apps.compactMap { app in
            guard let root = TrustedRoot.of(app) else { return nil }
            let stays = AttributedString(localized: "\(app.name)’s root certificate stays trusted on this Mac after the app goes.")
            return Text([stays, AttributedString(localized: root.step(in: app.name))].joinedAsSentences())
        }
    }

    /// The first of these chosen apps, as an alert lists them.
    private func list(_ apps: [InstalledApp]) -> String {
        RemovalFailureAlert.listed(names(apps))
    }

    /// Each app's name, or its place when another chosen app has the same name.
    private func names(_ apps: [InstalledApp]) -> [String] {
        apps.map { app in
            plan.apps.contains { $0.name == app.name && $0.url != app.url } ? app.url.abbreviatedPath : app.name
        }
    }

    /// The commands the going of the chosen apps among `urls` leaves to the person, each once: copies of an app that go
    /// together leave the same ones.
    private func commands(moving urls: Set<URL>) -> [CommandToRun] {
        var said: Set<String> = []
        return (plan.bulk?.uninstallations ?? []).filter { urls.contains($0.app.url) }.flatMap { uninstallation in
            let app = uninstallation.app
            let movesItsReceipt = plan.items.contains {
                $0.kind == .homebrewReceipt && $0.apps.contains(app.reference) && urls.contains($0.url)
            }
            return CommandToRun.of(
                app, first: uninstallation.commandToRunFirst(moving: urls),
                leftInTheSystem: uninstallation.leftInTheSystem(moving: urls),
                cask: movesItsReceipt ? nil : library.cask(for: app),
                folders: uninstallation.foldersHomebrewDeletes, brew: homebrew.wordForTerminal,
                isAdministrator: helper.isAdministrator, naming: list([app]),
                uninstallsItself: uninstallation.uninstallsItself
            )
        }
        .filter { said.insert($0.command).inserted }
    }

    /// The apps whose privacy permissions the removal resets.
    private func resetting(_ request: RemovalRequest) -> [InstalledApp] {
        guard !request.urls.isEmpty, request.resetsPrivacy else { return [] }
        return PrivacyReset.apps(among: plan.apps, moving: request.urls, copies: plan.otherCopies(of:))
    }

    private func requestRemoval(again: Bool = false) {
        plan.requestRemoval(quitting: quitting, again: again) { await rescan() } move: { request in
            await remove(request, unasked: true)
        }
    }

    /// One removal, from the privacy reset before the move to the scan after it, with the page busy throughout.
    /// An app opened since the press moves nothing, and quits first, as at the press.
    private func remove(_ request: RemovalRequest, unasked: Bool = false) async {
        let plan = plan
        defer { plan.question.finish() }
        guard await Navigator.shared.holdingRequests({ await plan.processesToQuit() }).isEmpty else {
            return requestRemoval(again: true)
        }
        let result = await library.whileRemovingApps { await progress.run(toMove: request.urls.count) {
            await QuitGuard.shared.run {
                // The privacy reset runs before the move, because `tccutil` only finds an app that is still in its
                // place.
                let service = TrashService(exclusions: ExclusionsStore.shared.exclusions)
                let privacy = await PrivacyReset.reset(resetting(request), beforeMovingWith: service)
                let result = await history.moving(
                    plan.part(naming: []), sizes: request.sizes, sharingStorage: request.sharingStorage
                ) { await plan.move(request, using: service) }
                await plan.record(
                    result, sizes: request.sizes, sharingStorage: request.sharingStorage,
                    unasked: unasked ? .init(among: plan.apps, movedBy: result, resets: privacy) : nil, in: history
                )
                let kept = plan.bulk?.appsThatKeptTheirFiles(after: result, selection: request.urls) ?? []
                let left = plan.bulk?.leftForAnAdministrator(after: result) ?? []
                await LeftForAnAdministrator().record(left)
                var dockIcons: RemovalOutcome.DockIcons?
                if request.removesFromTheDock {
                    let moved = Set(result.trashed.map(\.originalURL))
                    // Asked of every app that moved, since one opened after the last scan has a tile now, and of every
                    // app already in the Trash whose own files moved.
                    let inTheTrash = plan.appsInTheTrash(withFilesAmong: moved).map(\.url)
                    let apps = (plan.apps.map(\.url).filter(moved.contains) + inTheTrash).sorted { $0.path < $1.path }
                    let stayed = await DockTiles().takeOut(apps, foundAt: result.trashedAt, forgetting: Set(inTheTrash))
                    dockIcons = RemovalOutcome.DockIcons(stayed) { url in
                        plan.apps.first { $0.url == url }?.name ?? url.deletingPathExtension().lastPathComponent
                    }
                }
                outcome.report(
                    result,
                    privacy: privacy,
                    keptTheirFiles: kept.map(\.name),
                    startingFromTheTrash: plan.apps.filter { result.startsFromTheTrash.contains($0.url) }.map(\.name),
                    leftForAnAdministrator: left.count,
                    shellReferences: await ShellReferences.find(naming: result.trashed.map(\.originalURL)),
                    dockIcons: dockIcons,
                    commandsLeft: commands(moving: Set(result.trashed.map(\.originalURL))).filter(\.isForAfterwards)
                        .map(\.left)
                )
                if let state = await AppManagement.state(
                    after: result,
                    appBundles: Set(plan.apps.map(\.url)),
                    movedByTheHelper: plan.privilegedURLs
                ) {
                    let refused = AppManagement.refusedApp(
                        among: plan.apps, after: result, movedByTheHelper: plan.privilegedURLs
                    )
                    home.record(appManagement: state, refusedApp: refused?.name)
                }
                return result
            }
        } }
        // When an app bundle moved, reloading the library changes the selection, which rebuilds this page. When
        // only files moved, the plan is refreshed here: otherwise they would stay listed, and moving them again
        // would fail for each one.
        let bundles = Set(plan.apps.map(\.url))
        if result.trashed.contains(where: { bundles.contains($0.originalURL) }) {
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

/// The icons of the first three chosen apps, stacked with small offsets.
private struct AppStack: View {
    let apps: [InstalledApp]

    var body: some View {
        ZStack {
            ForEach(Array(apps.prefix(3).enumerated()).reversed(), id: \.offset) { index, app in
                AppIcon(url: app.url)
                    .frame(width: 58, height: 58)
                    .offset(x: [0, 9, -10][index], y: [0, -4, 6][index])
                    .zIndex(Double(3 - index))
            }
        }
        .frame(width: 86, height: 76)
        .accessibilityHidden(true)
    }
}

/// The lists further down that a badge in the header scrolls to: with many apps chosen they start far below the top.
private enum ListJump {
    case files, review
}

/// A list the header's badges scroll to. A jump lands on its heading, which stays at the top while the rows scroll
/// under it: a jump to the first row would leave that row hidden under the heading.
struct JumpSection<Jump: Hashable, Content: View, Header: View>: View {
    let jump: Jump
    @ViewBuilder let content: Content
    @ViewBuilder let header: Header

    var body: some View {
        Section {
            content
        } header: {
            header
                .id(jump)
        }
    }
}

/// A badge in the header with the name of a list and how many items it holds, which scrolls to that list.
private struct ListJumpBadge: View {
    let to: ListJump
    let title: LocalizedStringResource
    let count: Int
    let proxy: ScrollViewProxy

    var body: some View {
        Button {
            proxy.scrollTo(to, anchor: .top)
        } label: {
            Badge(
                title: Text(verbatim: "\(String(localized: title)) \u{00B7} \(count.formatted())"),
                systemImage: "arrow.down"
            )
            .minimumTarget()
        }
        .buttonStyle(keptAtRest: .plain)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text("^[\(count) item](inflect: true)"))
    }
}

/// Several apps' page while it looks for what they left: under the page's header, the tables of the apps, of the files
/// they leave behind and of what to review, as long as they were on the last such page.
private struct SeveralAppsSkeleton: View {
    static let page = "severalApps"
    static let file = SkeletonRemovalRow.kind(note: true)
    static var files: [SkeletonRow] { SkeletonShapes.part(2, of: page, fresh: Array(repeating: file, count: 14)) }
    static var review: [SkeletonRow] { SkeletonShapes.part(3, of: page, fresh: []) }
    /// Whether the page was a list to read the last time.
    static var readsOnly: Bool { !SkeletonShapes.part(4, of: page, fresh: []).isEmpty }
    let rows: Rows

    var body: some View {
        SkeletonList { rows }
            .scrollBarBelowSectionHeaders(true)
    }

    struct Rows: View {
        let needsHelper: Bool
        let toKnowFirst: [Text]
        let commands: [CommandToRun]

        var body: some View {
            let helper = needsHelper ? [SkeletonNotice.needsTheHelper.rawValue] : []
            let kept = SkeletonShapes.part(0, of: SeveralAppsSkeleton.page, fresh: []).map(\.kind)
            let notices = SkeletonRow.rows(kept + helper)
            let apps = SkeletonShapes.part(1, of: SeveralAppsSkeleton.page, fresh: [1, 1])
            let files = SeveralAppsSkeleton.files
            let review = SeveralAppsSkeleton.review
            let readsOnly = SeveralAppsSkeleton.readsOnly
            SkeletonNotices(rows: notices, begins: true)
            if !readsOnly {
                ToKnowFirstSection(notes: toKnowFirst)
                CommandsToRunSection(commands: commands)
            }
            if readsOnly {
                let found = SkeletonRow.rows((apps + files + review).map(\.kind), part: 1)
                SkeletonTable(rows: found, selects: false, begins: notices.isEmpty) {
                    SkeletonText(String(localized: "Found on This Mac"))
                }
            } else {
                SkeletonTable(rows: apps, counts: false, begins: notices.isEmpty) {
                    SkeletonText(String(localized: "Apps"))
                }
                if !files.isEmpty {
                    SkeletonTable(rows: files, counts: false) {
                        SkeletonText(String(localized: "Files They Leave Behind"))
                    }
                }
                if !review.isEmpty {
                    SkeletonTable(rows: review, counts: false) {
                        heading("Review Before Removing", AppDetailView.reviewNote)
                    }
                }
            }
        }
    }
}
