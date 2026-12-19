// Draws Floats' icon (a dark hub with coloured buttons fanned out around it) into <dir>/Floats.icns.
import AppKit
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let set = "\(out)/Floats.iconset"
try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
func c(_ h: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px), u = s / 1024
    let bg = NSBezierPath(roundedRect: NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u), xRadius: 185 * u, yRadius: 185 * u)
    NSGradient(starting: c(0xF1F5F9), ending: c(0xCBD5E1))!.draw(in: bg, angle: -90)
    let hub = NSPoint(x: 380 * u, y: 512 * u), r: CGFloat = 270 * u
    let colors: [UInt32] = [0x2563EB, 0x0D9488, 0xD97706, 0xDC2626, 0x7C3AED]
    for (i, col) in colors.enumerated() {
        let a = (90.0 - Double(i) * 45.0) * .pi / 180
        let p = NSPoint(x: hub.x + r * CGFloat(cos(a)), y: hub.y + r * CGFloat(sin(a)))
        c(col).setFill(); NSBezierPath(ovalIn: NSRect(x: p.x - 78 * u, y: p.y - 78 * u, width: 156 * u, height: 156 * u)).fill()
    }
    c(0x1E293B).setFill(); NSBezierPath(ovalIn: NSRect(x: hub.x - 120 * u, y: hub.y - 120 * u, width: 240 * u, height: 240 * u)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for b in [16, 32, 128, 256, 512] {
    try! draw(b).write(to: URL(fileURLWithPath: "\(set)/icon_\(b)x\(b).png"))
    try! draw(b * 2).write(to: URL(fileURLWithPath: "\(set)/icon_\(b)x\(b)@2x.png"))
}
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set, "-o", "\(out)/Floats.icns"]
try! p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(atPath: set)
