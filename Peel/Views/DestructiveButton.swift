import SwiftUI

/// A button that removes something, drawn in red while it can be pressed. Off, by itself or by what holds it, it looks
/// like any other button that is off: SwiftUI draws a destructive button's red the same whether it can be pressed or
/// not, on macOS 26 and 27 alike.
struct DestructiveButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(title, role: isEnabled ? .destructive : nil, action: action)
    }
}
