import AppKit
import QuartzCore
import DayDotCore

/// Developer aid: DAYDOT_CHECK="card0" holds one state for a picture; "drive" runs the pointer logic and real clicks
/// inside the app's own window, without touching the user's pointer.
@MainActor
enum SelfCheck {
    /// The window draws itself into a file, which also works when the screen cannot be captured.
    private static func picture(_ b: Bar, _ name: String) {
        guard let v = b.panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds),
              let folder = ProcessInfo.processInfo.environment["DAYDOT_DIR"] else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("slow-\(name).png"))
    }

    /// Clicks along the tab row, then down the switches of the Bar page.
    private static func tabs(_ app: AppDelegate) {
        setvbuf(stdout, nil, _IOLBF, 0)
        _Concurrency.Task { @MainActor in
            func wait(_ s: Double) async { try? await _Concurrency.Task.sleep(nanoseconds: UInt64(s * 1e9)) }
            await wait(1)
            for b in app.bars.values {
                print("-- \(Int(b.height))")
                b.open(); await wait(0.5); b.showSettings(true); await wait(0.7)
                let top = b.outline.top, left = Metrics.settings.width
                var seen: [String] = []
                for x in stride(from: CGFloat(20), to: 300, by: 10) {
                    b.tab = -1; click(b, depth: left - x, y: top + 34); await wait(0.03)
                    seen.append("\(Int(x)):\(b.tab < 0 ? "-" : String(b.tab))")
                }
                print(seen.joined(separator: " "), b.settings)
                b.tab = 3; await wait(0.5)
                picture(b, "tab3-\(Int(b.height))")
                // Left / Right is skipped; the switches stop above the login one.
                for y in stride(from: CGFloat(150), to: 400, by: 10) {
                    let was = b.placement; click(b, depth: 37, y: top + y); await wait(0.1)
                    let now = b.placement
                    print(Int(y), was == now ? "-" : "stay \(now.stay ?? false) hidden \(now.hidden ?? [])", b.settings)
                }
                picture(b, "tab3b-\(Int(b.height))")
            }
            NSApp.terminate(nil)
        }
    }

    /// "slow-card0-card1" goes from one state to the next over about ten seconds.
    private static func slow(_ parts: [String], _ app: AppDelegate) {
        func go(_ b: Bar, _ to: String) {
            let n = Int(to.suffix(1)) ?? 0
            if to.hasPrefix("card") { b.showSettings(false); b.open(); b.show(Slot(rawValue: n)) }
            if to.hasPrefix("settings") { b.open(); b.showSettings(true) }
            if to.hasPrefix("pin"), let s = Slot(rawValue: n) { b.open(); b.show(s); if b.pinned != s { b.togglePin(s) }; b.close() }
            if to == "dot" { b.close() }
        }
        guard parts.count == 3 else { return }
        for b in app.bars.values { go(b, parts[1]) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MainActor.assumeIsolated {
            Bar.pace = 24
            for b in app.bars.values { go(b, parts[2]) }
            _Concurrency.Task { @MainActor in
                for i in 0..<7 { for b in app.bars.values { picture(b, "\(Int(b.height))-\(i)") }; try? await _Concurrency.Task.sleep(nanoseconds: 600_000_000) }
            }
        } }
    }

    static func run(_ step: String, _ app: AppDelegate) {
        for b in app.bars.values { b.frozen = true }
        if step == "drive" { drive(app); return }
        if step == "tabs" { tabs(app); return }
        if step.hasPrefix("slow-") { slow(step.split(separator: "-").map(String.init), app); return }
        for b in app.bars.values {
            if step == "dot" { continue }
            b.open()
            if step.hasPrefix("card") { b.show(Int(step.suffix(1)).flatMap(Slot.init)) }
            if step.hasPrefix("pin"), let s = Int(step.suffix(1)).flatMap(Slot.init) {
                b.togglePin(s); b.close()
            }
            if step == "stay" { b.setStay(true); b.close() }
            if step == "few" { for s in [Slot.music, .timer, .top, .quick, .reminders] { b.setShown(s, false) }; b.show(.ai) }
            if step.hasPrefix("settings") { b.tab = Int(step.suffix(1)) ?? 0; b.showSettings(true) }
        }
    }

    /// Like a real click: if the bar would let it through to the window behind, it never arrives.
    private static func click(_ b: Bar, depth: CGFloat, y: CGFloat) {
        b.handle(depth: depth, y: y, onScreen: true)
        guard !b.panel.ignoresMouseEvents else { return }
        let p = NSPoint(x: b.right ? Metrics.window - depth : depth, y: b.height - y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: b.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                b.panel.sendEvent(e)
            }
        }
    }

    private static func drive(_ app: AppDelegate) {
        setvbuf(stdout, nil, _IOLBF, 0)
        var failed = 0
        func check(_ name: String, _ ok: Bool) { print(ok ? "ok   \(name)" : "FAIL \(name)"); if !ok { failed += 1 } }
        func wait(_ s: Double) async { try? await _Concurrency.Task.sleep(nanoseconds: UInt64(s * 1e9)) }
        func key(_ b: Bar, _ s: String, _ code: UInt16) {
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: b.panel.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s,
                                        isARepeat: false, keyCode: code) { b.panel.sendEvent(e) }
        }
        _Concurrency.Task { @MainActor in
            await wait(0.5)
            check("one bar per screen", app.bars.count == NSScreen.screens.count)
            for b in app.bars.values {
                let m = b.middle
                print("-- screen \(Int(b.frame.width))x\(Int(b.frame.height))")
                b.handle(depth: 200, y: m, onScreen: true)
                check("closed lets clicks through", b.panel.ignoresMouseEvents)
                b.handle(depth: 5, y: m, onScreen: true); b.handle(depth: -40, y: m, onScreen: false); await wait(0.2)
                check("passing across does not open", !b.isOpen)
                b.handle(depth: 8, y: m, onScreen: true); await wait(0.6)
                check("dot opens", b.isOpen)
                for i in 0..<Metrics.rings {
                    b.handle(depth: 37, y: b.ringY(Slot(rawValue: i)!), onScreen: true); await wait(0.6)
                    check("ring \(i) shows its card", b.card?.rawValue == i && !b.panel.ignoresMouseEvents)
                }
                b.handle(depth: 200, y: b.outline.top - 60, onScreen: true)
                check("clicks beside the shape pass through", b.panel.ignoresMouseEvents)
                b.handle(depth: 37, y: b.ringY(.quick), onScreen: true); await wait(0.6)
                let before = app.store.day.quick.filter(\.done).count
                let o = b.outline
                click(b, depth: o.depth + o.cardDepth - 60, y: o.cardTop + 13 + 28 + 4 + 14); await wait(0.3)
                check("clicking a row ticks it", app.store.day.quick.filter(\.done).count == before + 1)
                b.handle(depth: 300, y: m + 400, onScreen: true); await wait(0.9)
                check("leaving closes", !b.isOpen && b.card == nil)
                b.open(); b.show(.top); b.togglePin(.top)
                b.handle(depth: 300, y: m + 400, onScreen: true); await wait(0.9)
                check("a pinned card rests by itself", b.isOpen && b.compact && b.card == .top && b.placement.pin == "top")
                check("clicks beside a pinned card pass through", b.panel.ignoresMouseEvents)
                let cardMiddle = (b.outline.top + b.outline.bottom) / 2
                b.handle(depth: 40, y: cardMiddle, onScreen: true); await wait(0.6)
                check("hovering a pinned card opens the bar", !b.compact && b.isOpen)
                b.handle(depth: 40, y: cardMiddle, onScreen: true); b.handle(depth: 42, y: cardMiddle + 3, onScreen: true); await wait(0.2)
                check("and stays on that card", b.card == .top)
                b.handle(depth: 37, y: b.ringY(.ai), onScreen: true); await wait(0.5)
                check("other cards still show", b.card == .ai)
                b.handle(depth: 300, y: m + 420, onScreen: true); await wait(0.9)
                check("then it returns to the pinned one", b.compact && b.card == .top)
                b.togglePin(.top); b.open()
                await wait(0.5)
                // This part needs the keyboard, so it only runs while nobody is typing.
                if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 10 { print("SKIPPED typing: keyboard in use") } else {
                b.show(.quick); b.startAdding(); await wait(0.5)
                func idle(_ t: CGEventType) -> String { String(format: "%.1f", CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: t)) }
                print("     key window: \(b.panel.isKeyWindow), front app: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "none"), seconds since real click \(idle(.leftMouseDown)), key \(idle(.keyDown))")
                let count = app.store.day.quick.count
                check("adding takes the keyboard", b.panel.isKeyWindow)
                print("     focus: \(b.panel.firstResponder.map { String(describing: type(of: $0)) } ?? "none")")
                key(b, "H", 4); key(b, "i", 34); key(b, "\r", 36); await wait(0.3)
                check("typing adds a task", app.store.day.quick.count == count + 1 && app.store.day.quick.last?.title == "Hi")
                print("     titles: \(app.store.day.quick.suffix(2).map(\.title))")
                b.stopAdding(); await wait(0.3)
                check("keyboard is handed back", !b.panel.isKeyWindow && b.panel.isVisible)
                }
                click(b, depth: Metrics.flare, y: b.outline.bottom + Metrics.flare); await wait(0.6)
                check("gear opens settings", b.settings)
                b.handle(depth: 300, y: 5, onScreen: true); await wait(0.7)
                check("settings stay open", b.settings)
                let box = b.outline
                for (x, tab) in [(100, 1), (172, 2), (222, 3), (40, 0), (222, 3)] {
                    click(b, depth: Metrics.settings.width - CGFloat(x), y: box.top + 34); await wait(0.15)
                    check("a click opens settings tab \(tab)", b.tab == tab)
                }
                b.setShown(.timer, false); b.setShown(.quick, false); await wait(0.5)
                check("settings stay put while rings are switched off", b.outline == box)
                b.setShown(.timer, true); b.setShown(.quick, true); b.tab = 0
                app.store.day.quick.append(DayDotCore.Task(" "))
                b.close(); await wait(0.5)
                check("unnamed rows are dropped", !app.store.day.quick.contains { $0.title == " " })
                let was = b.right; b.setRight(!was); await wait(0.1)
                check("moves to the other side", was ? b.panel.frame.minX == b.frame.minX : b.panel.frame.maxX == b.frame.maxX)
                b.setRight(was)
            }
            let all = Array(app.bars.values)
            if all.count > 1 {
                all[0].togglePin(.top); all[1].togglePin(.music); all.forEach { $0.close() }; await wait(0.5)
                check("two screens keep different pins", all[0].card == .top && all[1].card == .music && all[0].compact && all[1].compact)
                all[0].togglePin(.top); all[1].togglePin(.music); all.forEach { $0.close() }; await wait(0.5)
                check("unpinned screens close", all.allSatisfy { !$0.isOpen })
            }
            if let b = all.first {
                for s in [Slot.music, .timer, .top, .quick] { b.setShown(s, false) }
                b.open(); await wait(0.5)
                check("hidden rings are gone", b.slots == [.reminders, .ai])
                b.handle(depth: 37, y: b.ringY(.ai), onScreen: true); await wait(0.6)
                check("the rest still open their cards", b.card == .ai && b.outline.cardTop >= b.outline.top && b.outline.cardBottom <= b.outline.bottom + 0.1)
                b.setShown(.ai, false); b.setShown(.reminders, false)
                check("the last ring cannot be hidden", b.slots == [.reminders])
                for s in Slot.allCases { b.setShown(s, true) }
                b.setStay(true)
                b.handle(depth: 300, y: b.middle + 440, onScreen: true); await wait(0.9)
                check("always open rests open, without a card", b.isOpen && !b.compact && b.card == nil && b.panel.ignoresMouseEvents)
                b.handle(depth: 37, y: b.ringY(.top), onScreen: true); await wait(0.5)
                check("and still shows cards", b.card == .top && !b.panel.ignoresMouseEvents)
                b.setStay(false); b.close(); await wait(0.5)
                check("switched off, it closes again", !b.isOpen)
                b.open(); await wait(0.5)
                click(b, depth: 37, y: b.ringY(.timer) - 8); await wait(1.2)
                check("clicking the timer ring starts it", app.shared.timer.state.running && app.shared.timer.state.remaining(Date()) < 25 * 60)
                click(b, depth: 37, y: b.ringY(.timer) - 8); await wait(0.3)
                check("clicking again pauses it", !app.shared.timer.state.running)
                b.close(); b.peek(.timer); await wait(0.5)
                check("it can show itself", b.isOpen && b.card == .timer)
                b.close()
            }
            for b in all {
                b.open(); b.show(.music); await wait(0.7)
                for s in [Slot.timer, .top, .ai, .music] {
                    Frames.start(); b.show(s); await wait(0.55)
                    print("     motion to \(s.key): " + Frames.report())
                }
                b.showSettings(true); await wait(0.5); b.showSettings(false); await wait(0.5)
                b.close(); await wait(0.5)
            }
            check("both logos load", Logo.image("Claude") != nil && Logo.image("Codex") != nil)
            check("AI usage was read", !app.shared.usage.current.isEmpty)
            print("     " + app.shared.usage.current.map { s in s.id + " " + s.windows.map { "\($0.label) \(Int($0.percent))%" }.joined(separator: ", ") }.joined(separator: "; "))
            if app.shared.player.song?.bundle != "test.daydot.player" { print("SKIPPED music: silent test player is not running") } else if let b = app.bars.values.first {
                b.open(); await wait(1)
                let start = app.shared.player.song?.playing
                click(b, depth: 37, y: b.ringY(.music) - 8); await wait(0.9)
                check("clicking the music ring pauses", start == true && app.shared.player.song?.playing == false)
                click(b, depth: 37, y: b.ringY(.music) - 8); await wait(0.9)
                check("clicking again plays", app.shared.player.song?.playing == true)
                let title = app.shared.player.song?.title; app.shared.player.next(); await wait(0.9)
                check("next song", app.shared.player.song?.title != title && app.shared.player.cover != nil)
                b.close()
            }
            print(failed == 0 ? "ALL OK" : "\(failed) FAILED")
            fflush(stdout)
            exit(failed == 0 ? 0 : 1)
        }
    }
}

/// Counts drawn frames while the shape moves, for the self-check.
enum Frames {
    nonisolated(unsafe) private static var times: [Double]?
    static func start() { times = [] }
    static func note() { times?.append(CACurrentMediaTime()) }
    static func report() -> String {
        // The shape is drawn and also used as a mask, so calls come in pairs.
        let t = (times ?? []).sorted(), gaps = zip(t.dropFirst(), t).map { $0 - $1 }.filter { $0 > 0.002 }
        times = nil
        return "\(gaps.count + 1) frames, longest gap \(Int((gaps.max() ?? 0) * 1000)) ms"
    }
}
