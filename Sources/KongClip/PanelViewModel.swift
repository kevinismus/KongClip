import AppKit
import KongClipCore
import Combine
import ImageIO
import SwiftUI

@MainActor
final class PanelViewModel: ObservableObject {
    struct Toast: Equatable {
        var message: String
        var showsUndo: Bool
    }

    let store: ClipStore
    @Published var isAccessibilityTrusted: Bool
    @Published var toast: Toast?
    @Published var hoveredID: UUID?
    @Published var openNonce: Int = 0

    var onPaste: (ClipItem, Bool) -> Void = { _, _ in }
    var thumbnailProvider: (ClipItem) -> NSImage?
    private var toastTask: Task<Void, Never>?
    private let thumbnailCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()
    private var cachedKeys: Set<String> = []
    private var cacheCancellable: AnyCancellable?

    init(store: ClipStore, isAccessibilityTrusted: Bool, thumbnailProvider: ((ClipItem) -> NSImage?)? = nil) {
        self.store = store
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.thumbnailProvider = thumbnailProvider ?? { item in
            store.imageURL(for: item).flatMap { Self.loadDownsampledThumbnail(at: $0, maxPixelSize: 112) }
        }
        self.cacheCancellable = store.$items.sink { [weak self] items in
            self?.evictRemovedThumbnails(keeping: Set(items.compactMap(\.imageFilename)))
        }
    }

    var showsAccessibilityStrip: Bool { !isAccessibilityTrusted }

    var preferredHeight: CGFloat {
        PanelMetrics.panelHeight(
            pinned: store.filteredPinnedItems.map { ClipKindTag($0.kind) },
            recent: store.filteredRecentItems.map { ClipKindTag($0.kind) },
            showsAccessibilityStrip: showsAccessibilityStrip
        )
    }

    func thumbnail(for item: ClipItem) -> NSImage? {
        guard let filename = item.imageFilename else { return nil }
        let key = filename as NSString
        if let cached = thumbnailCache.object(forKey: key) { return cached }
        guard let image = thumbnailProvider(item) else { return nil }
        let cost = Int(image.size.width * image.size.height * 4)
        thumbnailCache.setObject(image, forKey: key, cost: max(cost, 1))
        cachedKeys.insert(filename)
        return image
    }

    private func evictRemovedThumbnails(keeping active: Set<String>) {
        for key in cachedKeys where !active.contains(key) {
            thumbnailCache.removeObject(forKey: key as NSString)
            cachedKeys.remove(key)
        }
    }

    private static func loadDownsampledThumbnail(at url: URL, maxPixelSize: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return NSImage(contentsOf: url)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return NSImage(contentsOf: url)
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width / 2, height: cgImage.height / 2))
    }

    func timeLabel(for item: ClipItem) -> String {
        item.isPinned ? "Pinned" : RelativeTime.label(for: item.lastUsedAt, now: store.currentDate)
    }

    func paste(_ item: ClipItem, plainTextOnly: Bool) {
        store.selectedID = item.id
        onPaste(item, plainTextOnly)
    }

    func togglePin(_ item: ClipItem) {
        store.togglePin(id: item.id)
        store.selectedID = item.id
    }

    func delete(_ item: ClipItem) {
        if hoveredID == item.id { hoveredID = nil }
        store.delete(id: item.id)
    }

    func clearAll() {
        if store.clearUnpinned() {
            showToast(Toast(message: "Cleared recent history", showsUndo: true), duration: .seconds(4))
        } else {
            showToast(Toast(message: "No recent items to clear", showsUndo: false), duration: .milliseconds(1800))
        }
    }

    func undoClear() {
        store.undoClear()
        toastTask?.cancel()
        toast = nil
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
        store.dismissUndo()
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    func showToast(_ toast: Toast, duration: Duration) {
        toastTask?.cancel()
        self.toast = toast
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.dismissToast()
        }
    }
}
