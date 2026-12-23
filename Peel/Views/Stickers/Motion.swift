import SwiftUI

/// The three speeds of animation: `touch` for what answers the pointer or comes where nothing stood, `step` for what
/// changes in place, `settle` for what arrives and moves the layout. Use one of them rather than a new duration.
enum Motion {
    case touch
    case step
    case settle

    /// Whether an animated change moves something, or only changes it in place, such as its opacity or its color.
    /// Reduce Motion turns off `movement` only: Apple's accessibility guidance asks for fades in place of movement,
    /// not for no animation at all.
    enum Kind {
        case fade
        case movement
    }

    var duration: Double {
        switch self {
        case .touch: 0.12
        case .step: 0.22
        case .settle: 0.32
        }
    }

    var animation: Animation {
        .smooth(duration: duration)
    }
}

extension View {
    func motion(_ speed: Motion = .step, _ kind: Motion.Kind = .fade, value: some Equatable) -> some View {
        modifier(MotionModifier(speed: speed, kind: kind, value: value))
    }

    /// Shows everything that changes with `answer` at once, whatever would animate it otherwise: what a scan found
    /// takes the place of what stood in for it in one frame, the figures too.
    func showsAtOnce(_ answer: some Equatable) -> some View {
        transaction(value: answer) { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }

    /// A number's digits roll to `value`, down when it falls and up when it rises, or fade there under Reduce Motion.
    func numberTransition(value: Double) -> some View {
        modifier(NumberTransition(value: value))
    }
}

/// SwiftUI rolls the digits of `numericText` under Reduce Motion too, so this asks first.
struct NumberTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: Double

    static func transition(to value: Double, reducingMotion: Bool) -> ContentTransition {
        reducingMotion ? .opacity : .numericText(value: value)
    }

    func body(content: Content) -> some View {
        content.contentTransition(Self.transition(to: value, reducingMotion: reduceMotion))
    }
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let speed: Motion
    let kind: Motion.Kind
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reduceMotion && kind == .movement ? nil : speed.animation, value: value)
    }
}
