import AppKit
import PeelCore
import SwiftUI

/// AppKit's checkbox, for the rows of a list. SwiftUI asks a checkbox `Toggle` for its size each time the list measures
/// a row, which drops frames while a long list scrolls. This one reads its size once.
struct NativeCheckbox: NSViewRepresentable {
    @Binding var isOn: Bool
    let label: String
    var help: String?
    var hint: String?
    var isMixed = false

    func makeCoordinator() -> Coordinator {
        Coordinator(isOn: $isOn)
    }

    func makeNSView(context: Context) -> Host {
        let host = Host()
        host.checkbox.target = context.coordinator
        host.checkbox.action = #selector(Coordinator.toggle(_:))
        host.checkbox.state = state
        update(host.checkbox, in: context)
        return host
    }

    func updateNSView(_ host: Host, context: Context) {
        context.coordinator.isOn = $isOn
        host.show(state)
        update(host.checkbox, in: context)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView host: Host, context: Context) -> CGSize? {
        RowCheckbox.size(at: host.checkbox.controlSize)
    }

    /// Holds the checkbox one level below the view SwiftUI hosts, so it answers VoiceOver's Show Menu itself.
    /// SwiftUI answers it for the view it hosts and opens nothing while that view is disabled, which would take the
    /// row's menu away from a row that cannot be selected.
    final class Host: NSView {
        let checkbox = RowCheckbox(frame: .zero)
        private var waitingState: NSControl.StateValue?

        init() {
            super.init(frame: .zero)
            checkbox.autoresizingMask = [.width, .height]
            addSubview(checkbox)
        }

        required init?(coder: NSCoder) {
            nil
        }

        /// Gives the checkbox a state at the next layout, before the next frame and once SwiftUI has finished updating.
        /// As the state changes AppKit can ask SwiftUI for the row's accessibility elements, for a client that watches
        /// Peel, and SwiftUI can't answer that in the middle of an update: it goes round in a cycle for good.
        func show(_ state: NSControl.StateValue) {
            waitingState = checkbox.state == state ? nil : state
            if waitingState != nil { needsLayout = true }
        }

        override func layout() {
            super.layout()
            guard let waitingState else { return }
            self.waitingState = nil
            checkbox.state = waitingState
        }
    }

    private var state: NSControl.StateValue {
        isMixed ? .mixed : isOn ? .on : .off
    }

    private func update(_ checkbox: RowCheckbox, in context: Context) {
        let size = NSControl.ControlSize(context.environment.controlSize) ?? .regular
        let isEnabled = context.environment.isEnabled
        if checkbox.controlSize != size { checkbox.controlSize = size }
        if checkbox.isEnabled != isEnabled { checkbox.isEnabled = isEnabled }
        // At rest it keeps the look it had.
        if !context.environment.isAtRest { checkbox.isDimmed = !isEnabled }
        // Read so that SwiftUI comes here when the row is chosen, whose checkbox is then drawn lighter.
        _ = context.environment.backgroundProminence
        checkbox.needsLayout = true
        if checkbox.accessibilityLabel() != label { checkbox.setAccessibilityLabel(label) }
        if checkbox.toolTip != help { checkbox.toolTip = help }
        if checkbox.accessibilityHelp() != hint ?? help { checkbox.setAccessibilityHelp(hint ?? help) }
    }

    final class Coordinator: NSObject {
        var isOn: Binding<Bool>

        init(isOn: Binding<Bool>) {
            self.isOn = isOn
        }

        @objc func toggle(_ checkbox: RowCheckbox) {
            isOn.wrappedValue = checkbox.state == .on
        }
    }
}

extension VerticalAlignment {
    /// The middle of the first line of a checkbox's title, which the checkbox is centered on.
    nonisolated static let checkboxTitleLine = VerticalAlignment(CheckboxTitleLine.self)

    private nonisolated enum CheckboxTitleLine: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions[VerticalAlignment.center]
        }
    }
}

extension View {
    /// Draws this view as a checkbox's title, dimmed two levels when disabled, as SwiftUI dims its checkbox's label.
    func checkboxTitle() -> some View {
        modifier(CheckboxTitleStyle())
    }

    /// Marks this text as the first line of a checkbox's title, whose middle is its baseline less half its cap height,
    /// where AppKit centers a checkbox beside its title.
    func checkboxTitleLine() -> some View {
        modifier(CheckboxTitleLineGuide())
    }
}

private struct CheckboxTitleStyle: ViewModifier {
    @LooksOn private var looksOn

    func body(content: Content) -> some View {
        if looksOn {
            content
        } else {
            content.foregroundStyle(.tertiary, .quaternary, .quinary)
        }
    }
}

private struct CheckboxTitleLineGuide: ViewModifier {
    @Environment(\.font) private var font
    @Environment(\.fontResolutionContext) private var fontContext

    func body(content: Content) -> some View {
        let capHeight = CTFontGetCapHeight((font ?? .body).resolve(in: fontContext).ctFont)
        content.alignmentGuide(.checkboxTitleLine) { $0[.firstTextBaseline] - capHeight / 2 }
    }
}
