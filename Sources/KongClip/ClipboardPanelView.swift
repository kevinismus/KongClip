import KongClipCore
import SwiftUI

struct ClipboardPanelView: View {
    @ObservedObject var model: PanelViewModel
    @ObservedObject var store: ClipStore

    init(model: PanelViewModel) {
        self.model = model
        self.store = model.store
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.showsAccessibilityStrip { accessibilityStrip }
            list
            footer
        }
        .padding(PanelMetrics.panelBorder)
        .frame(width: PanelMetrics.width)
        .frame(maxHeight: .infinity)
        .background(VisualEffectBackdrop(material: .popover, blendingMode: .behindWindow, cornerRadius: PanelMetrics.windowRadius))
        .clipShape(RoundedRectangle(cornerRadius: PanelMetrics.windowRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PanelMetrics.windowRadius, style: .continuous)
                .strokeBorder(Palette.neutralBorder, lineWidth: PanelMetrics.panelBorder)
        )
        .overlay(alignment: .bottom) { toast }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Palette.inkSecondary)
                .frame(width: 16, height: 16)
            SearchField(text: $store.searchQuery, placeholder: "Search clipboard…")
                .frame(height: 19)
            HStack(spacing: 8) {
                Text("⌃⌥V")
                    .font(.system(size: 10, weight: .medium))
                    .tracking(0.2)
                    .foregroundStyle(Palette.inkFaint)
                    .frame(height: 14)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Palette.surface))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.hairline, lineWidth: 1))
                    .help("Shortcut: Control + Option + V")
                HoverButton(title: "Clear All", action: model.clearAll)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: PanelMetrics.headerHeight - 1)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1).offset(y: 1) }
        .padding(.bottom, 1)
    }

    private var accessibilityStrip: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised")
                .font(.system(size: 11))
                .foregroundStyle(Palette.inkSecondary)
            Text("Allow Accessibility so KongClip can paste for you.")
                .font(.system(size: 11))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button(action: model.openAccessibilitySettings) {
                Text("Open Settings")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.buttonFill))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.neutralBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .frame(height: PanelMetrics.accessibilityStripHeight - 1)
        .background(Palette.stripSurface)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1).offset(y: 1) }
        .padding(.bottom, 1)
    }

    private var list: some View {
        let pinned = store.filteredPinnedItems
        let recent = store.filteredRecentItems
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: PanelMetrics.childGap) {
                    if pinned.isEmpty && recent.isEmpty {
                        emptyState
                    } else {
                        section("Pinned", items: pinned)
                        if !pinned.isEmpty && !recent.isEmpty {
                            Rectangle()
                                .fill(Palette.hairline)
                                .frame(height: 1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        }
                        section("Recent", items: recent)
                    }
                }
                .padding(PanelMetrics.listPadding)
            }
            .scrollIndicators(.automatic)
            .onChange(of: store.selectedID) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
            .onChange(of: model.openNonce) { _, _ in
                guard let id = store.selectedID else { return }
                proxy.scrollTo(id, anchor: .top)
            }
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func section(_ title: String, items: [ClipItem]) -> some View {
        if !items.isEmpty {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(Palette.inkFaint)
                .frame(height: 12)
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: PanelMetrics.rowGap) {
                ForEach(items) { item in
                    ClipRowView(
                        item: item,
                        isSelected: store.selectedID == item.id,
                        isHovered: model.hoveredID == item.id,
                        timeLabel: model.timeLabel(for: item),
                        thumbnail: model.thumbnail(for: item),
                        onHover: { hovering in
                            if hovering {
                                model.hoveredID = item.id
                            } else if model.hoveredID == item.id {
                                model.hoveredID = nil
                            }
                        },
                        onActivate: { plain in model.paste(item, plainTextOnly: plain) },
                        onTogglePin: { model.togglePin(item) }
                    )
                    .id(item.id)
                }
            }
        }
    }

    private var emptyState: some View {
        let searching = !store.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
        return VStack(spacing: 4) {
            Text(searching ? "No matching clips" : "Clipboard history is empty")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.ink)
            Text(searching ? "Try a different search term." : "Copy anything to see it here.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: PanelMetrics.emptyStateHeight)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            hint(keys: ["Enter"], label: "paste")
            separator
            hint(keys: ["Shift", "Enter"], label: "plain text")
            separator
            hint(keys: ["Esc"], label: "close")
        }
        .frame(maxWidth: .infinity)
        .frame(height: PanelMetrics.footerHeight - 1)
        .padding(.top, 1)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    private var separator: some View {
        Text("·").font(.system(size: 11)).foregroundStyle(Palette.neutralBorder)
    }

    private func hint(keys: [String], label: String) -> some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(height: 13)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Palette.surface))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.neutralBorder, lineWidth: 1))
            }
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Palette.inkSecondary)
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let toast = model.toast {
            HStack(spacing: 8) {
                Text(toast.message)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                if toast.showsUndo {
                    Button("Undo", action: model.undoClear)
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.accent)
                        .padding(.horizontal, 2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Palette.windowFallback))
            .overlay(Capsule().strokeBorder(Palette.neutralBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
            .padding(.bottom, PanelMetrics.footerHeight + 12)
            .transition(.opacity.combined(with: .offset(y: 10)))
            .accessibilityElement(children: .combine)
        }
    }
}

struct HoverButton: View {
    let title: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(Palette.ink)
                .frame(height: 14)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isHovered ? Palette.rowHover : .clear))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
