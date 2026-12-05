import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <output.iconset>\n".utf8))
    exit(64)
}
let iconset = URL(fileURLWithPath: arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let cg = context.cgContext
    let s = CGFloat(pixels) / 1024

    let tile = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    cg.addPath(CGPath(roundedRect: tile, cornerWidth: 185 * s, cornerHeight: 185 * s, transform: nil))
    cg.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    cg.fillPath()
    cg.addPath(CGPath(roundedRect: tile.insetBy(dx: 2 * s, dy: 2 * s), cornerWidth: 183 * s, cornerHeight: 183 * s, transform: nil))
    cg.setStrokeColor(CGColor(srgbRed: 0.867, green: 0.867, blue: 0.867, alpha: 1))
    cg.setLineWidth(4 * s)
    cg.strokePath()

    let ink = CGColor(srgbRed: 0.2, green: 0.2, blue: 0.2, alpha: 1)
    cg.setStrokeColor(ink)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.setLineWidth(44 * s)
    let board = CGRect(x: 302 * s, y: 236 * s, width: 420 * s, height: 520 * s)
    cg.addPath(CGPath(roundedRect: board, cornerWidth: 56 * s, cornerHeight: 56 * s, transform: nil))
    cg.strokePath()

    let clip = CGRect(x: 412 * s, y: 712 * s, width: 200 * s, height: 96 * s)
    cg.addPath(CGPath(roundedRect: clip, cornerWidth: 28 * s, cornerHeight: 28 * s, transform: nil))
    cg.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    cg.drawPath(using: .fillStroke)

    cg.setLineWidth(36 * s)
    for (y, width) in [(580.0, 230.0), (480.0, 180.0), (380.0, 120.0)] {
        cg.move(to: CGPoint(x: 397 * s, y: y * s))
        cg.addLine(to: CGPoint(x: (397 + width) * s, y: y * s))
    }
    cg.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try render(pixels: size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(pixels: size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
