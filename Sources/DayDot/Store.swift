import AppKit
import DayDotCore

@MainActor
final class Store: ObservableObject {
    @Published var day: Day { didSet { if day != oldValue { save() } } }
    @Published private(set) var now = Date()
    @Published private(set) var problem: String?
    private let file: DayFile
    let folder: URL
    private var timer: Timer?

    nonisolated static var place: URL {
        ProcessInfo.processInfo.environment["DAYDOT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Day Dot")
    }

    init() {
        let folder = Self.place
        self.folder = folder
        file = DayFile(folder: folder)
        do {
            day = try file.load()
        } catch {
            day = .starter(now: Date())
            problem = "Your list could not be opened."
        }
        tick()
        let t = Timer(timeInterval: 10, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    var minute: Int { Day.minute(of: now) }
    var due: Bool { day.next(nowMinute: minute).map { day.state($0, nowMinute: minute) == .due } ?? false }

    private func tick() {
        now = Date()
        var copy = day
        if copy.rollOver(now: now) { day = copy }
    }

    private func save() {
        // An unopened file is left alone rather than replaced with the starter list.
        if problem == "Your list could not be opened." { return }
        do { try file.save(day); problem = nil } catch { problem = "Changes are not being saved." }
    }

    /// Rows added in settings but never given a name.
    func dropEmpty() {
        func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var d = day
        d.top.removeAll { blank($0.title) }
        d.quick.removeAll { blank($0.title) }
        d.reminders.removeAll { blank($0.title) }
        day = d
    }

    func toggleTop(_ id: UUID) { if let i = day.top.firstIndex(where: { $0.id == id }) { day.top[i].done.toggle() } }
    func toggleQuick(_ id: UUID) { if let i = day.quick.firstIndex(where: { $0.id == id }) { day.quick[i].done.toggle() } }
    func toggleReminder(_ id: UUID) { if let i = day.reminders.firstIndex(where: { $0.id == id }) { day.reminders[i].done.toggle() } }

    static func clock(_ minute: Int) -> String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("jmm")
        let d = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
        return f.string(from: d)
    }
}
