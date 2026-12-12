import CoreGraphics
import Testing
@testable import KongClipCore

struct PanelGeometryTests {
    let size = CGSize(width: 448, height: 518)
    let visible = CGRect(x: 0, y: 25, width: 1440, height: 875)

    static let anchors: [CGPoint] = [
        CGPoint(x: 720, y: 450), CGPoint(x: 0, y: 0), CGPoint(x: 1440, y: 900),
        CGPoint(x: 0, y: 900), CGPoint(x: 1440, y: 0), CGPoint(x: -500, y: 2000),
        CGPoint(x: 5000, y: -300), CGPoint(x: 1430, y: 40), CGPoint(x: 10, y: 890)
    ]

    @Test(arguments: anchors)
    func staysInsideVisibleFrame(_ point: CGPoint) {
        let frame = PanelGeometry.frame(anchor: CGRect(origin: point, size: CGSize(width: 1, height: 16)), size: size, visibleFrame: visible)
        let inner = visible.insetBy(dx: 12, dy: 12)
        #expect(inner.contains(frame))
        #expect(frame.size == size)
    }

    @Test func previewGapCoversBothSidesAndLowerRows() {
        let panel = CGRect(x: 400, y: 100, width: 320, height: 390)
        for x in [52, 728] {
            let preview = CGRect(x: x, y: 200, width: 340, height: 290)
            let gap = PanelGeometry.previewGap(panel: panel, preview: preview)
            let edge = preview.midX < panel.midX ? panel.minX : panel.maxX
            #expect(gap.contains(CGPoint(x: edge, y: 110)))
            #expect(gap.contains(CGPoint(x: edge + 4, y: 280)))
            #expect(!gap.contains(CGPoint(x: panel.midX, y: 280)))
            #expect(!gap.contains(CGPoint(x: edge, y: 550)))
        }
    }

    @Test func centeredFrameSitsInUpperThird() {
        let frame = PanelGeometry.centeredFrame(size: CGSize(width: 300, height: 320), visibleFrame: visible)
        #expect(frame.midX == visible.midX)
        #expect(frame.maxY > visible.midY)
        #expect(visible.insetBy(dx: 12, dy: 12).contains(frame))
    }

    @Test func placesBelowCaretWhenRoom() {
        let caret = CGRect(x: 300, y: 700, width: 1, height: 16)
        let frame = PanelGeometry.frame(anchor: caret, size: size, visibleFrame: visible)
        #expect(frame.maxY == caret.minY - 6)
        #expect(frame.minX == 300)
    }

    @Test func flipsAboveCaretNearBottom() {
        let caret = CGRect(x: 300, y: 100, width: 1, height: 16)
        let frame = PanelGeometry.frame(anchor: caret, size: size, visibleFrame: visible)
        #expect(frame.minY == caret.maxY + 6)
    }

    @Test func secondaryScreenWithNegativeOrigin() {
        let left = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let frame = PanelGeometry.frame(anchor: CGRect(x: -5, y: -190, width: 0, height: 0), size: size, visibleFrame: left)
        #expect(left.insetBy(dx: 12, dy: 12).contains(frame))
    }

    @Test func shrinksToTinyScreen() {
        let tiny = CGRect(x: 0, y: 0, width: 300, height: 400)
        let frame = PanelGeometry.frame(anchor: CGRect(x: 150, y: 200, width: 0, height: 0), size: size, visibleFrame: tiny)
        #expect(tiny.insetBy(dx: 12, dy: 12).contains(frame))
    }

    @Test func convertsQuartzToAppKit() {
        let rect = PanelGeometry.appKitRect(fromQuartz: CGRect(x: 100, y: 50, width: 2, height: 18), primaryScreenHeight: 900)
        #expect(rect == CGRect(x: 100, y: 832, width: 2, height: 18))
    }

    @Test func rejectsBogusCaretRects() {
        let screens = [CGRect(x: 0, y: 0, width: 1440, height: 900)]
        let window = CGRect(x: 100, y: 100, width: 800, height: 600)
        #expect(!PanelGeometry.isValidCaretRect(CGRect(x: 0, y: 862, width: 0, height: 0), screenFrames: screens, windowFrame: window))
        #expect(!PanelGeometry.isValidCaretRect(CGRect(x: 20, y: 20, width: 1, height: 16), screenFrames: screens, windowFrame: window))
        #expect(!PanelGeometry.isValidCaretRect(CGRect(x: 2000, y: 300, width: 1, height: 16), screenFrames: screens, windowFrame: nil))
        #expect(!PanelGeometry.isValidCaretRect(CGRect(x: 300, y: 300, width: 1, height: 500), screenFrames: screens, windowFrame: window))
        #expect(!PanelGeometry.isValidCaretRect(CGRect(x: 200, y: 300, width: 500, height: 20), screenFrames: screens, windowFrame: window))
        #expect(PanelGeometry.isValidCaretRect(CGRect(x: 300, y: 300, width: 1, height: 18), screenFrames: screens, windowFrame: window))
    }

    @Test func placesSidePreviewRightOrLeftAndPreservesAspect() throws {
        let panelLeft = CGRect(x: 100, y: 400, width: 300, height: 320)
        let rightFrame = try #require(PanelGeometry.sidePreviewFrame(
            panelFrame: panelLeft,
            imagePixelSize: CGSize(width: 1280, height: 800),
            visibleFrame: visible
        ))
        #expect(rightFrame.minX == panelLeft.maxX + 8)
        #expect(visible.insetBy(dx: 12, dy: 12).contains(rightFrame))

        let panelRight = CGRect(x: 1120, y: 400, width: 300, height: 320)
        let leftFrame = try #require(PanelGeometry.sidePreviewFrame(
            panelFrame: panelRight,
            imagePixelSize: CGSize(width: 1280, height: 800),
            visibleFrame: visible
        ))
        #expect(leftFrame.maxX == panelRight.minX - 8)
        #expect(visible.insetBy(dx: 12, dy: 12).contains(leftFrame))

        let tiny = CGRect(x: 0, y: 0, width: 340, height: 400)
        #expect(PanelGeometry.sidePreviewFrame(
            panelFrame: CGRect(x: 20, y: 40, width: 300, height: 320),
            imagePixelSize: CGSize(width: 1280, height: 800),
            visibleFrame: tiny
        ) == nil)
    }
}
