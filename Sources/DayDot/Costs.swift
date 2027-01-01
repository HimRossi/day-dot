import Foundation
import DayDotCore

/// Adds up what Claude Code and Codex have used, from the token counts they write on this Mac.
/// Only the counts, the model names and the times are used. The conversations are neither kept nor sent anywhere.
@MainActor
final class Costs: ObservableObject {
    @Published private(set) var totals: [Int: [String: Spent]] = [:]
    @Published private(set) var ready = false
    private let reader: Reader
    private var busy = false
    private var last = Date.distantPast

    init(folder: URL) { reader = Reader(file: folder.appendingPathComponent("costs.plist")) }

    func refresh() {
        guard !busy, Date().timeIntervalSince(last) > 60 else { return }
        busy = true
        reader.queue.async { [reader] in
            let totals = reader.update { part in
                DispatchQueue.main.async { MainActor.assumeIsolated { self.totals = part } }
            }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if self.totals != totals { self.totals = totals }
                self.ready = true; self.busy = false; self.last = Date()
            } }
        }
    }

    func models(_ days: Int) -> [(model: String, spent: Spent)] { Ledger.sum(totals, last: days, today: Ledger.day(Date())) }
    func spent(_ days: Int, _ service: String? = nil) -> Double {
        models(days).filter { service == nil || Self.service($0.model) == service }.reduce(0) { $0 + $1.spent.cost }
    }
    static func service(_ model: String) -> String { model.hasPrefix("claude") ? "Claude" : "Codex" }
}

private final class Reader: @unchecked Sendable {
    let queue = DispatchQueue(label: "costs", qos: .utility)
    private let file: URL
    private var ledger: Ledger?
    init(file: URL) { self.file = file }

    /// Newest records first, so today is right long before the first count is finished. Progress is kept as it goes.
    func update(_ progress: ([Int: [String: Spent]]) -> Void) -> [Int: [String: Spent]] {
        var l = ledger ?? (try? Data(contentsOf: file)).flatMap { try? PropertyListDecoder().decode(Ledger.self, from: $0) } ?? Ledger()
        if l.version != Ledger.version { l = Ledger() }
        let today = Ledger.day(Date()), home = FileManager.default.homeDirectoryForCurrentUser
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        var found: [(path: String, id: UInt64, size: UInt64, when: Date, codex: Bool)] = []
        for (folder, codex) in [(".claude/projects", false), (".codex/sessions", true)] {
            guard let all = FileManager.default.enumerator(at: home.appendingPathComponent(folder), includingPropertiesForKeys: Array(keys)) else { continue }
            for case let url as URL in all where url.pathExtension == "jsonl" {
                guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true, let when = v.contentModificationDate,
                      Date().timeIntervalSince(when) < Double(Ledger.days + 1) * 86_400 else { continue }
                found.append((url.path, Ledger.fingerprint(url.path), UInt64(v.fileSize ?? 0), when, codex))
            }
        }
        let alive = Set(found.map(\.id))
        var changed = false, saved = Date()
        for f in found.sorted(by: { $0.when > $1.when }) {
            let mark = l.files[f.id] ?? Ledger.Mark()
            guard f.size != mark.offset else { continue }
            let marks = f.codex ? ["\"type\":\"token_count\"", "\"type\":\"turn_context\""] : ["\"usage\":{"]
            guard let end = Lines.read(f.path, from: mark.offset, containing: marks, { line in
                guard let j = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
                if f.codex { l.codex(j, file: f.id, today: today) } else { l.claude(j, today: today) }
            }), end != mark.offset else { continue }
            l.files[f.id, default: Ledger.Mark()].offset = end
            changed = true
            if Date().timeIntervalSince(saved) > 5 { save(l); progress(l.totals); saved = Date() }
        }
        if changed {
            l.files = l.files.filter { alive.contains($0.key) }
            l.forget(before: today)
            save(l)
        }
        ledger = l
        return l.totals
    }

    private func save(_ l: Ledger) {
        let e = PropertyListEncoder(); e.outputFormat = .binary
        if let d = try? e.encode(l) { try? Files.write(d, to: file) }
    }
}
