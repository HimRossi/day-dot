import AppKit
import SwiftUI
import DayDotCore

final class BarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

final class FirstClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The things every screen shares.
@MainActor
struct Shared {
    let store: Store
    let player: Player
    let usage: Usage
    let costs: Costs
    let timer: FocusTimer
}

/// The bar on one screen. It is a dot, the full bar, or (when something is pinned) one small card.
@MainActor
final class Bar: ObservableObject {
    let screenID: String
    private(set) var frame: NSRect
    let shared: Shared
    let panel: BarPanel
    private(set) var stage: Stage?
    var full: Bool { isOpen && !compact }
    var dragging: Bool { dragFraction != nil }
    private var store: Store { shared.store }

    @Published private(set) var isOpen = false
    /// Pinned and at rest: only the pinned card shows.
    @Published private(set) var compact = false
    @Published private(set) var card: Slot?
    /// Always open and not in use, so nothing needs to follow the pointer closely.
    private var resting = false
    @Published private(set) var settings = false
    @Published private(set) var pinned: Slot?
    @Published private(set) var adding = false
    @Published var tab = 0
    @Published private(set) var dragFraction: Double?
    @Published private var cardHeights: [Slot: CGFloat] = [:]

    private var closing: DispatchWorkItem?
    private var opening: DispatchWorkItem?
    private static let unplaced = CGPoint(x: -1, y: -1)
    private var settingsRings = Metrics.rings
    /// Where the card was when settings opened. The widening bar swallows it there.
    private var settingsCard: ClosedRange<CGFloat>?
    private var held: CGPoint?
    private var heldUntil = Date.distantPast
    private var peekUntil = Date.distantPast
    private var watch: Timer?
    /// Stops macOS slowing the animation and pointer timers while the whole bar is open.
    private var awake: NSObjectProtocol?
    private var listening = false
    /// Set only by the self-check, so the real pointer cannot interfere.
    var frozen = false

    init(screen: NSScreen, id: String, shared: Shared) {
        screenID = id
        frame = screen.frame
        self.shared = shared
        panel = BarPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.animationBehavior = .none
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        pinned = (shared.store.day.screens[id] ?? Placement()).pin.flatMap(Slot.init(key:))
        if pinned != nil || stay {
            isOpen = true; compact = !stay; card = pinned; resting = stay
        }
        stage = Stage(bar: self)
        panel.contentView = stage
        place()
        panel.orderFrontRegardless()
        settle()
    }

    func update(screen: NSScreen) { frame = screen.frame; place() }
    func shutDown() {
        closing?.cancel(); opening?.cancel()
        isOpen = false
        settle()
        panel.close()
        panel.contentView = nil; stage = nil
    }

    // MARK: Placement

    var placement: Placement { store.day.screens[screenID] ?? Placement() }
    var right: Bool { placement.right }
    var height: CGFloat { frame.height }
    var middle: CGFloat { Outline.middle(dragFraction ?? placement.height, height: height, rings: slots.count) }
    var stay: Bool { placement.stay ?? false }

    /// The rings this screen shows, always at least one.
    var slots: [Slot] {
        let hidden = placement.hidden ?? []
        let list = Slot.allCases.filter { !hidden.contains($0.key) }
        return list.isEmpty ? [.top] : list
    }
    func ringY(_ s: Slot) -> CGFloat { Outline.ringY(slots.firstIndex(of: s) ?? 0, middle: middle, rings: slots.count) }

    func setShown(_ s: Slot, _ on: Bool) {
        if !on, slots == [s] { return }
        if !on, pinned == s { pinned = nil }
        animate {
            save { p in
                let hidden = Set(p.hidden ?? []).subtracting([s.key]).union(on ? [] : [s.key])
                p.hidden = hidden.isEmpty ? nil : hidden.sorted()
                p.pin = pinned?.key
            }
        }
        settle()
    }

    func setStay(_ on: Bool) { save { $0.stay = on ? true : nil } }

    private func save(_ change: (inout Placement) -> Void) {
        var p = placement
        change(&p)
        store.day.screens[screenID] = p
    }

    func setRight(_ value: Bool) {
        guard value != right else { return }
        save { $0.right = value }
        place()
    }

    private func place() {
        let w = Metrics.window
        panel.setFrame(NSRect(x: right ? frame.maxX - w : frame.minX, y: frame.minY, width: w, height: frame.height), display: true)
        stage?.follow()
    }

    // MARK: Shape

    var outline: Outline {
        if !isOpen { return .closed(middle: middle) }
        if settings {
            // Sized when it opened, so it does not move while rings are switched on and off.
            return .settings(middle: Outline.middle(placement.height, height: height, rings: settingsRings), height: height, rings: settingsRings, over: settingsCard)
        }
        let open = Outline.open(middle: middle, card: card.map { slots.firstIndex(of: $0) ?? 0 }, cardHeight: card.flatMap { cardHeights[$0] } ?? 150, rings: slots.count)
        return compact ? open.compact : open
    }

    func measured(_ slot: Slot, _ h: CGFloat) {
        guard abs((cardHeights[slot] ?? 0) - h) > 0.5 else { return }
        // A card that is not showing is measured quietly, so its size is known before it appears.
        if isOpen, card == slot { animate { cardHeights[slot] = h } } else { cardHeights[slot] = h }
    }

    /// Above 1 only in the self-check, to photograph a movement halfway.
    static var pace = 1.0

    func animate(_ change: () -> Void) {
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(calm ? .easeOut(duration: 0.12) : .smooth(duration: 0.42 * Self.pace), change)
    }

    /// Runs only what the current state needs: a pinned card costs almost nothing.
    private func settle() {
        let live = isOpen && !compact && !resting
        if live, watch == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Bar is open")
            let t = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.pointer(at: NSEvent.mouseLocation) }
            }
            RunLoop.main.add(t, forMode: .common)
            watch = t
        } else if !live, watch != nil {
            watch?.invalidate(); watch = nil
            if let awake { ProcessInfo.processInfo.endActivity(awake) }
            awake = nil
        }
        let listen = isOpen && (pinned == .music || (!compact && slots.contains(.music)))
        if listen != listening {
            listening = listen
            if listen { shared.player.begin() } else { shared.player.end() }
        }
        if isOpen, pinned == .ai || slots.contains(.ai) { shared.usage.refresh(); shared.costs.refresh() }
    }

    // MARK: Pointer

    /// Only told to the system when it changes; this runs on every pointer move.
    private func letThrough(_ on: Bool) {
        if panel.ignoresMouseEvents != on { panel.ignoresMouseEvents = on }
    }

    /// Depth is the distance from this bar's screen edge; y runs down from the top of the screen.
    func pointer(at p: NSPoint) {
        guard !frozen else { return }
        let depth = right ? frame.maxX - p.x : p.x - frame.minX
        handle(depth: depth, y: frame.maxY - p.y, onScreen: NSMouseInRect(p, frame, false))
    }

    /// A short pause before opening, so passing across to the next screen does not open it.
    private func openSoon(_ near: Bool, y: CGFloat, after: Double = 0.09) {
        if !near { opening?.cancel(); opening = nil } else if opening == nil {
            let work = DispatchWorkItem { [weak self] in self?.opening = nil; self?.open(at: y) }
            opening = work
            DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: work)
        }
    }

    func handle(depth: CGFloat, y: CGFloat, onScreen: Bool) {
        if dragFraction != nil { return }
        guard isOpen else {
            let near = onScreen && depth <= Metrics.bump.width + 2 && abs(y - middle) <= Metrics.bump.height / 2 + 6
            letThrough(!near)
            openSoon(near, y: y)
            return
        }
        let o = outline
        if compact {
            let inside = onScreen && depth >= -1 && depth <= o.depth && y >= o.top && y <= o.bottom
            letThrough(!inside)
            openSoon(inside && !adding, y: y, after: 0.14)
            return
        }
        let inShape = depth >= -1 && ((depth <= o.depth && y >= o.top && y <= o.bottom)
            || ((card != nil || settings) && depth <= o.depth + o.cardDepth && y >= o.cardTop && y <= o.cardBottom))
        let inGear = hypot(depth - Metrics.flare, y - (o.bottom + Metrics.flare)) <= Metrics.gear + 2
        let inside = onScreen && (inShape || inGear)
        letThrough(!inside)
        if resting {
            guard inside else { return }
            resting = false
            settle()
        }

        // A pinned card slides aside as the bar opens, which can leave the pointer on a ring. That alone is not a choice.
        if let h = held, hypot(depth - h.x, y - h.y) > 16 || Date() > heldUntil && depth > o.depth { held = nil }
        if held == .some(Self.unplaced) { held = CGPoint(x: depth, y: y) }

        if onScreen, inShape, !settings, !adding, held == nil, depth <= o.depth {
            let i = Int(((y - middle) / Metrics.slot + CGFloat(slots.count - 1) / 2).rounded())
            if slots.indices.contains(i), slots[i] != card { let s = slots[i]; animate { card = s } }
        }
        // A little slack around the shape, so a small slip does not close it.
        let close = onScreen && (inside || (depth <= o.depth + 14 && y >= o.top - 20 && y <= o.bottom + 2 * Metrics.flare + 10))
        if close || settings || adding || peekUntil > Date() { closing?.cancel(); closing = nil } else if closing == nil {
            let work = DispatchWorkItem { [weak self] in self?.close() }
            closing = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        }
    }

    /// A click somewhere else ends typing and settings.
    func clickedElsewhere() {
        guard !frozen, isOpen, !(compact || resting) || adding else { return }
        close()
    }

    // MARK: Actions

    /// Opens in one motion, with the card for the ring nearest the pointer.
    func open(at y: CGFloat? = nil) {
        guard !isOpen || compact || resting else { return }
        resting = false
        if compact { held = Self.unplaced; heldUntil = Date().addingTimeInterval(0.4) }
        animate {
            if let y, card == nil { card = slots.min { abs(ringY($0) - y) < abs(ringY($1) - y) } }
            isOpen = true; compact = false
        }
        settle()
    }

    /// Back to rest: the dot, the pinned card, or the whole bar if it is always open.
    func close() {
        if settings { store.dropEmpty() }
        closing?.cancel(); closing = nil
        peekUntil = .distantPast; held = nil
        animate { settings = false; adding = false; card = pinned; compact = pinned != nil && !stay; isOpen = pinned != nil || stay }
        resting = stay
        settle()
        letThrough(true)
        releaseKeyboard()
    }

    func show(_ s: Slot?) { animate { card = s } }

    /// Each screen keeps its own pin.
    func togglePin(_ s: Slot) {
        animate {
            pinned = pinned == s ? nil : s
            if pinned == nil { compact = false }
        }
        save { $0.pin = pinned?.key }
        settle()
    }

    /// Opens by itself for a few seconds to show something.
    func peek(_ s: Slot) {
        guard !settings, !adding else { return }
        peekUntil = Date().addingTimeInterval(7)
        open(); show(s)
    }

    func showSettings(_ on: Bool) {
        if on, !settings {
            settingsRings = slots.count
            let o = outline
            settingsCard = o.cardDepth > 0 && o.cardTop < o.cardBottom ? o.cardTop...o.cardBottom : nil
        }
        if !on { store.dropEmpty() }
        resting = false
        animate { settings = on; compact = false; adding = false; card = on ? nil : pinned }
        settle()
        if on { if !frozen { panel.makeKey() } } else { releaseKeyboard() }
    }

    func startAdding() { panel.makeKey(); animate { adding = true } }
    func stopAdding() { animate { adding = false }; releaseKeyboard() }

    /// Hands typing back to whichever app the user was in.
    private func releaseKeyboard() {
        guard panel.isKeyWindow else { return }
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    // MARK: Dragging

    func drag() {
        guard !settings else { return }
        let y = frame.maxY - NSEvent.mouseLocation.y
        dragFraction = min(max(Double(y / height), 0), 1)
        if card != nil { animate { card = nil } }
    }

    func drop() {
        guard dragFraction != nil else { return }
        let switched = (NSEvent.mouseLocation.x > frame.midX) != right
        let fraction = Double(middle / height)
        save { $0.height = fraction; if switched { $0.right.toggle() } }
        dragFraction = nil
        if switched { place() }
    }
}
