import Foundation
import ImageIO
import CoreGraphics

/// Song details come from other apps, including any web page that plays sound, so nothing in them is trusted.
public enum Untrusted {
    /// Seconds that are safe to do sums with and show.
    public static func seconds(_ v: Any?) -> Double {
        guard let d = (v as? NSNumber)?.doubleValue, d.isFinite else { return 0 }
        return min(max(d, 0), 359_999)
    }

    public static func text(_ v: Any?) -> String {
        let s = (v as? String ?? "").prefix(300)
        return String(s.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : Character($0) })
    }

    /// When a position was measured. Anything implausible counts as now.
    public static func moment(_ v: Any?, now: Date) -> Date {
        guard let d = (v as? NSNumber)?.doubleValue, d.isFinite else { return now }
        let date = Date(timeIntervalSince1970: d)
        return date <= now && now.timeIntervalSince(date) < 360_000 ? date : now
    }

    /// A small copy of a cover. Huge pictures are refused before they are unpacked.
    public static func cover(_ data: Data) -> CGImage? {
        guard data.count < 8_000_000, let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              (1...6000).contains(w), (1...6000).contains(h) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 200, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
    }

    public static func clock(_ s: Double) -> String {
        let n = Int(seconds(s))
        return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
    }
}
