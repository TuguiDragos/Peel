import AppKit
@testable import PeelCore
import Testing

@MainActor
final class RowCheckboxTests {
    private nonisolated static let states: [NSControl.StateValue] = [.off, .on, .mixed]
    private var windows: [NSWindow] = []

    private final class Row: NSView {
        var clicks: [NSPoint] = []
        var releases: [NSPoint] = []
        var rightClicks: [NSPoint] = []

        override func mouseDown(with event: NSEvent) { clicks.append(event.locationInWindow) }
        override func mouseUp(with event: NSEvent) { releases.append(event.locationInWindow) }
        override func rightMouseDown(with event: NSEvent) { rightClicks.append(event.locationInWindow) }
    }

    private final class SharpWindow: NSWindow {
        override var backingScaleFactor: CGFloat { 2 }
    }

    @MainActor
    private final class Clicks: NSObject {
        var states: [NSControl.StateValue] = []

        @objc func clicked(_ checkbox: RowCheckbox) { states.append(checkbox.state) }
    }

    private func row<Kind: NSView>(_ kind: Kind.Type = Row.self) -> (NSWindow, Kind) {
        let window = SharpWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.borderless], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        windows.append(window)
        let row = Kind(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        window.contentView = row
        return (window, row)
    }

    private func checkbox(in row: NSView, at size: NSControl.ControlSize = .regular) -> RowCheckbox {
        let checkbox = RowCheckbox(frame: NSRect(origin: CGPoint(x: 20, y: 30), size: RowCheckbox.size(at: size)))
        checkbox.controlSize = size
        row.addSubview(checkbox)
        return checkbox
    }

    private func appKits(like checkbox: RowCheckbox, in row: NSView) -> NSButton {
        let button = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        button.controlSize = checkbox.controlSize
        button.frame = checkbox.frame.offsetBy(dx: 40, dy: 0)
        button.allowsMixedState = checkbox.state == .mixed
        button.state = checkbox.state
        button.isEnabled = !checkbox.isDimmed
        row.addSubview(button)
        return button
    }

    private func settle(_ checkboxes: [RowCheckbox]) {
        let deadline = Date(timeIntervalSinceNow: 5)
        while !checkboxes.allSatisfy({ $0.subviews.isEmpty }), Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
            checkboxes.forEach { $0.window?.layoutIfNeeded() }
        }
    }

    private func pixels(of view: NSView, in row: NSView) throws -> [UInt8] {
        row.layoutSubtreeIfNeeded()
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return Array(UnsafeBufferPointer(start: try #require(bitmap.bitmapData), count: bitmap.bytesPerPlane))
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    @Test(arguments: states, [NSControl.ControlSize.regular, .small])
    func looksAsAppKitsCheckbox(state: NSControl.StateValue, size: NSControl.ControlSize) throws {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for (isDimmed, isPressed) in [(false, false), (false, true), (true, false)] {
                let (window, row) = row()
                row.appearance = NSAppearance(named: appearance)
                let checkbox = checkbox(in: row, at: size)
                checkbox.state = state
                checkbox.isDimmed = isDimmed
                if isPressed { checkbox.mouseDown(with: try mouse(.leftMouseDown, at: .zero, in: window)) }
                let button = appKits(like: checkbox, in: row)
                button.isHighlighted = isPressed

                let appKits = try pixels(of: button, in: row)
                #expect(appKits.contains { $0 != 0 })
                #expect(alike(try pixels(of: checkbox, in: row), appKits))
                settle([checkbox])
                #expect(checkbox.subviews.isEmpty)
                #expect(alike(try pixels(of: checkbox, in: row), appKits))
            }
        }
    }

    private func alike(_ one: [UInt8], _ other: [UInt8]) -> Bool {
        one.count == other.count && zip(one, other).allSatisfy { abs(Int($0) - Int($1)) <= 1 }
    }

    @Test(arguments: states)
    func aChosenRowHasItsOwnLookAndLeavesTheOtherRowsTheirs(state: NSControl.StateValue) throws {
        let (_, chosen) = row(NSTableRowView.self)
        let (_, other) = row(NSTableRowView.self)
        chosen.isEmphasized = true
        chosen.isSelected = true
        let checkboxes = [chosen, other].map { checkbox(in: $0) }
        checkboxes.forEach { $0.state = state }
        let buttons = zip(checkboxes, [chosen, other]).map { appKits(like: $0, in: $1) }

        func looks(_ views: [NSView]) throws -> [[UInt8]] {
            try zip(views, [chosen, other]).map { try pixels(of: $0, in: $1) }
        }
        for isChosen in [true, false] {
            (chosen.isSelected, other.isEmphasized, other.isSelected) = (isChosen, !isChosen, !isChosen)
            checkboxes.forEach { $0.needsLayout = true }
            for _ in 0..<2 {
                let (own, appKits) = (try looks(checkboxes), try looks(buttons))
                #expect(!alike(appKits[0], appKits[1]))
                #expect(alike(own[0], appKits[0]) && alike(own[1], appKits[1]))
                settle(checkboxes)
            }
        }
    }

    @Test func aRowThatScrollsInHoldsNoButtonOfAppKits() {
        let (window, row) = row()
        let first = checkbox(in: row)
        window.layoutIfNeeded()
        settle([first])
        let next = checkbox(in: row)
        window.layoutIfNeeded()
        #expect(first.subviews.isEmpty && next.subviews.isEmpty)
    }

    @Test func aLayerThatDrawsWithMoreThanAColorOrAShapeIsNeverCopied() {
        let (around, fill, shape) = (CALayer(), CALayer(), CAShapeLayer())
        [fill, shape].forEach(around.addSublayer)
        #expect(RowCheckbox.copy(of: around)?.sublayers?.map { "\(type(of: $0))" } == ["CALayer", "CAShapeLayer"])

        func with<Kind: CALayer>(_ layer: Kind, _ change: (Kind) -> Void) -> CALayer {
            change(layer)
            return layer
        }
        let turned = CATransform3DMakeRotation(1, 0, 0, 1)
        let others: [(String, CALayer)] = [
            ("a picture", with(CALayer()) { $0.contents = NSImage(size: NSSize(width: 1, height: 1)) }),
            ("a shadow", with(CALayer()) { $0.shadowOpacity = 0.5 }),
            ("a border", with(CALayer()) { $0.borderWidth = 1 }),
            ("a mask", with(CALayer()) { $0.mask = CALayer() }),
            ("a filter", with(CALayer()) { $0.filters = [Self.blur] }),
            ("a filter behind", with(CALayer()) { $0.backgroundFilters = [Self.blur] }),
            ("a blend", with(CALayer()) { $0.compositingFilter = Self.blur }),
            ("a turn", with(CALayer()) { $0.transform = turned }),
            ("a turn of what is in it", with(CALayer()) { $0.sublayerTransform = turned }),
            ("a scroll", with(CALayer()) { $0.bounds.origin.x = 1 }),
            ("a depth", with(CALayer()) { $0.zPosition = 1 }),
            ("two round corners", with(CALayer()) { $0.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner] }),
            ("a stroke", with(CAShapeLayer()) { $0.strokeColor = .black }),
            ("a gradient", CAGradientLayer()), ("words", CATextLayer()), ("repeated layers", CAReplicatorLayer()),
        ]
        for (what, other) in others {
            fill.addSublayer(other)
            #expect(RowCheckbox.copy(of: around) == nil, "\(what) alone")
            other.addSublayer(CALayer())
            #expect(RowCheckbox.copy(of: around) == nil, "\(what) around another layer")
            other.removeFromSuperlayer()
        }
        shape.fillRule = .evenOdd
        #expect((RowCheckbox.copy(of: shape) as? CAShapeLayer)?.fillRule == .evenOdd)
    }

    @Test func aCopyIsCompositedAsItsLayerIs() throws {
        let layer = CALayer()
        layer.allowsGroupOpacity.toggle()
        layer.shouldRasterize.toggle()
        layer.rasterizationScale = 3
        layer.allowsEdgeAntialiasing.toggle()
        layer.edgeAntialiasingMask = .layerTopEdge
        let copy = try #require(RowCheckbox.copy(of: layer))

        #expect(copy.allowsGroupOpacity == layer.allowsGroupOpacity)
        #expect(copy.shouldRasterize == layer.shouldRasterize && copy.rasterizationScale == 3)
        #expect(copy.allowsEdgeAntialiasing == layer.allowsEdgeAntialiasing)
        #expect(copy.edgeAntialiasingMask == .layerTopEdge)
    }

    private static var blur: Any { CIFilter(name: "CIGaussianBlur") as Any }

    @Test(arguments: [
        (NotificationCenter.default, NSColor.systemColorsDidChangeNotification),
        (NSWorkspace.shared.notificationCenter, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification),
    ])
    func aChangeOfColorsCopiesTheLooksAgain(center: NotificationCenter, change: Notification.Name) {
        let rows = [row(), row()]
        let checkboxes = rows.map { checkbox(in: $0.1) }
        rows.forEach { $0.0.layoutIfNeeded() }
        settle(checkboxes)
        let before = checkboxes[0].copy
        #expect(before != nil && checkboxes[1].copy === before)

        center.post(name: change, object: nil)
        rows[0].0.layoutIfNeeded()
        #expect(checkboxes[0].copy == nil && checkboxes[0].subviews.count == 1)
        settle([checkboxes[0]])
        let after = checkboxes[0].copy
        #expect(after != nil && after !== before)
        rows[1].0.layoutIfNeeded()
        #expect(checkboxes[1].copy === after)
    }

    @Test func aClickChangesItOnceAndOneThatEndsOutsideChangesNothing() throws {
        let (window, row) = row()
        let checkbox = checkbox(in: row)
        let clicks = Clicks()
        checkbox.target = clicks
        checkbox.action = #selector(Clicks.clicked)
        let (inside, outside) = (NSPoint(x: 28, y: 38), NSPoint(x: 100, y: 38))

        checkbox.mouseDown(with: try mouse(.leftMouseDown, at: inside, in: window))
        #expect(checkbox.state == .off && clicks.states.isEmpty)
        checkbox.mouseUp(with: try mouse(.leftMouseUp, at: inside, in: window))
        #expect(clicks.states == [.on])

        checkbox.mouseDown(with: try mouse(.leftMouseDown, at: inside, in: window))
        checkbox.mouseDragged(with: try mouse(.leftMouseDragged, at: outside, in: window))
        checkbox.mouseUp(with: try mouse(.leftMouseUp, at: outside, in: window))
        #expect(clicks.states == [.on])

        checkbox.mouseDown(with: try mouse(.leftMouseDown, at: inside, in: window))
        checkbox.mouseDragged(with: try mouse(.leftMouseDragged, at: outside, in: window))
        checkbox.mouseDragged(with: try mouse(.leftMouseDragged, at: inside, in: window))
        checkbox.mouseUp(with: try mouse(.leftMouseUp, at: inside, in: window))
        #expect(clicks.states == [.on, .off])
        #expect(row.clicks.isEmpty && row.releases.isEmpty)
    }

    @Test func aMixedCheckboxTurnsOnWithAClick() {
        let checkbox = RowCheckbox(frame: NSRect(x: 0, y: 0, width: 16, height: 16))
        checkbox.state = .mixed
        checkbox.performClick(nil)
        #expect(checkbox.state == .on)
    }

    @Test func aClickOnOneThatIsOffGoesToItsRow() throws {
        let (window, row) = row()
        let checkbox = checkbox(in: row)
        checkbox.isEnabled = false
        let point = NSPoint(x: 28, y: 38)
        checkbox.mouseDown(with: try mouse(.leftMouseDown, at: point, in: window))
        checkbox.mouseUp(with: try mouse(.leftMouseUp, at: point, in: window))
        #expect(checkbox.state == .off)
        #expect(row.clicks == [point] && row.releases == [point])
    }

    @Test(arguments: zip(states, [0, 1, 2]))
    func voiceOverHearsACheckbox(state: NSControl.StateValue, value: Int) {
        let checkbox = RowCheckbox(frame: NSRect(x: 0, y: 0, width: 16, height: 16))
        checkbox.state = state
        #expect(checkbox.isAccessibilityElement() && checkbox.accessibilityRole() == .checkBox)
        #expect(checkbox.accessibilityValue() as? Int == value)
        #expect(checkbox.isAccessibilityEnabled())
        #expect(checkbox.accessibilityPerformPress())
        #expect(checkbox.state == (state == .on ? .off : .on))
        checkbox.isEnabled = false
        #expect(!checkbox.isAccessibilityEnabled() && !checkbox.accessibilityPerformPress())
        #expect(checkbox.state == (state == .on ? .off : .on))
    }

    @Test func showMenuOpensWhatARightClickOnItOpensEvenWhileItCannotBeChanged() {
        let (_, row) = row()
        let checkbox = checkbox(in: row)
        checkbox.isEnabled = false
        let center = NSPoint(x: checkbox.frame.midX, y: checkbox.frame.midY)

        #expect(checkbox.accessibilityPerformShowMenu())
        #expect(row.rightClicks.isEmpty)
        let deadline = Date(timeIntervalSinceNow: 2)
        while row.rightClicks.isEmpty, Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
        }
        #expect(row.rightClicks == [center])
        #expect(checkbox.state == .off)
    }

    @Test func showMenuOpensNothingOutsideAWindow() {
        let checkbox = RowCheckbox(frame: NSRect(x: 0, y: 0, width: 16, height: 16))
        #expect(!checkbox.accessibilityPerformShowMenu())
    }
}
