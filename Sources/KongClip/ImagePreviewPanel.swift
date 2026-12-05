import AppKit
import KongClipCore
import SwiftUI

struct ImagePreviewContentView: View {
    let image: NSImage?
    let title: String
    let metadata: String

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

@MainActor
final class ImagePreviewPanel: NSPanel {
    private let hostingView = NSHostingView(rootView: ImagePreviewContentView(image: nil, title: "", metadata: ""))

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
        imagePixelSize: CGSize,
        beside panelFrame: CGRect,
        in visibleFrame: CGRect
    ) {
        guard let frame = PanelGeometry.sidePreviewFrame(
            panelFrame: panelFrame,
            imagePixelSize: imagePixelSize,
            visibleFrame: visibleFrame
        ) else {
            hide()
            return
        }
        hostingView.rootView = ImagePreviewContentView(image: image, title: title, metadata: metadata)
        setFrame(frame, display: true)
        orderFront(nil)
        invalidateShadow()
    }

    func hide() {
        guard isVisible else { return }
        orderOut(nil)
    }
}
