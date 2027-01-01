import Foundation

/// A set of numbers easing to new values without bouncing. Interrupted halfway, it carries on from its current position and speed.
public struct Glide {
    public private(set) var from: [Double], speed: [Double], to: [Double]
    public private(set) var start: TimeInterval
    /// Higher is quicker.
    public private(set) var rate: Double
    public var length: TimeInterval { 9.5 / rate }

    public init(at values: [Double], rate: Double) { from = values; to = values; speed = values.map { _ in 0 }; start = -.infinity; self.rate = rate }

    public func values(_ now: TimeInterval) -> [Double] {
        let t = now - start
        guard t < length else { return to }
        let e = exp(-rate * max(0, t))
        return to.indices.map { let d = from[$0] - to[$0]; return to[$0] + (d + (speed[$0] + rate * d) * max(0, t)) * e }
    }

    private func speeds(_ now: TimeInterval) -> [Double] {
        let t = now - start
        guard t < length else { return to.map { _ in 0 } }
        let e = exp(-rate * max(0, t))
        return to.indices.map { let d = from[$0] - to[$0], b = speed[$0] + rate * d; return (b - rate * (d + b * max(0, t))) * e }
    }

    public mutating func go(to new: [Double], now: TimeInterval, rate newRate: Double? = nil) {
        (from, speed) = (values(now), speeds(now))
        to = new; start = now
        if let newRate { rate = newRate }
    }

    /// Moves everything at once, such as while dragging, without disturbing the easing.
    public mutating func shift(_ index: [Int], by d: Double) { for i in index { from[i] += d; to[i] += d } }

    public func moving(_ now: TimeInterval) -> Bool { now - start < length }
}
