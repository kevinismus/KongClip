import CoreGraphics

public enum PanelGeometry {
    public static func appKitRect(fromQuartz rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func isValidCaretRect(
        _ rect: CGRect,
        screenFrames: [CGRect],
        windowFrame: CGRect? = nil
    ) -> Bool {
        guard rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.width.isFinite, rect.height.isFinite,
              rect.height >= 4, rect.height <= 300,
              rect.width >= 0, rect.width <= 120 else { return false }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard screenFrames.contains(where: { $0.contains(center) }) else { return false }
        if let windowFrame, windowFrame.width > 0, windowFrame.height > 0 {
            guard windowFrame.insetBy(dx: -8, dy: -8).contains(center) else { return false }
        }
        return true
    }

    public static func frame(
        anchor: CGRect,
        size: CGSize,
        visibleFrame: CGRect,
        padding: CGFloat = 12,
        gap: CGFloat = 6
    ) -> CGRect {
        let bounds = visibleFrame.insetBy(dx: padding, dy: padding)
        let width = min(size.width, max(bounds.width, 0))
        let height = min(size.height, max(bounds.height, 0))

        var y = anchor.minY - gap - height
        if y < bounds.minY, anchor.maxY + gap + height <= bounds.maxY {
            y = anchor.maxY + gap
        }
        let x = clamp(anchor.minX, lower: bounds.minX, upper: bounds.maxX - width)
        y = clamp(y, lower: bounds.minY, upper: bounds.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Spotlight-style placement: horizontally centred, top edge in the upper third of the screen.
    public static func centeredFrame(size: CGSize, visibleFrame: CGRect, padding: CGFloat = 12) -> CGRect {
        let bounds = visibleFrame.insetBy(dx: padding, dy: padding)
        let width = min(size.width, max(bounds.width, 0))
        let height = min(size.height, max(bounds.height, 0))
        let x = clamp(visibleFrame.midX - width / 2, lower: bounds.minX, upper: bounds.maxX - width)
        let top = visibleFrame.maxY - visibleFrame.height * 0.22
        let y = clamp(top - height, lower: bounds.minY, upper: bounds.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    public static func sidePreviewFrame(
        panelFrame: CGRect,
        imagePixelSize: CGSize,
        visibleFrame: CGRect,
        maxImageSize: CGSize = CGSize(width: 340, height: 240),
        minWidth: CGFloat = 160,
        minImageHeight: CGFloat = 96,
        captionHeight: CGFloat = 26,
        inset: CGFloat = 8,
        padding: CGFloat = 12,
        gap: CGFloat = 8
    ) -> CGRect? {
        guard imagePixelSize.width > 0, imagePixelSize.height > 0 else { return nil }
        let bounds = visibleFrame.insetBy(dx: padding, dy: padding)
        let rightSpace = bounds.maxX - (panelFrame.maxX + gap)
        let leftSpace = (panelFrame.minX - gap) - bounds.minX
        let placeRight: Bool
        let availableWidth: CGFloat
        if rightSpace >= leftSpace {
            placeRight = true
            availableWidth = rightSpace
        } else {
            placeRight = false
            availableWidth = leftSpace
        }

        let maxPanelWidth = min(maxImageSize.width + inset * 2, availableWidth)
        let maxPanelHeight = min(maxImageSize.height + inset * 2 + captionHeight, bounds.height)
        guard maxPanelWidth >= minWidth, maxPanelHeight >= minImageHeight + inset * 2 + captionHeight else {
            return nil
        }

        let availImgW = maxPanelWidth - inset * 2
        let availImgH = maxPanelHeight - inset * 2 - captionHeight
        let scale = min(availImgW / imagePixelSize.width, availImgH / imagePixelSize.height, 1.0)
        let fittedW = max(imagePixelSize.width * scale, minWidth - inset * 2)
        let fittedH = max(imagePixelSize.height * scale, minImageHeight)
        let width = min(ceil(fittedW + inset * 2), maxPanelWidth)
        let height = min(ceil(fittedH + inset * 2 + captionHeight), maxPanelHeight)

        let x = placeRight ? panelFrame.maxX + gap : panelFrame.minX - gap - width
        let y = clamp(panelFrame.maxY - height, lower: bounds.minY, upper: bounds.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Include the row padding so the pointer may pause on either edge of the gap.
    public static func previewGap(panel: CGRect, preview: CGRect) -> CGRect {
        let left = panel.midX < preview.midX ? panel : preview
        let right = panel.midX < preview.midX ? preview : panel
        let span = panel.union(preview)
        return CGRect(x: left.maxX, y: span.minY, width: max(0, right.minX - left.maxX), height: span.height)
            .insetBy(dx: -10, dy: 0)
    }

    public static func sideTextPreviewFrame(
        panelFrame: CGRect,
        visibleFrame: CGRect,
        preferredWidth: CGFloat = 340,
        preferredHeight: CGFloat = 290,
        minWidth: CGFloat = 220,
        padding: CGFloat = 12,
        gap: CGFloat = 8
    ) -> CGRect? {
        let bounds = visibleFrame.insetBy(dx: padding, dy: padding)
        let rightSpace = bounds.maxX - (panelFrame.maxX + gap)
        let leftSpace = (panelFrame.minX - gap) - bounds.minX
        let placeRight = rightSpace >= leftSpace
        let availableWidth = placeRight ? rightSpace : leftSpace
        let width = min(preferredWidth, availableWidth)
        let height = min(preferredHeight, bounds.height)
        guard width >= minWidth, height >= 120 else { return nil }
        let x = placeRight ? panelFrame.maxX + gap : panelFrame.minX - gap - width
        let y = clamp(panelFrame.maxY - height, lower: bounds.minY, upper: bounds.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private static func clamp(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        min(max(value, lower), max(lower, upper))
    }
}
