import SwiftUI

/// A setting's switch beside its title and circled i. A setting a configuration profile sets can't be changed from
/// Peel, so its switch is off and says why, as Tweaks says it.
struct SettingSwitchRow: View {
    let title: LocalizedStringResource
    let isOn: Binding<Bool>
    let detail: LocalizedStringResource
    var isDisabled = false
    var isForced = false
    /// macOS has not said yet what the setting holds: the row says so where its switch stands, and the switch keeps its
    /// place unseen rather than show a guess.
    var isChecking = false

    var body: some View {
        LabeledContent {
            // The unseen switch keeps the row its height and the baseline the title lines up with, and the words end
            // where the switch ends.
            ZStack(alignment: .trailing) {
                Toggle(isOn: isOn) { EmptyView() }
                    .labelsHidden()
                    .accessibilityLabel(Text(title))
                    .disabled(isDisabled || isForced || isChecking)
                    .opacity(isChecking ? 0 : 1)
                    .accessibilityHidden(isChecking)
                if isChecking {
                    StatusLabel(title: Text("Checking…"), systemImage: "hourglass", tint: .secondary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                }
            }
        } label: {
            SettingTitle(title: title, detail: detail, isForced: isForced)
        }
    }
}

/// A setting's title with its circled i and, at the title's end, why its control is off: a configuration profile sets
/// it. On the title's baseline: beside the control, it made the row taller.
struct SettingTitle: View {
    let title: LocalizedStringResource
    let detail: LocalizedStringResource
    let isForced: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            titled(title, detail)
            if isForced {
                Spacer(minLength: 8)
                LockedByAProfile()
            }
        }
    }
}

/// What a control says beside it while a configuration profile sets what it changes.
struct LockedByAProfile: View {
    var body: some View {
        StatusLabel(title: Text("Locked by a profile"), systemImage: "lock", tint: .accentColor)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
