import AppKit
import SwiftUI
import DayDotCore

@main
enum Main {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == "mcp" { Claude.serve(); return }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var store: Store!
    private(set) var shared: Shared!
    private(set) var bars: [String: Bar] = [:]
    private var monitors: [Any] = []

    func applicationDidFinishLaunching(_ note: Notification) {
        signal(SIGPIPE, SIG_IGN)
        buildEditMenu()
        store = Store()
        Claude.listen(store)
        shared = Shared(store: store, player: Player(), usage: Usage(), costs: Costs(folder: store.folder), timer: FocusTimer(store.day.timer ?? TimerLengths()))
        shared.timer.ended = { [weak self] in self?.barUnderPointer?.peek(.timer) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.shared.timer.check() }
        }
        sync()
        if bars.values.contains(where: { $0.slots.contains(.ai) }) { shared.usage.refresh(); shared.costs.refresh() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sync() }
        }
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in MainActor.assumeIsolated { self?.moved() } }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] e in MainActor.assumeIsolated { self?.moved() }; return e }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.bars.values.forEach { $0.clickedElsewhere() } }
        }) { monitors.append(m) }
        // Only with a folder of its own, so a check can never touch the real lists.
        let env = ProcessInfo.processInfo.environment
        if let steps = env["DAYDOT_CHECK"], env["DAYDOT_DIR"] != nil { SelfCheck.run(steps, self) }
    }

    /// Opening the app again brings up settings, so it can always be reached.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        let bar = barUnderPointer
        bar?.open(); bar?.showSettings(true)
        return false
    }

    private var barUnderPointer: Bar? {
        let here = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        return here.flatMap { bars[Self.id($0)] } ?? bars.values.first
    }

    private func moved() { let p = NSEvent.mouseLocation; bars.values.forEach { $0.pointer(at: p) } }

    static func id(_ s: NSScreen) -> String {
        let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        guard let u = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue() else { return "display-\(n)" }
        return CFUUIDCreateString(nil, u) as String
    }

    /// One bar per connected screen that is switched on, and always at least one.
    func sync() {
        var wanted: [(String, NSScreen)] = NSScreen.screens.map { (Self.id($0), $0) }
        let on = wanted.filter { store.day.screens[$0.0]?.on ?? true }
        wanted = on.isEmpty ? Array(wanted.prefix(1)) : on
        for (id, bar) in bars where !wanted.contains(where: { $0.0 == id }) { bar.shutDown(); bars[id] = nil }
        for (id, screen) in wanted {
            if let bar = bars[id] { bar.update(screen: screen) } else { bars[id] = Bar(screen: screen, id: id, shared: shared) }
        }
    }

    func isOn(_ id: String) -> Bool { bars[id] != nil }

    func setOn(_ id: String, _ on: Bool) {
        if !on && bars.count <= 1 { return }
        var p = store.day.screens[id] ?? Placement()
        p.on = on
        store.day.screens[id] = p
        // After the click has finished, since this may remove the window it came from.
        DispatchQueue.main.async { self.sync() }
    }

    /// Never shown, but it makes copy, paste and undo work in the text fields.
    private func buildEditMenu() {
        let main = NSMenu(), item = NSMenuItem(), edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        item.submenu = edit
        main.addItem(item)
        NSApp.mainMenu = main
    }
}
