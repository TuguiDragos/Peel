import SwiftUI

/// A checkbox that also resets the app's privacy permissions during a reset, with its circled i. It is off until the
/// user selects it, because History can't bring the permissions back.
struct PrivacyResetRow: View {
    @Environment(\.redactionReasons) private var redaction
    @Binding var isOn: Bool
    let detail: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            checkbox($isOn)
                .looksAtRest(like: checkbox(.constant(isOn)))
                // In a skeleton, the checkbox and its words as a box and a bar, where they stand.
                .opacity(redaction.contains(.placeholder) ? 0 : 1)
                .overlay(alignment: .leading) {
                    if redaction.contains(.placeholder) {
                        HStack(spacing: 6) {
                            NativeCheckbox(isOn: .constant(false), label: "")
                                .drawnInSkeleton(cornerRadius: 3.5)
                            SkeletonText(String(localized: "Also reset privacy permissions"))
                        }
                    }
                }
            InfoNote(name: String(localized: "Reset privacy permissions"), detail: detail)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
    }

    private func checkbox(_ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text("Also reset privacy permissions")
        }
        .toggleStyle(.checkbox)
    }
}
