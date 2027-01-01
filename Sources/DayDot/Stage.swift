import AppKit
import Combine
import SwiftUI
import DayDotCore

/// Everything drawn on one screen: the black shape and the pieces that travel with it.
///
/// A movement is worked out once, as a list of positions, and handed to macOS to play. The app takes no part in
/// drawing its frames, so it stays smooth while the app or the Mac is busy.
@MainActor
final class Stage: NSView {
    private unowned let bar: Bar
    private let shapeHolder = Flipped(), content = Flipped(), black = CAShapeLayer(), mask = CAShapeLayer()
    private let strip: NSView, rings: [NSView], cards: [NSView], settings: NSView, gear: NSView, dot: NSView
    private var glide: Glide
    /// How visible each card's words are. They change quicker than the shape, so nothing old lingers in it.
    private var words: Glide
    private var middle: CGFloat = 0
    private var wasRight: Bool, wasHeight: CGFloat = 0
    private var watching: Set<AnyCancellable> = []
    private var waiting = false

    /// What moves. The cards' visibility follows the last one.
    private enum C: Int, CaseIterable { case depth, top, bottom, cardDepth, cardTop, cardBottom, strip, slide, cardEdge, settings, gearDepth, gearY, gear, dot, shadow, rings, cards }
    private static let heights = [C.top, .bottom, .cardTop, .cardBottom, .gearY].map(\.rawValue)
    private static let tall: CGFloat = 800, dotSize: CGFloat = 32

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(bar: Bar) {
        self.bar = bar
        func host(_ p: Piece) -> NSView {
            let v = FirstClickHost(rootView: PieceView(piece: p, bar: bar, store: bar.shared.store, player: bar.shared.player,
                                                       usage: bar.shared.usage, costs: bar.shared.costs, timer: bar.shared.timer))
            v.sizingOptions = []
            v.wantsLayer = true
            return v
        }
        strip = host(.strip); rings = Slot.allCases.map { host(.ring($0)) }; cards = Slot.allCases.map { host(.card($0)) }; settings = host(.settings); gear = host(.gear); dot = host(.dot)
        wasRight = bar.right
        glide = Glide(at: [], rate: 15); words = glide
        super.init(frame: .zero)
        wantsLayer = true
        shapeHolder.wantsLayer = true; content.wantsLayer = true
        addSubview(shapeHolder); addSubview(content); addSubview(gear); addSubview(dot)
        ([strip] + rings + cards + [settings]).forEach(content.addSubview)
        black.fillColor = .black
        black.shadowColor = .black; black.shadowRadius = 14; black.shadowOffset = .zero
        shapeHolder.layer?.addSublayer(black)
        content.layer?.mask = mask
        // The bar changes first and is read a moment later, so several changes become one movement.
        bar.objectWillChange.sink { [weak self] in self?.soon() }.store(in: &watching)
        bar.shared.store.$day.sink { [weak self] _ in self?.soon() }.store(in: &watching)
    }
    required init?(coder: NSCoder) { nil }

    private func soon() {
        guard !waiting else { return }
        waiting = true
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.waiting = false; self?.follow() } }
    }

    private var target: [Double] {
        let o = bar.outline, full = bar.full
        let list: [CGFloat] = [o.depth, o.top, o.bottom, o.cardDepth, o.cardTop, o.cardBottom, full && !bar.settings ? 1 : 0, full ? 0 : 30,
                               bar.compact ? Metrics.pinEdge : Metrics.strip, bar.settings ? 1 : 0, full ? Metrics.flare : 8,
                               full ? o.bottom + Metrics.flare : bar.compact ? o.bottom : bar.middle, full ? 1 : 0, bar.isOpen ? 0 : 1, bar.isOpen ? 0.28 : 0, bar.settings ? 0 : 1]
        return list.map(Double.init)
    }
    private var wordsTarget: [Double] { Slot.allCases.map { bar.isOpen && !bar.settings && bar.card == $0 ? 1 : 0 } }

    /// Moves to where the bar now says everything should be.
    func follow() {
        // One update for the new places and the movement towards them. As two, the words jump ahead for a moment.
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let now = CACurrentMediaTime(), new = target, say = wordsTarget
        if wasRight != bar.right || wasHeight != bar.height || glide.to.isEmpty {
            wasRight = bar.right; wasHeight = bar.height; middle = bar.middle
            glide = Glide(at: new, rate: 15); words = Glide(at: say, rate: 15)
            arrange(); show([new + say], length: 0)
            return
        }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if bar.dragging, bar.middle != middle { glide.shift(Self.heights, by: bar.middle - middle) }
        let moved = bar.middle != middle
        middle = bar.middle
        let far = zip(glide.to + words.to, new + say).contains { abs($0 - $1) > 0.01 }
        guard far || moved else { return }
        if far {
            // From one card to another the words change at once. Opening and closing, they wait for the shape.
            let swap = words.to.contains(1) && say.contains(1) && words.to != say
            glide.go(to: new, now: now, rate: (calm ? 45 : 15) / Bar.pace)
            if words.to != say { words.go(to: say, now: now, rate: (calm ? 45 : swap ? 36 : 15) / Bar.pace) }
        }
        arrange()
        guard glide.moving(now) else { show([new + say], length: 0); return }
        // Twice as many steps as the fastest screen can show.
        let end = glide.start + glide.length, n = max(2, Int((end - now) / Bar.pace * 240))
        show((0...n).map { let t = now + (end - now) * Double($0) / Double(n); return glide.values(t) + words.values(t) }, length: end - now, began: now)
    }

    /// Puts every piece where it will end up. The movement is added on top.
    private func arrange() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let w = Metrics.window, h = bar.height, v = glide.to
        func at(_ c: C) -> CGFloat { CGFloat(v[c.rawValue]) }
        func x(_ depth: CGFloat, _ width: CGFloat) -> CGFloat { bar.right ? w - depth - width : depth }
        for v in [shapeHolder, content] { v.frame = NSRect(x: 0, y: 0, width: w, height: h) }
        black.frame = shapeHolder.bounds; mask.frame = content.bounds
        strip.frame = NSRect(x: x(0, Metrics.strip), y: 0, width: Metrics.strip, height: h)
        for (i, r) in rings.enumerated() {
            guard let s = Slot(rawValue: i), bar.slots.contains(s) else { continue }
            r.frame = NSRect(x: x(0, Metrics.strip), y: bar.ringY(s) - Metrics.slot / 2, width: Metrics.strip, height: Metrics.slot)
        }
        for c in cards { c.frame = NSRect(x: x(at(.cardEdge), Metrics.card), y: at(.cardTop), width: Metrics.card, height: Self.tall) }
        if bar.settings { settings.frame = NSRect(x: x(0, Metrics.settings.width), y: at(.top), width: Metrics.settings.width, height: Metrics.settings.height) }
        let g = Metrics.gear
        gear.frame = NSRect(x: x(at(.gearDepth) - g, 2 * g), y: at(.gearY) - g, width: 2 * g, height: 2 * g)
        dot.frame = NSRect(x: x(11 - Self.dotSize / 2, Self.dotSize), y: bar.middle - Self.dotSize / 2, width: Self.dotSize, height: Self.dotSize)
        CATransaction.commit()
    }

    private func show(_ steps: [[Double]], length: TimeInterval, began: TimeInterval = 0) {
        guard let last = steps.last else { return }
        let w = Metrics.window, side: CGFloat = bar.right ? -1 : 1
        func put(_ layer: CALayer?, _ key: String, final: (() -> Void)?, _ value: ([Double]) -> Any, added: Bool = false) {
            guard let layer else { return }
            final?()
            guard length > 0 else { layer.removeAnimation(forKey: "glide." + key); return }
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = steps.map(value)
            a.duration = length
            // The outline cannot be blended between steps, so nothing is: shape and contents always show the same step.
            a.calculationMode = .discrete
            // Starts at the moment it was planned for, and until then shows its first step, never the last.
            a.beginTime = layer.convertTime(began, from: nil)
            a.fillMode = .backwards
            a.isAdditive = added
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            layer.add(a, forKey: "glide." + key)
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let paths = steps.map { s in
            Outline(depth: max(0, s[0]), top: s[1], bottom: s[2], cardDepth: max(0, s[3]), cardTop: s[4], cardBottom: s[5]).path(width: w, right: bar.right)
        }
        for layer in [black, mask] {
            var i = -1
            put(layer, "path", final: { layer.path = paths.last }, { _ in i += 1; return paths[i] })
        }
        put(black, "shadowOpacity", final: { self.black.shadowOpacity = Float(last[C.shadow.rawValue]) }, { Float($0[C.shadow.rawValue]) })
        func fade(_ v: NSView, _ i: Int, after: Double = 0, full: Double = 1) {
            // What leaves is gone before what arrives begins to show.
            func seen(_ s: [Double]) -> Double { min(1, max(0, (s[i] - after) / (full - after))) }
            put(v.layer, "opacity", final: { v.alphaValue = seen(last) }, { seen($0) })
        }
        func travel(_ v: NSView, _ offset: @escaping ([Double]) -> CGPoint) {
            put(v.layer, "position", final: nil, { NSValue(point: offset($0)) }, added: true)
        }
        /// Turns or scales a piece about its own centre, wherever its layer happens to be anchored.
        func turn(_ v: NSView, _ change: @escaping ([Double]) -> CATransform3D) {
            guard let l = v.layer else { return }
            let x = (0.5 - l.anchorPoint.x) * v.bounds.width, y = (0.5 - l.anchorPoint.y) * v.bounds.height
            put(l, "transform", final: nil, {
                CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-x, -y, 0), change($0)), CATransform3DMakeTranslation(x, y, 0))
            })
        }
        func off(_ s: [Double], _ c: C) -> CGFloat { CGFloat(s[c.rawValue] - last[c.rawValue]) }
        for (i, r) in rings.enumerated() {
            let shown = Slot(rawValue: i).map(bar.slots.contains) ?? false
            func seen(_ s: [Double]) -> Double { shown ? min(1, max(0, (s[C.strip.rawValue] - 0.4) / 0.6)) : 0 }
            put(r.layer, "opacity", final: { r.alphaValue = seen(last) }, { seen($0) })
            travel(r) { CGPoint(x: -side * $0[C.slide.rawValue], y: 0) }
            // The rings shrink into themselves as the panel takes over.
            turn(r) { CATransform3DMakeScale(0.2 + 0.8 * $0[C.rings.rawValue], 0.2 + 0.8 * $0[C.rings.rawValue], 1) }
        }
        for (i, c) in cards.enumerated() {
            fade(c, C.cards.rawValue + i, after: 0.5)
            travel(c) { CGPoint(x: side * off($0, .cardEdge), y: off($0, .cardTop)) }
        }
        fade(settings, C.settings.rawValue, after: 0.9, full: 0.985)
        fade(gear, C.gear.rawValue)
        travel(gear) { CGPoint(x: side * off($0, .gearDepth), y: off($0, .gearY)) }
        // A quarter turn as settings open and back as they close. The icon looks the same at both ends.
        turn(gear) { CATransform3DMakeRotation(($0[C.settings.rawValue] - last[C.settings.rawValue]) * .pi / 2 * side, 0, 0, 1) }
        fade(dot, C.dot.rawValue)
        CATransaction.commit()
    }

    /// For the self-check: everything has arrived where the bar says it is.
    var settled: Bool { !glide.moving(CACurrentMediaTime()) && zip(glide.to + words.to, target + wordsTarget).allSatisfy { abs($0 - $1) < 0.01 } && abs(gear.frame.midY - glide.to[C.gearY.rawValue]) < 1 }

    /// Only the piece in use can be clicked, wherever the others happen to be.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = superview.map { convert(point, from: $0) } ?? point
        guard bar.isOpen else { return nil }
        let inner = content.convert(p, from: self)
        if bar.full, hypot(p.x - gear.frame.midX, p.y - gear.frame.midY) <= Metrics.gear { return gear.hitTest(p) }
        if bar.settings { return settings.hitTest(inner) }
        if bar.full, strip.frame.contains(inner) {
            return bar.slots.first { rings[$0.rawValue].frame.contains(inner) }.flatMap { rings[$0.rawValue].hitTest(inner) } ?? strip.hitTest(inner)
        }
        return bar.card.flatMap { cards[$0.rawValue].hitTest(inner) }
    }
}

private final class Flipped: NSView { override var isFlipped: Bool { true } }
