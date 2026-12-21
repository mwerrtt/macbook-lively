// Draws the app icon. Usage: swift scripts/icon.swift <output.iconset>
import AppKit
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
func color(_ hex: Int, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a) }
func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(pixels) / 1024
    let t = NSAffineTransform(); t.scale(by: s); t.concat()
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    tile.addClip()
    NSGradient(colorsAndLocations: (color(0xFFB067), 0.30), (color(0xD8607A), 0.62), (color(0x4B2C6F), 1))!.draw(in: NSRect(x: 100, y: 100, width: 824, height: 824), angle: 90)
    color(0xFFF1D0).setFill(); NSBezierPath(ovalIn: NSRect(x: 392, y: 440, width: 240, height: 240)).fill()
    func dune(_ y: [CGFloat], _ c: NSColor) {
        let p = NSBezierPath(); p.move(to: NSPoint(x: 90, y: 90)); p.line(to: NSPoint(x: 90, y: y[0]))
        p.curve(to: NSPoint(x: 934, y: y[3]), controlPoint1: NSPoint(x: 380, y: y[1]), controlPoint2: NSPoint(x: 620, y: y[2]))
        p.line(to: NSPoint(x: 934, y: 90)); p.close(); c.setFill(); p.fill()
    }
    dune([470, 610, 400, 560], color(0xC4576A)); dune([420, 330, 560, 380], color(0x8A3A5E)); dune([250, 460, 230, 290], color(0x3D1C46))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
