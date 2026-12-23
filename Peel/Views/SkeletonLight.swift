import AppKit
import SwiftUI

/// The light that passes over a skeleton once it is in, moved by Core Animation, so Peel draws nothing for it frame by
/// frame. It rests while nobody can see it, and under Reduce Motion it never passes.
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
    /// How wide the light is, in points, and how far it goes in a second.
    private static let band = 300.0
    static let speed = 600.0
    /// How long the skeleton stands before the light first passes, longer than it takes to come in.
    static let pause = 0.3
    /// How much of the skeleton shows in the dark where the light is not.
    nonisolated static let restInTheDark = 0.55
    /// The crossing the light is in or waits to begin, and whether others follow it. Nil while it rests.
    private var crossing: (begin: CFTimeInterval, length: CFTimeInterval, goesOn: Bool)?
    var isStill = false {
        didSet { if isStill != oldValue { light() } }
    }
    var hasScrollBar = true {
        didSet { if hasScrollBar != oldValue { arranged() } }
    }

    /// Whether the person can see a light in the window.
    private let isSeen: (NSWindow?) -> Bool
    private var isUnderASheet = false

    init(
        rootView: AnyView,
        isSeen: @escaping (NSWindow?) -> Bool = { NSApp.isActive && $0?.occlusionState.contains(.visible) == true }
    ) {
        self.isSeen = isSeen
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
        let changes: [(Notification.Name, Selector)] = [
            (NSWindow.didChangeOcclusionStateNotification, #selector(changed)),
            (NSWindow.willBeginSheetNotification, #selector(goesUnderASheet)),
            (NSWindow.didEndSheetNotification, #selector(leavesASheet)),
        ]
        for (name, selector) in changes {
            center.removeObserver(self, name: name, object: window)
            if let newWindow { center.addObserver(self, selector: selector, name: name, object: newWindow) }
        }
    }

    override func viewDidMoveToWindow() {
        isUnderASheet = window?.attachedSheet != nil
        needsLayout = true
        arranged()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        arranged()
    }

    override func layout() {
        super.layout()
        // A split view lays this out before it is in a window, where the list would measure fewer rows than the one
        // that takes its place, and so have a scroll bar of another length.
        if window != nil { host.frame = bounds }
        if bounds.size != mask.frame.size { arranged() }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func isAccessibilityElement() -> Bool { false }

    override func accessibilityChildren() -> [Any]? { nil }

    @objc private func changed() {
        light()
    }

    @objc private func goesUnderASheet() {
        isUnderASheet = true
        light()
    }

    @objc private func leavesASheet() {
        isUnderASheet = window?.attachedSheet != nil
        light()
    }

    /// Lays the mask out for the view's size, its appearance, and the scroll bar macOS shows beside a list.
    @objc private func arranged() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let rest = isDark ? Self.restInTheDark : 1
        let crest: CGFloat = isDark ? 1 : 0.45
        let scrollBarWidth = hasScrollBar && NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let width = max(0, bounds.width - scrollBarWidth)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = bounds
        rows.frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        scrollBar.frame = CGRect(x: width, y: 0, width: scrollBarWidth, height: bounds.height)
        let edge = NSColor.black.withAlphaComponent(rest).cgColor
        wave.colors = [edge, edge, NSColor.black.withAlphaComponent(crest).cgColor, edge, edge]
        // Covers the rows wherever the light is.
        let span = 2 * (width + Self.band)
        let half = Self.band / 2 / span
        wave.locations = [0, NSNumber(value: 0.5 - half), 0.5, NSNumber(value: 0.5 + half), 1]
        wave.bounds = CGRect(x: 0, y: 0, width: span, height: bounds.height)
        // At rest the light waits before the rows, so a skeleton that holds still is one gray.
        wave.position = CGPoint(x: -Self.band / 2, y: bounds.height / 2)
        CATransaction.commit()
        light()
    }

    /// Sends the light across, or lets it rest once it has crossed, so it neither jumps nor goes out over the rows.
    private func light() {
        let now = CACurrentMediaTime()
        let length = (rows.bounds.width + Self.band) / Self.speed
        let before = crossing.flatMap { crossing in
            let passed = max(0, ((now - crossing.begin) / crossing.length).rounded(.down))
            return passed == 0 || crossing.goesOn ? crossing.begin + passed * crossing.length : nil
        }
        if isStill || bounds.width == 0 {
            crossing = nil
        } else if isSeen(window), !isUnderASheet {
            crossing = (before ?? now + Self.pause, length, true)
        } else {
            crossing = before.flatMap { $0 < now ? ($0, length, false) : nil }
        }
        guard let crossing else {
            wave.removeAnimation(forKey: "across")
            return
        }
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = -Self.band / 2
        move.toValue = rows.bounds.width + Self.band / 2
        move.duration = length
        move.repeatCount = crossing.goesOn ? .infinity : 1
        move.beginTime = wave.convertTime(crossing.begin, from: nil)
        wave.add(move, forKey: "across")
    }
}
