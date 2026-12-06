#!/usr/bin/env swift
// Generates the 1280x640 GitHub social preview and 1600x900 X launch card
// directly from the real rendered KongClip UI screenshots and app icon.
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 5 else {
    fputs("Usage: make-launch-visuals.swift <preview-dark.png> <app-icon.icns> <social-out.png> <x-card-out.png>\n", stderr)
    exit(64)
}

let previewURL = URL(fileURLWithPath: CommandLine.arguments[1])
let iconURL = URL(fileURLWithPath: CommandLine.arguments[2])
let socialOut = URL(fileURLWithPath: CommandLine.arguments[3])
let xOut = URL(fileURLWithPath: CommandLine.arguments[4])

guard let previewImage = NSImage(contentsOf: previewURL),
      let iconImage = NSImage(contentsOf: iconURL) else {
    fputs("Error: could not load preview image or app icon.\n", stderr)
    exit(1)
}

func makeBitmap(width: Int, height: Int, draw: (CGContext, CGSize) -> Void) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    let size = CGSize(width: width, height: height)
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx
    draw(ctx.cgContext, size)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func drawBackground(in cg: CGContext, size: CGSize) {
    let space = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(srgbRed: 0.055, green: 0.062, blue: 0.082, alpha: 1),
        CGColor(srgbRed: 0.085, green: 0.098, blue: 0.132, alpha: 1)
    ] as CFArray
    let grad = CGGradient(colorsSpace: space, colors: bgColors, locations: [0.0, 1.0])!
    cg.drawLinearGradient(
        grad,
        start: CGPoint(x: 0, y: size.height),
        end: CGPoint(x: size.width, y: 0),
        options: []
    )

    // Subtle cool blue radial glow behind the macOS app preview on the right.
    let glowColors = [
        CGColor(srgbRed: 0.14, green: 0.45, blue: 0.96, alpha: 0.22),
        CGColor(srgbRed: 0.14, green: 0.45, blue: 0.96, alpha: 0.0)
    ] as CFArray
    let glow = CGGradient(colorsSpace: space, colors: glowColors, locations: [0.0, 1.0])!
    cg.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: size.width * 0.72, y: size.height * 0.52),
        startRadius: 20,
        endCenter: CGPoint(x: size.width * 0.72, y: size.height * 0.52),
        endRadius: size.width * 0.42,
        options: []
    )

    // Faint editorial grid hairlines for subtle depth without clutter.
    cg.saveGState()
    cg.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.032))
    cg.setLineWidth(1)
    let step: CGFloat = 64
    var x: CGFloat = step
    while x < size.width {
        cg.move(to: CGPoint(x: x, y: 0))
        cg.addLine(to: CGPoint(x: x, y: size.height))
        x += step
    }
    var y: CGFloat = step
    while y < size.height {
        cg.move(to: CGPoint(x: 0, y: y))
        cg.addLine(to: CGPoint(x: size.width, y: y))
        y += step
    }
    cg.strokePath()
    cg.restoreGState()
}

func drawBadge(_ text: String, at origin: CGPoint, fontSize: CGFloat) -> CGFloat {
    let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor(srgbRed: 0.84, green: 0.88, blue: 0.96, alpha: 1)
    ]
    let str = NSAttributedString(string: text, attributes: attrs)
    let textSize = str.size()
    let padX: CGFloat = 14
    let padY: CGFloat = 8
    let rect = CGRect(
        x: origin.x,
        y: origin.y,
        width: ceil(textSize.width) + padX * 2,
        height: ceil(textSize.height) + padY * 2
    )
    let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
    NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.07).setFill()
    path.fill()
    NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14).setStroke()
    path.lineWidth = 1
    path.stroke()
    str.draw(at: CGPoint(x: rect.minX + padX, y: rect.minY + padY))
    return rect.width
}

func drawCard(width: Int, height: Int, headline: String, subtitle: String, badges: [String], footer: String) -> Data {
    makeBitmap(width: width, height: height) { cg, size in
        drawBackground(in: cg, size: size)

        let scale = size.width / 1280.0
        let padX: CGFloat = 68 * scale
        let leftWidth: CGFloat = 480 * scale

        // App icon + wordmark at top left.
        let iconSize: CGFloat = 56 * scale
        let topY = size.height - 72 * scale - iconSize
        iconImage.draw(in: CGRect(x: padX, y: topY, width: iconSize, height: iconSize))

        let brandAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 32 * scale, weight: .bold),
            .foregroundColor: NSColor.white,
            .kern: -0.6 * scale
        ]
        NSAttributedString(string: "KongClip", attributes: brandAttrs)
            .draw(at: CGPoint(x: padX + iconSize + 16 * scale, y: topY + 9 * scale))

        // Headline.
        let headParagraph = NSMutableParagraphStyle()
        headParagraph.lineHeightMultiple = 1.06
        let headAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 44 * scale, weight: .bold),
            .foregroundColor: NSColor.white,
            .kern: -1.1 * scale,
            .paragraphStyle: headParagraph
        ]
        let headRect = CGRect(x: padX, y: topY - 148 * scale, width: leftWidth, height: 126 * scale)
        NSAttributedString(string: headline, attributes: headAttrs).draw(in: headRect)

        // Subtitle.
        let subParagraph = NSMutableParagraphStyle()
        subParagraph.lineHeightMultiple = 1.32
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 20 * scale, weight: .regular),
            .foregroundColor: NSColor(srgbRed: 0.68, green: 0.73, blue: 0.82, alpha: 1),
            .paragraphStyle: subParagraph
        ]
        let subRect = CGRect(x: padX, y: topY - 252 * scale, width: leftWidth, height: 92 * scale)
        NSAttributedString(string: subtitle, attributes: subAttrs).draw(in: subRect)

        // Spec badges (wrap to 2 rows if needed).
        var bx = padX
        var by = topY - 322 * scale
        let gap: CGFloat = 10 * scale
        for badge in badges {
            let font = NSFont.monospacedSystemFont(ofSize: 14 * scale, weight: .medium)
            let estW = (badge as NSString).size(withAttributes: [.font: font]).width + 28 * scale
            if bx + estW > padX + leftWidth - 16 * scale {
                bx = padX
                by -= 44 * scale
            }
            let w = drawBadge(badge, at: CGPoint(x: bx, y: by), fontSize: 14 * scale)
            bx += w + gap
        }

        // Footer line.
        let footAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 14 * scale, weight: .regular),
            .foregroundColor: NSColor(srgbRed: 0.50, green: 0.56, blue: 0.66, alpha: 1)
        ]
        NSAttributedString(string: footer, attributes: footAttrs)
            .draw(at: CGPoint(x: padX, y: 52 * scale))

        // Real KongClip UI preview on the right with crisp drop shadow.
        let rightAreaX = padX + leftWidth + 36 * scale
        let rightAreaW = size.width - rightAreaX - 54 * scale
        let rightAreaH = size.height - 116 * scale
        let imgAspect = previewImage.size.width / max(previewImage.size.height, 1)
        var drawW = rightAreaW
        var drawH = drawW / imgAspect
        if drawH > rightAreaH {
            drawH = rightAreaH
            drawW = drawH * imgAspect
        }
        let imgX = rightAreaX + (rightAreaW - drawW) / 2
        let imgY = (size.height - drawH) / 2

        cg.saveGState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 36 * scale
        shadow.shadowOffset = NSSize(width: 0, height: -18 * scale)
        shadow.set()
        previewImage.draw(in: CGRect(x: imgX, y: imgY, width: drawW, height: drawH))
        cg.restoreGState()
    }
}

let socialPNG = drawCard(
    width: 1280,
    height: 640,
    headline: "Win+V clipboard\nhistory for macOS.",
    subtitle: "Native Swift 6 popover with on-device Vision OCR, fuzzy search, transforms, and secret blocking.",
    badges: ["Swift 6", "2.0 MB DMG", "On-Device OCR", "0 Dependencies", "MIT Free"],
    footer: "github.com/kevinismus/KongClip  ·  macOS 14+ Universal"
)

let xPNG = drawCard(
    width: 1600,
    height: 900,
    headline: "Win+V clipboard\nhistory for macOS.",
    subtitle: "Free, open-source Swift 6. Opens at your cursor with ⌃⌥V, searches screenshot text via Apple Vision, transforms on paste, and blocks leaked keys.",
    badges: ["2.0 MB DMG", "On-Device OCR", "0 Dependencies", "Apple Silicon + Intel", "MIT Free"],
    footer: "github.com/kevinismus/KongClip  ·  Free forever, no strings attached"
)

try FileManager.default.createDirectory(at: socialOut.deletingLastPathComponent(), withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: xOut.deletingLastPathComponent(), withIntermediateDirectories: true)
try socialPNG.write(to: socialOut, options: .atomic)
try xPNG.write(to: xOut, options: .atomic)
print("Wrote \(socialOut.path) and \(xOut.path)")
