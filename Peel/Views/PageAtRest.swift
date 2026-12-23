import SwiftUI

extension EnvironmentValues {
    /// Whether the page around this rests while Peel works on it: its controls are off, and look as they did.
    @Entry var isAtRest = false
}

extension View {
    /// Turns off what is in this while `isAtRest` holds, for VoiceOver too, and leaves how it looks: what dims it then
    /// dims all of it once.
    func rests(while isAtRest: Bool) -> some View {
        disabled(isAtRest)
            .transformEnvironment(\.isAtRest) { $0 = $0 || isAtRest }
    }

    /// Gives buttons a style of macOS, without its look for a button that is off while their page rests.
    func buttonStyle(keptAtRest style: some PrimitiveButtonStyle) -> some View {
        buttonStyle(KeptAtRest(style: style))
    }

    /// Draws `look` in place of this while the page rests: a copy, that does nothing, of a control macOS would dim.
    func looksAtRest(like look: some View) -> some View {
        modifier(LookAtRest(look: look))
    }
}

/// Whether a control looks on: while its page rests, whether it was on before.
@propertyWrapper
struct LooksOn: DynamicProperty {
    private final class Memory {
        var wasOn = true
    }

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isAtRest) private var isAtRest
    @State private var memory = Memory()

    var wrappedValue: Bool { isAtRest ? memory.wasOn : isEnabled }

    func update() {
        if !isAtRest { memory.wasOn = isEnabled }
    }
}

private struct KeptAtRest<Style: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    let style: Style

    func makeBody(configuration: Configuration) -> some View {
        KeptButton(configuration: configuration, style: style)
    }
}

private struct KeptButton<Style: PrimitiveButtonStyle>: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let style: Style
    @Environment(\.isAtRest) private var isAtRest

    var body: some View {
        Button(configuration)
            .buttonStyle(style)
            .looksAtRest(
                like: Button(role: configuration.role, action: {}, label: { configuration.label }).buttonStyle(style)
            )
            // With a copy over it, SwiftUI leaves a button drawn as words alone without its name.
            .accessibilityLabel { name in
                if isAtRest { configuration.label } else { name }
            }
    }
}

private struct LookAtRest<Look: View>: ViewModifier {
    let look: Look
    @LooksOn private var looksOn
    @Environment(\.isAtRest) private var isAtRest

    func body(content: Content) -> some View {
        content
            // With no opacity at all it would be gone for VoiceOver too.
            .opacity(isAtRest ? 0.001 : 1)
            .overlay {
                if isAtRest {
                    look
                        .environment(\.isEnabled, looksOn)
                        // In a list the title of a menu and the shape under it would each be dimmed by itself.
                        .compositingGroup()
                        .focusable(false)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .animation(nil, value: isAtRest)
    }
}
