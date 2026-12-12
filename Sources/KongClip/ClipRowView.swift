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

func highlightedText(_ text: String, query: String) -> Text {
    guard !query.isEmpty else { return Text(verbatim: text) }
    var result = AttributedString(text)
    for range in SearchExcerpt.ranges(in: text, query: query) {
        guard let match = Range(range, in: result) else { continue }
        result[match].backgroundColor = Color(red: 1, green: 0.86, blue: 0.38)
        result[match].foregroundColor = Color.black
    }
    return Text(result)
}

struct ClipRowView: View {
    let item: ClipItem
    let query: String
    let isSelected: Bool
    var pastePlainByDefault = false
    let sourceAppIcon: NSImage?
    let timeLabel: String
    let queuePosition: Int?
    let cachedThumbnail: NSImage?
    let loadThumbnail: () async -> NSImage?
    let onRowHover: (Bool) -> Void
    let onActivate: (Bool) -> Void
    let onTransform: (ClipTransform) -> Void
    let onOpenExternal: () -> Void
    let onPasteOCR: () -> Void
    let onToggleQueue: () -> Void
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
        .onHover {
            isHovered = $0
            onRowHover($0)
        }
        .onDisappear { onRowHover(false) }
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
            if case .image = item.kind {
                Button(item.hasOCRText ? "Paste Recognized Text (OCR)" : "Extract & Paste Text (OCR)") {
                    onPasteOCR()
                }
            }
            if case .url = item.kind {
                Button("Open in Browser") { onOpenExternal() }
            } else if case .files = item.kind {
                Button("Reveal in Finder") { onOpenExternal() }
            }
            let transforms = ClipTransform.availableTransforms(for: item).filter { $0 != .ocrText }
            if !transforms.isEmpty {
                Menu("Transform & Paste") {
                    ForEach(transforms) { transform in
                        Button(transform.title) { onTransform(transform) }
                    }
                }
            }
            Divider()
            Button(queuePosition != nil ? "Remove from Paste Queue" : "Add to Paste Queue") {
                onToggleQueue()
            }
            Button(item.isPinned ? "Unpin" : "Pin") { onTogglePin() }
            Divider()
            Button("Delete", role: .destructive) { onDelete() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private var standardRow: some View {
        HStack(spacing: 7) {
            leadingBadge
            content
                .frame(maxWidth: .infinity, alignment: .leading)
            trailingAccessory
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private var leadingBadge: some View {
        if let swatch = ColorSwatch.parse(item.plainText) {
            swatchDot(swatch)
        } else if let icon = sourceAppIcon {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
        } else {
            Image(systemName: fallbackSymbol)
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(isSelected ? Palette.selectedInk.opacity(0.85) : Palette.inkFaint)
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
        }
    }

    private var fallbackSymbol: String {
        switch item.kind {
        case .text: "doc.text"
        case .url: "globe"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .files: "folder"
        case .image: "photo"
        }
    }

    @ViewBuilder
    private var trailingAccessory: some View {
        if isHovered || isSelected {
            HStack(spacing: 2) {
                if let pos = queuePosition {
                    queueBadge(pos)
                }
                RowActionButton(
                    symbol: item.isPinned ? "pin.fill" : "pin",
                    isActive: item.isPinned,
                    isRowSelected: isSelected,
                    isVisible: true,
                    overImage: false,
                    helpText: item.isPinned ? "Unpin (⌘P)" : "Pin (⌘P)",
                    accessibilityText: item.isPinned ? "Unpin item" : "Pin item",
                    action: onTogglePin
                )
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
        } else {
            HStack(spacing: 4) {
                if let pos = queuePosition {
                    queueBadge(pos)
                }
                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Palette.inkFaint)
                } else {
                    Text(timeLabel)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Palette.inkFaint)
                        .lineLimit(1)
                }
            }
        }
    }

    private func queueBadge(_ position: Int) -> some View {
        Text("#\(position)")
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(isSelected ? Palette.selectedFill : Palette.selectedInk)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(isSelected ? Palette.selectedInk : Palette.accent))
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
        .overlay(alignment: .bottomTrailing) {
            if item.hasOCRText {
                HStack(spacing: 3) {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 8.5, weight: .semibold))
                    Text("OCR")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(Color.white.opacity(0.95))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.black.opacity(0.62)))
                .padding(5)
            }
        }
        .overlay(alignment: .leading) {
            if let ocr = item.ocrText, !query.isEmpty, !SearchExcerpt.ranges(in: ocr, query: query).isEmpty {
                highlightedText(rowExcerpt(ocr), query: query)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(.black.opacity(0.76)))
                    .padding(.horizontal, 5)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isHovered || isSelected || item.isPinned || queuePosition != nil {
                HStack(spacing: 2) {
                    if let pos = queuePosition {
                        Text("#\(pos)")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Palette.accent))
                    }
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

    private func rowExcerpt(_ text: String) -> String {
        SearchExcerpt.excerpt(text, query: query, before: 9, limit: 90)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case let .text(plain, _, _):
            primaryText(query.isEmpty ? item.displayTitle : rowExcerpt(plain))
        case let .url(urlString, _):
            VStack(alignment: .leading, spacing: 1) {
                highlightedText(query.isEmpty ? urlString : rowExcerpt(urlString), query: query)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isSelected ? Palette.selectedInk : Palette.link)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    subText(query.isEmpty ? subtitle : rowExcerpt(subtitle))
                }
            }
        case let .code(snippet):
            highlightedText(query.isEmpty ? item.displayTitle : rowExcerpt(snippet), query: query)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(isSelected ? Palette.selectedInk : Palette.ink)
                .lineLimit(1)
        case .files:
            VStack(alignment: .leading, spacing: 1) {
                primaryText(query.isEmpty ? item.displayTitle : rowExcerpt(item.plainText))
                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    subText(query.isEmpty ? subtitle : rowExcerpt(subtitle))
                }
            }
        case .image:
            EmptyView()
        }
    }

    private func swatchDot(_ swatch: ColorSwatch) -> some View {
        Circle()
            .fill(Color(.sRGB, red: swatch.r, green: swatch.g, blue: swatch.b, opacity: swatch.a))
            .overlay(Circle().strokeBorder(Palette.neutralBorder, lineWidth: 1))
            .frame(width: 12, height: 12)
            .accessibilityHidden(true)
    }

    private func primaryText(_ text: String) -> some View {
        highlightedText(text, query: query)
            .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
            .foregroundStyle(isSelected ? Palette.selectedInk : Palette.ink)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func subText(_ text: String) -> some View {
        highlightedText(text, query: query)
            .font(.system(size: 10.5))
            .foregroundStyle(isSelected ? Palette.selectedInk.opacity(0.8) : Palette.inkSecondary)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}
