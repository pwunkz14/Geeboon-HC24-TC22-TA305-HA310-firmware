// Draws the app icon (original artwork) and writes AppIcon.iconset PNGs. Usage: swift make-icon.swift OUTDIR
import AppKit

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.055
    let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let shape = NSBezierPath(roundedRect: body, xRadius: s * 0.225, yRadius: s * 0.225)
    NSGradient(colors: [NSColor(srgbRed: 0.13, green: 0.16, blue: 0.22, alpha: 1), NSColor(srgbRed: 0.04, green: 0.05, blue: 0.08, alpha: 1)])!
        .draw(in: shape, angle: -90)
    NSColor(white: 1, alpha: 0.10).setStroke(); shape.lineWidth = s * 0.006; shape.stroke()

    // "display": 4:3 screen with a gradient background and a tiny status bar
    let sw = s * 0.60, sh = sw * 0.75
    let screen = NSRect(x: (s - sw) / 2, y: s * 0.42, width: sw, height: sh)
    let sp = NSBezierPath(roundedRect: screen, xRadius: s * 0.04, yRadius: s * 0.04)
    NSGradient(colors: [NSColor(srgbRed: 0.55, green: 0.75, blue: 0.98, alpha: 1), NSColor(srgbRed: 0.88, green: 0.93, blue: 0.97, alpha: 1)])!
        .draw(in: sp, angle: -90)
    NSColor(white: 0, alpha: 0.5).setStroke(); sp.lineWidth = s * 0.012; sp.stroke()
    NSColor(srgbRed: 1, green: 0.55, blue: 0.1, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: screen.minX + sw * 0.08, y: screen.maxY - sh * 0.24, width: sw * 0.30, height: sh * 0.13),
                 xRadius: s * 0.012, yRadius: s * 0.012).fill()
    // temperature-style digits
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: s * 0.20, weight: .heavy),
                                                .foregroundColor: NSColor(srgbRed: 0.05, green: 0.15, blue: 0.3, alpha: 1)]
    let t = NSAttributedString(string: "350°", attributes: attrs)
    let ts = t.size()
    t.draw(at: NSPoint(x: screen.midX - ts.width / 2, y: screen.minY + sh * 0.12))

    // caption
    let cap = NSAttributedString(string: "GBN", attributes: [.font: NSFont.systemFont(ofSize: s * 0.15, weight: .black),
                                                               .foregroundColor: NSColor(srgbRed: 1, green: 0.55, blue: 0.1, alpha: 1),
                                                               .kern: s * 0.01])
    let cs = cap.size()
    cap.draw(at: NSPoint(x: (s - cs.width) / 2, y: s * 0.17))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
