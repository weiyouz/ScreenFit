import AppKit
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let violet = NSColor(srgbRed: 0.45, green: 0.39, blue: 1, alpha: 1)
let indigo = NSColor(srgbRed: 0.25, green: 0.20, blue: 0.81, alpha: 1)
let shade = NSColor(srgbRed: 0.10, green: 0.09, blue: 0.32, alpha: 1)

for size in [16, 32, 128, 256, 512] {
    for multiplier in 1...2 {
        let pixels = size * multiplier
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        let scale = CGFloat(pixels) / 1024.0
        context.cgContext.scaleBy(x: scale, y: scale)
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
        }
        let tile = rect(82, 82, 860, 860, 206)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = shade.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = 32 * scale
        shadow.shadowOffset = NSSize(width: 0, height: -18 * scale)
        shadow.set()
        indigo.setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        let surface = NSGradient(starting: violet, ending: indigo)!
        surface.draw(in: tile, angle: -55)
        NSColor.white.withAlphaComponent(0.24).setStroke()
        tile.lineWidth = 9
        tile.stroke()
        // Use the same two overlapping screens as the sidebar mark.
        NSColor.white.setStroke()
        let back = rect(225, 442, 408, 351, 56)
        back.lineWidth = 55
        back.stroke()
        let front = rect(389, 264, 410, 351, 56)
        NSGraphicsContext.saveGraphicsState()
        rect(323, 201, 541, 480, 95).addClip()
        surface.draw(in: tile, angle: -55)
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.setStroke()
        front.lineWidth = 55
        front.stroke()
        NSColor.white.setFill()
        rect(529, 324, 130, 41, 20).fill()
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = multiplier == 2 ? "@2x" : ""
        let url = root.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }
}
