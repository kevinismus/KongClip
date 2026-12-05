import AppKit
import KongClipCore
import SwiftUI

@MainActor
enum PreviewRenderer {
    static func render(to outputURL: URL, appearanceName: NSAppearance.Name? = nil) throws {
        let now = Date()
        let store = ClipStore(persistence: nil, now: { now })
        let items = sampleItems(now: now)
        store.replaceItems(items)
        store.selectedID = items.first { $0.imageFilename != nil }?.id

        let thumbnail = sampleThumbnail()
        let model = PanelViewModel(store: store, isAccessibilityTrusted: true) { _ in thumbnail }
        let size = CGSize(width: PanelMetrics.width, height: model.preferredHeight)

        let hostingView = NSHostingView(rootView: ClipboardPanelView(model: model))
        hostingView.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -10_000, y: -10_000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        if let appearanceName {
            window.appearance = NSAppearance(named: appearanceName)
        }
        window.contentView = hostingView
        window.orderFrontRegardless()

        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        hostingView.layoutSubtreeIfNeeded()

        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * scale),
            pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { throw RenderError.bitmap }
        rep.size = size
        hostingView.cacheDisplay(in: hostingView.bounds, to: rep)
        window.orderOut(nil)

        guard let png = rep.representation(using: .png, properties: [:]) else { throw RenderError.encoding }
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: outputURL, options: .atomic)
    }

    enum RenderError: Error {
        case bitmap
        case encoding
    }

    private static func sampleItems(now: Date) -> [ClipItem] {
        func item(_ kind: ClipKind, minutesAgo: Double, pinned: Bool = false, hash: String) -> ClipItem {
            let date = now.addingTimeInterval(-minutesAgo * 60)
            return ClipItem(kind: kind, contentHash: hash, createdAt: date, isPinned: pinned)
        }
        return [
            item(.text(plain: "Design review notes — Q3 launch checklist", rtfData: nil, htmlData: nil), minutesAgo: 30, pinned: true, hash: "p1"),
            item(.url(urlString: "https://developer.apple.com/design/human-interface-guidelines/macos", title: "Human Interface Guidelines — macOS"), minutesAgo: 0, hash: "u1"),
            item(.code(snippet: "const clip = await navigator.clipboard.readText();"), minutesAgo: 1, hash: "c1"),
            item(.image(filename: "Screenshot 2025-05-14.png", width: 1280, height: 800, byteCount: 412_000, format: "PNG"), minutesAgo: 2, hash: "i1"),
            item(.text(plain: "Project milestones and owner assignments for the May release", rtfData: nil, htmlData: nil), minutesAgo: 3, hash: "t1"),
            item(.text(plain: "Dashboard color palette and spacing rules — #f7f5f8 surface, #dddddd border", rtfData: nil, htmlData: nil), minutesAgo: 6, hash: "t2"),
            item(.text(plain: "Weekly sync action items and blockers", rtfData: nil, htmlData: nil), minutesAgo: 12, hash: "t3")
        ]
    }

    private static func sampleThumbnail() -> NSImage {
        NSImage(size: CGSize(width: 112, height: 72), flipped: true) { rect in
            NSColor(srgbRed: 0.96, green: 0.95, blue: 0.96, alpha: 1).setFill()
            rect.fill()
            NSColor(srgbRed: 0.86, green: 0.86, blue: 0.87, alpha: 1).setFill()
            CGRect(x: 0, y: 0, width: rect.width, height: 12).fill()
            let blobs: [(CGRect, NSColor)] = [
                (CGRect(x: 18, y: 22, width: 44, height: 40), NSColor(srgbRed: 0.95, green: 0.42, blue: 0.62, alpha: 1)),
                (CGRect(x: 48, y: 28, width: 36, height: 34), NSColor(srgbRed: 0.98, green: 0.62, blue: 0.27, alpha: 1)),
                (CGRect(x: 70, y: 20, width: 30, height: 30), NSColor(srgbRed: 0.18, green: 0.68, blue: 0.66, alpha: 1))
            ]
            for (blobRect, color) in blobs {
                color.setFill()
                NSBezierPath(ovalIn: blobRect).fill()
            }
            return true
        }
    }
}
