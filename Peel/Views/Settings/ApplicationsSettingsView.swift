import PeelCore
import SwiftUI

/// What Peel asks and selects on the pages of Applications.
struct ApplicationsSettingsView: View {
    static let movingNote: LocalizedStringResource = "Without it, Move to Trash moves what is selected right away, resets the privacy permissions of the app, and removes it from the Dock. History cannot bring the permissions back. Peel still asks when it has a warning to show."
    static let quittingNote: LocalizedStringResource = "Without it, Peel asks an open app to quit as soon as you press Move to Trash, as Quit in its menu does. The app can still ask you to save your work, and Peel never forces an app to quit without asking."
    static let selectingAllNote: LocalizedStringResource = "Without it, Select All and Command-A select every row right away, including the rows under Review Before Removing. What Peel never moves stays unselected."
    static let everythingNote: LocalizedStringResource = "Without it, Peel selects only what it recommends. With it, the rows under Review Before Removing start selected too. What Peel never moves stays unselected."
    static let advice: LocalizedStringResource = "Peel recommends leaving these at their defaults. Change one only if you know what it does."

    @AppStorage(SettingsKey.asksBeforeMoving, store: PeelPreferences.store) private var asksBeforeMoving = true
    @AppStorage(SettingsKey.asksBeforeQuitting, store: PeelPreferences.store) private var asksBeforeQuitting = true
    @AppStorage(SettingsKey.asksBeforeSelectingAll, store: PeelPreferences.store)
    private var asksBeforeSelectingAll = true
    @AppStorage(SettingsKey.selectsEverything, store: PeelPreferences.store) private var selectsEverything = false

    var body: some View {
        Form {
            Section("What Peel Asks") {
                row("Ask before moving an app to the Trash", $asksBeforeMoving, Self.movingNote, SettingsKey.asksBeforeMoving)
                row("Ask before quitting an open app", $asksBeforeQuitting, Self.quittingNote, SettingsKey.asksBeforeQuitting)
                row(
                    "Ask before Select All adds what Peel does not recommend", $asksBeforeSelectingAll,
                    Self.selectingAllNote, SettingsKey.asksBeforeSelectingAll
                )
            }

            Section {
                row(
                    "Open the page of an app with everything selected", $selectsEverything, Self.everythingNote,
                    SettingsKey.selectsEverything
                )
            } header: {
                Text("What Peel Selects")
            } footer: {
                VStack(spacing: 12) {
                    Self.warning
                    Button("Restore Defaults", action: SettingsKey.restoreApplicationsDefaults)
                        .disabled(isAtItsDefaults)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            }
        }
        .groupedForm()
    }

    /// One text, so the symbol stays beside the first word however the sentence breaks.
    static var warning: some View {
        Text("\(Text(Image(systemName: "exclamationmark.triangle.fill")).foregroundStyle(.orange)) \(Text(advice))")
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(Text(advice))
    }

    private func row(
        _ title: LocalizedStringResource, _ isOn: Binding<Bool>, _ detail: LocalizedStringResource, _ key: String
    ) -> some View {
        SettingSwitchRow(title: title, isOn: isOn, detail: detail, isForced: SettingsKey.isForced(key))
    }

    /// Whether Restore Defaults has nothing to change: a setting a configuration profile sets is not its to restore.
    private var isAtItsDefaults: Bool {
        [
            (SettingsKey.asksBeforeMoving, asksBeforeMoving),
            (SettingsKey.asksBeforeQuitting, asksBeforeQuitting),
            (SettingsKey.asksBeforeSelectingAll, asksBeforeSelectingAll),
            (SettingsKey.selectsEverything, !selectsEverything),
        ].allSatisfy { key, isAtItsDefault in isAtItsDefault || SettingsKey.isForced(key) }
    }
}

extension UninstallQuestions {
    /// As Settings > Applications has them at this moment.
    static var chosen: UninstallQuestions {
        let store = PeelPreferences.store
        return UninstallQuestions(
            beforeQuitting: store.isOn(SettingsKey.asksBeforeQuitting, whenNeverSet: true),
            beforeMoving: store.isOn(SettingsKey.asksBeforeMoving, whenNeverSet: true)
        )
    }
}
