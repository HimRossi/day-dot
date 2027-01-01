import AppKit
// Draws the app icon: a white dot inside a ring on black.
let out = CommandLine.arguments[1]
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                   ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    NSColor.black.set()
    NSBezierPath(roundedRect: NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8), xRadius: s * 0.18, yRadius: s * 0.18).fill()
    let c = NSPoint(x: s / 2, y: s / 2)
    func arc(_ color: NSColor, _ end: CGFloat) {
        let p = NSBezierPath(); p.appendArc(withCenter: c, radius: s * 0.24, startAngle: 90, endAngle: end, clockwise: true)
        p.lineWidth = s * 0.055; p.lineCapStyle = .round; color.set(); p.stroke()
    }
    arc(NSColor(white: 1, alpha: 0.18), -269.9)
    arc(NSColor(red: 0.33, green: 0.96, blue: 0.74, alpha: 1), -150)
    NSColor.white.set()
    NSBezierPath(ovalIn: NSRect(x: c.x - s * 0.07, y: c.y - s * 0.07, width: s * 0.14, height: s * 0.14)).fill()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
