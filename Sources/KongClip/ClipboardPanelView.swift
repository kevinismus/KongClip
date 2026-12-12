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
            filterBar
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
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Palette.inkSecondary)
                .frame(width: 14, height: 14)
            SearchField(text: $store.searchQuery, placeholder: "Search clips, app:Safari…")
                .frame(height: 18)
            if !store.pasteQueue.isEmpty {
                Button(action: model.pasteNextFromQueue) {
                    Text("Queue \(store.pasteQueue.count)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Palette.selectedInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Palette.accent))
                }
                .buttonStyle(.plain)
                .help("Paste next queued item (⇧⌘V)")
            }
            if store.hasUnpinnedItems {
                HoverButton(title: "Clear", action: model.clearAll)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: PanelMetrics.headerHeight - 1)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1).offset(y: 1) }
        .padding(.bottom, 1)
    }

    private var filterBar: some View {
        HStack(spacing: 4) {
            ForEach(ClipFilter.allCases) { filter in
                let isSelected = store.effectiveFilter == filter
                Button {
                    store.selectFilter(filter)
                } label: {
                    Text(filter.title)
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Palette.ink : Palette.inkSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? Palette.tabSelectedFill : .clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            if !store.pasteQueue.isEmpty {
                Button("Reset", action: model.clearPasteQueue)
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.inkFaint)
                    .help("Clear paste queue")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: PanelMetrics.filterBarHeight - 1)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1).offset(y: 1) }
        .padding(.bottom, 1)
    }

    private var accessibilityStrip: some View {
        HStack(spacing: 8) {
            Text("Enable Accessibility for auto-paste")
                .font(.system(size: 11))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button(action: model.openAccessibilitySettings) {
                Text("Settings")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Palette.buttonFill))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.neutralBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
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
                VStack(spacing: 0) {
                    if pinned.isEmpty && recent.isEmpty {
                        emptyState
                    } else {
                        if !pinned.isEmpty {
                            rowGroup(pinned)
                        }
                        if !pinned.isEmpty && !recent.isEmpty {
                            Rectangle()
                                .fill(Palette.hairline)
                                .frame(height: 1)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                        }
                        if !recent.isEmpty {
                            rowGroup(recent)
                        }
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

    private func rowGroup(_ items: [ClipItem]) -> some View {
        let query = ClipSearchEngine.parseQuery(store.searchQuery).textQuery
        return LazyVStack(spacing: PanelMetrics.rowGap) {
            ForEach(items) { item in
                ClipRowView(
                    item: item,
                    query: query,
                    isSelected: store.selectedID == item.id,
                    pastePlainByDefault: model.pastePlainByDefault,
                    sourceAppIcon: model.sourceAppIcon(for: item.sourceBundleID),
                    timeLabel: model.compactTimeLabel(for: item),
                    queuePosition: store.pasteQueuePosition(of: item.id),
                    cachedThumbnail: model.cachedThumbnail(for: item),
                    loadThumbnail: { await model.loadThumbnail(for: item) },
                    onRowHover: { model.onRowHover(item.id, $0) },
                    onActivate: { plain in model.paste(item, plainTextOnly: plain) },
                    onTransform: { transform in model.transformPaste(item, transform: transform) },
                    onOpenExternal: { model.openExternal(item) },
                    onPasteOCR: { model.pasteOCR(item) },
                    onToggleQueue: { model.toggleInQueue(item) },
                    onTogglePin: { model.togglePin(item) },
                    onDelete: { model.delete(item) }
                )
                .id(item.id)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            hint("↩", "Paste")
            if let selected = store.selectedItem {
                if case .image = selected.kind {
                    hint("⌘O", "OCR")
                } else if case .url = selected.kind {
                    hint("⌘↩", "Open")
                    hint("⌘T", "Transform")
                } else {
                    hint("⌘Y", "Preview")
                    hint("⌘T", "Transform")
                }
            }
            Spacer(minLength: 0)
            Text("Tab Filter")
                .font(.system(size: 10))
                .foregroundStyle(Palette.inkFaint)
        }
        .padding(.horizontal, 10)
        .frame(height: PanelMetrics.footerHeight)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 3) {
            Text(key)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Palette.keycapFill))
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(Palette.inkFaint)
        }
    }

    private var emptyState: some View {
        let searching = !store.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty || store.activeFilter != .all
        return VStack(spacing: 4) {
            Text(searching ? "No matches" : "Clipboard is empty")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Palette.ink)
            Text(searching ? "Try another search or press Tab to switch filters." : "Copy text or screenshots, then press \(model.shortcutDisplay) anytime.")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .frame(height: PanelMetrics.emptyStateHeight)
    }

    @ViewBuilder
    private var toast: some View {
        if let toast = model.toast {
            HStack(spacing: 8) {
                Text(toast.message)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.ink)
                if toast.showsUndo {
                    Button("Undo", action: model.undoClear)
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Palette.accent)
                        .padding(.horizontal, 2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Palette.windowFallback))
            .overlay(Capsule().strokeBorder(Palette.neutralBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
            .padding(.bottom, 30)
            .transition(.opacity.combined(with: .offset(y: 8)))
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
                .foregroundStyle(isHovered ? Palette.ink : Palette.inkSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(isHovered ? Palette.rowHover : .clear))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
