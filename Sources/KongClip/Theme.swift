import SwiftUI
import KongClipCore

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

enum Palette {
    static let window = Color(hex: 0xFFFFFF)
    static let surface = Color(hex: 0xF7F5F8)
    static let row = Color(hex: 0xF8F6F9)
    static let rowHover = Color(hex: 0xF1EEF4)
    static let imageFallback = Color(hex: 0xD8D8D8)
    static let ink = Color(hex: 0x333333)
    static let inkSecondary = Color(hex: 0x777777)
    static let inkFaint = Color(hex: 0xAAAAAA)
    static let inverse = Color.white
    static let hairline = Color(hex: 0xEEEEEE)
    static let neutralBorder = Color(hex: 0xDDDDDD)
    static let accentBlue = Color(hex: 0x007AFF)
    static let accentSlate = Color(hex: 0x6295B6)
}

enum PanelMetrics {
    static let width: CGFloat = 448
    static let maxHeight: CGFloat = 540
    static let windowRadius: CGFloat = 20
    static let rowRadius: CGFloat = 10
    static let headerHeight: CGFloat = 54
    static let footerHeight: CGFloat = 38
    static let accessibilityStripHeight: CGFloat = 36
    static let listPadding: CGFloat = 8
    static let childGap: CGFloat = 2
    static let rowGap: CGFloat = 4
    static let sectionLabelHeight: CGFloat = 22
    static let dividerHeight: CGFloat = 13
    static let emptyStateHeight: CGFloat = 122
    static let panelBorder: CGFloat = 1

    static func rowHeight(_ kind: ClipKindTag) -> CGFloat {
        switch kind {
        case .text: 41
        case .url: 57
        case .code: 44
        case .image: 58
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
