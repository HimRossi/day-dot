import AppKit
import DayDotCore

/// Claude starts a second copy of this program with "mcp" and talks to it through its input and output. That copy hands each
/// request to the running app, so the app stays the only one that writes the lists. Nothing listens on the network.
enum Claude {
    private static let wait = 5.0
    private static func port(_ folder: URL) -> CFString { "io.github.himrossi.daydot.lists.\(folder.standardizedFileURL.path)" as CFString }

    private static func pack(_ r: (text: String, failed: Bool)) -> Data { Data((r.failed ? "!" : " ").utf8) + Data(r.text.utf8) }

    private static func run(_ name: String, _ args: [String: Any], _ day: inout Day) -> (text: String, failed: Bool) {
        do { return (try Tools.run(name, args, on: &day), false) } catch { return ((error as? Tools.Problem)?.text ?? "That did not work", true) }
    }

    // MARK: In the app

    @MainActor private static var store: Store?

    @MainActor static func listen(_ s: Store) {
        store = s
        let heard: CFMessagePortCallBack = { _, _, data, _ in
            let request = data.map { $0 as Data } ?? Data()
            let reply = MainActor.assumeIsolated { Claude.hear(request) }
            return Unmanaged.passRetained(reply as CFData)
        }
        guard let p = CFMessagePortCreateLocal(nil, port(s.folder), heard, nil, nil) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMessagePortCreateRunLoopSource(nil, p, 0), .commonModes)
    }

    @MainActor private static func hear(_ data: Data) -> Data {
        guard let store, let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let name = o["name"] as? String else { return pack(("Not understood", true)) }
        var day = store.day
        let r = run(name, o["args"] as? [String: Any] ?? [:], &day)
        if !r.failed { store.day = day }
        if name != "get_day", !r.failed, let problem = store.problem { return pack((problem, true)) }
        return pack(r)
    }

    // MARK: In the copy Claude starts

    static func serve() {
        let folder = Store.place
        while let line = readLine() {
            if line.isEmpty { continue }
            if let out = MCP.answer(Data(line.utf8), call: { ask($0, $1, folder) }) { FileHandle.standardOutput.write(out + Data("\n".utf8)) }
        }
    }

    private static func ask(_ name: String, _ args: [String: Any], _ folder: URL) -> (text: String, failed: Bool) {
        if let app = CFMessagePortCreateRemote(nil, port(folder)) {
            guard let data = try? JSONSerialization.data(withJSONObject: ["name": name, "args": args]) else { return ("Not understood", true) }
            var back: Unmanaged<CFData>?
            let code = CFMessagePortSendRequest(app, 0, data as CFData, wait, wait, CFRunLoopMode.defaultMode.rawValue, &back)
            guard code == kCFMessagePortSuccess, let reply = back?.takeRetainedValue() as Data?, let mark = reply.first else {
                return ("Day Dot did not answer in time. Use get_day to see whether the change was made before trying again.", true)
            }
            return (String(decoding: reply.dropFirst(), as: UTF8.self), mark == UInt8(ascii: "!"))
        }
        // An older copy of the app would overwrite a change made behind its back.
        if ProcessInfo.processInfo.environment["DAYDOT_DIR"] == nil,
           NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.himrossi.daydot").contains(where: { $0.processIdentifier != getpid() }) {
            return ("Day Dot is open but not answering. Quit it and open it again.", true)
        }
        // The app is closed, so the file is changed directly, one at a time.
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lock = open(folder.appendingPathComponent(".lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lock >= 0, flock(lock, LOCK_EX) == 0 else { return ("The lists could not be opened", true) }
        defer { close(lock) }
        do {
            let file = DayFile(folder: folder)
            var day = try file.load()
            let was = day, r = run(name, args, &day)
            if !r.failed, day != was { try file.save(day) }
            return r
        } catch { return ("The lists could not be opened or saved", true) }
    }
}
