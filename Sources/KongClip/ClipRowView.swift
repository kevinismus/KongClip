import AppKit
import KongClipCore
import SwiftUI

struct RowActionButton: View {
    let symbol: String
    let isActive: Bool
    let isRowSelected: Bool
    let isVisible: Bool
    let helpText: String
    let accessibilityText: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(foreground)
                .frame(width: 20, height: 20)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(background))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .onHover { isHovered = $0 }
        .help(helpText)
        .accessibilityLabel(accessibilityText)
    }

    private var foreground: Color {
        if isRowSelected { return isHovered || isActive ? Palette.selectedInk : Palette.selectedInk.opacity(0.8) }
        if isHovered { return Palette.ink }
        return isActive ? Palette.inkSecondary : Palette.inkFaint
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
    let thumbnail: NSImage?
    let onHover: (Bool) -> Void
    let onActivate: (Bool) -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    private var tag: ClipKindTag { ClipKindTag(item.kind) }

    var body: some View {
        HStack(spacing: 8) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
            if isHovered || isSelected || item.isPinned {
                HStack(spacing: 2) {
                    RowActionButton(
                        symbol: item.isPinned ? "pin.fill" : "pin",
                        isActive: item.isPinned,
                        isRowSelected: isSelected,
                        isVisible: isHovered || isSelected || item.isPinned,
                        helpText: item.isPinned ? "Unpin (⌘P)" : "Pin (⌘P)",
                        accessibilityText: item.isPinned ? "Unpin item" : "Pin item",
                        action: onTogglePin
                    )
                    if isHovered || isSelected {
                        RowActionButton(
                            symbol: "trash",
                            isActive: false,
                            isRowSelected: isSelected,
                            isVisible: true,
                            helpText: "Delete (⌘⌫)",
                            accessibilityText: "Delete item",
                            action: onDelete
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: PanelMetrics.rowHeight(tag))
        .background(RoundedRectangle(cornerRadius: PanelMetrics.rowRadius, style: .continuous).fill(rowBackground))
        .contentShape(RoundedRectangle(cornerRadius: PanelMetrics.rowRadius, style: .continuous))
        .onHover(perform: onHover)
        .onTapGesture {
            onActivate(NSEvent.modifierFlags.contains(.shift))
        }
        .contextMenu {
            Button("Paste") { onActivate(false) }
            Button("Paste as Plain Text") { onActivate(true) }
            Button(item.isPinned ? "Unpin" : "Pin") { onTogglePin() }
            Divider()
            Button("Delete", role: .destructive) { onDelete() }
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
            VStack(alignment: .leading, spacing: 1) {
                Text(urlString)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isSelected ? Palette.selectedInk : Palette.link)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    subText(subtitle)
                }
            }
        case .code:
            Text(item.displayTitle)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(isSelected ? Palette.selectedInk : Palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
        case .image:
            HStack(spacing: 9) {
                thumbnailView
                VStack(alignment: .leading, spacing: 1) {
                    primaryText(item.displayTitle)
                    if let subtitle = item.subtitle, !subtitle.isEmpty {
                        subText(subtitle)
                    }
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
        .frame(width: 38, height: 26)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(isSelected ? Palette.selectedInk.opacity(0.35) : Palette.neutralBorder, lineWidth: 1)
        )
    }

    private func primaryText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
            .foregroundStyle(isSelected ? Palette.selectedInk : Palette.ink)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func subText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5))
            .foregroundStyle(isSelected ? Palette.selectedInk.opacity(0.8) : Palette.inkSecondary)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}
