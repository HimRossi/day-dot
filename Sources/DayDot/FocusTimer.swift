import AppKit
import DayDotCore

@MainActor
final class FocusTimer: ObservableObject {
    @Published private(set) var state: Pomodoro
    /// Called when a stretch ends, to show it.
    var ended: (() -> Void)?
    private var alarm: Timer?

    init(_ lengths: TimerLengths) { state = Pomodoro(lengths) }

    func set(_ lengths: TimerLengths) { if state.lengths != lengths { state.lengths = lengths } }
    func toggle() { state.toggle(Date()); arm() }
    func skip() { state.skip(Date()); arm() }
    func reset() { state.reset(); arm() }

    /// One wake-up at the end, rather than counting every second.
    private func arm() {
        alarm?.invalidate(); alarm = nil
        guard let end = state.endsAt else { return }
        let t = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        RunLoop.main.add(t, forMode: .common)
        alarm = t
    }

    /// Also called after the Mac wakes, since timers do not run while it sleeps.
    func check() {
        guard state.endsAt != nil else { return }
        if state.tick(Date()) { NSSound(named: "Glass")?.play(); ended?() }
        arm()
    }
}
