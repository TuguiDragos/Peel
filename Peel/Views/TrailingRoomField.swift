import AppKit
import SwiftUI

struct TrailingRoomField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String?
    let label: String
    let room: CGFloat
    let onSubmit: () -> Void
    let onEndEditing: () -> Void
    let onCancel: () -> String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit, onEndEditing: onEndEditing, onCancel: onCancel)
    }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.cell?.sendsActionOnEndEditing = false
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submit)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.text = $text
        context.coordinator.onSubmit = onSubmit
        context.coordinator.onEndEditing = onEndEditing
        context.coordinator.onCancel = onCancel
        let composing = (field.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
        if !composing, field.stringValue != text {
            field.stringValue = text
        }
        field.placeholderString = prompt
        field.setAccessibilityLabel(label)
        field.isEnabled = context.environment.isEnabled
        field.room = room
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var onSubmit: () -> Void
        var onEndEditing: () -> Void
        var onCancel: () -> String

        init(
            text: Binding<String>,
            onSubmit: @escaping () -> Void,
            onEndEditing: @escaping () -> Void,
            onCancel: @escaping () -> String
        ) {
            self.text = text
            self.onSubmit = onSubmit
            self.onEndEditing = onEndEditing
            self.onCancel = onCancel
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let editor = notification.userInfo?["NSFieldEditor"] as? NSText else { return }
            text.wrappedValue = editor.string
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            onEndEditing()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            handle(commandSelector) { shown in
                textView.string = shown
                textView.selectAll(nil)
            }
        }

        func handle(_ command: Selector, showing show: (String) -> Void) -> Bool {
            guard command == #selector(NSResponder.cancelOperation(_:)) else { return false }
            show(onCancel())
            return true
        }

        @objc func submit() {
            onSubmit()
        }
    }

    class Field: NSTextField {
        private var observers: [any NSObjectProtocol] = []

        override class var cellClass: AnyClass? {
            get { Cell.self }
            set {}
        }

        var room: CGFloat {
            get { (cell as? Cell)?.room ?? 0 }
            set {
                guard let cell = cell as? Cell, cell.room != newValue else { return }
                cell.room = newValue
                needsDisplay = true
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for token in observers { NotificationCenter.default.removeObserver(token) }
            observers = []
            guard let window else { return }
            let ends: [(Notification.Name, NSWindow?)] = [
                (NSWindow.willCloseNotification, window), (NSApplication.willTerminateNotification, nil),
            ]
            for (name, object) in ends {
                let token = NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) {
                    [weak self] _ in
                    MainActor.assumeIsolated { self?.finishEditing() }
                }
                observers.append(token)
            }
        }

        var isBeingEdited: Bool {
            currentEditor() != nil
        }

        private func finishEditing() {
            guard isBeingEdited else { return }
            window?.makeFirstResponder(nil)
        }

        isolated deinit {
            for token in observers { NotificationCenter.default.removeObserver(token) }
        }
    }

    final class Cell: NSTextFieldCell {
        var room: CGFloat = 0

        override func drawingRect(forBounds rect: NSRect) -> NSRect {
            var drawn = super.drawingRect(forBounds: rect)
            drawn.size.width = max(0, drawn.size.width - room)
            return drawn
        }

        override func resetCursorRect(_ cellFrame: NSRect, in controlView: NSView) {
            var text = cellFrame
            text.size.width = max(0, text.size.width - room)
            super.resetCursorRect(text, in: controlView)
        }
    }
}
