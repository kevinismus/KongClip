import CoreGraphics

public enum PanelGeometry {
    public static func appKitRect(fromQuartz rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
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

    private static func clamp(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        min(max(value, lower), max(lower, upper))
    }
}
