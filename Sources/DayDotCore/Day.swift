import Foundation

public struct Task: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var title: String
    public var doneWhen: String = ""
    public var done = false
    public init(_ title: String, doneWhen: String = "") {
        self.title = title
        self.doneWhen = doneWhen
    }
}

public struct Reminder: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var title: String
    /// Minutes after midnight.
    public var minute: Int
    public var done = false
    public init(_ title: String, hour: Int, _ minute: Int = 0) {
        self.title = title
        self.minute = hour * 60 + minute
    }
}

/// Where the bar sits on one screen.
public struct Placement: Codable, Equatable {
    public var right = true
    /// 0 is the top of the screen, 1 the bottom.
    public var height = 0.5
    public var on = true
    /// The card kept open on this screen.
    public var pin: String?
    /// Rings switched off on this screen.
    public var hidden: [String]?
    /// The whole bar stays open on this screen.
    public var stay: Bool?
    public init() {}
}

public enum ReminderState { case done, missed, due, upcoming }

public struct Day: Codable, Equatable {
    public static let resetHour = 4
    public static let topLimit = 3
    /// How long a reminder counts as "due now" before it is missed.
    public static let dueWindow = 60

    public var key: String
    public var top: [Task]
    public var quick: [Task]
    public var reminders: [Reminder]
    public var screens: [String: Placement] = [:]
    /// Optional, so lists saved before the timer existed still open.
    public var timer: TimerLengths?
    /// The AI ring shows today's cost instead of the limit.
    public var ringCost: Bool?

    public init(key: String, top: [Task] = [], quick: [Task] = [], reminders: [Reminder] = []) {
        self.key = key
        self.top = top
        self.quick = quick
        self.reminders = reminders
    }

    /// The same day with any impossible number from a hand-edited file brought into range.
    public var checked: Day {
        var d = self
        for i in d.reminders.indices { d.reminders[i].minute = min(1439, max(0, d.reminders[i].minute)) }
        for (k, p) in d.screens { d.screens[k]?.height = p.height.isFinite ? min(1, max(0, p.height)) : 0.5 }
        if let t = d.timer { d.timer = t.checked }
        return d
    }

    public static func starter(now: Date, calendar: Calendar = .current) -> Day {
        Day(key: key(for: now, calendar: calendar),
            top: [Task("Plan the week", doneWhen: "Three priorities are on the calendar"),
                  Task("Finish the draft", doneWhen: "The last section is written"),
                  Task("Read a chapter", doneWhen: "One idea is in your notes")],
            quick: [Task("Reply to a message"), Task("Water the plants"), Task("Pick up groceries")],
            reminders: [Reminder("Drink water", hour: 7, 15), Reminder("Stretch", hour: 10),
                        Reminder("Take a walk", hour: 12, 30), Reminder("Screen break", hour: 16),
                        Reminder("Wind down", hour: 22, 30)])
    }

    /// The day runs from 04:00 to 04:00, so late evenings still count as today.
    public static func key(for date: Date, calendar: Calendar = .current) -> String {
        let d = calendar.date(byAdding: .hour, value: -resetHour, to: date) ?? date
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Starts a new day: finished tasks leave, unfinished ones carry over, reminders untick.
    /// Never runs backwards, so travelling west does not wipe anything.
    @discardableResult
    public mutating func rollOver(now: Date, calendar: Calendar = .current) -> Bool {
        let today = Self.key(for: now, calendar: calendar)
        guard today > key else { return false }
        key = today
        top.removeAll(where: \.done)
        quick.removeAll(where: \.done)
        for i in reminders.indices { reminders[i].done = false }
        return true
    }

    /// Minutes since the 04:00 reset.
    public static func sinceReset(_ minute: Int) -> Int {
        (minute - resetHour * 60 + 1440) % 1440
    }

    public static func minute(of date: Date, calendar: Calendar = .current) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    public var sortedReminders: [Reminder] {
        reminders.sorted { Self.sinceReset($0.minute) < Self.sinceReset($1.minute) }
    }

    public func state(_ r: Reminder, nowMinute: Int) -> ReminderState {
        if r.done { return .done }
        let gap = Self.sinceReset(nowMinute) - Self.sinceReset(r.minute)
        if gap < 0 { return .upcoming }
        return gap < Self.dueWindow ? .due : .missed
    }

    /// The reminder to act on: the latest one due now, else the next one coming.
    public func next(nowMinute: Int) -> Reminder? {
        let list = sortedReminders
        return list.last { state($0, nowMinute: nowMinute) == .due }
            ?? list.first { state($0, nowMinute: nowMinute) == .upcoming }
    }

    public var currentTop: Task? { top.first { !$0.done } }

    public static func share(_ done: Int, _ total: Int) -> Double {
        total == 0 ? 0 : Double(done) / Double(total)
    }
}
