import PeelCore
import SwiftUI

/// What Peel asks and selects on the pages of Applications.
struct ApplicationsSettingsView: View {
    static let movingNote: LocalizedStringResource = "Without it, Move to Trash moves what is selected right away, resets the privacy permissions of the app, and removes it from the Dock. History cannot bring the permissions back. Peel still asks when it has a warning to show."
    static let quittingNote: LocalizedStringResource = "Without it, Peel asks an open app to quit as soon as you press Move to Trash, as Quit in its menu does. The app can still ask you to save your work, and Peel never forces an app to quit without asking."
    static let selectingAllNote: LocalizedStringResource = "Without it, Select All and Command-A select every row right away, including the rows under Review Before Removing. What Peel never moves stays unselected."
    static let everythingNote: LocalizedStringResource = "Without it, Peel selects only what it recommends. With it, the rows under Review Before Removing start selected too. What Peel never moves stays unselected."
    static let advice: LocalizedStringResource = "Peel recommends leaving these at their defaults. Change one only if you know what it does."

    @AppStorage(ApplicationsSetting.asksBeforeMoving.key, store: PeelPreferences.store)
    private var asksBeforeMoving = ApplicationsSetting.asksBeforeMoving.isOnByDefault
    @AppStorage(ApplicationsSetting.asksBeforeQuitting.key, store: PeelPreferences.store)
    private var asksBeforeQuitting = ApplicationsSetting.asksBeforeQuitting.isOnByDefault
    @AppStorage(ApplicationsSetting.asksBeforeSelectingAll.key, store: PeelPreferences.store)
    private var asksBeforeSelectingAll = ApplicationsSetting.asksBeforeSelectingAll.isOnByDefault
    @AppStorage(ApplicationsSetting.selectsEverything.key, store: PeelPreferences.store)
    private var selectsEverything = ApplicationsSetting.selectsEverything.isOnByDefault

    var body: some View {
        Form {
            Section("What Peel Asks") {
                row("Ask before moving an app to the Trash", $asksBeforeMoving, Self.movingNote, .asksBeforeMoving)
                row("Ask before quitting an open app", $asksBeforeQuitting, Self.quittingNote, .asksBeforeQuitting)
                row(
                    "Ask before Select All adds what Peel does not recommend", $asksBeforeSelectingAll,
                    Self.selectingAllNote, .asksBeforeSelectingAll
                )
            }

            Section {
                row(
                    "Open the page of an app with everything selected", $selectsEverything, Self.everythingNote,
                    .selectsEverything
                )
            } header: {
                Text("What Peel Selects")
            } footer: {
                VStack(spacing: 12) {
                    Self.warning
                    Button("Restore Defaults", action: ApplicationsSetting.restoreDefaults)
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
        _ title: LocalizedStringResource, _ isOn: Binding<Bool>, _ detail: LocalizedStringResource,
        _ setting: ApplicationsSetting
    ) -> some View {
        SettingSwitchRow(title: title, isOn: isOn, detail: detail, isForced: setting.isForced)
    }

    /// Whether Restore Defaults has nothing to change: a setting a configuration profile sets is not its to restore.
    private var isAtItsDefaults: Bool {
        [
            (ApplicationsSetting.asksBeforeMoving, asksBeforeMoving),
            (.asksBeforeQuitting, asksBeforeQuitting),
            (.asksBeforeSelectingAll, asksBeforeSelectingAll),
            (.selectsEverything, selectsEverything),
        ].allSatisfy { setting, isOn in isOn == setting.isOnByDefault || setting.isForced }
    }
}

extension UninstallQuestions {
    /// As Settings > Applications has them at this moment.
    static var chosen: UninstallQuestions {
        UninstallQuestions(
            beforeQuitting: ApplicationsSetting.asksBeforeQuitting.isOn(),
            beforeMoving: ApplicationsSetting.asksBeforeMoving.isOn()
        )
    }
}
