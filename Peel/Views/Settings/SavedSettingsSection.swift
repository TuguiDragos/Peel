import AppKit
import PeelCore
import SwiftUI

/// The section that lists the copies of settings that app resets kept, so the user can put one back later.
/// A copy can hold a license key, so each can also be moved to the Trash.
struct SavedSettingsSection: View {
    static let unreadable: LocalizedStringResource = "Peel cannot read the saved copies"
    static let unreadableNote: LocalizedStringResource = "None can be listed or put back until it can."

    @Environment(AppLibrary.self) private var library
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(ExclusionsStore.self) private var exclusions
    @State private var workingOn: PreferenceBackup.Copy.ID?
    @State private var failure: Failure?
    @State private var copyToTrash: PreferenceBackup.Copy?
    @State private var copyToPutBack: PreferenceBackup.Copy?
    /// The copies whose app, or a copy of it writing the same settings, is running. Stored and read again on every
    /// launch and quit, because a read of the workspace while drawing gives Observation nothing to follow.
    @State private var openApps: Set<String> = []

    private var copies: [PreferenceBackup.Copy]? { SavedSettings.shared.copies }

    var body: some View {
        Group {
            if copies?.isEmpty != true {
                Section {
                    if let copies {
                        ForEach(copies) { copy in
                            row(for: copy)
                        }
                    } else {
                        Self.unreadableRow(why: SavedSettings.shared.whyUnreadable)
                    }
                } header: {
                    heading(
                        "Saved Settings",
                        "A reset keeps a copy of the settings it clears, and Put Back works from it even after the app has written new ones. A copy can hold a license key or an account, so move the ones you no longer need to the Trash."
                    )
                }
            }
        }
        .onChange(of: copies, initial: true) {
            refreshOpenApps()
        }
        // Put Back waits for the app to quit. The workspace reports every change to the apps that run through
        // key-value observing, while it posts no notice for a menu bar or background app.
        .onReceive(NSWorkspace.shared.publisher(for: \.runningApplications)) { _ in
            refreshOpenApps()
        }
        .confirmationDialog(putBackQuestion, isPresented: isAskingToPutBack, presenting: copyToPutBack) { copy in
            Button("Put Back") {
                Task { await putBack(copy, named: library.name(forReference: copy.bundleIdentifier)) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { copy in
            Text("Peel first saves the settings \(library.name(forReference: copy.bundleIdentifier)) has now, as a copy of their own, then puts these in their place.")
        }
        .confirmationDialog(trashQuestion, isPresented: isAskingToTrash, presenting: copyToTrash) { copy in
            Button("Move to Trash") {
                Task { await moveToTrash(copy, named: library.name(forReference: copy.bundleIdentifier)) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(failure?.title ?? "", isPresented: isShowingFailure) {
            Button("OK") {}
        } message: {
            Text(verbatim: failure?.message ?? "")
        }
    }

    private func row(for copy: PreferenceBackup.Copy) -> some View {
        let name = library.name(forReference: copy.bundleIdentifier)
        let isOpen = openApps.contains(copy.bundleIdentifier)
        let refusal = PreferenceBackup.refusal(
            ofPuttingBack: copy.bundleIdentifier, installedAt: places(of: copy), exclusions: exclusions.exclusions
        )
        return Self.row(name: name, date: copy.date) {
            Group {
                ShowInFinderButton(url: copy.folder)
                    .accessibilityLabel(Text("Show the saved settings of \(name) in Finder"))
                RowSymbolButton("Move to Trash", systemImage: "trash") {
                    copyToTrash = copy
                }
                .help(history.holdingReason.map { Text(verbatim: $0.explanation) } ?? Text("Move to Trash"))
                .disabled(!history.mayMove)
                .accessibilityLabel(Text("Move the saved settings of \(name) to the Trash"))
                Button("Put Back") {
                    copyToPutBack = copy
                }
                .disabled(isOpen || refusal != nil)
                .accessibilityLabel(Text("Put back the saved settings of \(name)"))
                .help(Text(verbatim: Self.putBackHelp(
                    refusal: refusal, exclusionsUnreadable: exclusions.exclusions.isUnreadable, isOpen: isOpen,
                    name: name
                )))
            }
            .disabled(workingOn != nil)
        }
    }

    static func row(name: String, date: Date, @ViewBuilder buttons: () -> some View) -> some View {
        // The buttons stand on the middle of the row's two lines, where `LabeledContent` would set them on the first.
        MarksAfterLines(spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: name)
                    Text(date, format: .dateTime.day().month().year().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
        } marks: {
            buttons()
        }
    }

    static func unreadableRow(why: SystemError?) -> some View {
        MarksAfterLines(spacing: 8) {
            HStack(spacing: 8) {
                NotedStatus(title: Text(Self.unreadable), note: Text(verbatim: unreadableNote(why: why)))
                Spacer(minLength: 8)
            }
        } marks: {
            ShowInFinderButton(url: PreferenceBackup.defaultDirectory)
        }
    }

    /// Why no copy can be listed, with what macOS answered when it said.
    static func unreadableNote(why: SystemError?) -> String {
        let note = String(localized: unreadableNote)
        return why.map { FileProblem.failed($0).said(after: note, about: PreferenceBackup.defaultDirectory) } ?? note
    }

    /// What the Put Back button says it does or why it can't, here in Settings, beside the Exclusions tab.
    static func putBackHelp(
        refusal: PreferenceBackup.Restored?, exclusionsUnreadable: Bool, isOpen: Bool, name: String
    ) -> String {
        switch refusal {
        case .exclusionsNotKnown?:
            exclusionsUnreadable
                ? String(localized: "Peel cannot read your exclusions, so it puts nothing back. Start the list over in the Exclusions tab.")
                : String(localized: "Checking…")
        case .excluded?:
            String(localized: "This app is excluded, so Peel leaves its settings alone. Change that in the Exclusions tab.")
        default:
            isOpen
                ? String(localized: "Quit \(name) first, or it can write its own settings over these.")
                : String(localized: "Puts these settings back, after saving the ones the app has now.")
        }
    }

    /// Whether the app a copy belongs to is running, by the rule a reset uses: the app, its helpers, and another
    /// copy of it that writes the same settings, but no extension of it.
    private func isRunning(_ bundleIdentifier: String) -> Bool {
        guard let app = library.apps.first(where: { $0.bundleIdentifier == bundleIdentifier }) else {
            return !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
        }
        return !RunningCopies.toQuitBeforeAReset(of: app, among: RunningCopies.current, installedApps: library.apps)
            .isEmpty
    }

    private func refreshOpenApps() {
        openApps = Set((copies ?? []).map(\.bundleIdentifier).filter(isRunning))
    }

    /// Where the apps whose settings `copy` holds are installed, which an exclusion of a place reaches.
    private func places(of copy: PreferenceBackup.Copy) -> [URL] {
        library.apps.filter { $0.bundleIdentifier == copy.bundleIdentifier }.map(\.url)
    }

    private func putBack(_ copy: PreferenceBackup.Copy, named name: String) async {
        workingOn = copy.id
        defer { workingOn = nil }
        // Asked again at the moment of Put Back and before the settings in use are cleared: an app opened since the
        // row was drawn would write its own settings over these when it quits.
        let restored = await QuitGuard.shared.run {
            await PreferenceBackup.restore(
                from: copy.folder,
                of: copy.bundleIdentifier,
                installedAt: places(of: copy),
                exclusions: ExclusionsStore.shared.exclusions
            ) { @MainActor in
                isRunning(copy.bundleIdentifier)
            }
        }
        // The settings the app had until now may have become a copy of their own.
        SavedSettings.shared.reload()
        switch restored {
        case .complete:
            break
        case .incomplete(let clearedSome):
            failure = Failure(
                title: String(localized: "Not all of the settings saved for \(name) could be put back."),
                message: PreferenceBackup.Restored.saidAfterIncomplete(clearedSome: clearedSome)
            )
        case .notSaved(let why):
            failure = Failure(title: String(localized: "Peel couldn’t save the settings \(name) has now, so it put nothing back."), message: why.sentence)
        case .copyUnreadable(let why):
            failure = Failure(title: String(localized: "Peel couldn’t read the settings saved for \(name), so it put nothing back."), message: why.sentence(about: copy.folder))
        case .appIsOpen:
            failure = Failure(title: String(localized: "Quit \(name) first, or it can write its own settings over these."), message: "")
        case .exclusionsNotKnown:
            failure = Failure(
                title: String(localized: "Peel couldn’t read your exclusions"),
                message: exclusions.nothingMovesUntilStartedOver
            )
        case .excluded:
            failure = Failure(
                title: String(localized: "This app is excluded"),
                message: String(localized: "Peel leaves its settings alone. Change that in the Exclusions tab.")
            )
        }
    }

    private func moveToTrash(_ copy: PreferenceBackup.Copy, named name: String) async {
        workingOn = copy.id
        defer { workingOn = nil }
        // Measured before the move, since nothing is left at that path after it.
        let size = await FileSize.reclaimableSize(of: copy.folder)
        await QuitGuard.shared.run {
            let source = "Settings Saved for \(name)"
            let measured = [URL: Int64](measured: [(copy.folder, size)])
            let result = await history.moving(
                tool: .applications, source: source, sourceKey: "savedSettings.\(name)", sizes: measured
            ) {
                await TrashService(exclusions: ExclusionsStore.shared.exclusions).trash([copy.folder])
            }
            if let reason = result.failures.first?.reason {
                failure = Failure(title: String(localized: "The copy couldn’t be moved to the Trash."), message: reason.explanation)
            }
            await history.record(
                result,
                tool: .applications,
                source: source,
                sourceKey: "savedSettings.\(name)",
                sizes: measured
            )
        }
        SavedSettings.shared.reload()
    }

    private var trashQuestion: Text {
        guard let copy = copyToTrash else { return Text(verbatim: "") }
        let name = library.name(forReference: copy.bundleIdentifier)
        return Text("Move the settings saved for \(name) on \(copy.date, format: .dateTime.day().month().year().hour().minute()) to the Trash?")
    }

    private var putBackQuestion: Text {
        guard let copy = copyToPutBack else { return Text(verbatim: "") }
        let name = library.name(forReference: copy.bundleIdentifier)
        return Text("Put back the settings saved for \(name) on \(copy.date, format: .dateTime.day().month().year().hour().minute())?")
    }

    private var isAskingToPutBack: Binding<Bool> {
        Binding(
            get: { copyToPutBack != nil },
            set: { if !$0 { copyToPutBack = nil } }
        )
    }

    private var isAskingToTrash: Binding<Bool> {
        Binding(
            get: { copyToTrash != nil },
            set: { if !$0 { copyToTrash = nil } }
        )
    }

    private var isShowingFailure: Binding<Bool> {
        Binding(
            get: { failure != nil },
            set: { if !$0 { failure = nil } }
        )
    }

    private struct Failure {
        let title: String
        let message: String
    }
}
