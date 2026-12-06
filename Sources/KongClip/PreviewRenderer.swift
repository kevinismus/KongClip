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
        let imageItem = items.first { $0.imageFilename != nil }
        store.selectedID = imageItem?.id

        let thumbnail = sampleThumbnail()
        let model = PanelViewModel(store: store, isAccessibilityTrusted: true) { _ in thumbnail }
        let panelSize = CGSize(width: PanelMetrics.width, height: model.preferredHeight)
        let previewSize = CGSize(width: 280, height: 210)
        let gap: CGFloat = 10
        let totalSize = CGSize(width: panelSize.width + gap + previewSize.width, height: panelSize.height)

        let combined = HStack(alignment: .top, spacing: gap) {
            ClipboardPanelView(model: model)
                .frame(width: panelSize.width, height: panelSize.height)
            ImagePreviewContentView(
                image: thumbnail,
                title: imageItem?.displayTitle ?? "Screenshot",
                metadata: "1280 × 800 · PNG",
                ocrText: imageItem?.ocrText
            )
            .frame(width: previewSize.width, height: previewSize.height + 52)
        }
        .frame(width: totalSize.width, height: totalSize.height, alignment: .topLeading)

        let hostingView = NSHostingView(rootView: combined)
        hostingView.frame = CGRect(origin: .zero, size: totalSize)
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -10_000, y: -10_000), size: totalSize),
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

        try snapshot(hostingView, in: window, to: outputURL)
    }

    /// Renders the Settings window, title bar included, with throwaway settings and sample data.
    static func renderSettings(to outputURL: URL, appearanceName: NSAppearance.Name? = nil, tab: SettingsTab) throws {
        let now = Date()
        let suite = "KongClipPreview-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { throw RenderError.bitmap }
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let store = ClipStore(persistence: nil, now: { now })
        store.replaceItems(sampleItems(now: now))
        let services = SettingsServices(
            registerShortcut: { _ in true },
            suspendHotKey: {},
            resumeHotKey: { true },
            activeShortcut: { .defaultShortcut },
            isAccessibilityTrusted: { true },
            loginItemStatus: { .enabled },
            setLaunchAtLogin: { _ in },
            storageUsage: {
                StorageUsage(totalBytes: 2_480_000, imageCount: 3, directoryURL: URL(fileURLWithPath: "/tmp"))
            }
        )
        let model = SettingsModel(settings: settings, store: store, services: services)
        model.selectedTab = tab

        let size = CGSize(width: SettingsMetrics.width, height: SettingsMetrics.height)
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -10_000, y: -10_000), size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "KongClip Settings"
        if let appearanceName {
            window.appearance = NSAppearance(named: appearanceName)
        }
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(size)
        window.orderFrontRegardless()

        // The content view's superview is the window frame view, which also draws the title bar.
        let target = window.contentView?.superview ?? hosting.view
        try snapshot(target, in: window, to: outputURL)
    }

    private static func snapshot(_ view: NSView, in window: NSWindow, to outputURL: URL) throws {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        view.layoutSubtreeIfNeeded()

        let size = view.bounds.size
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
        view.cacheDisplay(in: view.bounds, to: rep)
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
            ClipItem(
                kind: .image(filename: "Screenshot 2026-12-06.png", width: 1280, height: 800, byteCount: 412_000, format: "PNG"),
                contentHash: "i1",
                createdAt: now.addingTimeInterval(-120),
                ocrText: "Q4 Revenue Dashboard · $142.8K MRR (+18.4% MoM) · Latency p99 14ms"
            ),
            item(.text(plain: "Project milestones and owner assignments for the May release", rtfData: nil, htmlData: nil), minutesAgo: 3, hash: "t1"),
            item(.text(plain: "#007AFF", rtfData: nil, htmlData: nil), minutesAgo: 12, hash: "t3")
        ]
    }

    private static func sampleThumbnail() -> NSImage {
        NSImage(size: CGSize(width: 560, height: 350), flipped: true) { rect in
            NSColor(srgbRed: 0.11, green: 0.12, blue: 0.15, alpha: 1).setFill()
            rect.fill()
            NSColor(srgbRed: 0.16, green: 0.17, blue: 0.21, alpha: 1).setFill()
            CGRect(x: 0, y: 0, width: rect.width, height: 38).fill()
            let dots: [(CGFloat, NSColor)] = [
                (18, NSColor(srgbRed: 1.0, green: 0.37, blue: 0.34, alpha: 1)),
                (36, NSColor(srgbRed: 1.0, green: 0.74, blue: 0.18, alpha: 1)),
                (54, NSColor(srgbRed: 0.15, green: 0.79, blue: 0.25, alpha: 1))
            ]
            for (x, color) in dots {
                color.setFill()
                NSBezierPath(ovalIn: CGRect(x: x, y: 13, width: 12, height: 12)).fill()
            }
            NSColor(srgbRed: 0.20, green: 0.22, blue: 0.27, alpha: 1).setFill()
            NSBezierPath(roundedRect: CGRect(x: 24, y: 58, width: 150, height: 266), xRadius: 10, yRadius: 10).fill()
            NSColor(srgbRed: 0.16, green: 0.18, blue: 0.23, alpha: 1).setFill()
            NSBezierPath(roundedRect: CGRect(x: 190, y: 58, width: 346, height: 150), xRadius: 10, yRadius: 10).fill()
            NSBezierPath(roundedRect: CGRect(x: 190, y: 224, width: 346, height: 100), xRadius: 10, yRadius: 10).fill()

            let bars: [(CGFloat, CGFloat, NSColor)] = [
                (214, 92, NSColor(srgbRed: 0.25, green: 0.56, blue: 0.96, alpha: 1)),
                (260, 120, NSColor(srgbRed: 0.32, green: 0.78, blue: 0.65, alpha: 1)),
                (306, 74, NSColor(srgbRed: 0.95, green: 0.55, blue: 0.32, alpha: 1)),
                (352, 110, NSColor(srgbRed: 0.62, green: 0.48, blue: 0.96, alpha: 1)),
                (398, 128, NSColor(srgbRed: 0.25, green: 0.56, blue: 0.96, alpha: 1)),
                (444, 86, NSColor(srgbRed: 0.32, green: 0.78, blue: 0.65, alpha: 1)),
                (490, 102, NSColor(srgbRed: 0.95, green: 0.55, blue: 0.32, alpha: 1))
            ]
            for (x, h, color) in bars {
                color.setFill()
                NSBezierPath(roundedRect: CGRect(x: x, y: 192 - h, width: 26, height: h), xRadius: 5, yRadius: 5).fill()
            }

            let lines: [(CGFloat, CGFloat, NSColor)] = [
                (244, 210, NSColor(srgbRed: 0.85, green: 0.88, blue: 0.94, alpha: 0.9)),
                (268, 280, NSColor(srgbRed: 0.56, green: 0.62, blue: 0.72, alpha: 0.7)),
                (292, 165, NSColor(srgbRed: 0.56, green: 0.62, blue: 0.72, alpha: 0.55))
            ]
            for (y, w, color) in lines {
                color.setFill()
                NSBezierPath(roundedRect: CGRect(x: 212, y: y, width: w, height: 10), xRadius: 4, yRadius: 4).fill()
            }
            return true
        }
    }
}
