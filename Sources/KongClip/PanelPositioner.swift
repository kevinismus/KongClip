import AppKit
import ApplicationServices
import KongClipCore

@MainActor
enum PanelPositioner {
    static func frame(for size: CGSize, placement: PopupPlacement) -> CGRect {
        let anchor: CGRect
        switch placement {
        case .caretOrCursor: anchor = caretRect() ?? mouseAnchor()
        case .mouseCursor, .screenCenter: anchor = mouseAnchor()
        }
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return CGRect(origin: anchor.origin, size: size) }
        if placement == .screenCenter {
            return PanelGeometry.centeredFrame(size: size, visibleFrame: screen.visibleFrame)
        }
        return PanelGeometry.frame(anchor: anchor, size: size, visibleFrame: screen.visibleFrame)
    }

    private static func mouseAnchor() -> CGRect {
        let location = NSEvent.mouseLocation
        return CGRect(x: location.x, y: location.y, width: 0, height: 0)
    }

    static func caretRect() -> CGRect? {
        guard AXIsProcessTrusted(), let primary = NSScreen.screens.first else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.05)
        guard let element: AXUIElement = copyAttribute(systemWide, kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.05)
        guard let range: AXValue = copyAttribute(element, kAXSelectedTextRangeAttribute) else { return nil }

        var queryRange = range
        var cfRange = CFRange(location: 0, length: 0)
        if AXValueGetValue(range, .cfRange, &cfRange), cfRange.length > 0 {
            var collapsed = CFRange(location: cfRange.location, length: 0)
            if let collapsedValue = AXValueCreate(.cfRange, &collapsed) {
                queryRange = collapsedValue
            }
        }

        var boundsRef: CFTypeRef?
        var status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            queryRange,
            &boundsRef
        )
        if status != .success && queryRange !== range {
            status = AXUIElementCopyParameterizedAttributeValue(
                element,
                kAXBoundsForRangeParameterizedAttribute as CFString,
                range,
                &boundsRef
            )
        }
        guard status == .success,
            let boundsRef,
            CFGetTypeID(boundsRef) == AXValueGetTypeID() else { return nil }

        var quartzRect = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &quartzRect) else { return nil }

        let primaryHeight = primary.frame.height
        let appKitCaret = PanelGeometry.appKitRect(fromQuartz: quartzRect, primaryScreenHeight: primaryHeight)
        let windowFrame = focusedWindowFrame(for: element, primaryScreenHeight: primaryHeight)
        let screenFrames = NSScreen.screens.map(\.frame)
        guard PanelGeometry.isValidCaretRect(appKitCaret, screenFrames: screenFrames, windowFrame: windowFrame) else {
            return nil
        }
        return appKitCaret
    }

    private static func focusedWindowFrame(for element: AXUIElement, primaryScreenHeight: CGFloat) -> CGRect? {
        guard let window: AXUIElement = copyAttribute(element, kAXWindowAttribute),
              let posVal: AXValue = copyAttribute(window, kAXPositionAttribute),
              let sizeVal: AXValue = copyAttribute(window, kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posVal, .cgPoint, &origin),
              AXValueGetValue(sizeVal, .cgSize, &size),
              size.width > 0, size.height > 0 else { return nil }
        return PanelGeometry.appKitRect(
            fromQuartz: CGRect(origin: origin, size: size),
            primaryScreenHeight: primaryScreenHeight
        )
    }

    private static func copyAttribute<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return nil }
        return value as? T
    }
}
