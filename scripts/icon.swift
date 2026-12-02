import AppKit

// Draw the app's open-book mark at each macOS icon scale.
let output = URL(fileURLWithPath: CommandLine.arguments[1])
func chunk(_ type: String, _ bytes: Data) -> Data {
    var size = UInt32(bytes.count + 8).bigEndian
    return Data(type.utf8) + withUnsafeBytes(of: &size) { Data($0) } + bytes
}
let types = [16: ["icp4", "ic11"], 32: ["icp5", "ic12"], 128: ["ic07", "ic13"],
             256: ["ic08", "ic14"], 512: ["ic09", "ic10"]]
var icons = Data()
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: CGFloat(size) / 128, y: CGFloat(size) / 128)
        NSColor(srgbRed: 0.18, green: 0.34, blue: 0.27, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 8, y: 8, width: 112, height: 112), xRadius: 25, yRadius: 25).fill()
        for right in [false, true] {
            ctx.saveGState()
            if right { ctx.translateBy(x: 128, y: 0); ctx.scaleBy(x: -1, y: 1) }
            let page = NSBezierPath()
            page.move(to: NSPoint(x: 28, y: 84))
            page.curve(to: NSPoint(x: 62, y: 78), controlPoint1: NSPoint(x: 40, y: 88), controlPoint2: NSPoint(x: 53, y: 85))
            page.line(to: NSPoint(x: 62, y: 39))
            page.curve(to: NSPoint(x: 28, y: 45), controlPoint1: NSPoint(x: 49, y: 46), controlPoint2: NSPoint(x: 37, y: 47))
            page.close()
            NSColor(srgbRed: 0.94, green: 0.94, blue: 0.85, alpha: 1).setFill()
            page.fill()
            ctx.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()
        icons += chunk(types[points]![scale - 1], bitmap.representation(using: .png, properties: [:])!)
    }
}
try chunk("icns", icons).write(to: output)
