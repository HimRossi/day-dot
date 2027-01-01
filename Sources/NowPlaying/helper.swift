// Reads and controls whatever this Mac is playing (Spotify, Music, a browser tab).
// macOS only answers Apple-signed programs, so this small library is loaded by /usr/bin/perl (see now-playing.pl).
// It writes one JSON line whenever something changes and reads commands, one word per line: toggle, next, previous.
// It stops when its input closes.
import AppKit
import Foundation

private typealias GetInfo = @convention(c) (DispatchQueue, @escaping @convention(block) (NSDictionary?) -> Void) -> Void
private typealias GetPlaying = @convention(c) (DispatchQueue, @escaping @convention(block) (Bool) -> Void) -> Void
private typealias GetPID = @convention(c) (DispatchQueue, @escaping @convention(block) (Int32) -> Void) -> Void
private typealias Send = @convention(c) (Int32, NSDictionary?) -> Bool

@_cdecl("daydot_now_playing")
public func daydotNowPlaying() {
    guard let lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
          let a = dlsym(lib, "MRMediaRemoteGetNowPlayingInfo"),
          let b = dlsym(lib, "MRMediaRemoteGetNowPlayingApplicationIsPlaying"),
          let c = dlsym(lib, "MRMediaRemoteGetNowPlayingApplicationPID"),
          let d = dlsym(lib, "MRMediaRemoteSendCommand") else { print("{\"error\":true}"); return }
    let getInfo = unsafeBitCast(a, to: GetInfo.self), getPlaying = unsafeBitCast(b, to: GetPlaying.self)
    let getPID = unsafeBitCast(c, to: GetPID.self), send = unsafeBitCast(d, to: Send.self)
    let queue = DispatchQueue(label: "now-playing")
    var last = Data(), lastArt: Int?

    func read() {
        let group = DispatchGroup()
        var info: NSDictionary?, playing = false, pid: Int32 = 0
        group.enter(); getInfo(queue) { info = $0; group.leave() }
        group.enter(); getPlaying(queue) { playing = $0; group.leave() }
        group.enter(); getPID(queue) { pid = $0; group.leave() }
        group.notify(queue: queue) {
            func v(_ k: String) -> Any? { info?["kMRMediaRemoteNowPlayingInfo" + k] }
            var out: [String: Any] = [:]
            if let title = v("Title") as? String, !title.isEmpty {
                out["title"] = title
                out["artist"] = v("Artist") as? String ?? ""
                out["playing"] = playing
                let app = pid > 0 ? NSRunningApplication(processIdentifier: pid) : nil
                out["app"] = app?.localizedName ?? ""
                out["bundle"] = app?.bundleIdentifier ?? ""
                for (key, name) in [("duration", "Duration"), ("elapsed", "ElapsedTime")] {
                    if let n = v(name) as? Double, n.isFinite, n >= 0 { out[key] = n }
                }
                if let t = v("Timestamp") as? Date { out["at"] = t.timeIntervalSince1970 }
            }
            // Sent only when the cover changes; it is large.
            let art = (v("ArtworkData") as? Data).flatMap { $0.count < 8_000_000 ? $0 : nil }
            guard let plain = try? JSONSerialization.data(withJSONObject: out, options: .sortedKeys) else { return }
            let artID = art?.hashValue
            if plain == last && artID == lastArt { return }
            last = plain
            if artID != lastArt { out["art"] = art?.base64EncodedString() ?? ""; lastArt = artID }
            guard let line = try? JSONSerialization.data(withJSONObject: out) else { return }
            FileHandle.standardOutput.write(line + Data("\n".utf8))
        }
    }

    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: 0.7)
    timer.setEventHandler(handler: read)
    timer.resume()
    while let line = readLine() {
        guard let code = ["toggle": Int32(2), "next": 4, "previous": 5][line] else { continue }
        queue.async { _ = send(code, nil) }
        for wait in [0.12, 0.35] { queue.asyncAfter(deadline: .now() + wait, execute: read) }
    }
}
