import AppKit
import SwiftUI

/// The light that passes over a skeleton: a wave Core Animation moves across it, so Peel draws nothing for it frame by
/// frame. In the dark it brightens what it passes and in the light it lightens it. A scroll bar beside the rows stays
/// out of it. It rests while its window can't be seen, while another app is active, and under Reduce Motion.
struct SkeletonLight<Content: View>: NSViewRepresentable {
    /// Whether the skeleton's list has a scroll bar of its own beside its rows.
    let hasScrollBar: Bool
    @ViewBuilder let content: Content

    func makeNSView(context: Context) -> SkeletonLightView {
        SkeletonLightView(rootView: AnyView(content.environment(\.self, context.environment)))
    }

    func updateNSView(_ view: SkeletonLightView, context: Context) {
        view.host.rootView = AnyView(content.environment(\.self, context.environment))
        view.isStill = context.environment.accessibilityReduceMotion
        view.hasScrollBar = hasScrollBar
    }
}

final class SkeletonLightView: NSView {
    let host: NSHostingView<AnyView>
    private let mask = CALayer()
    private let rows = CALayer()
    private let wave = CAGradientLayer()
    private let scrollBar = CALayer()
    private static let period = 1.6
    var isStill = false {
        didSet { if isStill != oldValue { light() } }
    }
    var hasScrollBar = true {
        didSet { if hasScrollBar != oldValue { arranged() } }
    }

    init(rootView: AnyView) {
        host = NSHostingView(rootView: rootView)
        host.sizingOptions = []
        host.safeAreaRegions = []
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(host)
        rows.masksToBounds = true
        rows.addSublayer(wave)
        mask.addSublayer(rows)
        mask.addSublayer(scrollBar)
        scrollBar.backgroundColor = NSColor.black.cgColor
        wave.startPoint = CGPoint(x: 0, y: 0.5)
        wave.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.mask = mask
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            center.addObserver(self, selector: #selector(changed), name: name, object: nil)
        }
        let scrollBars = NSScroller.preferredScrollerStyleDidChangeNotification
        center.addObserver(self, selector: #selector(arranged), name: scrollBars, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        let center = NotificationCenter.default
        let occlusion = NSWindow.didChangeOcclusionStateNotification
        center.removeObserver(self, name: occlusion, object: window)
        if let newWindow {
            center.addObserver(self, selector: #selector(changed), name: occlusion, object: newWindow)
        }
    }

    override func viewDidMoveToWindow() {
        light()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        arranged()
    }

    override func layout() {
        super.layout()
        host.frame = bounds
        if bounds.size != mask.frame.size { arranged() }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func isAccessibilityElement() -> Bool { false }

    override func accessibilityChildren() -> [Any]? { nil }

    @objc private func changed() {
        light()
    }

    /// Lays the mask out for the view's size, its appearance, and the scroll bar macOS shows beside a list.
    @objc private func arranged() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let rest: CGFloat = isDark ? 0.55 : 1
        let crest: CGFloat = isDark ? 1 : 0.45
        let scrollBarWidth = hasScrollBar && NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let width = max(0, bounds.width - scrollBarWidth)
        let band = width * 0.6
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = bounds
        rows.frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        scrollBar.frame = CGRect(x: width, y: 0, width: scrollBarWidth, height: bounds.height)
        let edge = NSColor.black.withAlphaComponent(rest).cgColor
        wave.colors = [edge, edge, NSColor.black.withAlphaComponent(crest).cgColor, edge, edge]
        let span = 2 * (width + band)
        let half = band / 2 / max(span, 1)
        wave.locations = [0, NSNumber(value: 0.5 - half), 0.5, NSNumber(value: 0.5 + half), 1]
        wave.bounds = CGRect(x: 0, y: 0, width: span, height: bounds.height)
        // At rest the light waits before the rows, so a skeleton that holds still is one gray.
        wave.position = CGPoint(x: -band, y: bounds.height / 2)
        wave.removeAnimation(forKey: "across")
        CATransaction.commit()
        light()
    }

    private func light() {
        let moves = !isStill && NSApp.isActive && window?.occlusionState.contains(.visible) == true && bounds.width > 0
        guard moves != (wave.animation(forKey: "across") != nil) else { return }
        wave.removeAnimation(forKey: "across")
        guard moves else { return }
        let band = rows.bounds.width * 0.6
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = -band
        move.toValue = rows.bounds.width + band
        move.duration = Self.period
        move.repeatCount = .infinity
        // Where the wave is follows the clock, so a skeleton SwiftUI makes again goes on from the same place.
        move.timeOffset = CACurrentMediaTime().truncatingRemainder(dividingBy: Self.period)
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        wave.add(move, forKey: "across")
    }
}
