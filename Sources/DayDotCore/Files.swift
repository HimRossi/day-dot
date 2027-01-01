import Foundation

/// Keeps the day in one private file on this Mac.
public struct DayFile {
    public let url: URL
    public init(folder: URL) { url = folder.appendingPathComponent("day.json") }

    /// A missing file starts fresh. An unreadable one is set aside, never overwritten.
    public func load(now: Date = Date()) throws -> Day {
        guard FileManager.default.fileExists(atPath: url.path) else { return .starter(now: now) }
        let data = try Data(contentsOf: url)
        do {
            return try JSONDecoder().decode(Day.self, from: data).checked
        } catch {
            let aside = url.deletingLastPathComponent()
                .appendingPathComponent("day-unreadable-\(Int(now.timeIntervalSince1970)).json")
            try FileManager.default.moveItem(at: url, to: aside)
            return .starter(now: now)
        }
    }

    public func save(_ day: Day) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try Files.write(encoder.encode(day), to: url)
    }
}

public enum Files {
    /// Written beside the real file with private access, then swapped in, so it is never readable by others.
    public static func write(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let fresh = url.deletingLastPathComponent().appendingPathComponent(".day-\(UUID().uuidString)")
        guard fm.createFile(atPath: fresh.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        guard rename(fresh.path, url.path) == 0 else {
            try? fm.removeItem(at: fresh)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
