import AppKit
import KongClipCore
import SwiftUI

/// Use TextKit for full-length clips so scrolling doesn't require laying out one giant SwiftUI Text.
private struct ScrollablePreviewText: NSViewRepresentable {
    let text: String
    let query: String
    let font: NSFont
    var inset: CGFloat = 12
    var color: NSColor = .labelColor

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isEditable = false
        view.isSelectable = false
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: inset, height: inset)
        view.textContainer?.lineFragmentPadding = 0
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        let content = NSMutableAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: color
        ])
        let matches = SearchExcerpt.ranges(in: text, query: query).map { NSRange($0, in: text) }
        for range in matches {
            content.addAttributes([.backgroundColor: NSColor.systemYellow, .foregroundColor: NSColor.black], range: range)
        }
        guard view.textStorage?.isEqual(to: content) != true else { return }
        view.textStorage?.setAttributedString(content)
        let target = matches.first ?? NSRange(location: 0, length: 0)
        DispatchQueue.main.async { [weak view] in
            view?.scrollRangeToVisible(target)
        }
    }
}

struct ImagePreviewContentView: View {
    let image: NSImage?
    let title: String
    let metadata: String
    var ocrText: String? = nil
    var query = ""

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Palette.imageFallback
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Palette.neutralBorder, lineWidth: 1)
            )
            .padding(8)

            if let ocr = ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "text.viewfinder")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Palette.accent)
                        Text("OCR Text")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                        Spacer()
                        Text("⌘O to paste")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(Palette.inkFaint)
                    }
                    ScrollablePreviewText(text: ocr, query: query, font: .systemFont(ofSize: 10.5), inset: 0)
                        .frame(height: 40)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Palette.stripSurface)
                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
            }

            HStack(spacing: 6) {
                highlightedText(title, query: query)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text(metadata)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
        .padding(PanelMetrics.panelBorder)
        .background(VisualEffectBackdrop(material: .popover, blendingMode: .behindWindow, cornerRadius: PanelMetrics.windowRadius))
        .clipShape(RoundedRectangle(cornerRadius: PanelMetrics.windowRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PanelMetrics.windowRadius, style: .continuous)
                .strokeBorder(Palette.neutralBorder, lineWidth: PanelMetrics.panelBorder)
        )
    }
}

struct QuickPreviewContentView: View {
    let item: ClipItem
    let sourceAppName: String?
    let sourceAppIcon: NSImage?
    let timeLabel: String
    var query = ""

    var body: some View {
        VStack(spacing: 0) {
            contentBody
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            HStack(spacing: 6) {
                if let icon = sourceAppIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 13, height: 13)
                }
                if let sourceAppName, !sourceAppName.isEmpty {
                    Text(sourceAppName)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
                Text(timeLabel)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.inkFaint)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(item.metadataSummary)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
        .padding(PanelMetrics.panelBorder)
        .background(VisualEffectBackdrop(material: .popover, blendingMode: .behindWindow, cornerRadius: PanelMetrics.windowRadius))
        .clipShape(RoundedRectangle(cornerRadius: PanelMetrics.windowRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PanelMetrics.windowRadius, style: .continuous)
                .strokeBorder(Palette.neutralBorder, lineWidth: PanelMetrics.panelBorder)
        )
    }

    @ViewBuilder
    private var contentBody: some View {
        if let swatch = ColorSwatch.parse(item.plainText) {
            colorPreview(swatch)
        } else {
            switch item.kind {
            case let .url(urlString, title):
                urlPreview(urlString: urlString, title: title)
            case let .files(paths):
                ScrollView { filesPreview(paths) }
                    .id(item.id)
            case let .code(snippet):
                textPreview(snippet, monospaced: true)
            case let .text(plain, _, _):
                textPreview(plain, monospaced: false)
            case .image:
                EmptyView()
            }
        }
    }

    private func colorPreview(_ swatch: ColorSwatch) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(.sRGB, red: swatch.r, green: swatch.g, blue: swatch.b, opacity: swatch.a))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.neutralBorder, lineWidth: 1))
                .frame(height: 86)

            VStack(spacing: 6) {
                colorRow("HEX", swatch.hexString)
                colorRow("RGB", swatch.rgbString)
                colorRow("HSL", swatch.hslString)
                colorRow("SwiftUI", swatch.swiftUIString)
            }
            Spacer(minLength: 0)
            Text("Press ⌘T to paste in another color format.")
                .font(.system(size: 10.5))
                .foregroundStyle(Palette.inkSecondary)
        }
        .padding(12)
    }

    private func colorRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .frame(width: 48, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
    }

    private func urlPreview(urlString: String, title: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "globe")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.link)
                Text(URL(string: urlString)?.host() ?? "Link")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
            }
            if let title, !title.isEmpty {
                highlightedText(title, query: query)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(3)
            }
            ScrollablePreviewText(text: urlString, query: query, font: .monospacedSystemFont(ofSize: 11, weight: .regular), inset: 0, color: .linkColor)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Text("⌘↩ Open in browser")
                if ClipTransform.stripTrackingParams(from: urlString) != nil,
                   ClipTransform.stripTrackingParams(from: urlString) != urlString {
                    Text("·")
                    Text("⌘T Strip tracking params")
                }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(Palette.inkSecondary)
        }
        .padding(12)
    }

    private func filesPreview(_ paths: [String]) -> some View {
        let firstMatch = query.isEmpty ? nil : paths.firstIndex { $0.localizedCaseInsensitiveContains(query) }
        let start = firstMatch ?? 0
        let ordered = paths[start...] + paths[..<start]
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(ordered.enumerated()), id: \.offset) { _, path in
                HStack(spacing: 6) {
                    Image(systemName: "doc")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.inkSecondary)
                    VStack(alignment: .leading, spacing: 1) {
                        highlightedText((path as NSString).lastPathComponent, query: query)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        highlightedText((path as NSString).abbreviatingWithTildeInPath, query: query)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
        }
        .padding(12)
    }

    private func textPreview(_ text: String, monospaced: Bool) -> some View {
        ScrollablePreviewText(text: text, query: query, font: monospaced
            ? .monospacedSystemFont(ofSize: 11, weight: .regular)
            : .systemFont(ofSize: 12))
    }
}

@MainActor
final class ImagePreviewPanel: NSPanel {
    var onPointerExit: (() -> Void)?
    private let hostingView = NSHostingView(rootView: AnyView(EmptyView()))

    init() {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 240, height: 180),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        hostingView.sizingOptions = []
        contentView = hostingView
        hostingView.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self, userInfo: nil
        ))
    }

    override func mouseExited(with event: NSEvent) {
        onPointerExit?()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(
        image: NSImage?,
        title: String,
        metadata: String,
        ocrText: String? = nil,
        query: String,
        imagePixelSize: CGSize,
        beside panelFrame: CGRect,
        in visibleFrame: CGRect
    ) {
        let extraCaption: CGFloat = (ocrText?.isEmpty == false) ? 82 : 26
        guard let frame = PanelGeometry.sidePreviewFrame(
            panelFrame: panelFrame,
            imagePixelSize: imagePixelSize,
            visibleFrame: visibleFrame,
            captionHeight: extraCaption
        ) else {
            hide()
            return
        }
        hostingView.rootView = AnyView(
            ImagePreviewContentView(image: image, title: title, metadata: metadata, ocrText: ocrText, query: query)
        )
        setFrame(frame, display: true)
        orderFront(nil)
        invalidateShadow()
    }

    func showItem(
        _ item: ClipItem,
        sourceAppName: String?,
        sourceAppIcon: NSImage?,
        timeLabel: String,
        query: String,
        beside panelFrame: CGRect,
        in visibleFrame: CGRect
    ) {
        let height: CGFloat = ColorSwatch.parse(item.plainText) != nil ? 275 : 290
        guard let frame = PanelGeometry.sideTextPreviewFrame(
            panelFrame: panelFrame,
            visibleFrame: visibleFrame,
            preferredWidth: 340,
            preferredHeight: height
        ) else {
            hide()
            return
        }
        hostingView.rootView = AnyView(
            QuickPreviewContentView(
                item: item,
                sourceAppName: sourceAppName,
                sourceAppIcon: sourceAppIcon,
                timeLabel: timeLabel,
                query: query
            )
        )
        setFrame(frame, display: true)
        orderFront(nil)
        invalidateShadow()
    }

    func hide() {
        guard isVisible else { return }
        orderOut(nil)
    }
}
