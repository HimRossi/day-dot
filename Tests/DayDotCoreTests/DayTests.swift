import XCTest
import ImageIO
@testable import DayDotCore

final class DayTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2027, month: 1, day: d, hour: h, minute: m))!
    }

    func testDayChangesAtFour() {
        XCTAssertEqual(Day.key(for: at(2, 3, 59), calendar: cal), "2027-01-01")
        XCTAssertEqual(Day.key(for: at(2, 4), calendar: cal), "2027-01-02")
    }

    func testRollOverKeepsUnfinished() {
        var day = Day.starter(now: at(1, 9), calendar: cal)
        day.top[0].done = true; day.quick[1].done = true; day.reminders[0].done = true
        XCTAssertFalse(day.rollOver(now: at(2, 3), calendar: cal))
        XCTAssertTrue(day.rollOver(now: at(2, 5), calendar: cal))
        XCTAssertEqual(day.top.map(\.title), ["Finish the draft", "Read a chapter"])
        XCTAssertEqual(day.quick.count, 2)
        XCTAssertEqual(day.reminders.count, 5)
        XCTAssertFalse(day.reminders[0].done)
        XCTAssertFalse(day.rollOver(now: at(1, 9), calendar: cal), "never goes backwards")
    }

    func testReminderStatesAndNext() {
        var day = Day(key: "x", reminders: [Reminder("late", hour: 1), Reminder("ten", hour: 10), Reminder("noon", hour: 12)])
        XCTAssertEqual(day.sortedReminders.map(\.title), ["ten", "noon", "late"])
        XCTAssertEqual(day.next(nowMinute: 9 * 60)?.title, "ten")
        XCTAssertEqual(day.state(day.reminders[1], nowMinute: 10 * 60 + 59), .due)
        XCTAssertEqual(day.state(day.reminders[1], nowMinute: 11 * 60), .missed)
        XCTAssertEqual(day.next(nowMinute: 11 * 60)?.title, "noon")
        XCTAssertEqual(day.next(nowMinute: 23 * 60)?.title, "late")
        day.reminders[1].done = true
        XCTAssertEqual(day.next(nowMinute: 10 * 60 + 5)?.title, "noon")
        XCTAssertNil(day.next(nowMinute: 3 * 60))
    }

    func testFileRoundTripPrivateAndKeepsBrokenFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = DayFile(folder: dir)
        var day = try file.load(); day.top[0].title = "Mine"; day.screens["A"] = Placement()
        try file.save(day)
        XCTAssertEqual(try file.load(), day)
        let mode = try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        try Data("{broken".utf8).write(to: file.url)
        _ = try file.load()
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("day-unreadable") })
    }

    /// Every in-between moment must be a clean outline: no spikes, no gaps, and no corner tighter than the fixed radius.
    func testCornersStayRoundWhileMoving() {
        func mix(_ a: Outline, _ b: Outline, _ t: CGFloat) -> Outline {
            func l(_ k: KeyPath<Outline, CGFloat>) -> CGFloat { a[keyPath: k] + (b[keyPath: k] - a[keyPath: k]) * t }
            return Outline(depth: l(\.depth), top: l(\.top), bottom: l(\.bottom), cardDepth: l(\.cardDepth), cardTop: l(\.cardTop), cardBottom: l(\.cardBottom))
        }
        let m: CGFloat = 480
        let states = [Outline.closed(middle: m), .open(middle: m, card: nil, cardHeight: 0), .settings(middle: m, height: 967)]
            + (0..<6).map { Outline.open(middle: m, card: $0, cardHeight: [208, 226, 170, 250, 270, 330][$0]) }
            + (0..<6).map { Outline.open(middle: m, card: $0, cardHeight: [208, 226, 170, 250, 270, 330][$0]).compact }
        for a in states { for b in states { for i in 0...24 {
            let o = mix(a, b, CGFloat(i) / 24), p = o.points()
            guard o.depth > 1 else { continue }
            XCTAssertFalse(p.contains { !$0.x.isFinite || !$0.y.isFinite || $0.x < -0.01 })
            XCTAssertEqual(p.first!.x, 0, accuracy: 0.8); XCTAssertEqual(p.last!.x, 0, accuracy: 0.8)
            guard o.depth > 60, o.cardDepth > 60 else { continue }
            // Turning angle per point of length along the outline is 1 / radius.
            let q = p.reduce(into: [CGPoint]()) { if $0.isEmpty || hypot($0.last!.x - $1.x, $0.last!.y - $1.y) > 0.6 { $0.append($1) } }
            for k in 1..<max(2, q.count - 1) where q.count > 2 {
                let u = CGPoint(x: q[k].x - q[k-1].x, y: q[k].y - q[k-1].y), v = CGPoint(x: q[k+1].x - q[k].x, y: q[k+1].y - q[k].y)
                let turn = abs(atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y))
                XCTAssertLessThan(turn, 0.22, "sharp corner")
            }
        } } }
    }

    func testEachRingMovesTheCardEvenly() {
        let tops = (0..<6).map { Outline.open(middle: 480, card: $0, cardHeight: 210).cardTop }
        let steps = zip(tops.dropFirst(), tops).map { $0 - $1 }
        for s in steps { XCTAssertEqual(s, steps[0], accuracy: 0.01); XCTAssertGreaterThan(s, 40) }
    }

    func testGlideArrivesWithoutBounceAndCarriesOnWhenInterrupted() {
        var g = Glide(at: [0], rate: 15)
        g.go(to: [100], now: 0)
        let path = stride(from: 0, through: g.length, by: 0.005).map { g.values($0)[0] }
        XCTAssertEqual(path[0], 0); XCTAssertEqual(path.last!, 100, accuracy: 0.2)
        XCTAssertTrue(zip(path.dropFirst(), path).allSatisfy { $0 >= $1 && $0 <= 100 })
        // Turning back halfway: no jump in place, and no sudden change of speed.
        let t = 0.08, before = g.values(t)[0], speed = (g.values(t)[0] - g.values(t - 0.001)[0]) / 0.001
        g.go(to: [0], now: t)
        XCTAssertEqual(g.values(t)[0], before, accuracy: 0.001)
        XCTAssertEqual((g.values(t + 0.001)[0] - before) / 0.001, speed, accuracy: abs(speed) * 0.1)
        XCTAssertEqual(g.values(t + 2)[0], 0)
    }

    private func reply(_ id: String, _ model: String, out: Int, at: String = "2026-12-30T12:00:00.000Z") -> [String: Any] {
        ["type": "assistant", "timestamp": at, "requestId": "r", "message": ["id": id, "model": model, "usage": [
            "input_tokens": 1000, "cache_creation_input_tokens": 3000, "cache_read_input_tokens": 1_000_000, "output_tokens": out,
            "cache_creation": ["ephemeral_1h_input_tokens": 2000, "ephemeral_5m_input_tokens": 1000]] as [String: Any]] as [String: Any]]
    }

    func testEachReplyIsPricedOnceWithItsFinalLength() {
        let utc = TimeZone(identifier: "UTC")!, today = Ledger.day("2026-12-30T00:00:00Z", zone: utc)!
        var l = Ledger()
        for out in [10, 10, 1000, 1000] { l.claude(reply("a", "claude-opus-5-6", out: out), today: today, zone: utc) }
        // 1000 at $4, 1000 at $5, 2000 at $8, a million at $0.20, 1000 at $20, each per million.
        let s = l.totals[today]!["claude-opus-5-6"]!
        XCTAssertEqual(s.cost, 0.004 + 0.005 + 0.016 + 0.2 + 0.02, accuracy: 1e-9)
        XCTAssertEqual(s.tokens.total, 1_005_000)
        l.claude(reply("old", "claude-opus-5-6", out: 5, at: "2026-11-20T12:00:00Z"), today: today, zone: utc)
        l.claude(reply("x", "claude-next-9", out: 5), today: today, zone: utc)
        XCTAssertEqual(l.totals.count, 1)
        XCTAssertEqual(l.totals[today]!["claude-next-9"]!.cost, 0)
        XCTAssertNil(Prices.cost("claude-next-9", Tokens()))
        let back = try! PropertyListDecoder().decode(Ledger.self, from: PropertyListEncoder().encode(l))
        XCTAssertEqual(back.totals, l.totals); XCTAssertEqual(back.seen.count, l.seen.count)
    }

    func testCodexCountsReusedInputOnce() {
        let utc = TimeZone(identifier: "UTC")!, today = Ledger.day("2026-12-30T00:00:00Z", zone: utc)!
        var l = Ledger()
        let u = ["input_tokens": 15086, "cached_input_tokens": 9344, "cache_write_input_tokens": 0, "output_tokens": 170]
        l.codex(["type": "turn_context", "payload": ["model": "gpt-6.3-astra"]], file: 1, today: today, zone: utc)
        for _ in 0..<2 {
            l.codex(["type": "event_msg", "timestamp": "2026-12-30T12:31:27Z", "payload": ["type": "token_count", "info": ["last_token_usage": u, "total_token_usage": u]] as [String: Any]], file: 1, today: today, zone: utc)
        }
        XCTAssertEqual(l.totals[today]!["gpt-6.3-astra"]!.cost, (5742 * 8 + 9344 * 0.4 + 170 * 40) / 1e6, accuracy: 1e-9)
    }

    func testPricesByLengthAndNames() {
        XCTAssertEqual(Prices.cost("claude-haiku-5-5", Tokens(input: 100_000))!, 0.01, accuracy: 1e-9)
        XCTAssertEqual(Prices.cost("claude-haiku-5-5", Tokens(input: 200_000))!, 0.1, accuracy: 1e-9)
        XCTAssertEqual(Prices.cost("gpt-6.3-astra", Tokens(input: 300_000, output: 1000))!, 4.86, accuracy: 1e-9)
        XCTAssertEqual(Prices.plain("claude-haiku-4-5-20251001"), "claude-haiku-4-5"); XCTAssertEqual(Prices.plain("claude-opus-4-8[1m]"), "claude-opus-4-8")
        XCTAssertEqual(Prices.name("claude-opus-5-6"), "Opus 5.6"); XCTAssertEqual(Prices.name("gpt-6.3-astra"), "GPT-6.3 Astra")
        XCTAssertEqual([0.5, 12.3, 1234.6].map { Prices.money($0) }, ["$0.50", "$12.30", "$1,235"])
        XCTAssertEqual([0.5, 12.3, 1234.6, 45000].map { Prices.money($0, short: true) }, ["$0.50", "$12", "$1.2k", "$45k"])
    }

    func testDaysFollowTheLocalClock() {
        let madrid = TimeZone(identifier: "Europe/Madrid")!
        for s in ["2026-12-30T22:59:59Z", "2026-12-30T23:00:00Z", "2026-07-01T21:59:00Z", "2024-02-29T22:00:00Z"] {
            XCTAssertEqual(Ledger.day(s, zone: madrid), Ledger.day(ISO8601DateFormatter().date(from: s)!, zone: madrid), s)
        }
    }

    func testLinesResumeAndWaitForTheEnd() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: f) }
        try Data("one x\nno\ntwo x\nhalf x".utf8).write(to: f)
        var got: [String] = []
        func go(_ from: UInt64) -> UInt64 { Lines.read(f.path, from: from, containing: ["x"]) { got.append(String(decoding: $0, as: UTF8.self)) }! }
        let at = go(0)
        XCTAssertEqual(got, ["one x", "two x"]); XCTAssertEqual(at, 15)
        let h = try FileHandle(forWritingTo: f); h.seekToEndOfFile(); h.write(Data(" done\n".utf8)); try h.close()
        _ = go(at)
        XCTAssertEqual(got.last, "half x done"); XCTAssertEqual(got.count, 3)
    }

    func testAnyNumberOfRingsFits() {
        for rings in 1...Metrics.rings { for h in [800.0, 967, 1620] { for f in [0.0, 0.5, 1] {
            let m = Outline.middle(f, height: h, rings: rings)
            XCTAssertLessThanOrEqual(Outline.settings(middle: m, height: h, rings: rings).bottom + 58, h)
            for card in 0..<rings { for ch in stride(from: 80.0, through: 340, by: 20) {
                let o = Outline.open(middle: m, card: card, cardHeight: ch, rings: rings)
                XCTAssertGreaterThanOrEqual(o.top, 40); XCTAssertLessThanOrEqual(o.bottom + 58, h)
                XCTAssertGreaterThanOrEqual(o.cardTop, o.top); XCTAssertLessThanOrEqual(o.cardBottom, o.bottom + 0.01)
                XCTAssertGreaterThanOrEqual(o.cardBottom - o.cardTop, ch - 0.01)
            } }
        } } }
    }

    func testHostileSongDetails() {
        let now = Date()
        XCTAssertEqual(Untrusted.clock(1e300), "99:59:59")
        XCTAssertEqual(Untrusted.clock(.nan), "0:00"); XCTAssertEqual(Untrusted.clock(-5), "0:00"); XCTAssertEqual(Untrusted.clock(75), "1:15")
        XCTAssertEqual(Untrusted.seconds(Double.infinity), 0); XCTAssertEqual(Untrusted.seconds("x"), 0)
        XCTAssertEqual(Untrusted.moment(-1e300, now: now), now); XCTAssertEqual(Untrusted.moment(1e300, now: now), now)
        XCTAssertEqual(Untrusted.text(String(repeating: "a", count: 9999)).count, 300)
        XCTAssertEqual(Untrusted.text("a\nb"), "a b"); XCTAssertEqual(Untrusted.text("Beyonc\u{e9} \u{1F1EA}\u{1F1F8}"), "Beyonc\u{e9} \u{1F1EA}\u{1F1F8}")
        XCTAssertNil(Untrusted.cover(Data("not a picture".utf8)))
        XCTAssertNil(picture(9000, 10).flatMap(Untrusted.cover))
        XCTAssertEqual(picture(800, 400).flatMap(Untrusted.cover)?.width, 200)
    }

    private func picture(_ w: Int, _ h: Int) -> Data? {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        let out = NSMutableData()
        guard let i = c?.makeImage(), let d = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d)
        return out as Data
    }

    func testImpossibleSavedNumbersAreBroughtIntoRange() throws {
        let bad = #"{"key":"2027-01-01","top":[],"quick":[],"reminders":[{"id":"5E0F1C52-0E0B-4C4B-8E57-2F4C1B7E9A11","title":"x","minute":99999999,"done":false}],"screens":{"A":{"right":true,"height":-9,"on":true}},"timer":{"focus":9223372036854775807,"rest":-4,"long":15}}"#
        let day = try JSONDecoder().decode(Day.self, from: Data(bad.utf8)).checked
        XCTAssertEqual(day.reminders[0].minute, 1439); XCTAssertEqual(day.screens["A"]?.height, 0)
        XCTAssertEqual(day.timer?.focus, 180); XCTAssertEqual(day.timer?.rest, 1)
    }

    func testPomodoroCycle() {
        var t = at(1, 9), p = Pomodoro()
        XCTAssertEqual(p.remaining(t), 1500)
        for round in 1...4 {
            p.start(t); t += 1499; XCTAssertFalse(p.tick(t)); t += 1
            XCTAssertTrue(p.tick(t))
            XCTAssertEqual(p.finished, round)
            XCTAssertEqual(p.phase, round == 4 ? .long : .rest)
            XCTAssertTrue(p.running, "breaks start by themselves")
            t += round == 4 ? 900 : 300
            XCTAssertTrue(p.tick(t)); XCTAssertEqual(p.phase, .focus); XCTAssertFalse(p.running)
        }
        XCTAssertEqual(p.finished, 0)
        p.start(t); p.pause(t + 100); XCTAssertEqual(p.remaining(t + 999), 1400)
        var l = TimerLengths(); l.focus = 50; p.lengths = l
        XCTAssertEqual(p.remaining(t), 1400, "a paused stretch keeps its time")
        p.skip(t); XCTAssertEqual(p.finished, 0); XCTAssertEqual(p.phase, .rest)
        p.reset(); XCTAssertEqual(p.remaining(t), 3000)
    }

    func testListsSavedByTheFirstVersionStillOpen() throws {
        let old = #"{"key":"2027-01-01","top":[],"quick":[],"reminders":[],"screens":{"A":{"right":false,"height":0.3,"on":true}}}"#
        let day = try JSONDecoder().decode(Day.self, from: Data(old.utf8))
        XCTAssertEqual(day.screens["A"]?.right, false); XCTAssertNil(day.screens["A"]?.pin); XCTAssertNil(day.timer)
    }

    func testUsageReplies() throws {
        func json(_ s: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any] }
        let c = UsageReply.claude(json(#"{"rate_limits":{"five_hour":null,"seven_day":{"utilization":37,"resets_at":"2027-01-02T10:00:00+00:00"},"limits":[{"kind":"weekly_all","percent":37},{"kind":"weekly_scoped","percent":8,"resets_at":"2027-01-02T10:00:00.123+00:00","scope":{"model":{"display_name":"Fable"}}}]}}"#))
        XCTAssertEqual(c.map(\.label), ["This week", "Fable"])
        XCTAssertEqual(c.map(\.percent), [37, 8])
        XCTAssertEqual(c[0].resets?.timeIntervalSince1970, 1798884000)
        XCTAssertNotNil(c[1].resets)
        let x = UsageReply.codex(json(#"{"rateLimits":{"primary":{"usedPercent":7,"windowDurationMins":300,"resetsAt":1798828755},"secondary":{"usedPercent":130,"windowDurationMins":10080,"resetsAt":1799415555}}}"#))
        XCTAssertEqual(x.map(\.label), ["5 hours", "This week"])
        XCTAssertEqual(x[1].percent, 100)
        XCTAssertTrue(UsageReply.claude([:]).isEmpty && UsageReply.codex([:]).isEmpty)
    }

    func testOutlineStaysOnScreenAndInsideStrip() {
        for h in [700.0, 967, 1620] { for f in [0.0, 0.5, 1] {
            let m = Outline.middle(f, height: h)
            let s = Outline.settings(middle: m, height: h)
            XCTAssertGreaterThanOrEqual(s.top, 60); XCTAssertLessThanOrEqual(s.bottom + 58, h)
            for card in 0..<Metrics.rings { for ch in stride(from: 80.0, through: 480, by: 20) {
                let o = Outline.open(middle: m, card: card, cardHeight: ch)
                XCTAssertGreaterThanOrEqual(o.cardTop, o.top); XCTAssertLessThanOrEqual(o.cardBottom, o.bottom + 0.01)
                let box = o.path(width: 430, right: true).boundingBox
                XCTAssertEqual(box.maxX, 430, accuracy: 0.01)
                XCTAssertEqual(box.minX, 430 - Metrics.strip - Metrics.card, accuracy: 0.01)
            } }
        } }
        let rest = Outline.closed(middle: 300).path(width: 430, right: false).boundingBox
        XCTAssertEqual(rest.width, Metrics.bump.width, accuracy: 0.01)
        XCTAssertEqual(rest.midY, 300, accuracy: 0.01); XCTAssertLessThan(rest.height, 60)
    }

    // MARK: Claude

    private func use(_ name: String, _ args: [String: Any] = [:], _ d: inout Day) throws -> [String: Any] {
        let s = try Tools.run(name, args, on: &d, now: at(1, 9))
        return try JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any]
    }
    private func refused(_ name: String, _ args: [String: Any], _ d: Day, line: UInt = #line) {
        var copy = d
        XCTAssertThrowsError(try Tools.run(name, args, on: &copy, now: at(1, 9)), line: line)
        XCTAssertEqual(copy, d, "a refusal changes nothing", line: line)
    }

    func testClaudeAddsEditsMovesAndRemoves() throws {
        var d = Day(key: "2027-01-01")
        d.screens["a"] = Placement()
        let r = try use("add_items", ["items": [["list": "top", "title": " Ship it\n", "done_when": "It is live"], ["list": "quick", "title": "Call"],
                                                ["list": "quick", "title": "Post"], ["list": "reminders", "title": "Water", "time": "9:05"]]], &d)
        XCTAssertEqual((r["added"] as? [Any])?.count, 4)
        XCTAssertEqual(d.top[0].title, "Ship it"); XCTAssertEqual(d.reminders[0].minute, 545)
        func id(_ u: UUID) -> String { String(u.uuidString.prefix(8)) }
        _ = try use("edit_item", ["id": id(d.quick[1].id).lowercased(), "done": true, "position": 1], &d)
        XCTAssertEqual(d.quick.map(\.title), ["Post", "Call"]); XCTAssertTrue(d.quick[0].done)
        _ = try use("edit_item", ["id": id(d.quick[1].id), "list": "top", "title": "Call Ana", "position": 99], &d)
        XCTAssertEqual(d.top.map(\.title), ["Ship it", "Call Ana"]); XCTAssertEqual(d.quick.count, 1)
        _ = try use("edit_item", ["id": id(d.reminders[0].id), "time": "23:59"], &d)
        XCTAssertEqual(d.reminders[0].minute, 1439)
        _ = try use("remove_item", ["id": id(d.top[0].id)], &d)
        XCTAssertEqual(d.top.map(\.title), ["Call Ana"]); XCTAssertEqual(d.screens.count, 1)
    }

    func testClaudeIsRefusedWithoutHarm() {
        let d = Day.starter(now: at(1, 9), calendar: cal), quick = d.quick[0].id.uuidString, bell = d.reminders[0].id.uuidString
        refused("add_items", ["items": [["list": "quick", "title": "fine"], ["list": "top", "title": "fourth"]]], d)
        refused("add_items", ["items": [["list": "quick", "title": "  "]]], d)
        refused("add_items", ["items": [["list": "quick", "title": String(repeating: "a", count: 201)]]], d)
        for t in ["24:00", "9", "9:5", "-1:30", "", "٠٩:٣٠"] { refused("add_items", ["items": [["list": "reminders", "title": "x", "time": t]]], d) }
        refused("add_items", ["items": [["list": "reminders", "title": "x"]]], d)
        refused("edit_item", ["id": quick, "list": "top"], d)
        refused("edit_item", ["id": quick, "time": "10:00"], d)
        refused("edit_item", ["id": quick, "position": 0], d)
        refused("edit_item", ["id": quick], d)
        refused("edit_item", ["id": bell, "list": "quick"], d)
        refused("remove_item", ["id": ""], d)
        refused("remove_item", ["id": "00000000"], d)
        refused("quit", [:], d)
    }

    func testClaudeConversation() throws {
        func say(_ s: String) -> [String: Any]? {
            MCP.answer(Data(s.utf8)) { n, _ in (n, n == "bad") }.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
        }
        let hello = say(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}"#)?["result"] as? [String: Any]
        XCTAssertEqual(hello?["protocolVersion"] as? String, "2024-11-05")
        XCTAssertNil(say(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#))
        let list = (say(#"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#)?["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        XCTAssertEqual(list?.compactMap { $0["name"] as? String }, ["get_day", "add_items", "edit_item", "remove_item"])
        let bad = say(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"bad"}}"#)?["result"] as? [String: Any]
        XCTAssertEqual(bad?["isError"] as? Bool, true)
        XCTAssertNotNil(say("nonsense")?["error"]); XCTAssertNotNil(say("[]")?["error"])
        XCTAssertNotNil(say(#"{"jsonrpc":"2.0","id":3,"method":"other"}"#)?["error"])
    }
}
