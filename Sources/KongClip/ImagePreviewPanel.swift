import AppKit
import KongClipCore
import SwiftUI

struct ImagePreviewContentView: View {
    let image: NSImage?
    let title: String
    let metadata: String
    var ocrText: String? = nil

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
                    Text(ocr)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Palette.stripSurface)
                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
            }

            HStack(spacing: 6) {
                Text(title)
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
                filesPreview(paths)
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
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(3)
            }
            Text(urlString)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Palette.link)
                .fixedSize(horizontal: false, vertical: true)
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
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(paths.prefix(10).enumerated()), id: \.offset) { _, path in
                HStack(spacing: 6) {
                    Image(systemName: "doc")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.inkSecondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text((path as NSString).lastPathComponent)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Text((path as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            if paths.count > 10 {
                Text("+\(paths.count - 10) more files")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    private func textPreview(_ text: String, monospaced: Bool) -> some View {
        let preview = text.count > 4_000 ? String(text.prefix(4_000)) + "\n…" : text
        return ScrollView(.vertical) {
            Text(preview)
                .font(monospaced ? .system(size: 11, design: .monospaced) : .system(size: 12))
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.disabled)
                .padding(12)
        }
    }
}

@MainActor
final class ImagePreviewPanel: NSPanel {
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
        ignoresMouseEvents = true
        animationBehavior = .utilityWindow
        hostingView.sizingOptions = []
        contentView = hostingView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(
        image: NSImage?,
        title: String,
        metadata: String,
        ocrText: String? = nil,
        imagePixelSize: CGSize,
        beside panelFrame: CGRect,
        in visibleFrame: CGRect
    ) {
        let extraCaption: CGFloat = (ocrText?.isEmpty == false) ? 74 : 26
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
            ImagePreviewContentView(image: image, title: title, metadata: metadata, ocrText: ocrText)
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
                timeLabel: timeLabel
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
