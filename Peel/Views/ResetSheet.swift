import AppKit
import PeelCore
import SwiftUI

/// Makes an app forget its settings without uninstalling it. What is selected goes to the Trash, and the
/// preference domains are saved first, because cfprefsd is told to forget them afterwards.
struct ResetSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppLibrary.self) private var library
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(ExclusionsStore.self) private var exclusions
    @Environment(HomeModel.self) private var home
    @State private var plan: ResetPlan
    /// Set once the sheet has moved files to the Trash or put settings back, so the page behind it knows that what
    /// it lists has changed.
    @Binding var changedFiles: Bool
    @State private var isConfirming = false
    @State private var copiesSettings = false
    @State private var isPuttingBack = false
    /// The result of Put Settings Back, or nil before it is pressed. A result is shown either way, so a success
    /// doesn't look like a click that did nothing.
    @State private var putBack: PreferenceBackup.Restored?

    init(app: InstalledApp, changedFiles: Binding<Bool>) {
        self.init(plan: ResetPlan(app: app), changedFiles: changedFiles)
    }

    init(plan: ResetPlan, changedFiles: Binding<Bool>) {
        _plan = State(initialValue: plan)
        _changedFiles = changedFiles
    }

    static let changeOfMindNote: LocalizedStringResource = "The old settings were saved before they were cleared. Put them back from here, or later from Settings > General > Saved Settings, where the copy stays until you move it to the Trash. History will not put the old files back once the app has written new ones in their place."

    /// What the reset moves and that the app opens without it, said of one item or of several.
    static func movesSentence(count: Int, size: String, app: String, copiesSettings: Bool) -> LocalizedStringResource {
        switch (copiesSettings, count == 1) {
        case (true, true):
            "Peel moves ^[\(count) item](inflect: true), \(size), to the Trash and copies the settings first. \(app) opens without it."
        case (true, false):
            "Peel moves ^[\(count) item](inflect: true), \(size), to the Trash and copies the settings first. \(app) opens without them."
        case (false, true):
            "Peel moves ^[\(count) item](inflect: true), \(size), to the Trash. \(app) opens without it."
        case (false, false):
            "Peel moves ^[\(count) item](inflect: true), \(size), to the Trash. \(app) opens without them."
        }
    }

    static func privacyNote(_ app: String) -> LocalizedStringResource {
        "Peel clears what \(app) was allowed to access, such as the camera or the microphone, so it asks you again. History cannot bring that back."
    }

    var body: some View {
        VStack(spacing: 0) {
            if plan.didReset {
                outcome
            } else {
                choices
            }
        }
        .frame(width: 560, height: 520)
        // Escape closes a sheet even while its buttons are off.
        .interactiveDismissDisabled(plan.isResetting || isPuttingBack)
        .motion(.step, .movement, value: plan.didReset)
        .confirmationDialog("Reset \(plan.app.name)?", isPresented: $isConfirming) {
            Button("Reset", role: .destructive) {
                Task {
                    await QuitGuard.shared.run {
                        let result = await history.moving(
                            tool: .applications, source: "Reset of \(plan.app.name)", sourceKey: "reset.\(plan.app.name)",
                            sizes: sizes
                        ) {
                            await plan.performReset()
                        }
                        if !result.trashed.isEmpty {
                            changedFiles = true
                        }
                        await history.record(
                            result,
                            tool: .applications,
                            source: "Reset of \(plan.app.name)",
                            sourceKey: "reset.\(plan.app.name)",
                            sizes: sizes
                        )
                        if let outcome = plan.outcome {
                            plan.tell(outcome)
                        }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            confirmation
        }
        // The question stands for what it showed, so a change under it, such as an exclusion, closes it.
        .onChange(of: plan.selectedURLs) { isConfirming = false }
        .onChange(of: plan.canResetPrivacy) { isConfirming = false }
        // Runs again when the exclusions change, because an item the user excludes must drop out of the reset.
        .task(id: exclusions.revision) {
            await plan.refresh(installedApps: library.apps)
        }
        .onChange(of: home.fullDiskAccess) { _, access in
            guard access == .granted, plan.needsFullDiskAccess else { return }
            Task { await plan.refresh(installedApps: library.apps) }
        }
        // A reset needs the app quit, so the sheet follows the apps that run. The workspace reports every change
        // to them through key-value observing, while it posts no notice for a menu bar or background app.
        .onReceive(NSWorkspace.shared.publisher(for: \.runningApplications, options: .new)) { _ in
            plan.refreshRunningState()
        }
    }

    private var phase: ScanPhase {
        if plan.reset == nil { return .scanning(.walk) }
        return plan.foundNothing && !plan.canResetPrivacy ? .message : .content
    }

    /// What VoiceOver hears when the scan ends with nothing listed.
    private var whyNothingIsListed: LocalizedStringResource? {
        if plan.isExcluded { return "This app is excluded" }
        guard plan.foundNothing else { return "Not Everything Could Be Read" }
        return phase == .message ? "Nothing to Reset" : nil
    }

    /// What the reset moves and how much, what the chosen groups cost, and what History can't undo.
    private var confirmation: Text {
        guard !plan.selectedURLs.isEmpty else {
            return Text("\(plan.app.name) asks you again for what it was allowed to access. History can’t undo this.")
        }
        var sentences = [
            Text(Self.movesSentence(
                count: plan.selectedURLs.count, size: plan.selected.text, app: plan.app.name,
                copiesSettings: copiesSettings
            )),
        ]
        let groups = plan.reset?.groups(in: plan.selectedURLs) ?? []
        if groups.contains(.webData) {
            sentences.append(Text(AppReset.Group.webData.explanation))
        }
        if groups.contains(.appData) {
            sentences.append(Text("What the app keeps for you is selected too, and it can include your own work."))
        }
        if plan.resetsPrivacy && plan.canResetPrivacy {
            sentences.append(Text("Its privacy permissions are reset too, and History can’t bring them back."))
        }
        return sentences.dropFirst().reduce(sentences[0]) { Text("\($0)\n\n\($1)") }
    }

    private var rows: [ResetRow] {
        (plan.isAppRunning ? [.quit] : [])
            + AppReset.Group.allCases.flatMap { listed(in: $0) }.map(\.inReset)
            + (plan.canResetPrivacy ? [.privacy] : [])
    }

    private func press(_ row: ResetRow) -> Bool {
        switch row {
        case .quit: plan.quitApp()
        case .item(let url):
            return plan.toggle(url, among: Set(plan.items.filter { $0.whyNobodyCanMove == nil }.map(\.url)))
        case .privacy: plan.resetsPrivacy.toggle()
        }
        return true
    }

    private var choices: some View {
        CheckboxList(rows: rows, press: press) {
            header
                .listRowSeparator(.hidden)

            RemovalsHeldBanner()

            ScanResults(skeleton: { ResetSkeleton.Rows(knowing: skeletonFacts) }) {
                // The sheet has no Rescan: it looks again by itself once the access is on.
                ClosedPlacesNotice(
                    needsFullDiskAccess: plan.needsFullDiskAccess && home.fullDiskAccessMayBeMissing,
                    staysClosed: plan.staysClosedWithFullDiskAccess
                )

                if let why = plan.whySettingsNotSaved {
                    Notice(
                        title: Text("Nothing was reset"),
                        detail: Text(verbatim: [String(localized: "Peel couldn’t save a copy of the settings first, so it moved nothing."), why.sentence].joinedAsSentences())
                    ) { EmptyView() }
                    .listRowSeparator(.hidden)
                }

                if plan.isAppRunning {
                    AppIsOpenSection(app: plan.app.name) { plan.quitApp() }
                }

                if plan.foundNothing {
                    NoSettingsSection(app: plan.app.name)
                }

                ForEach(AppReset.Group.allCases, id: \.self) { group in
                    let rows = listed(in: group)
                    if !rows.isEmpty {
                        let items = plan.items(in: group)
                        Section {
                            ForEach(rows, id: \.inReset) { $0 }
                                .listRowSeparator(.hidden)
                        } header: {
                            SectionHeaderLine {
                                heading(group.title, group.explanation)
                            } actions: {
                                SelectMenu(
                                    list: SelectableRows(
                                        rows: rows.map(\.url),
                                        selectable: items.filter { $0.whyNobodyCanMove == nil }.map(\.url),
                                        recommended: items.map(\.url).filter(plan.suggested.contains)
                                    ),
                                    place: Text(group.title),
                                    selection: plan
                                )
                            }
                        }
                    }
                }

                if plan.canResetPrivacy {
                    PrivacyResetRow(
                        isOn: $plan.resetsPrivacy,
                        detail: Text(Self.privacyNote(plan.app.name))
                    )
                    .tag(ResetRow.privacy)
                    .id(ResetRow.privacy)
                }

                if plan.keepsAppData {
                    WhatStaysSection(app: plan.app.name)
                }
            }
        }
        .accessibilityLabel(Text("Reset \(plan.app.name)"))
        .dimmedWhileBusy(plan.isResetting)
        .rests(while: plan.isResetting)
        .scrollBarBelowSectionHeaders()
        .scanState(keepingHeader: phase, scan: plan.scanRun) {
            if plan.isExcluded {
                ContentUnavailableView(
                    "This app is excluded",
                    systemImage: "hand.raised",
                    description: Text("Peel leaves it and its files alone. Change that in Settings.")
                )
            } else {
                ContentUnavailableView(
                    "Nothing to Reset",
                    systemImage: "sparkles",
                    description: Text("Peel found no settings on this Mac that are certainly \(plan.app.name)’s own.")
                )
            }
        } skeleton: {
            ResetSkeleton(knowing: skeletonFacts)
        }
        // The rows of each group, then the note about closed places, whether the app keeps data for its person, and
        // whether nothing was found.
        .remembersSkeletonShape(
            of: SkeletonShapes.page(ResetSkeleton.page, ofApp: plan.app.reference), kind: ResetSkeleton.page
        ) {
            plan.reset == nil ? nil
                : AppReset.Group.allCases.map { listed(in: $0).map(\.skeletonKind) }
                    + [
                        ClosedPlacesNotice.shape(
                            needsFullDiskAccess: plan.needsFullDiskAccess,
                            staysClosed: plan.staysClosedWithFullDiskAccess
                        ),
                        plan.keepsAppData ? [0] : [],
                        plan.foundNothing ? [0] : [],
                    ]
        }
        .announcesScan(
            plan.scanRun.isRunning,
            found: listedCount == 0 ? nil : AttributedString(localized: "^[\(listedCount) item](inflect: true)."),
            couldNotLook: whyNothingIsListed,
            wasStopped: plan.scanRun.wasStopped
        )
        .edgeBar(.bottom, holdsWords: true) { bar }
    }

    private var listedCount: Int { plan.items.count + plan.leftWhole.count }

    /// The rows of `group`: what the reset can take, then the containers it leaves whole.
    private func listed(in group: AppReset.Group) -> [RemovalRow] {
        var rows = plan.items(in: group).map { item in
            row(item.url, kind: item.kind, size: item.size, staysFor: item.whyNobodyCanMove)
        }
        if group == .appData {
            rows += plan.leftWhole.map { row($0.url, kind: .containers, size: $0.size, staysFor: $0.why) }
        }
        if !rows.isEmpty { rows[0].isFirst = true }
        return rows
    }

    private func row(_ url: URL, kind: SearchLocation.Kind, size: Int64?, staysFor reason: HoldBack?) -> RemovalRow {
        RemovalRow(
            url: url,
            icon: .symbol(kind.symbolName),
            detail: nil,
            warning: reason.map { String(localized: $0.explanation) },
            size: size ?? 0,
            isMeasured: size != nil,
            isLeftAlone: reason != nil,
            hasNoteColumn: false,
            selection: plan, isSelected: plan.isSelected(url)
        )
    }

    /// What the sheet's skeleton knows before the scan, from the app itself.
    private var skeletonFacts: ResetSkeleton.Facts {
        ResetSkeleton.Facts(
            pages: [SkeletonShapes.page(ResetSkeleton.page, ofApp: plan.app.reference), ResetSkeleton.page],
            app: plan.app.name, isOpen: plan.isAppRunning, resetsPrivacy: plan.canResetPrivacy
        )
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 18) {
            Image(nsImage: IconCache.icon(for: plan.app.url))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 64, height: 64)
                .accessibilityIgnoresInvertColors()
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Reset \(plan.app.name)")
                    .font(.title.bold())
                    .headsThePage()
                Text("\(plan.app.name) stays installed and forgets what is selected below. What is selected goes to the Trash, and any settings in it are copied first.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 6)
    }

    private var bar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(plan.selected.text)
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                Text("^[\(plan.selectedURLs.count) item](inflect: true)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            // Closing the sheet during the reset would lose the Put Settings Back button that follows it.
            Button("Cancel") { dismiss() }
                .buttonStyle(.bordered)
                .keyboardShortcut(.cancelAction)
                .disabled(plan.isResetting)
            // Reset is not the default action, so pressing Return can't start the one step here that changes
            // something.
            Button("Reset") {
                copiesSettings = plan.selectionCopiesSettings()
                isConfirming = true
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                !plan.hasAnythingToReset || plan.isResetting || plan.isAppRunning
                    || !history.mayMove
            )
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var outcome: some View {
        List {
            VStack(alignment: .leading, spacing: 10) {
                outcomeTitle
                    .font(.title.bold())
                    .headsThePage()
                // Two paragraphs, not one sentence joined in code: languages build sentences differently.
                Group {
                    if plan.askedToMove > 0 {
                        filesDetail
                    }
                    if let privacyDetail {
                        privacyDetail
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)

            if !plan.failures.isEmpty {
                Section {
                    ForEach(plan.failures, id: \.url) { failure in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(failure.url.abbreviatedPath)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .font(.callout)
                            Text(verbatim: failure.reason.explanation)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listRows()
                } header: {
                    Text("Not Moved")
                }
            }

            if let backup = plan.backup {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        if plan.isAppRunning {
                            HStack(spacing: 10) {
                                Text("Quit \(plan.app.name) first, or it can write its own settings over these.")
                                    .font(.callout)
                                Spacer(minLength: 8)
                                Button("Quit \(plan.app.name)") { plan.quitApp() }
                                    .buttonStyle(.bordered)
                            }
                        }
                        if let refusal = plan.putBackRefusal {
                            putBackResult(refusal, from: backup)
                        } else if let putBack {
                            putBackResult(putBack, from: backup)
                        }
                    }
                    .padding(.vertical, 2)
                    .listRowSeparator(.hidden)
                } header: {
                    heading("If You Change Your Mind", Self.changeOfMindNote)
                }
            }
        }
        .accessibilityLabel(outcomeTitle)
        .scrollBarBelowSectionHeaders()
        .edgeBar(.bottom, holdsWords: true) {
            ResetOutcomeBar(
                backup: plan.backup, mayPutBack: !plan.isAppRunning && plan.putBackRefusal == nil,
                isPuttingBack: isPuttingBack, putBack: putSettingsBack(from:), done: { dismiss() }
            )
        }
    }

    private func putSettingsBack(from backup: URL) {
        isPuttingBack = true
        Task {
            let restored = await plan.putSettingsBack(from: backup)
            putBack = restored
            switch restored {
            case .complete, .incomplete: changedFiles = true
            case .notSaved, .appIsOpen, .exclusionsNotKnown, .excluded, .copyUnreadable: break
            }
            isPuttingBack = false
        }
    }

    /// What Put Settings Back did, each way it can end.
    @ViewBuilder
    private func putBackResult(_ restored: PreferenceBackup.Restored, from copy: URL) -> some View {
        switch restored {
        case .complete:
            Text("The settings are back as they were.")
                .font(.callout)
                .foregroundStyle(.secondary)
        case .incomplete(let clearedSome):
            VStack(alignment: .leading, spacing: 2) {
                StatusLabel(title: Text("Not all of the saved settings could be put back."), tint: .red)
                Text(verbatim: PreferenceBackup.Restored.saidAfterIncomplete(clearedSome: clearedSome))
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        case .notSaved(let why):
            let said = String(localized: "Peel couldn’t save the settings \(plan.app.name) has now, so it put nothing back.")
            StatusLabel(title: Text(verbatim: [said, why.sentence].joinedAsSentences()), tint: .red)
                .font(.callout)
                .foregroundStyle(.secondary)
        case .copyUnreadable(let why):
            let said = String(localized: "Peel couldn’t read the settings saved for \(plan.app.name), so it put nothing back.")
            StatusLabel(title: Text(verbatim: [said, why.sentence(about: copy)].joinedAsSentences()), tint: .red)
                .font(.callout)
                .foregroundStyle(.secondary)
        case .appIsOpen:
            StatusLabel(title: Text("Quit \(plan.app.name) first, or it can write its own settings over these."), tint: .red)
                .font(.callout)
                .foregroundStyle(.secondary)
        case .exclusionsNotKnown:
            VStack(alignment: .leading, spacing: 2) {
                StatusLabel(title: Text("Peel couldn’t read your exclusions"), tint: .red)
                Text(verbatim: exclusions.nothingMovesUntilRead)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        case .excluded:
            VStack(alignment: .leading, spacing: 2) {
                StatusLabel(title: Text("This app is excluded"), tint: .red)
                Text("Peel leaves it and its files alone. Change that in Settings.")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    private var outcomeTitle: Text {
        plan.outcome.map { Text(ResetPlan.title(of: $0, app: plan.app.name)) } ?? Text(verbatim: "")
    }

    private var privacyDetail: Text? {
        guard let privacy = plan.privacy else { return nil }
        guard let problem = privacy.explanation else {
            return Text("Its privacy permissions were reset, so it asks you again the next time it needs them.")
        }
        return Text("Its privacy permissions weren’t reset. \(problem)")
    }

    private var filesDetail: Text {
        guard plan.movedCount > 0 else {
            return Text("None of what you selected could be moved to the Trash. The reasons are below.")
        }
        return plan.failures.isEmpty
            ? Text("Everything went to the Trash. History can put it back until the app writes new files in its place.")
            : Text("What could be moved went to the Trash. History can put it back until the app writes new files in its place.")
    }

    private var sizes: [URL: Int64] {
        Dictionary(plan.items.map { ($0.url, $0.size) }, uniquingKeysWith: { first, _ in first })
    }
}

/// The bar at the foot of the sheet once a reset is done: what the saved copy of the settings allows, then Done. In the
/// bar Tab reaches its buttons, as it cannot inside a list, and no menu works under a sheet.
struct ResetOutcomeBar: View {
    let backup: URL?
    let mayPutBack: Bool
    let isPuttingBack: Bool
    let putBack: (URL) -> Void
    let done: () -> Void

    var body: some View {
        ActionRow {
            if let backup {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([backup])
                }
                .leadsActionRow()
                Button("Put Settings Back") { putBack(backup) }
                    .disabled(isPuttingBack || !mayPutBack)
            }
            // Closed while the settings go back, the sheet would let the page scan again before they are back.
            Button("Done", action: done)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isPuttingBack)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}

private enum ResetRow: Hashable {
    case quit, item(URL), privacy
}

private extension RemovalRow {
    var inReset: ResetRow { .item(url) }
}

/// What a reset asks of the app while it is open: to quit it first.
private struct AppIsOpenSection: View {
    let app: String
    let quit: () -> Void

    var body: some View {
        Section {
            HStack(spacing: 10) {
                Text("\(app) is open. Quit it first, or it can write its settings again.")
                    .barInSkeleton()
                    .font(.callout)
                Spacer(minLength: 8)
                Button("Quit \(app)", action: quit)
                    .buttonStyle(keptAtRest: .bordered)
                    .drawnInSkeleton(cornerRadius: .infinity)
            }
            .listRowSeparator(.hidden)
            .tag(ResetRow.quit)
            .id(ResetRow.quit)
        }
    }
}

private struct NoSettingsSection: View {
    let app: String

    var body: some View {
        Section {
            Text("Peel found no settings on this Mac that are certainly \(app)’s own.")
                .barInSkeleton()
                .font(.callout)
                .foregroundStyle(.secondary)
                .listRowSeparator(.hidden)
        } header: {
            Text(AppReset.Group.settings.title)
                .barInSkeleton()
        }
    }
}

/// What Peel never offers to remove of what the app keeps for its person.
private struct WhatStaysSection: View {
    let app: String

    var body: some View {
        Section {
            Text("Peel never offers to remove what \(app) keeps for you, whether that is mail, messages, notes, or photos.")
                .barInSkeleton()
                .font(.callout)
                .foregroundStyle(.secondary)
                .listRowSeparator(.hidden)
        } header: {
            Text("What Stays")
                .barInSkeleton()
        }
    }
}

/// The Reset sheet while it looks for an app's settings: a section for each group it found last time, each with as
/// many rows.
private struct ResetSkeleton: View {
    static let page = "reset"

    /// What the skeleton knows before the scan: whose shape it takes, the app's name, whether it is open, and whether
    /// its privacy permissions can be reset.
    struct Facts {
        /// The app's own sheet, then the last app's.
        let pages: [String]
        let app: String
        let isOpen: Bool
        let resetsPrivacy: Bool
    }

    let knowing: Facts

    var body: some View {
        SkeletonList { Rows(knowing: knowing) }
            .scrollBarBelowSectionHeaders(true)
    }

    struct Rows: View {
        let knowing: Facts

        var body: some View {
            let groups = AppReset.Group.allCases
            let parts = groups.indices.map {
                SkeletonShapes.part($0, of: knowing.pages, fresh: $0 == 0 ? Array(repeating: 0, count: 4) : [])
            }
            let closedPlaces = ClosedPlacesNotice(
                shape: SkeletonShapes.part(groups.count, of: knowing.pages, fresh: [])
            )
            let keepsData = !SkeletonShapes.part(groups.count + 1, of: knowing.pages, fresh: []).isEmpty
            let foundNothing = !SkeletonShapes.part(groups.count + 2, of: knowing.pages, fresh: []).isEmpty
            let first = parts.firstIndex { !$0.isEmpty }
            closedPlaces?
                .beginsSkeleton()
            if knowing.isOpen {
                AppIsOpenSection(app: knowing.app) {}
                    .beginsSkeleton(closedPlaces == nil)
            }
            if foundNothing {
                NoSettingsSection(app: knowing.app)
                    .beginsSkeleton(closedPlaces == nil && !knowing.isOpen)
            }
            ForEach(groups.indices, id: \.self) { index in
                if !parts[index].isEmpty {
                    Section {
                        ForEach(parts[index]) { row in
                            SkeletonRemovalRow(row: row, isFirst: row.index == 0, hasKind: false)
                        }
                        .listRowSeparator(.hidden)
                    } header: {
                        SectionHeaderLine {
                            heading(groups[index].title, groups[index].explanation)
                        } actions: {
                            SkeletonSelectMenu()
                        }
                        .beginsSkeleton(closedPlaces == nil && !knowing.isOpen && index == first)
                    }
                }
            }
            if knowing.resetsPrivacy {
                PrivacyResetRow(isOn: .constant(true), detail: Text(verbatim: ""))
            }
            if keepsData {
                WhatStaysSection(app: knowing.app)
            }
        }
    }
}
