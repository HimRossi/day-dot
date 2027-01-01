import SwiftUI
import DayDotCore

enum Ink {
    /// Finished, always.
    static let green = Color(red: 0.22, green: 0.85, blue: 0.42)
    static let violet = Color(red: 0.69, green: 0.57, blue: 0.97)
    static let coral = Color(red: 0.95, green: 0.42, blue: 0.49)
    /// A reminder is waiting.
    static let amber = Color(red: 1, green: 0.72, blue: 0.3)
    static let text = Color.white
    /// Running timer.
    static let blue = Color(red: 0.4, green: 0.71, blue: 1)
    private static var strong: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    /// On black: soft 8.3 to 1, faint 5.3 to 1. Apple asks for at least 4.5 at these sizes.
    static var soft: Color { .white.opacity(strong ? 0.85 : 0.64) }
    static var faint: Color { .white.opacity(strong ? 0.75 : 0.5) }
    static var track: Color { .white.opacity(strong ? 0.35 : 0.18) }
    static var line: Color { .white.opacity(strong ? 0.35 : 0.12) }
}

extension View {
    /// SF Pro Display, set tight, as in the reference. Falls back to the system font, its close relative.
    func type(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        let name = weight == .semibold ? "SFProDisplay-Semibold" : weight == .medium ? "SFProDisplay-Medium" : "SFProDisplay-Regular"
        let font = NSFont(name: name, size: size) == nil ? Font.system(size: size, weight: weight) : Font.custom(name, fixedSize: size)
        return self.font(font).tracking(-size * 0.005)
    }
}

enum Slot: Int, CaseIterable {
    case music, timer, top, quick, reminders, ai
    var title: String { ["Now Playing", "Focus Timer", "Top 3", "Quick Tasks", "Reminders", "AI Usage"][rawValue] }
    /// Saved with a pin, so the order can change later.
    var key: String { String(describing: self) }
    init?(key: String) { guard let s = Self.allCases.first(where: { $0.key == key }) else { return nil }; self = s }
}

struct BlackShape: Shape {
    var o: Outline
    var right: Bool
    typealias P = AnimatablePair<CGFloat, CGFloat>
    var animatableData: AnimatablePair<P, AnimatablePair<P, P>> {
        get { .init(.init(o.depth, o.top), .init(.init(o.bottom, o.cardDepth), .init(o.cardTop, o.cardBottom))) }
        set {
            o = Outline(depth: max(0, newValue.first.first), top: newValue.first.second,
                        bottom: newValue.second.first.first, cardDepth: max(0, newValue.second.first.second),
                        cardTop: newValue.second.second.first, cardBottom: newValue.second.second.second)
        }
    }
    func path(in r: CGRect) -> Path {
        Frames.note()
        return Path(o.path(width: r.width, right: right))
    }
}

struct BarView: View {
    @ObservedObject var bar: Bar
    @ObservedObject var store: Store
    @ObservedObject var player: Player
    @ObservedObject var usage: Usage
    @ObservedObject var timer: FocusTimer

    private func x(_ depth: CGFloat) -> CGFloat { bar.right ? Metrics.window - depth : depth }

    var body: some View {
        let o = bar.outline
        let shape = BlackShape(o: o, right: bar.right)
        ZStack(alignment: .topLeading) {
            shape.fill(.black).shadow(color: .black.opacity(bar.isOpen ? 0.28 : 0), radius: 14)
            ZStack(alignment: .topLeading) {
                if bar.isOpen {
                    strip.opacity(full && !bar.settings ? 1 : 0)
                        .animation(.smooth(duration: (bar.settings ? 0.14 : 0.3) * Bar.pace), value: bar.settings)
                        .offset(x: full ? 0 : (bar.right ? 30 : -30)).allowsHitTesting(full && !bar.settings)
                }
                cards(o)
                if bar.settings {
                    SettingsView(bar: bar, store: store)
                        .frame(width: Metrics.settings.width, height: Metrics.settings.height)
                        .position(x: x(Metrics.settings.width / 2), y: o.top + Metrics.settings.height / 2)
                        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2 * Bar.pace).delay(0.16 * Bar.pace)),
                                                removal: .opacity.animation(.easeOut(duration: 0.1 * Bar.pace))))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .mask(shape)
            gear(o)
            dot(o)
        }
        .frame(width: Metrics.window, height: bar.height)
        .environment(\.colorScheme, .dark)
        .onExitCommand { bar.close() }
        .onReceive(store.$day) { timer.set($0.timer ?? TimerLengths()) }
        .onReceive(store.$now) { _ in if bar.isOpen, bar.pinned == .ai || bar.slots.contains(.ai) { usage.refresh() } }
    }

    private var full: Bool { bar.isOpen && !bar.compact }

    /// While the timer runs, an arc around it shows how far along it is.
    private func dot(_ o: Outline) -> some View {
        ZStack {
            Circle().fill(store.due ? Ink.amber : .white).frame(width: store.due ? 11 : 9, height: store.due ? 11 : 9)
            if timer.state.running && !bar.isOpen {
                TimelineView(.periodic(from: .now, by: 5)) { t in
                    ZStack {
                        Circle().stroke(.black.opacity(0.45), lineWidth: 2.5)
                        Circle().trim(from: 0, to: max(0.03, timer.state.share(t.date)))
                            .stroke(timer.state.phase == .focus ? Ink.blue : .white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }.frame(width: 17, height: 17)
                }
            }
        }
        .shadow(color: .black.opacity(0.55), radius: 2.5)
        .scaleEffect(bar.isOpen ? 0.2 : 1)
        .opacity(bar.isOpen ? 0 : 1)
        .position(x: x(11), y: bar.middle)
        .allowsHitTesting(false)
        .accessibilityLabel(store.due ? "Day Dot, a reminder is due" : "Day Dot")
    }

    private var strip: some View {
        ZStack {
            Color.black.opacity(0.001)
                .frame(width: Metrics.strip, height: Metrics.stripHeight(bar.slots.count))
                .position(x: x(Metrics.strip / 2), y: bar.middle)
            ForEach(bar.slots, id: \.self) { s in
                ring(s).position(x: x(Metrics.strip / 2), y: bar.ringY(s))
            }
        }
        .contentShape(Rectangle().path(in: CGRect(x: x(Metrics.strip / 2) - Metrics.strip / 2, y: bar.middle - Metrics.stripHeight(bar.slots.count) / 2,
                                                  width: Metrics.strip, height: Metrics.stripHeight(bar.slots.count))))
        .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { _ in bar.drag() }.onEnded { _ in bar.drop() })
        .transition(.opacity)
    }

    @ViewBuilder private func ring(_ s: Slot) -> some View {
        switch s {
        case .music:
            TimelineView(.periodic(from: .now, by: 1)) { t in
                let song = player.song, at = song?.position(t.date) ?? 0
                Ring(share: song.map { $0.duration > 0 ? at / $0.duration : 0 } ?? 0, color: .white,
                     icon: song?.playing == true ? "pause.fill" : "play.fill", label: song == nil ? "Music" : Player.time(at))
            }
            .contentShape(Rectangle())
            .onTapGesture { player.toggle() }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(player.song?.playing == true ? "Pause" : "Play")
        case .timer:
            TimelineView(.periodic(from: .now, by: 1)) { t in
                Ring(share: timer.state.share(t.date), color: timer.state.phase == .focus ? Ink.blue : .white,
                     icon: timer.state.running ? "pause.fill" : "timer", label: FocusTimer.clock(timer.state.remaining(t.date)))
            }
            .contentShape(Rectangle())
            .onTapGesture { timer.toggle() }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(timer.state.running ? "Pause Timer" : "Start Timer")
        case .top: progress(s, store.day.top.map(\.done), "flag.fill")
        case .quick: progress(s, store.day.quick.map(\.done), "list.bullet")
        case .reminders: progress(s, store.day.reminders.map(\.done), "bell.fill", waiting: store.due)
        case .ai:
            let p = usage.highest
            Ring(share: (p ?? 0) / 100, color: (p ?? 0) >= 75 ? Ink.coral : Ink.violet, icon: "sparkles", logo: usage.highestName.flatMap(Logo.image), label: p.map { "\(Int($0.rounded()))%" } ?? "AI")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("AI usage, \(Int(p ?? 0)) percent")
        }
    }

    private func progress(_ s: Slot, _ done: [Bool], _ icon: String, waiting: Bool = false) -> some View {
        let n = done.filter { $0 }.count, all = !done.isEmpty && n == done.count
        return Ring(share: Day.share(n, done.count), color: Ink.green, icon: all ? "checkmark" : icon, label: "\(n)/\(done.count)", tint: all ? Ink.green : waiting ? Ink.amber : .white)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(s.title), \(n) of \(done.count) done")
    }

    /// Every card is always there and travels with the shape; only the current one is visible. Nothing is swapped in or out.
    private func cards(_ o: Outline) -> some View {
        let edge = bar.compact ? Metrics.pinEdge : Metrics.strip
        return ForEach(Slot.allCases, id: \.self) { s in
            let on = bar.isOpen && !bar.settings && bar.card == s
            CardView(slot: s, active: on, bar: bar, store: store, player: player, usage: usage, timer: timer)
                .frame(width: Metrics.card)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bar.measured(s, $0) }
                .opacity(on ? 1 : 0)
                .animation(.smooth(duration: (on ? 0.3 : 0.16) * Bar.pace), value: on)
                .offset(x: bar.right ? Metrics.window - edge - Metrics.card : edge, y: o.cardTop)
                .allowsHitTesting(on)
                .accessibilityHidden(!on)
        }
    }

    private func gear(_ o: Outline) -> some View {
        Button { bar.showSettings(!bar.settings) } label: {
            ZStack {
                Circle().fill(.black)
                Image(systemName: "gearshape").font(.system(size: 19, weight: .medium)).foregroundStyle(.white)
            }
            .frame(width: Metrics.gear * 2, height: Metrics.gear * 2)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .scaleEffect(full ? 1 : 0.1)
        .opacity(full ? 1 : 0)
        .position(x: x(full ? Metrics.flare : 8), y: full ? o.bottom + Metrics.flare : bar.compact ? o.bottom : bar.middle)
        .allowsHitTesting(full)
        .accessibilityHidden(!full)
        .accessibilityLabel("Settings")
    }
}

extension Player {
    static func time(_ s: Double) -> String { Untrusted.clock(s) }
}

extension FocusTimer {
    static func clock(_ s: TimeInterval) -> String { let n = Int(s.rounded(.up)); return String(format: "%d:%02d", n / 60, n % 60) }
}

/// A company's mark, in plain white so it sits with the other icons.
struct Logo: View {
    let image: NSImage
    let size: CGFloat
    var body: some View { Image(nsImage: image).renderingMode(.template).resizable().scaledToFit().frame(width: size, height: size).foregroundStyle(.white) }

    private static var cache: [String: NSImage] = [:]
    static func image(_ name: String) -> NSImage? {
        if let c = cache[name] { return c }
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg"), let i = NSImage(contentsOf: url) else { return nil }
        i.isTemplate = true
        cache[name] = i
        return i
    }
}

/// Lights up under the pointer and dips when pressed.
struct Touch: ButtonStyle {
    var radius: CGFloat = 8
    var spread: CGFloat = 0
    func makeBody(configuration c: Configuration) -> some View { Lit(c: c, radius: radius, spread: spread) }
    private struct Lit: View {
        let c: Configuration
        let radius: CGFloat, spread: CGFloat
        @State private var over = false
        var body: some View {
            c.label
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white.opacity(c.isPressed ? 0.2 : over ? 0.1 : 0)).padding(.horizontal, -spread))
                .onHover { over = $0 }
                .animation(.easeOut(duration: 0.12), value: over)
        }
    }
}

/// The one white button on a card or panel.
struct Solid: ButtonStyle {
    var height: CGFloat = 32
    func makeBody(configuration c: Configuration) -> some View {
        c.label.type(height > 34 ? 15 : 14, .medium).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: height)
            .background(Capsule().fill(.white.opacity(c.isPressed ? 0.75 : 1))).contentShape(Capsule())
    }
}

struct Ring: View {
    let share: Double
    let color: Color
    let icon: String
    var logo: NSImage?
    let label: String
    var tint: Color = .white

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Ink.track, lineWidth: 4.5)
                if share > 0.001 {
                    Circle().trim(from: 0, to: min(1, share))
                        .stroke(color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: share)
                }
                if let logo { Logo(image: logo, size: 17) } else {
                    Image(systemName: icon).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(tint)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 40, height: 40)
            Text(label).type(14.5).monospacedDigit().foregroundStyle(.white).lineLimit(1)
        }
    }
}

struct Tick: View {
    let on: Bool
    var body: some View {
        ZStack {
            Circle().strokeBorder(.white.opacity(on ? 0 : 0.38), lineWidth: 1.5)
            Circle().fill(Ink.green).scaleEffect(on ? 1 : 0.01).opacity(on ? 1 : 0)
            Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.black).opacity(on ? 1 : 0)
        }
        .frame(width: 18, height: 18)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: on)
    }
}
