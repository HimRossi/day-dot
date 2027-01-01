import Foundation

public struct Tokens: Codable, Equatable, Sendable {
    /// Plain input, input saved for reuse (for a short and a long time), input reused, and output.
    public var input = 0, short = 0, long = 0, reused = 0, output = 0
    public init(input: Int = 0, short: Int = 0, long: Int = 0, reused: Int = 0, output: Int = 0) {
        self.input = input; self.short = short; self.long = long; self.reused = reused; self.output = output
    }
    public var prompt: Int { input + short + long + reused }
    public var total: Int { prompt + output }
    static func + (a: Tokens, b: Tokens) -> Tokens {
        Tokens(input: a.input + b.input, short: a.short + b.short, long: a.long + b.long, reused: a.reused + b.reused, output: a.output + b.output)
    }
}

/// Published pay-per-use prices in dollars per million tokens, read on 1 January 2027 from
/// platform.claude.com/docs/en/about-claude/pricing and developers.openai.com/api/docs/pricing.
public enum Prices {
    struct Rate { var input, short, long, reused, output: Double }
    private static func claude(_ i: Double, _ reused: Double, _ o: Double) -> Rate { Rate(input: i, short: i * 1.25, long: i * 2, reused: reused, output: o) }
    private static func gpt(_ i: Double, _ reused: Double, _ o: Double) -> Rate { Rate(input: i, short: i * 1.25, long: i * 2.5, reused: reused, output: o) }

    private static let table: [String: Rate] = [
        "claude-fable-5-2": claude(8, 0.2, 40), "claude-mythos-5-2": claude(8, 0.2, 40),
        "claude-fable-5-1": claude(10, 0.25, 50), "claude-mythos-5-1": claude(10, 0.25, 50),
        "claude-fable-5": claude(10, 1, 50), "claude-mythos-5": claude(10, 1, 50),
        "claude-opus-5-6": claude(4, 0.2, 20), "claude-opus-5-5": claude(4, 0.2, 20),
        "claude-opus-5": claude(5, 0.5, 25), "claude-opus-4-8": claude(5, 0.5, 25), "claude-opus-4-7": claude(5, 0.5, 25),
        "claude-opus-4-6": claude(5, 0.5, 25), "claude-opus-4-5": claude(5, 0.5, 25),
        "claude-sonnet-5-6": claude(2, 0.1, 10), "claude-sonnet-5-5": claude(2, 0.1, 10), "claude-sonnet-5": claude(2, 0.2, 10),
        "claude-sonnet-4-6": claude(3, 0.3, 15), "claude-sonnet-4-5": claude(3, 0.3, 15),
        "claude-haiku-5-5": claude(0.1, 0.01, 0.5), "claude-haiku-4-5": claude(1, 0.1, 5),
        "gpt-6.3-astra": gpt(8, 0.4, 40), "gpt-6.2-astra": gpt(8, 0.4, 40), "gpt-6-astra": gpt(10, 1, 50),
        "gpt-6.2-sol": gpt(2, 0.1, 10), "gpt-6.1-sol": gpt(2, 0.1, 10), "gpt-6-sol": gpt(2, 0.2, 10),
        "gpt-6.1-terra": gpt(1, 0.05, 5), "gpt-6-luna": gpt(0.1, 0.01, 0.5),
        "gpt-5.6-sol": gpt(5, 0.5, 30), "gpt-5.6-terra": gpt(2, 0.2, 12), "gpt-5.6-luna": gpt(0.2, 0.02, 1.2),
        "gpt-5.5": gpt(5, 0.5, 30), "gpt-5.4": gpt(2.5, 0.25, 15), "gpt-5.4-mini": gpt(0.75, 0.075, 4.5), "gpt-5.2": gpt(1.75, 0.175, 14), "gpt-5.1": gpt(1.25, 0.125, 10),
    ]

    /// Drops a date or a note such as "[1m]" from the end of a name.
    public static func plain(_ model: String) -> String {
        model.replacingOccurrences(of: #"(\[[^\]]*\]|-20\d{6})+$"#, with: "", options: .regularExpression)
    }

    /// The cost of one request, or nil for a model whose price is not known here.
    public static func cost(_ model: String, _ t: Tokens, fast: Bool = false, prompt: Int? = nil) -> Double? {
        guard let r = table[model] else { return nil }
        let size = prompt ?? t.prompt
        var inputs = fast ? 2.0 : 1, output = fast ? 2.0 : 1
        if model == "claude-haiku-5-5", size > 100_000 { inputs *= 5; output *= 5 }
        if model.hasPrefix("gpt-6") || ["gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna", "gpt-5.5", "gpt-5.4"].contains(model), size > 272_000 { inputs *= 2; output *= 1.5 }
        let spent = Double(t.input) * r.input + Double(t.short) * r.short + Double(t.long) * r.long + Double(t.reused) * r.reused
        return (spent * inputs + Double(t.output) * r.output * output) / 1_000_000
    }

    /// Dollars per million tokens, before any surcharge for very long requests.
    public static func unit(_ model: String) -> (input: Double, reused: Double, output: Double)? { table[model].map { ($0.input, $0.reused, $0.output) } }

    /// "claude-opus-5-6" becomes "Opus 5.6", "gpt-6.3-astra" becomes "GPT-6.3 Astra".
    public static func name(_ model: String, full: Bool = false) -> String {
        var p = model.split(separator: "-").map(String.init)
        if p.first == "claude", p.count > 1 {
            p.removeFirst()
            return (full ? "Claude " : "") + p[0].capitalized + (p.count > 1 ? " " + p.dropFirst().joined(separator: ".") : "")
        }
        if p.first == "gpt", p.count > 1 { return (["GPT-" + p[1]] + p.dropFirst(2).map(\.capitalized)).joined(separator: " ") }
        return String(model.prefix(40))
    }

    public static func money(_ d: Double, short: Bool = false) -> String {
        if short, d >= 999.5 { return String(format: d < 9_950 ? "$%.1fk" : "$%.0fk", d / 1000) }
        if d < (short ? 9.95 : 99.995) { return String(format: short && d >= 1 ? "$%.1f" : "$%.2f", d) }
        let n = Int(min(d, 1e12).rounded()), s = String(n)
        return "$" + String(s.reversed().enumerated().flatMap { $0 > 0 && $0 % 3 == 0 ? [",", $1] : [$1] }.reversed())
    }

    public static func count(_ n: Int) -> String {
        n >= 1_000_000_000 ? String(format: "%.1fB", Double(n) / 1e9) : n >= 1_000_000 ? String(format: n >= 100_000_000 ? "%.0fM" : "%.1fM", Double(n) / 1e6)
            : n >= 1000 ? "\(n / 1000)k" : "\(n)"
    }
}

public struct Spent: Codable, Equatable, Sendable {
    public var tokens = Tokens(), cost = 0.0
    public init() {}
}

/// Running totals per day and model. Nothing else from the records is kept.
public struct Ledger: Codable, Sendable {
    /// Raised when prices or the way of counting change, which starts the count again.
    public static let version = 1
    public static let days = 30
    public struct Mark: Codable, Equatable, Sendable { public var offset: UInt64 = 0, model: String?; public init() {} }
    struct Seen: Sendable { var day: Int32, output: Int32 }

    public private(set) var version = Ledger.version
    /// How far each record has been read, by a fingerprint of its path.
    public var files: [UInt64: Mark] = [:]
    public private(set) var totals: [Int: [String: Spent]] = [:]
    /// Replies already counted. Each is written down several times, and again when a conversation is continued.
    var seen: [UInt64: Seen] = [:]

    public init() {}
    enum Key: CodingKey { case version, files, totals, ids, when, outputs }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        version = try c.decode(Int.self, forKey: .version)
        files = try c.decode([UInt64: Mark].self, forKey: .files)
        totals = try c.decode([Int: [String: Spent]].self, forKey: .totals)
        let ids = try c.decode([UInt64].self, forKey: .ids), when = try c.decode([Int32].self, forKey: .when), outputs = try c.decode([Int32].self, forKey: .outputs)
        guard ids.count == when.count, ids.count == outputs.count else { throw CocoaError(.coderReadCorrupt) }
        for i in ids.indices { seen[ids[i]] = Seen(day: when[i], output: outputs[i]) }
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: Key.self)
        try c.encode(version, forKey: .version); try c.encode(files, forKey: .files); try c.encode(totals, forKey: .totals)
        let all = Array(seen)
        try c.encode(all.map(\.key), forKey: .ids); try c.encode(all.map(\.value.day), forKey: .when); try c.encode(all.map(\.value.output), forKey: .outputs)
    }

    public static func fingerprint(_ s: String) -> UInt64 { s.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 } }

    /// Days since 1970 on this Mac's clock, from a time such as 2026-12-30T12:31:27.775Z.
    public static func day(_ stamp: String, zone: TimeZone = .current) -> Int? {
        let b = Array(stamp.utf8)
        guard b.count >= 19, b[4] == 45, b[10] == 84 else { return nil }
        func n(_ r: Range<Int>) -> Int? { Int(String(decoding: b[r], as: UTF8.self)) }
        guard let y = n(0..<4), let m = n(5..<7), let d = n(8..<10), let h = n(11..<13), let min = n(14..<16), (1...12).contains(m), (1...31).contains(d) else { return nil }
        let yy = m <= 2 ? y - 1 : y, era = yy / 400, yoe = yy - era * 400
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1
        let utc = (era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468) * 86_400 + h * 3600 + min * 60
        return Int((Double(utc + zone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(utc)))) / 86_400).rounded(.down))
    }
    public static func day(_ date: Date, zone: TimeZone = .current) -> Int {
        Int(((date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))) / 86_400).rounded(.down))
    }

    private static func number(_ v: Any?) -> Int { min(max((v as? NSNumber)?.intValue ?? 0, 0), 1_000_000_000) }

    /// One line written by Claude Code.
    public mutating func claude(_ j: [String: Any], today: Int, zone: TimeZone = .current) {
        guard j["type"] as? String == "assistant", let m = j["message"] as? [String: Any], let u = m["usage"] as? [String: Any],
              let id = m["id"] as? String, let model = m["model"] as? String, model != "<synthetic>",
              let day = (j["timestamp"] as? String).flatMap({ Self.day($0, zone: zone) }) else { return }
        let parts = u["cache_creation"] as? [String: Any], written = Self.number(u["cache_creation_input_tokens"])
        let long = min(written, Self.number(parts?["ephemeral_1h_input_tokens"]))
        let t = Tokens(input: Self.number(u["input_tokens"]), short: written - long, long: long, reused: Self.number(u["cache_read_input_tokens"]), output: Self.number(u["output_tokens"]))
        let searches = Self.number((u["server_tool_use"] as? [String: Any])?["web_search_requests"])
        count(id + (j["requestId"] as? String ?? ""), day, today, Prices.plain(model), t, fast: u["speed"] as? String == "fast",
              scale: u["inference_geo"] as? String == "us" ? 1.1 : 1, extra: Double(searches) * 0.01)
    }

    /// One line written by Codex. The model is named earlier in the same file.
    public mutating func codex(_ j: [String: Any], file: UInt64, today: Int, zone: TimeZone = .current) {
        guard let p = j["payload"] as? [String: Any] else { return }
        if j["type"] as? String == "turn_context" { if let m = p["model"] as? String { files[file, default: Mark()].model = Prices.plain(m) }; return }
        guard p["type"] as? String == "token_count", let info = p["info"] as? [String: Any], let u = info["last_token_usage"] as? [String: Any],
              let all = info["total_token_usage"] as? [String: Any], let model = files[file]?.model,
              let day = (j["timestamp"] as? String).flatMap({ Self.day($0, zone: zone) }) else { return }
        // Here the input includes what was reused or saved.
        let reused = Self.number(u["cached_input_tokens"]), saved = Self.number(u["cache_write_input_tokens"])
        let t = Tokens(input: max(0, Self.number(u["input_tokens"]) - reused - saved), short: saved, reused: reused, output: Self.number(u["output_tokens"]))
        // The same running total twice is the same reply, written again.
        count("\(file) \(Self.number(all["input_tokens"])) \(Self.number(all["output_tokens"]))", day, today, model, t)
    }

    private mutating func count(_ id: String, _ day: Int, _ today: Int, _ model: String, _ t: Tokens, fast: Bool = false, scale: Double = 1, extra: Double = 0) {
        guard day > today - Self.days, day <= today + 1, t.total > 0 else { return }
        let key = Self.fingerprint(id)
        var add = t, more = extra
        if let old = seen[key] {
            // Written down before the reply was finished: only the rest of it is new.
            guard t.output > Int(old.output) else { return }
            add = Tokens(output: t.output - Int(old.output)); more = 0
        }
        seen[key] = Seen(day: Int32(day), output: Int32(t.output))
        var s = totals[day]?[model] ?? Spent()
        s.tokens = s.tokens + add
        s.cost += (Prices.cost(model, add, fast: fast, prompt: t.prompt) ?? 0) * scale + more
        totals[day, default: [:]][model] = s
    }

    public mutating func forget(before today: Int) {
        totals = totals.filter { $0.key > today - Self.days }
        seen = seen.filter { Int($0.value.day) > today - Self.days }
    }

    /// Each model's total over the last so many days, dearest first.
    public static func sum(_ totals: [Int: [String: Spent]], last n: Int, today: Int) -> [(model: String, spent: Spent)] {
        var all: [String: Spent] = [:]
        for (day, models) in totals where day > today - n && day <= today + 1 {
            for (m, s) in models { var a = all[m] ?? Spent(); a.tokens = a.tokens + s.tokens; a.cost += s.cost; all[m] = a }
        }
        return all.map { ($0.key, $0.value) }.sorted { $0.1.cost != $1.1.cost ? $0.1.cost > $1.1.cost : $0.0 < $1.0 }
    }
}

/// Walks a growing file line by line from where it was left. A line still being written waits for next time.
public enum Lines {
    public static func read(_ path: String, from start: UInt64, containing marks: [String], _ each: (Data) -> Void) -> UInt64? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        var at = UInt64(info.st_size) < start ? 0 : start
        guard lseek(fd, off_t(at), SEEK_SET) >= 0 else { return nil }
        let wanted = marks.map { Array($0.utf8) }
        let chunk = 4 << 20, limit = 64 << 20
        var room = 2 * chunk, held = 0, skipping = false
        var base = UnsafeMutableRawPointer.allocate(byteCount: room, alignment: 16)
        defer { base.deallocate() }
        while true {
            if room - held < chunk {
                let bigger = UnsafeMutableRawPointer.allocate(byteCount: room * 2, alignment: 16)
                bigger.copyMemory(from: base, byteCount: held)
                base.deallocate(); base = bigger; room *= 2
            }
            let n = Darwin.read(fd, base + held, chunk)
            guard n > 0 else { return at }
            let end = held + n
            var used = 0, from = held
            while from < end, let hit = memchr(base + from, 10, end - from) {
                let stop = base.distance(to: hit), length = stop - used
                if !skipping, length > 0, wanted.contains(where: { memmem(base + used, length, $0, $0.count) != nil }) {
                    autoreleasepool { each(Data(bytes: base + used, count: length)) }
                }
                skipping = false; used = stop + 1; from = used
            }
            at += UInt64(used)
            held = end - used
            if held > 0, used > 0 { memmove(base, base + used, held) }
            // An absurdly long line is passed over rather than held in memory.
            if held > limit { at += UInt64(held); held = 0; skipping = true }
        }
    }
}
