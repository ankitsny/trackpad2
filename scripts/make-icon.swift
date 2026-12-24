// Draws Resources/Trackpad2.icns: a trackpad glyph on the pad's amber–violet–blue gradient.
// Run: swift scripts/make-icon.swift
import AppKit

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let image = NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
        let inset = s * 0.1
        let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
        let squircle = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
        NSGraphicsContext.current?.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = s * 0.03
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
        shadow.set()
        NSColor(white: 0.08, alpha: 1).setFill()
        squircle.fill()
        NSGraphicsContext.current?.restoreGraphicsState()

        squircle.addClip()
        NSGradient(colors: [NSColor(red: 1, green: 0.68, blue: 0.3, alpha: 1),
                            NSColor(red: 0.85, green: 0.35, blue: 0.75, alpha: 1),
                            NSColor(red: 0.4, green: 0.45, blue: 1, alpha: 1)])!
            .draw(in: body, angle: -45)

        // The trackpad: a dark glass slab with two edge wheels and a button row.
        let pad = body.insetBy(dx: body.width * 0.12, dy: body.height * 0.22)
        let padPath = NSBezierPath(roundedRect: pad, xRadius: pad.height * 0.14, yRadius: pad.height * 0.14)
        NSColor(white: 0.06, alpha: 0.82).setFill()
        padPath.fill()
        NSColor.white.withAlphaComponent(0.35).setStroke()
        padPath.lineWidth = s * 0.006
        padPath.stroke()

        let wheelW = pad.width * 0.09, gap = pad.width * 0.06
        for (i, x) in [pad.minX + gap, pad.maxX - gap - wheelW].enumerated() {
            let wheel = NSRect(x: x, y: pad.minY + pad.height * 0.14, width: wheelW, height: pad.height * 0.72)
            (i == 0 ? NSColor(red: 1, green: 0.75, blue: 0.3, alpha: 1) : NSColor(red: 0.45, green: 0.7, blue: 1, alpha: 1)).setFill()
            NSBezierPath(roundedRect: wheel, xRadius: wheelW / 2, yRadius: wheelW / 2).fill()
        }
        let rowX = pad.minX + gap * 2 + wheelW, rowW = pad.width - 2 * (gap * 2 + wheelW)
        for i in 0..<3 {
            let w = (rowW - gap) / 3 - gap / 3
            let r = NSRect(x: rowX + CGFloat(i) * (w + gap / 2), y: pad.maxY - pad.height * 0.3, width: w, height: pad.height * 0.18)
            NSColor.white.withAlphaComponent(i == 1 ? 0.95 : 0.4).setFill()
            NSBezierPath(roundedRect: r, xRadius: r.height * 0.3, yRadius: r.height * 0.3).fill()
        }
        // The finger's glow in the middle.
        let dot = NSRect(x: pad.midX + pad.width * 0.08, y: pad.minY + pad.height * 0.2, width: pad.height * 0.15, height: pad.height * 0.15)
        NSGradient(colors: [.white, NSColor.white.withAlphaComponent(0)])!.draw(in: NSBezierPath(ovalIn: dot.insetBy(dx: -dot.width * 0.35, dy: -dot.width * 0.35)), relativeCenterPosition: .zero)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: dot).fill()
        return true
    }
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: s, height: s))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let set = FileManager.default.temporaryDirectory.appendingPathComponent("Trackpad2-\(UUID()).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
try draw(512).write(to: root.appendingPathComponent("docs/media/icon.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", root.appendingPathComponent("Resources/Trackpad2.icns").path]
try p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(at: set)
print(p.terminationStatus == 0 ? "wrote Resources/Trackpad2.icns" : "iconutil failed")
