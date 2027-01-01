import AppKit
import DayDotCore

/// What the Mac is playing. The helper only runs while a bar is open.
@MainActor
final class Player: ObservableObject {
    struct Song: Equatable {
        var title = "", artist = "", app = "", bundle = ""
        var playing = false
        var duration = 0.0, elapsed = 0.0
        var at = Date()
        func position(_ now: Date) -> Double {
            let p = playing ? elapsed + max(0, now.timeIntervalSince(at)) : elapsed
            return duration > 0 ? min(p, duration) : p
        }
    }
    static let spotify = "com.spotify.client"
    @Published private(set) var song: Song?
    @Published private(set) var cover: NSImage?
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var users = 0
    private var stopping: DispatchWorkItem?

    func begin() {
        users += 1
        stopping?.cancel(); stopping = nil
        if process == nil { launch() }
    }

    func end() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        stopping = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    func toggle() {
        guard var s = song else { openSpotify(); return }
        // Shown at once; the helper confirms or corrects it a moment later.
        s.elapsed = s.position(Date()); s.at = Date(); s.playing.toggle()
        song = s
        send("toggle")
    }
    func next() { send("next") }
    func previous() { send("previous") }

    var hasSpotify: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.spotify) != nil }

    func openSpotify() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.spotify) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func send(_ word: String) {
        if process == nil { launch() }
        try? input?.write(contentsOf: Data((word + "\n").utf8))
    }

    /// The helper leaves when its input closes. If it is stuck it is ended.
    private func stop() {
        try? input?.close()
        if let p = process { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if p.isRunning { p.terminate() } } }
        input = nil; process = nil
    }

    private func launch() {
        guard let folder = Bundle.main.resourceURL,
              FileManager.default.fileExists(atPath: folder.appendingPathComponent("now-playing.dylib").path) else { return }
        let p = Process(), inPipe = Pipe(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [folder.appendingPathComponent("now-playing.pl").path, folder.appendingPathComponent("now-playing.dylib").path]
        p.standardInput = inPipe; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        // None of the app's own environment, so settings such as PERL5LIB cannot change what is loaded.
        p.environment = ["PATH": "/usr/bin:/bin"]
        buffer = Data()
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(data, from: p) } }
        }
        p.terminationHandler = { [weak self] p in
            DispatchQueue.main.async { MainActor.assumeIsolated { if self?.process === p { self?.process = nil; self?.input = nil } } }
        }
        guard (try? p.run()) != nil else { return }
        process = p; input = inPipe.fileHandleForWriting
    }

    private func receive(_ data: Data, from p: Process) {
        guard p === process else { return }
        buffer.append(data)
        if buffer.count > 16_000_000 { stop(); return }
        while let end = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<end])
            buffer = Data(buffer[buffer.index(after: end)...])
            guard let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], d["error"] == nil else { continue }
            if let art = d["art"] as? String {
                cover = Data(base64Encoded: art).flatMap(Untrusted.cover).map { NSImage(cgImage: $0, size: .zero) }
            }
            let title = Untrusted.text(d["title"])
            guard !title.isEmpty else { song = nil; continue }
            song = Song(title: title, artist: Untrusted.text(d["artist"]), app: Untrusted.text(d["app"]), bundle: Untrusted.text(d["bundle"]),
                        playing: d["playing"] as? Bool ?? false, duration: Untrusted.seconds(d["duration"]), elapsed: Untrusted.seconds(d["elapsed"]),
                        at: Untrusted.moment(d["at"], now: Date()))
        }
    }
}
