import SwiftUI

/// A checkbox that also resets the app's privacy permissions during a reset, with its circled i. It is off until the
/// user selects it, because History can't bring the permissions back.
struct PrivacyResetRow: View {
    @Binding var isOn: Bool
    let detail: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Toggle(isOn: $isOn) {
                Text("Also reset privacy permissions")
            }
            .toggleStyle(.checkbox)
            InfoNote(name: String(localized: "Reset privacy permissions"), detail: detail)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
    }
}
