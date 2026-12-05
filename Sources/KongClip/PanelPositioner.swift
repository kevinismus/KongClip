import AppKit
import ApplicationServices
import KongClipCore

@MainActor
enum PanelPositioner {
    static func frame(for size: CGSize) -> CGRect {
        let anchor = caretRect() ?? mouseAnchor()
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return CGRect(origin: anchor.origin, size: size) }
        return PanelGeometry.frame(anchor: anchor, size: size, visibleFrame: screen.visibleFrame)
    }

    private static func mouseAnchor() -> CGRect {
        let location = NSEvent.mouseLocation
        return CGRect(x: location.x, y: location.y, width: 0, height: 0)
    }

    static func caretRect() -> CGRect? {
        guard AXIsProcessTrusted() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        guard let element: AXUIElement = copyAttribute(systemWide, kAXFocusedUIElementAttribute),
              let range: AXValue = copyAttribute(element, kAXSelectedTextRangeAttribute) else { return nil }

        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            range,
            &boundsRef
        ) == .success,
            let boundsRef,
            CFGetTypeID(boundsRef) == AXValueGetTypeID() else { return nil }

        var quartzRect = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &quartzRect),
              quartzRect.origin != .zero || quartzRect.size != .zero,
              let primary = NSScreen.screens.first else { return nil }
        return PanelGeometry.appKitRect(fromQuartz: quartzRect, primaryScreenHeight: primary.frame.height)
    }

    private static func copyAttribute<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return nil }
        return value as? T
    }
}
