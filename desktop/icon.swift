// Draws the Orb Crew Dock icon (a glossy orb with a face) into an .iconset folder.
// Usage: swift icon.swift <out.iconset>
import Cocoa

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    // macOS icon grid: ~10% margin around the body
    let body = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    let tile = NSBezierPath(roundedRect: body, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(starting: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.20, alpha: 1),
               ending: NSColor(calibratedRed: 0.20, green: 0.16, blue: 0.36, alpha: 1))!.draw(in: tile, angle: -90)
    // orb
    let orb = NSRect(x: s * 0.24, y: s * 0.22, width: s * 0.52, height: s * 0.52)
    NSGradient(colors: [NSColor(calibratedRed: 0.62, green: 0.85, blue: 1.0, alpha: 1),
                        NSColor(calibratedRed: 0.42, green: 0.45, blue: 1.0, alpha: 1),
                        NSColor(calibratedRed: 0.55, green: 0.25, blue: 0.85, alpha: 1)])!
        .draw(in: NSBezierPath(ovalIn: orb), relativeCenterPosition: NSPoint(x: -0.35, y: 0.4))
    // highlight
    NSColor(white: 1, alpha: 0.35).setFill()
    NSBezierPath(ovalIn: NSRect(x: s * 0.33, y: s * 0.56, width: s * 0.14, height: s * 0.08)).fill()
    // eyes
    NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.16, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: s * 0.40, y: s * 0.42, width: s * 0.05, height: s * 0.09), xRadius: s * 0.025, yRadius: s * 0.025).fill()
    NSBezierPath(roundedRect: NSRect(x: s * 0.55, y: s * 0.42, width: s * 0.05, height: s * 0.09), xRadius: s * 0.025, yRadius: s * 0.025).fill()
    // smile
    let smile = NSBezierPath()
    smile.move(to: NSPoint(x: s * 0.43, y: s * 0.36))
    smile.curve(to: NSPoint(x: s * 0.57, y: s * 0.36), controlPoint1: NSPoint(x: s * 0.46, y: s * 0.31), controlPoint2: NSPoint(x: s * 0.54, y: s * 0.31))
    smile.lineWidth = s * 0.022
    smile.lineCapStyle = .round
    NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.16, alpha: 1).setStroke()
    smile.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
