import AppKit
import KongClipCore
import SwiftUI

struct RowActionButton: View {
    let symbol: String
    let isActive: Bool
    let isRowSelected: Bool
    let isVisible: Bool
    let overImage: Bool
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
        if overImage { return isHovered || isActive ? Color.white : Color.white.opacity(0.88) }
        if isRowSelected { return isHovered || isActive ? Palette.selectedInk : Palette.selectedInk.opacity(0.8) }
        if isHovered { return Palette.ink }
        return isActive ? Palette.inkSecondary : Palette.inkFaint
    }

    private var background: Color {
        guard isHovered else { return .clear }
        if overImage { return Color.white.opacity(0.22) }
        return isRowSelected ? Palette.selectedInk.opacity(0.2) : Palette.rowHover
    }
}

struct ClipRowView: View {
    let item: ClipItem
    let isSelected: Bool
    var pastePlainByDefault = false
    let cachedThumbnail: NSImage?
    let loadThumbnail: () async -> NSImage?
    let onActivate: (Bool) -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var loadedThumbnail: NSImage?

    private var tag: ClipKindTag { ClipKindTag(item.kind) }
    private var thumbnail: NSImage? { cachedThumbnail ?? loadedThumbnail }

    var body: some View {
        Group {
            if case let .image(_, width, height, _, _) = item.kind {
                imageRow(width: width, height: height)
            } else {
                standardRow
            }
        }
        .frame(height: PanelMetrics.rowHeight(tag))
        .background(RoundedRectangle(cornerRadius: PanelMetrics.rowRadius, style: .continuous).fill(rowBackground))
        .contentShape(RoundedRectangle(cornerRadius: PanelMetrics.rowRadius, style: .continuous))
        .onHover { isHovered = $0 }
        .onTapGesture {
            onActivate(NSEvent.modifierFlags.contains(.shift) != pastePlainByDefault)
        }
        .task(id: item.imageFilename) {
            guard item.imageFilename != nil else {
                loadedThumbnail = nil
                return
            }
            if cachedThumbnail != nil { return }
            loadedThumbnail = await loadThumbnail()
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

    private var standardRow: some View {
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
                        overImage: false,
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
                            overImage: false,
                            helpText: "Delete (⌘⌫)",
                            accessibilityText: "Delete item",
                            action: onDelete
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 8)
    }

    private func imageRow(width: Int, height: Int) -> some View {
        ZStack {
            Palette.imageFallback
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 76)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Palette.neutralBorder, lineWidth: 1)
        )
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 4) {
                Text(verbatim: "\(width) × \(height)")
                if isSelected {
                    Image(systemName: "return")
                        .font(.system(size: 8.5, weight: .semibold))
                }
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(isSelected ? Palette.selectedInk : Color.white.opacity(0.92))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(isSelected ? Palette.selectedFill : Color.black.opacity(0.58)))
            .padding(5)
        }
        .overlay(alignment: .topTrailing) {
            if isHovered || isSelected || item.isPinned {
                HStack(spacing: 1) {
                    RowActionButton(
                        symbol: item.isPinned ? "pin.fill" : "pin",
                        isActive: item.isPinned,
                        isRowSelected: isSelected,
                        isVisible: true,
                        overImage: true,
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
                            overImage: true,
                            helpText: "Delete (⌘⌫)",
                            accessibilityText: "Delete item",
                            action: onDelete
                        )
                    }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.58)))
                .padding(5)
            }
        }
        .padding(.horizontal, 5)
    }

    private var rowBackground: Color {
        if case .image = item.kind {
            return (isSelected || isHovered) ? Palette.rowHover : Palette.row
        }
        if isSelected { return Palette.selectedFill }
        return isHovered ? Palette.rowHover : Palette.row
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case let .text(plain, _, _):
            HStack(spacing: 6) {
                if let swatch = ColorSwatch.parse(plain) { swatchDot(swatch) }
                primaryText(item.displayTitle)
            }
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
        case let .code(snippet):
            HStack(spacing: 6) {
                if let swatch = ColorSwatch.parse(snippet) { swatchDot(swatch) }
                codeText
            }
        case .image:
            EmptyView()
        }
    }

    private var codeText: some View {
        Text(item.displayTitle)
            .font(.system(size: 11.5, design: .monospaced))
            .foregroundStyle(isSelected ? Palette.selectedInk : Palette.ink)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func swatchDot(_ swatch: ColorSwatch) -> some View {
        Circle()
            .fill(Color(.sRGB, red: swatch.r, green: swatch.g, blue: swatch.b, opacity: swatch.a))
            .overlay(Circle().strokeBorder(Palette.neutralBorder, lineWidth: 1))
            .frame(width: 11, height: 11)
            .accessibilityHidden(true)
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
