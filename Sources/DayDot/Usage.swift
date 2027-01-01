import Foundation
import DayDotCore

/// Asks Claude Code and Codex for the limits they already show. They use their own sign-in;
/// this app never sees it, and no AI message is sent.
@MainActor
final class Usage: ObservableObject {
    struct Service: Identifiable { let id: String; var windows: [UsageWindow]; var read: Date }
    @Published private(set) var services: [Service] = []
    @Published private(set) var asked = false
    private var lastAsk = Date.distantPast
    private var busy = false

    /// Whose limit is closest to running out.
    var highestName: String? {
        current.max { ($0.windows.map(\.percent).max() ?? 0) < ($1.windows.map(\.percent).max() ?? 0) }?.id
    }

    /// The limit closest to running out.
    var highest: Double? { current.flatMap(\.windows).map(\.percent).max() }

    /// A limit that has reset since it was read says nothing about now.
    var current: [Service] {
        let now = Date()
        return services.compactMap { s in
            var s = s
            s.windows.removeAll { ($0.resets ?? .distantFuture) <= now || now.timeIntervalSince(s.read) > 86_400 }
            return s.windows.isEmpty ? nil : s
        }
    }

    func refresh() {
        guard !busy, Date().timeIntervalSince(lastAsk) > 90 else { return }
        busy = true; lastAsk = Date()
        DispatchQueue.global(qos: .utility).async {
            var found: [(String, [UsageWindow])] = []
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: 2) { i in
                let r = i == 0 ? ("Claude", Ask.claude()) : ("Codex", Ask.codex())
                lock.lock(); found.append(r); lock.unlock()
            }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                for (name, windows) in found where !windows.isEmpty {
                    self.services.removeAll { $0.id == name }
                    self.services.append(Service(id: name, windows: windows, read: Date()))
                }
                self.services.sort { $0.id < $1.id }
                self.asked = true; self.busy = false
            } }
        }
    }
}

enum Ask {
    private static var home: String { NSHomeDirectory() }
    private static func find(_ name: String, _ extra: [String] = []) -> String? {
        (["\(home)/.local/bin/\(name)", "\(home)/.claude/local/\(name)", "/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)"] + extra)
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func claude() -> [UsageWindow] {
        guard let tool = find("claude") else { return [] }
        let args = ["--print", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--no-session-persistence",
                    "--tools", "", "--strict-mcp-config", "--mcp-config", "{\"mcpServers\":{}}", "--setting-sources", "",
                    "--settings", "{\"disableAllHooks\":true}"]
        let reply = talk(tool, args, [
            ["type": "control_request", "request_id": "start", "request": ["subtype": "initialize"]],
            ["type": "control_request", "request_id": "usage", "request": ["subtype": "get_usage", "skip_behaviors": true]],
        ]) { ($0["response"] as? [String: Any])?["request_id"] as? String == "usage" }
        return UsageReply.claude((reply?["response"] as? [String: Any])?["response"] as? [String: Any] ?? [:])
    }

    static func codex() -> [UsageWindow] {
        guard let tool = find("codex", ["/Applications/Codex.app/Contents/Resources/codex"]) else { return [] }
        let reply = talk(tool, ["app-server"], [
            ["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "day-dot", "version": "1"]]],
            ["method": "initialized"],
            ["id": 2, "method": "account/rateLimits/read"],
        ]) { $0["id"] as? Int == 2 }
        return UsageReply.codex(reply?["result"] as? [String: Any] ?? [:])
    }

    /// Starts the tool, sends the lines, and returns the first matching answer. Gives up after 20 seconds.
    private static func talk(_ tool: String, _ args: [String], _ lines: [[String: Any]], until match: ([String: Any]) -> Bool) -> [String: Any]? {
        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") }
        env["DISABLE_AUTOUPDATER"] = "1"
        env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        p.environment = env
        p.standardInput = input; p.standardOutput = output; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let giveUp = DispatchWorkItem { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: giveUp)
        defer { giveUp.cancel(); try? input.fileHandleForWriting.close(); if p.isRunning { p.terminate() } }
        for line in lines {
            guard let data = try? JSONSerialization.data(withJSONObject: line) else { continue }
            try? input.fileHandleForWriting.write(contentsOf: data + Data("\n".utf8))
        }
        var buffer = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { return nil }
            buffer.append(chunk)
            if buffer.count > 4_000_000 { return nil }
            while let end = buffer.firstIndex(of: 10) {
                let line = Data(buffer[buffer.startIndex..<end])
                buffer = Data(buffer[buffer.index(after: end)...])
                if let json = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], match(json) { return json }
            }
        }
    }
}
