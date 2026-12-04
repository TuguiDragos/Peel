import SwiftUI

/// A setting's switch beside its title and circled i. A setting a configuration profile sets can't be changed from
/// Peel, so its switch is off and says why, as Tweaks says it.
struct SettingSwitchRow: View {
    let title: LocalizedStringResource
    let isOn: Binding<Bool>
    let detail: LocalizedStringResource
    var isDisabled = false
    var isForced = false

    var body: some View {
        LabeledContent {
            Toggle(isOn: isOn) { EmptyView() }
                .labelsHidden()
                .accessibilityLabel(Text(title))
                .disabled(isDisabled || isForced)
        } label: {
            SettingTitle(title: title, detail: detail, isForced: isForced)
        }
    }
}

/// A setting's title with its circled i and, while a configuration profile sets it, why its control is off, at the
/// title's end. On the title's baseline: beside the control, it set the row's baseline and made the row taller.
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
