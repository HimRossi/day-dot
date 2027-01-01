import CoreGraphics

/// Measurements and placement of the black shape. y grows downwards; "depth" is distance from the screen edge.
public enum Metrics {
    public static let strip: CGFloat = 74
    public static let rings = 6
    public static func stripHeight(_ rings: Int) -> CGFloat { CGFloat(rings) * slot + 18 }
    public static let slot: CGFloat = 78
    public static let card: CGFloat = 244
    /// The margin beside a pinned card.
    public static let pinEdge: CGFloat = 12
    public static let corner: CGFloat = 24
    /// The curve that hugs the gear; the gear sits at its centre.
    public static let flare: CGFloat = 29
    public static let gear: CGFloat = 23
    public static let settings = CGSize(width: 372, height: 476)
    /// At rest: a small bump of black on the edge, with the dot in the middle of it.
    public static let bump = CGSize(width: 22, height: 38)
    public static let window: CGFloat = 430
    public static let topMargin: CGFloat = 70
    public static let bottomMargin: CGFloat = 74
}

public struct Outline: Equatable, Sendable {
    public var depth: CGFloat
    public var top: CGFloat
    public var bottom: CGFloat
    public var cardDepth: CGFloat
    public var cardTop: CGFloat
    public var cardBottom: CGFloat

    public init(depth: CGFloat, top: CGFloat, bottom: CGFloat, cardDepth: CGFloat, cardTop: CGFloat, cardBottom: CGFloat) {
        self.depth = depth; self.top = top; self.bottom = bottom
        self.cardDepth = cardDepth; self.cardTop = cardTop; self.cardBottom = cardBottom
    }

    public static func middle(_ fraction: Double, height: CGFloat, rings: Int = Metrics.rings) -> CGFloat {
        let bar = Metrics.stripHeight(rings)
        let low = Metrics.topMargin + bar / 2
        let high = max(low, height - Metrics.bottomMargin - bar / 2)
        return min(max(height * fraction, low), high)
    }

    public static func closed(middle m: CGFloat) -> Outline {
        Outline(depth: Metrics.bump.width, top: m - Metrics.bump.height / 2, bottom: m + Metrics.bump.height / 2, cardDepth: 0, cardTop: m, cardBottom: m)
    }

    /// Just the card, resting against the edge. Still a bar and a card, so it can grow into the whole bar in one motion.
    public var compact: Outline {
        Outline(depth: Metrics.strip, top: cardTop, bottom: cardBottom, cardDepth: Metrics.card + Metrics.pinEdge - Metrics.strip,
                cardTop: cardTop, cardBottom: cardBottom)
    }

    public static func ringY(_ i: Int, middle m: CGFloat, rings: Int = Metrics.rings) -> CGFloat { m + (CGFloat(i) - CGFloat(rings - 1) / 2) * Metrics.slot }

    public static func open(middle m: CGFloat, card: Int?, cardHeight: CGFloat, rings: Int = Metrics.rings) -> Outline {
        var bar = Metrics.stripHeight(rings)
        var top = m - bar / 2, bottom = m + bar / 2
        guard let card else {
            return Outline(depth: Metrics.strip, top: top, bottom: bottom, cardDepth: 0, cardTop: m - 30, cardBottom: m + 30)
        }
        // With few rings a card can be taller than the bar. The bar grows upwards, so the gear stays put if it can.
        if cardHeight > bar { bar = cardHeight; top = max(40, bottom - bar); bottom = top + bar }
        // The first card sits at the top and the last at the bottom, so each ring moves the card by a similar step.
        let along = rings > 1 ? CGFloat(card) / CGFloat(rings - 1) : 0.5
        let ct = top + (bar - cardHeight) * along
        return Outline(depth: Metrics.strip, top: top, bottom: bottom, cardDepth: Metrics.card, cardTop: ct, cardBottom: ct + cardHeight)
    }

    /// The bar itself widens into the panel and swallows the card where it is. The gear stays put if the screen has room.
    public static func settings(middle m: CGFloat, height: CGFloat, rings: Int = Metrics.rings, over card: ClosedRange<CGFloat>? = nil) -> Outline {
        let size = Metrics.settings
        let bottom = max(m + Metrics.stripHeight(rings) / 2, Metrics.topMargin + size.height), top = bottom - size.height
        let from = min(max(card?.lowerBound ?? m - 30, top), bottom), to = min(max(card?.upperBound ?? m + 30, from), bottom)
        // Aimed past the panel's edge, so the last of the card is gone before the settings appear.
        return Outline(depth: size.width, top: top, bottom: bottom, cardDepth: -40, cardTop: from, cardBottom: to)
    }

    /// The deepest the shape reaches at each height, as points down the screen from the edge and back to it.
    ///
    /// The bar and the card are two rounded slabs against the screen edge. Wherever two of them (or a slab and the edge) meet,
    /// a ball of fixed size is rested in the corner and its underside becomes the curve. Because the ball never changes size,
    /// corners stay round at every moment of an animation, whatever the sizes and positions are.
    public func points() -> [CGPoint] {
        let c = Metrics.corner
        let bar = Slab(top: top, bottom: bottom, depth: depth, corner: c)
        let card = Slab(top: cardTop, bottom: cardBottom, depth: cardDepth > 0.01 ? depth + cardDepth : 0, corner: c)
        let slabs = [bar, card].filter { $0.depth > 0.01 && $0.bottom - $0.top > 0.01 }
        guard let first = slabs.map(\.top).min(), let last = slabs.map(\.bottom).max() else { return [] }

        var balls: [Ball] = []
        if slabs.count == 2 {
            for up in [true, false] { if let b = Ball(radius: c, in: bar, and: card, up: up) { balls.append(b) } }
        }
        // The bump meets the edge in a small curve, which grows with the bar into the one that hugs the gear.
        let grown = min(1, max(0, (max(depth, depth + cardDepth) - Metrics.bump.width) / (Metrics.strip - Metrics.bump.width)))
        let flare = 9 + (Metrics.flare - 9) * grown
        func reach(_ y: CGFloat) -> CGFloat { slabs.map { $0.reach(y) }.max() ?? 0 }
        // The curves where the shape leaves the screen edge.
        for up in [true, false] {
            let end = up ? slabs.min { $0.top < $1.top }! : slabs.max { $0.bottom < $1.bottom }!
            if let b = Ball(radius: flare, against: end, up: up) { balls.append(b) }
        }

        var ys: [CGFloat] = [first, last]
        let steps = 22
        for s in slabs {
            let r = s.radius
            for k in 0...steps {
                let d = r * (1 - cos(CGFloat(k) / CGFloat(steps) * .pi / 2))
                ys.append(s.top + d); ys.append(s.bottom - d)
            }
            ys += [s.top - 0.001, s.bottom + 0.001]
        }
        for b in balls {
            for k in 0...steps * 2 {
                let y = b.y - b.radius * cos(CGFloat(k) / CGFloat(steps * 2) * .pi)
                if y > b.from, y < b.to { ys.append(y) }
            }
            ys += [b.from, b.to]
        }
        return ys.sorted().map { y in
            CGPoint(x: max(reach(y), balls.filter { y >= $0.from && y <= $0.to }.map { $0.underside(y) }.max() ?? 0), y: y)
        }
    }

    public func path(width: CGFloat, right: Bool) -> CGPath {
        let path = CGMutablePath(), pts = points()
        guard let a = pts.first, let z = pts.last else { return path }
        func at(_ p: CGPoint) -> CGPoint { CGPoint(x: right ? width - p.x : p.x, y: p.y) }
        path.move(to: at(CGPoint(x: 0, y: a.y)))
        for p in pts { path.addLine(to: at(p)) }
        path.addLine(to: at(CGPoint(x: 0, y: z.y)))
        path.closeSubpath()
        return path
    }
}

/// A rounded block standing against the screen edge.
struct Slab {
    var top, bottom, depth, corner: CGFloat
    var radius: CGFloat { min(corner, depth, (bottom - top) / 2) }

    /// How far it reaches at a height, after growing by `by` on every side.
    func reach(_ y: CGFloat, by g: CGFloat = 0) -> CGFloat {
        let d = min(y - (top - g), (bottom + g) - y), r = radius + g
        if d < 0 { return -.infinity }
        let inset = d >= r ? 0 : r - (r * r - (r - d) * (r - d)).squareRoot()
        return depth + g - inset
    }

    /// The height at which a ball centred here touches the slab.
    func touch(_ y: CGFloat, _ x: CGFloat, ball: CGFloat) -> CGFloat {
        let r = radius
        let cy = min(max(y, top + r), bottom - r), cx = min(x, depth - r)
        let dy = y - cy, dx = x - cx, far = max(0.0001, (dx * dx + dy * dy).squareRoot())
        return y - dy / far * ball
    }
}

struct Ball {
    var y, x, radius, from, to: CGFloat
    func underside(_ at: CGFloat) -> CGFloat { x - max(0, radius * radius - (at - y) * (at - y)).squareRoot() }

    /// Rests where the card leaves the bar, above it or below it.
    init?(radius r: CGFloat, in bar: Slab, and card: Slab, up: Bool) {
        let edge = up ? card.top - r : card.bottom + r, inner = (card.top + card.bottom) / 2
        guard up ? card.top > bar.top + 0.01 : card.bottom < bar.bottom - 0.01,
              let y = Ball.meet(edge, inner, { card.reach($0, by: r) - bar.reach($0, by: r) }) else { return nil }
        self.init(y: y, x: bar.reach(y, by: r), radius: r, one: bar.touch(y, bar.reach(y, by: r), ball: r), two: card.touch(y, bar.reach(y, by: r), ball: r))
    }

    /// Rests between the screen edge and the end of the shape.
    init?(radius r: CGFloat, against s: Slab, up: Bool) {
        guard let y = Ball.meet(up ? s.top - r : s.bottom + r, (s.top + s.bottom) / 2, { s.reach($0, by: r) - r }) else { return nil }
        self.init(y: y, x: r, radius: r, one: y, two: s.touch(y, r, ball: r))
    }

    private init(y: CGFloat, x: CGFloat, radius: CGFloat, one: CGFloat, two: CGFloat) {
        self.y = y; self.x = x; self.radius = radius; from = min(one, two); to = max(one, two)
    }

    /// The first height, going inwards, where the difference stops being negative.
    private static func meet(_ edge: CGFloat, _ inner: CGFloat, _ f: (CGFloat) -> CGFloat) -> CGFloat? {
        let start = edge + (inner > edge ? 0.0001 : -0.0001)
        if f(start) >= 0 { return start }
        guard f(inner) > 0 else { return nil }
        var a = start, b = inner
        for _ in 0..<40 { let mid = (a + b) / 2; if f(mid) >= 0 { b = mid } else { a = mid } }
        return b
    }
}
