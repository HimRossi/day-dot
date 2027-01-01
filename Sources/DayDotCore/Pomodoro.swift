import Foundation

public struct TimerLengths: Codable, Equatable, Sendable {
    public var focus = 25, rest = 5, long = 15
    public init() {}
    public var checked: TimerLengths {
        var t = self
        t.focus = min(180, max(1, focus)); t.rest = min(180, max(1, rest)); t.long = min(180, max(1, long))
        return t
    }
}

/// Focus, short break, focus ... with a long break after every fourth focus.
public struct Pomodoro: Equatable {
    public enum Phase: Equatable { case focus, rest, long }
    public static let rounds = 4
    public private(set) var phase = Phase.focus
    /// Focus sessions finished in this set, 0 to 4.
    public private(set) var finished = 0
    public private(set) var endsAt: Date?
    private var left: TimeInterval
    public var lengths: TimerLengths {
        // A new length applies straight away unless this stretch has already begun.
        didSet { if fresh { left = length } }
    }
    private var fresh = true

    public init(_ lengths: TimerLengths = TimerLengths()) {
        self.lengths = lengths
        left = TimeInterval(lengths.focus * 60)
    }

    public var running: Bool { endsAt != nil }
    public var started: Bool { !fresh }
    public var length: TimeInterval {
        TimeInterval(60 * (phase == .focus ? lengths.focus : phase == .rest ? lengths.rest : lengths.long))
    }
    public func remaining(_ now: Date) -> TimeInterval { max(0, endsAt?.timeIntervalSince(now) ?? left) }
    public func share(_ now: Date) -> Double { length > 0 ? min(1, max(0, 1 - remaining(now) / length)) : 0 }

    public mutating func start(_ now: Date) { guard !running else { return }; endsAt = now.addingTimeInterval(left); fresh = false }
    public mutating func pause(_ now: Date) { guard running else { return }; left = remaining(now); endsAt = nil }
    public mutating func toggle(_ now: Date) { if running { pause(now) } else { start(now) } }
    public mutating func reset() { endsAt = nil; phase = .focus; finished = 0; rewind() }

    /// Ends this stretch early. Only a focus that ran its course counts.
    public mutating func skip(_ now: Date) { let was = running; advance(counted: false); if was { start(now) } }

    /// Returns true when a stretch has just ended. A break starts by itself; the next focus waits for a click.
    public mutating func tick(_ now: Date) -> Bool {
        guard let endsAt, endsAt <= now else { return false }
        advance(counted: true)
        if phase != .focus { start(now) }
        return true
    }

    private mutating func advance(counted: Bool) {
        endsAt = nil
        if phase == .focus {
            if counted { finished += 1 }
            phase = finished >= Self.rounds ? .long : .rest
        } else {
            if phase == .long { finished = 0 }
            phase = .focus
        }
        rewind()
    }
    private mutating func rewind() { left = length; fresh = true }
}
