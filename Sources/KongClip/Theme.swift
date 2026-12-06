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
    static let stripSurface = Color(nsColor: .quaternaryLabelColor).opacity(0.18)
    static let row = Color.clear
    static let rowHover = Color(nsColor: .labelColor).opacity(0.06)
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
    static let keycapFill = Color(nsColor: .labelColor).opacity(0.07)
    static let tabSelectedFill = Color(nsColor: .labelColor).opacity(0.08)
}

enum PanelMetrics {
    static let width: CGFloat = 320
    static let maxHeight: CGFloat = 390
    static let windowRadius: CGFloat = 11
    static let rowRadius: CGFloat = 6
    static let headerHeight: CGFloat = 34
    static let filterBarHeight: CGFloat = 28
    static let footerHeight: CGFloat = 24
    static let accessibilityStripHeight: CGFloat = 28
    static let listPadding: CGFloat = 5
    static let rowGap: CGFloat = 1
    static let dividerHeight: CGFloat = 9
    static let emptyStateHeight: CGFloat = 80
    static let panelBorder: CGFloat = 1

    static func rowHeight(_ kind: ClipKindTag) -> CGFloat {
        switch kind {
        case .text: 30
        case .code: 30
        case .url: 40
        case .files: 40
        case .image: 86
        }
    }

    static func listHeight(pinned: [ClipKindTag], recent: [ClipKindTag]) -> CGFloat {
        guard !pinned.isEmpty || !recent.isEmpty else { return listPadding * 2 + emptyStateHeight }
        var total: CGFloat = listPadding * 2
        if !pinned.isEmpty {
            total += pinned.map(rowHeight).reduce(0, +)
            total += CGFloat(max(pinned.count - 1, 0)) * rowGap
        }
        if !pinned.isEmpty && !recent.isEmpty {
            total += dividerHeight
        }
        if !recent.isEmpty {
            total += recent.map(rowHeight).reduce(0, +)
            total += CGFloat(max(recent.count - 1, 0)) * rowGap
        }
        return total
    }

    static func panelHeight(pinned: [ClipKindTag], recent: [ClipKindTag], showsAccessibilityStrip: Bool) -> CGFloat {
        let chrome = headerHeight + filterBarHeight + footerHeight + panelBorder * 2 + (showsAccessibilityStrip ? accessibilityStripHeight : 0)
        return min(maxHeight, chrome + listHeight(pinned: pinned, recent: recent))
    }
}

enum ClipKindTag {
    case text, url, code, image, files

    init(_ kind: ClipKind) {
        switch kind {
        case .text: self = .text
        case .url: self = .url
        case .code: self = .code
        case .image: self = .image
        case .files: self = .files
        }
    }
}
