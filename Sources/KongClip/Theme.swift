import AppKit
import KongClipCore
import SwiftUI

struct VisualEffectBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var cornerRadius: CGFloat = PanelMetrics.windowRadius

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = true
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = true
        view.layer?.cornerRadius = cornerRadius
    }
}

enum Palette {
    static let windowFallback = Color(nsColor: .windowBackgroundColor)
    static let surface = Color(nsColor: .controlBackgroundColor).opacity(0.65)
    static let stripSurface = Color(nsColor: .quaternaryLabelColor).opacity(0.18)
    static let row = Color.clear
    static let rowHover = Color(nsColor: .labelColor).opacity(0.06)
    static let codeFill = Color(nsColor: .labelColor).opacity(0.06)
    static let codeSelectedFill = Color(nsColor: .alternateSelectedControlTextColor).opacity(0.18)
    static let imageFallback = Color(nsColor: .quaternaryLabelColor).opacity(0.35)
    static let ink = Color(nsColor: .labelColor)
    static let inkSecondary = Color(nsColor: .secondaryLabelColor)
    static let inkFaint = Color(nsColor: .tertiaryLabelColor)
    static let selectedFill = Color(nsColor: .selectedContentBackgroundColor)
    static let selectedInk = Color(nsColor: .alternateSelectedControlTextColor)
    static let link = Color(nsColor: .linkColor)
    static let hairline = Color(nsColor: .separatorColor)
    static let neutralBorder = Color(nsColor: .separatorColor)
    static let buttonFill = Color(nsColor: .controlColor)
    static let accent = Color.accentColor
}

enum PanelMetrics {
    static let width: CGFloat = 448
    static let maxHeight: CGFloat = 540
    static let windowRadius: CGFloat = 16
    static let rowRadius: CGFloat = 8
    static let headerHeight: CGFloat = 52
    static let footerHeight: CGFloat = 36
    static let accessibilityStripHeight: CGFloat = 36
    static let listPadding: CGFloat = 8
    static let childGap: CGFloat = 2
    static let rowGap: CGFloat = 2
    static let sectionLabelHeight: CGFloat = 22
    static let dividerHeight: CGFloat = 13
    static let emptyStateHeight: CGFloat = 122
    static let panelBorder: CGFloat = 1

    static func rowHeight(_ kind: ClipKindTag) -> CGFloat {
        switch kind {
        case .text: 40
        case .url: 54
        case .code: 42
        case .image: 56
        }
    }

    static func listHeight(pinned: [ClipKindTag], recent: [ClipKindTag]) -> CGFloat {
        guard !pinned.isEmpty || !recent.isEmpty else { return listPadding * 2 + emptyStateHeight }
        var blocks: [CGFloat] = []
        var gaps: CGFloat = 0
        func appendSection(_ rows: [ClipKindTag]) {
            guard !rows.isEmpty else { return }
            blocks.append(sectionLabelHeight)
            blocks.append(contentsOf: rows.map(rowHeight))
            gaps += CGFloat(rows.count - 1) * (rowGap - childGap)
        }
        appendSection(pinned)
        if !pinned.isEmpty && !recent.isEmpty { blocks.append(dividerHeight) }
        appendSection(recent)
        gaps += CGFloat(blocks.count - 1) * childGap
        return listPadding * 2 + blocks.reduce(0, +) + gaps
    }

    static func panelHeight(pinned: [ClipKindTag], recent: [ClipKindTag], showsAccessibilityStrip: Bool) -> CGFloat {
        let chrome = headerHeight + footerHeight + panelBorder * 2 + (showsAccessibilityStrip ? accessibilityStripHeight : 0)
        return min(maxHeight, chrome + listHeight(pinned: pinned, recent: recent))
    }
}

enum ClipKindTag {
    case text, url, code, image

    init(_ kind: ClipKind) {
        switch kind {
        case .text: self = .text
        case .url: self = .url
        case .code: self = .code
        case .image: self = .image
        }
    }
}
