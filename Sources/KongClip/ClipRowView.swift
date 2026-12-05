import AppKit
import KongClipCore
import SwiftUI

struct TextLinesIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = rect.width / 24
        var path = Path()
        for (y, endX) in [(7.0, 20.0), (12.0, 16.0), (17.0, 12.0)] {
            path.move(to: CGPoint(x: rect.minX + 4 * scale, y: rect.minY + y * scale))
            path.addLine(to: CGPoint(x: rect.minX + endX * scale, y: rect.minY + y * scale))
        }
        return path
    }
}

struct CodeBracketsIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = rect.width / 24
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
        }
        var path = Path()
        path.addLines([point(16, 18), point(22, 12), point(16, 6)])
        path.addLines([point(8, 6), point(2, 12), point(8, 18)])
        return path
    }
}

struct ClipTypeIcon: View {
    let kind: ClipKindTag
    let color: Color

    var body: some View {
        Group {
            switch kind {
            case .text:
                TextLinesIcon()
                    .stroke(color, style: StrokeStyle(lineWidth: 1.75 * 16 / 24, lineCap: .round))
            case .url:
                symbol("link")
            case .code:
                CodeBracketsIcon()
                    .stroke(color, style: StrokeStyle(lineWidth: 1.75 * 16 / 24, lineCap: .round, lineJoin: .round))
            case .image:
                symbol("photo")
            }
        }
        .frame(width: 16, height: 16)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 13, weight: .regular))
            .foregroundStyle(color)
    }
}

struct PinButton: View {
    let isPinned: Bool
    let isRowSelected: Bool
    let isVisible: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "pin")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(foreground)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(background))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isVisible ? 1 : 0)
        .onHover { isHovered = $0 }
        .help(isPinned ? "Unpin item" : "Pin item")
        .accessibilityLabel(isPinned ? "Unpin item" : "Pin item")
    }

    private var foreground: Color {
        if isRowSelected { return isHovered || isPinned ? Palette.inverse : Palette.inverse.opacity(0.85) }
        if isHovered { return Palette.ink }
        return isPinned ? Palette.inkSecondary : Palette.inkFaint
    }

    private var background: Color {
        guard isHovered else { return .clear }
        return isRowSelected ? Color.white.opacity(0.2) : Color.black.opacity(0.06)
    }
}

struct ClipRowView: View {
    let item: ClipItem
    let isSelected: Bool
    let isHovered: Bool
    let timeLabel: String
    let thumbnail: NSImage?
    let onHover: (Bool) -> Void
    let onActivate: (Bool) -> Void
    let onTogglePin: () -> Void

    private var tag: ClipKindTag { ClipKindTag(item.kind) }

    var body: some View {
        HStack(spacing: 10) {
            ClipTypeIcon(kind: tag, color: isSelected ? Palette.inverse : Palette.inkSecondary)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Text(timeLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(isSelected ? Palette.inverse.opacity(0.8) : Palette.inkFaint)
                    .lineLimit(1)
                    .fixedSize()
                PinButton(
                    isPinned: item.isPinned,
                    isRowSelected: isSelected,
                    isVisible: isHovered || isSelected || item.isPinned,
                    action: onTogglePin
                )
            }
            .padding(.leading, 4)
        }
        .padding(.horizontal, 13)
        .frame(height: PanelMetrics.rowHeight(tag))
        .background(RoundedRectangle(cornerRadius: PanelMetrics.rowRadius, style: .continuous).fill(rowBackground))
        .contentShape(RoundedRectangle(cornerRadius: PanelMetrics.rowRadius, style: .continuous))
        .onHover(perform: onHover)
        .onTapGesture {
            onActivate(NSEvent.modifierFlags.contains(.shift))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private var rowBackground: Color {
        if isSelected { return Palette.accentBlue }
        return isHovered ? Palette.rowHover : Palette.row
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .text:
            primaryText(item.displayTitle)
        case let .url(urlString, _):
            VStack(alignment: .leading, spacing: 2) {
                Text(urlString)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? Palette.inverse : Palette.accentSlate)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(height: 18)
                subText(item.subtitle ?? "")
            }
        case .code:
            Text(item.displayTitle)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(isSelected ? Palette.inverse : Palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: 18)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(isSelected ? Color.white.opacity(0.18) : Color.black.opacity(0.04))
                )
        case .image:
            HStack(spacing: 10) {
                thumbnailView
                VStack(alignment: .leading, spacing: 2) {
                    primaryText(item.displayTitle)
                    subText(item.subtitle ?? "")
                }
            }
        }
    }

    private var thumbnailView: some View {
        ZStack {
            Palette.imageFallback
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            }
        }
        .frame(width: 56, height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(isSelected ? Color.white.opacity(0.35) : Palette.neutralBorder, lineWidth: 1)
        )
    }

    private func primaryText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13.5, weight: isSelected ? .medium : .regular))
            .foregroundStyle(isSelected ? Palette.inverse : Palette.ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(height: 19)
    }

    private func subText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(isSelected ? Palette.inverse.opacity(0.82) : Palette.inkSecondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(height: 15)
    }
}
