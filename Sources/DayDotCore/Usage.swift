import Foundation

public struct UsageWindow: Equatable, Sendable {
    public var label: String
    public var percent: Double
    public var resets: Date?
    public init(label: String, percent: Double, resets: Date?) { self.label = label; self.percent = percent; self.resets = resets }
}

public enum UsageReply {
    /// Claude Code's answer to "get_usage".
    public static func claude(_ r: [String: Any]) -> [UsageWindow] {
        guard let limits = r["rate_limits"] as? [String: Any] else { return [] }
        var out: [UsageWindow] = []
        for (key, label) in [("five_hour", "5 hours"), ("seven_day", "This week")] {
            if let w = limits[key] as? [String: Any], let p = (w["utilization"] as? NSNumber)?.doubleValue {
                out.append(UsageWindow(label: label, percent: clamp(p), resets: (w["resets_at"] as? String).flatMap(date)))
            }
        }
        for l in limits["limits"] as? [[String: Any]] ?? [] where l["kind"] as? String == "weekly_scoped" {
            let model = (l["scope"] as? [String: Any])?["model"] as? [String: Any]
            if let name = model?["display_name"] as? String, let p = (l["percent"] as? NSNumber)?.doubleValue {
                out.append(UsageWindow(label: name, percent: clamp(p), resets: (l["resets_at"] as? String).flatMap(date)))
            }
        }
        return out
    }

    /// Codex's answer to "account/rateLimits/read".
    public static func codex(_ r: [String: Any]) -> [UsageWindow] {
        guard let limits = r["rateLimits"] as? [String: Any] else { return [] }
        return ["primary", "secondary"].compactMap { key in
            guard let w = limits[key] as? [String: Any], let p = (w["usedPercent"] as? NSNumber)?.doubleValue else { return nil }
            let minutes = (w["windowDurationMins"] as? NSNumber)?.intValue ?? 0
            let label = minutes == 10_080 ? "This week" : minutes >= 1440 ? "\(minutes / 1440) days" : "\(max(1, minutes / 60)) hours"
            return UsageWindow(label: label, percent: clamp(p), resets: (w["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
        }
    }

    static func clamp(_ p: Double) -> Double { min(100, max(0, p)) }
    static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }
}
