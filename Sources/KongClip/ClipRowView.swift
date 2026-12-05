import AppKit
import KongClipCore
import SwiftUI

struct ClipTypeIcon: View {
    let kind: ClipKindTag
    let color: Color

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: 13, weight: .regular))
            .foregroundStyle(color)
            .frame(width: 16, height: 16)
    }

    private var symbolName: String {
        switch kind {
        case .text: "text.alignleft"
        case .url: "link"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .image: "photo"
        }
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
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(foreground)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(background))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isVisible ? 1 : 0)
        .onHover { isHovered = $0 }
        .help(isPinned ? "Unpin item" : "Pin item")
        .accessibilityLabel(isPinned ? "Unpin item" : "Pin item")
    }

    private var foreground: Color {
        if isRowSelected { return isHovered || isPinned ? Palette.selectedInk : Palette.selectedInk.opacity(0.85) }
        if isHovered { return Palette.ink }
        return isPinned ? Palette.inkSecondary : Palette.inkFaint
    }

    private var background: Color {
        guard isHovered else { return .clear }
        return isRowSelected ? Palette.selectedInk.opacity(0.2) : Palette.rowHover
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
            ClipTypeIcon(kind: tag, color: isSelected ? Palette.selectedInk : Palette.inkSecondary)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Text(timeLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(isSelected ? Palette.selectedInk.opacity(0.8) : Palette.inkFaint)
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
        .padding(.horizontal, 12)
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
        if isSelected { return Palette.selectedFill }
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
                    .foregroundStyle(isSelected ? Palette.selectedInk : Palette.link)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(height: 18)
                subText(item.subtitle ?? "")
            }
        case .code:
            Text(item.displayTitle)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(isSelected ? Palette.selectedInk : Palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: 18)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isSelected ? Palette.codeSelectedFill : Palette.codeFill)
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
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(isSelected ? Palette.selectedInk.opacity(0.35) : Palette.neutralBorder, lineWidth: 1)
        )
    }

    private func primaryText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: isSelected ? .medium : .regular))
            .foregroundStyle(isSelected ? Palette.selectedInk : Palette.ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(height: 18)
    }

    private func subText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(isSelected ? Palette.selectedInk.opacity(0.82) : Palette.inkSecondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(height: 15)
    }
}
