public import AppKit

/// A checkbox for a row of a list, which shows a picture of AppKit's own. An `NSButton` holds a whole SwiftUI view,
/// too slow to make for each row a fast scroll brings in, so one is made only for a look no row has shown yet.
public final class RowCheckbox: NSControl {
    fileprivate struct Look: Hashable {
        let state: NSControl.StateValue
        let isDimmed: Bool
        let isPressed: Bool
        let size: NSControl.ControlSize
        let isInKeyWindow: Bool
        let isOnChosenRow: Bool
        let appearance: NSAppearance.Name
        let scale: CGFloat
    }

    private static var sizes: [NSControl.ControlSize: CGSize] = [:]

    private var look: Look?
    private(set) var picture: CGImage?
    /// AppKit's own checkbox, shown until there is a picture of this look.
    private var original: NSButton?
    private var isPressed = false { didSet { needsLayout = true } }

    /// Dimmed as a checkbox that can't be changed. It says nothing of `isEnabled`: a page at rest turns its checkboxes
    /// off and leaves how they look.
    public var isDimmed = false { didSet { if isDimmed != oldValue { needsLayout = true } } }

    @objc public dynamic var state = NSControl.StateValue.off {
        didSet {
            guard state != oldValue else { return }
            needsLayout = true
            if window != nil { NSAccessibility.post(element: self, notification: .valueChanged) }
        }
    }

    public static func size(at controlSize: NSControl.ControlSize) -> CGSize {
        if let size = sizes[controlSize] { return size }
        let size = original(at: controlSize).intrinsicContentSize
        sizes[controlSize] = size
        return size
    }

    /// Not `init(checkboxWithTitle:target:action:)`, which sizes the button to its title twice on the way.
    private static func original(at controlSize: NSControl.ControlSize) -> NSButton {
        let button = NSButton(frame: .zero)
        button.setButtonType(.switch)
        button.title = ""
        button.controlSize = controlSize
        return button
    }

    // MARK: Look

    public override var wantsUpdateLayer: Bool { true }

    public override func updateLayer() {
        layer?.contents = picture
    }

    public override func layout() {
        super.layout()
        guard let look = lookNow() else { return }
        let picture = CheckboxPictures.shared[look]
        guard look != self.look || picture !== self.picture else { return }
        self.look = look
        self.picture = picture
        needsDisplay = true
        original?.removeFromSuperview()
        original = picture == nil ? addOriginal(look) : nil
        guard original != nil else { return }
        // Drawn here, while AppKit lays out the window, the picture would cost the buttons beside it the look of their
        // chosen row.
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated { self?.takePicture() }
        }
    }

    private func lookNow() -> Look? {
        guard let window, !bounds.isEmpty else { return nil }
        let row = sequence(first: self as NSView, next: \.superview).lazy.compactMap { $0 as? NSTableRowView }.first
        return Look(
            state: state, isDimmed: isDimmed, isPressed: isPressed, size: controlSize,
            isInKeyWindow: window.isKeyWindow, isOnChosenRow: row?.interiorBackgroundStyle == .emphasized,
            appearance: effectiveAppearance.name, scale: window.backingScaleFactor
        )
    }

    private func addOriginal(_ look: Look) -> NSButton {
        let button = Self.original(at: look.size)
        button.frame = bounds
        button.allowsMixedState = look.state == .mixed
        button.state = look.state
        button.isEnabled = !look.isDimmed
        button.isHighlighted = look.isPressed
        button.refusesFirstResponder = true
        button.setAccessibilityElement(false)
        button.cell?.setAccessibilityElement(false)
        addSubview(button)
        return button
    }

    private func takePicture() {
        guard let look, look == lookNow() else { return }
        if CheckboxPictures.shared[look] == nil {
            let button = addOriginal(look)
            defer { button.removeFromSuperview() }
            guard let bitmap = button.bitmapImageRepForCachingDisplay(in: button.bounds) else { return }
            button.cacheDisplay(in: button.bounds, to: bitmap)
            CheckboxPictures.shared[look] = bitmap.cgImage
        }
        needsLayout = true
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        CheckboxPictures.shared.follow(self, while: window != nil)
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    // MARK: Clicks

    public override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    public override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return super.mouseDown(with: event) }
        isPressed = true
    }

    public override func mouseDragged(with event: NSEvent) {
        guard isEnabled else { return super.mouseDragged(with: event) }
        isPressed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    public override func mouseUp(with event: NSEvent) {
        guard isPressed else { return }
        isPressed = false
        performClick(nil)
    }

    public override func performClick(_ sender: Any?) {
        guard isEnabled else { return }
        state = state == .on ? .off : .on
        sendAction(action, to: target)
    }

    // MARK: Accessibility

    public override func isAccessibilityElement() -> Bool { true }

    public override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }

    public override func accessibilityValue() -> Any? { state == .mixed ? 2 : state.rawValue }

    public override func isAccessibilityEnabled() -> Bool { isEnabled }

    public override func accessibilityPerformPress() -> Bool {
        performClick(nil)
        return isEnabled
    }

    /// Opens what a right click on it opens, the row's menu, even while the checkbox cannot be changed.
    public override func accessibilityPerformShowMenu() -> Bool {
        guard window != nil else { return false }
        // From the run loop, as AppKit opens a view's menu, so VoiceOver has its answer before the menu holds the
        // main thread.
        RunLoop.main.perform { [weak self] in
            MainActor.assumeIsolated { self?.rightClick() }
        }
        return true
    }

    private func rightClick() {
        guard let window else { return }
        let center = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
        guard let event = NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: center,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ) else { return }
        rightMouseDown(with: event)
    }
}

/// The picture of each look, and the checkboxes that look again when their window becomes key or stops being key, and
/// when a color or a setting of Accessibility > Display changes: AppKit tells only its own controls.
@MainActor
private final class CheckboxPictures: NSObject {
    static let shared = CheckboxPictures()

    private var pictures: [RowCheckbox.Look: CGImage] = [:]
    private let checkboxes = NSHashTable<RowCheckbox>.weakObjects()

    override private init() {
        super.init()
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(lookAgain), name: name, object: nil)
        }
        center.addObserver(
            self, selector: #selector(takeAgain), name: NSColor.systemColorsDidChangeNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(takeAgain),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
    }

    subscript(look: RowCheckbox.Look) -> CGImage? {
        get { pictures[look] }
        set { pictures[look] = newValue }
    }

    func follow(_ checkbox: RowCheckbox, while isOnScreen: Bool) {
        if isOnScreen { checkboxes.add(checkbox) } else { checkboxes.remove(checkbox) }
    }

    @objc private func lookAgain() {
        for checkbox in checkboxes.allObjects { checkbox.needsLayout = true }
    }

    @objc private func takeAgain() {
        pictures = [:]
        lookAgain()
    }
}
