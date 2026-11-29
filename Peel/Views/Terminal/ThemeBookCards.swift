import AppKit
import Observation
import PeelCore
import QuartzCore
import SwiftUI

@Observable
final class ThemeBookModel {
    var shown: Int?
    @ObservationIgnored fileprivate weak var cards: ThemeBookCardsView?

    func step(_ offset: Int) {
        cards?.step(offset)
    }
}

struct ThemeBookCards: NSViewRepresentable {
    let model: ThemeBookModel
    let themes: [TerminalTheme]
    let page: Double
    let start: Int
    let reduceMotion: Bool

    func makeNSView(context: Context) -> ThemeBookCardsView {
        let view = ThemeBookCardsView(themes: themes, start: start)
        let model = model
        view.onShown = { model.shown = $0 }
        return view
    }

    func updateNSView(_ view: ThemeBookCardsView, context: Context) {
        model.cards = view
        view.reduceMotion = reduceMotion
        view.page = page
        view.follow(start)
    }
}

final class ThemeBookCardsView: NSView {
    var onShown: ((Int) -> Void)?

    var reduceMotion = false
    var isKeyboardNavigationOn: () -> Bool = { NSApp.isFullKeyboardAccessEnabled }

    var page = 340.0 {
        didSet {
            guard page != oldValue else { return }
            if !inLiveResize { forgetImages() }
            needsLayout = true
        }
    }

    private let themes: [TerminalTheme]
    private let stage = CALayer()
    private var cards: [Int: Card] = [:]
    private var images: [Int: CGImage] = [:]
    private var pending: Set<Int> = []
    private var version = 0
    private var aspect = 0.635
    private var motion: ThemeBookMotion
    private var shown: Int
    private var hasMoved = false
    private var drag: Tracking?
    private var scroll: Tracking?
    private var scrollEnd: Task<Void, Never>?
    private var link: CADisplayLink?

    init(themes: [TerminalTheme], start: Int) {
        self.themes = themes
        motion = .still(at: Double(start))
        shown = start
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = false
        layer?.addSublayer(stage)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override var canBecomeKeyView: Bool {
        isKeyboardNavigationOn() && super.canBecomeKeyView
    }

    override var focusRingMaskBounds: NSRect {
        guard isKeyboardNavigationOn() else { return .zero }
        let size = cardSize
        return NSRect(
            x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height
        )
    }

    override func drawFocusRingMask() {
        let ring = focusRingMaskBounds
        guard !ring.isEmpty else { return }
        let corner = Card.corner(onAPageOf: page)
        NSBezierPath(roundedRect: ring, xRadius: corner, yRadius: corner).fill()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window == nil else { return show() }
        link?.invalidate()
        link = nil
        scrollEnd?.cancel()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        forgetImages()
        show()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        forgetImages()
        show()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        forgetImages()
        show()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.frame = bounds
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / ThemeBookLayout(page: page).depth
        stage.sublayerTransform = perspective
        for card in cards.values {
            card.size(cardSize, page: page)
        }
        CATransaction.commit()
        noteFocusRingMaskChanged()
        show()
    }

    func follow(_ start: Int) {
        guard !hasMoved, motion.target != Double(start) else { return }
        motion = .still(at: Double(start))
        shown = start
        show()
    }

    private func go(to index: Int) {
        let now = CACurrentMediaTime()
        let target = Double(min(max(index, 0), themes.count - 1))
        hasMoved = true
        motion = reduceMotion ? .still(at: target) : motion.heading(to: target, at: now)
        show(at: now)
        run()
    }

    func step(_ offset: Int) {
        go(to: Int(motion.target.rounded()) + offset)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: step(-1)
        case 124: step(1)
        case 115: go(to: 0)
        case 119: go(to: themes.count - 1)
        default: super.keyDown(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
        hold(at: CACurrentMediaTime())
        let point = convert(event.locationInWindow, from: nil)
        drag = Tracking(from: unbanded(motion.target), origin: point.x, pressed: card(at: point))
    }

    override func mouseDragged(with event: NSEvent) {
        guard var drag else { return }
        let x = convert(event.locationInWindow, from: nil).x
        if !drag.isMoving {
            guard abs(x - drag.origin) >= 3 else { return }
            drag.isMoving = true
        }
        drag.raw = drag.from - (x - drag.origin) / ThemeBookLayout(page: page).step
        let position = ThemeBookLayout.rubberBanded(drag.raw, count: themes.count)
        drag.record(position, at: event.timestamp)
        self.drag = drag
        move(to: position)
    }

    override func mouseUp(with event: NSEvent) {
        guard let drag else { return }
        self.drag = nil
        let point = convert(event.locationInWindow, from: nil)
        if !drag.isMoving, let pressed = drag.pressed, card(at: point) == pressed {
            go(to: pressed)
        } else {
            release(drag, at: event.timestamp)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        guard event.hasPreciseScrollingDeltas else {
            let across = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            let delta = across ? event.scrollingDeltaX : event.scrollingDeltaY
            if delta != 0 { step(delta > 0 ? -1 : 1) }
            return
        }
        if event.phase.contains(.mayBegin) {
            hold(at: CACurrentMediaTime())
            return
        }
        if event.phase.contains(.began) || scroll == nil {
            hold(at: CACurrentMediaTime())
            scroll = Tracking(from: unbanded(motion.target))
        }
        guard var scroll else { return }
        if scroll.across == nil, event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 {
            scroll.across = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY)
        }
        let delta = switch scroll.across {
        case true?: event.scrollingDeltaX
        case false?: event.scrollingDeltaY
        case nil: 0.0
        }
        if delta != 0 {
            scroll.raw -= delta / ThemeBookLayout(page: page).step
            let position = ThemeBookLayout.rubberBanded(scroll.raw, count: themes.count)
            scroll.record(position, at: event.timestamp)
            move(to: position)
        }
        if !event.phase.isDisjoint(with: [.ended, .cancelled]) {
            self.scroll = nil
            release(scroll, at: event.timestamp)
        } else {
            self.scroll = scroll
            if event.phase.isEmpty { endScrollingSoon() }
        }
    }

    private func endScrollingSoon() {
        scrollEnd?.cancel()
        scrollEnd = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, let scroll = self.scroll else { return }
            self.scroll = nil
            release(scroll, at: ProcessInfo.processInfo.systemUptime)
        }
    }

    private func move(to position: Double) {
        hasMoved = true
        motion = .still(at: position)
        show()
    }

    private func hold(at time: Double) {
        motion = .still(at: motion.position(at: time))
        show(at: time)
    }

    private func release(_ tracking: Tracking, at time: Double) {
        let now = CACurrentMediaTime()
        let thrown = ThemeBookMotion.thrown(
            from: motion.position(at: now), velocity: reduceMotion ? 0 : tracking.velocity(at: time), at: now,
            count: themes.count
        )
        motion = reduceMotion ? .still(at: thrown.target) : thrown
        show(at: now)
        run()
    }

    private func unbanded(_ position: Double) -> Double {
        ThemeBookLayout.unbanded(position, count: themes.count)
    }

    private func run() {
        guard !motion.isStill || !pending.isEmpty, window != nil else { return }
        if link == nil {
            let link = displayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        link?.isPaused = false
    }

    @objc private func tick(_ link: CADisplayLink) {
        let time = link.targetTimestamp
        if !motion.isStill, motion.isSettled(at: time) {
            motion = .still(at: motion.target)
        }
        show(at: time)
        let started = CACurrentMediaTime()
        let at = motion.position(at: time)
        for index in pending.sorted(by: { abs(Double($0) - at) < abs(Double($1) - at) }) {
            dress(index)
            if CACurrentMediaTime() - started > 0.004 { break }
        }
        if motion.isStill, pending.isEmpty {
            pending = Set((shown - 2...shown + 2).filter { themes.indices.contains($0) && images[$0] == nil })
            if !pending.isEmpty { return }
        }
        guard motion.isStill, pending.isEmpty else { return }
        link.isPaused = true
        images = images.filter { abs($0.key - shown) <= 3 }
    }

    private func show(at time: Double = CACurrentMediaTime()) {
        guard window != nil, bounds.width > 0 else { return }
        let at = motion.position(at: time)
        let layout = ThemeBookLayout(page: page)
        let center = CGPoint(x: stage.bounds.midX, y: stage.bounds.midY)
        let visible = Set(themes.indices.filter { abs(Double($0) - at) < ThemeBookLayout.reach })
        let nearest = min(max(Int(at.rounded()), 0), themes.count - 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, card) in cards where !visible.contains(index) {
            card.layer.removeFromSuperlayer()
            cards[index] = nil
            pending.remove(index)
        }
        for index in visible {
            let card = cards[index] ?? makeCard(index)
            card.place(layout.placement(at: Double(index) - at), at: center)
            if card.version != version {
                if index == nearest || images[index] != nil { dress(index) } else { pending.insert(index) }
            }
        }
        CATransaction.commit()
        if !pending.isEmpty { run() }
        guard nearest != shown else { return }
        shown = nearest
        let onShown = onShown
        Task { onShown?(nearest) }
    }

    private func makeCard(_ index: Int) -> Card {
        let card = Card(color: themes[index].background)
        card.size(cardSize, page: page)
        stage.addSublayer(card.layer)
        cards[index] = card
        return card
    }

    private func dress(_ index: Int) {
        pending.remove(index)
        guard let image = images[index] ?? render(index) else { return }
        images[index] = image
        guard let card = cards[index], card.version != version else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        card.show(image, version: version)
        CATransaction.commit()
    }

    private func render(_ index: Int) -> CGImage? {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let renderer = ImageRenderer(
            content: TerminalSession(theme: themes[index], scale: page / 340)
                .frame(width: page)
                .environment(\.colorScheme, isDark ? .dark : .light)
        )
        renderer.scale = window?.backingScaleFactor ?? 2
        guard let image = renderer.cgImage else { return nil }
        let measured = Double(image.height) / Double(image.width)
        if abs(measured - aspect) > 0.0001 {
            aspect = measured
            for card in cards.values {
                card.size(cardSize, page: page)
            }
            noteFocusRingMaskChanged()
        }
        return image
    }

    private func forgetImages() {
        images.removeAll()
        version += 1
    }

    private var cardSize: CGSize {
        CGSize(width: page, height: page * aspect)
    }

    private func card(at point: CGPoint) -> Int? {
        guard let layer else { return nil }
        let onStage = stage.convert(point, from: layer)
        let front = cards.sorted { $0.value.layer.zPosition > $1.value.layer.zPosition }
        return front.first { _, card in
            card.layer.bounds.contains(card.layer.convert(onStage, from: stage))
        }?.key
    }
}

private struct Tracking {
    let from: Double
    var raw: Double
    var origin = 0.0
    var pressed: Int?
    var isMoving = false
    var across: Bool?
    private var samples: [(time: Double, position: Double)] = []

    init(from: Double, origin: Double = 0, pressed: Int? = nil) {
        self.from = from
        raw = from
        self.origin = origin
        self.pressed = pressed
    }

    mutating func record(_ position: Double, at time: Double) {
        samples.append((time, position))
        samples.removeAll { time - $0.time > 0.1 }
    }

    func velocity(at time: Double) -> Double {
        guard let first = samples.first, let last = samples.last, time - last.time < 0.06,
              last.time - first.time > 0.008
        else { return 0 }
        return (last.position - first.position) / (last.time - first.time)
    }
}

private final class Card {
    let layer = CALayer()
    let shade = CAGradientLayer()
    var version = -1

    init(color: UInt32) {
        layer.backgroundColor = CGColor(
            srgbRed: Double(color >> 16 & 0xFF) / 255, green: Double(color >> 8 & 0xFF) / 255,
            blue: Double(color & 0xFF) / 255, alpha: 1
        )
        layer.contentsGravity = .resize
        layer.minificationFilter = .trilinear
        layer.shadowColor = .black
        shade.masksToBounds = true
        layer.addSublayer(shade)
    }

    static func corner(onAPageOf page: Double) -> Double {
        10 * page / 340
    }

    func size(_ size: CGSize, page: Double) {
        let unit = page / 340
        let corner = Self.corner(onAPageOf: page)
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.cornerRadius = corner
        layer.shadowPath = CGPath(
            roundedRect: layer.bounds, cornerWidth: corner, cornerHeight: corner, transform: nil
        )
        layer.shadowRadius = 14 * unit
        layer.shadowOffset = CGSize(width: 0, height: -8 * unit)
        shade.frame = layer.bounds
        shade.cornerRadius = corner
    }

    func place(_ place: ThemeBookLayout.Placement, at center: CGPoint) {
        layer.position = center
        var transform = CATransform3DMakeTranslation(place.x, 0, 0)
        transform = CATransform3DRotate(transform, place.angle * .pi / 180, 0, 1, 0)
        transform = CATransform3DScale(transform, place.scale, place.scale, 1)
        layer.transform = transform
        layer.zPosition = place.order
        layer.shadowOpacity = Float(0.32 * place.shadow)
        shade.colors = [
            CGColor(gray: 0, alpha: place.shade * 0.4), CGColor(gray: 0, alpha: place.shade),
        ]
        let inner = place.x < 0 ? 1.0 : 0.0
        shade.startPoint = CGPoint(x: 1 - inner, y: 0.5)
        shade.endPoint = CGPoint(x: inner, y: 0.5)
    }

    func show(_ image: CGImage, version: Int) {
        layer.contents = image
        layer.backgroundColor = nil
        self.version = version
    }
}
