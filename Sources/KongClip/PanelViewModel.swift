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
    @Published var pastePlainByDefault = false

    var onPaste: (ClipItem, Bool) -> Void = { _, _ in }
    var thumbnailProvider: (ClipItem) -> (image: NSImage, byteCost: Int)?
    var previewImageProvider: (ClipItem) -> (image: NSImage, byteCost: Int)?
    private var toastTask: Task<Void, Never>?
    private let thumbnailCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 100
        cache.totalCostLimit = 16 * 1024 * 1024
        return cache
    }()
    private let previewCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 12
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()
    private var cachedKeys: Set<String> = []
    private var cacheCancellable: AnyCancellable?

    init(
        store: ClipStore,
        isAccessibilityTrusted: Bool,
        thumbnailProvider: ((ClipItem) -> NSImage?)? = nil,
        previewImageProvider: ((ClipItem) -> NSImage?)? = nil
    ) {
        self.store = store
        self.isAccessibilityTrusted = isAccessibilityTrusted
        if let thumbnailProvider {
            self.thumbnailProvider = { item in
                thumbnailProvider(item).map { ($0, Self.estimatedByteCost(of: $0)) }
            }
        } else {
            self.thumbnailProvider = { item in
                store.imageURL(for: item).flatMap { Self.loadRowThumbnail(at: $0, targetSize: CGSize(width: 560, height: 152)) }
            }
        }
        if let provider = previewImageProvider ?? thumbnailProvider {
            self.previewImageProvider = { item in
                provider(item).map { ($0, Self.estimatedByteCost(of: $0)) }
            }
        } else {
            self.previewImageProvider = { item in
                store.imageURL(for: item).flatMap { Self.loadDownsampledThumbnail(at: $0, maxPixelSize: 900) }
            }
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
        guard let result = thumbnailProvider(item) else { return nil }
        thumbnailCache.setObject(result.image, forKey: key, cost: max(result.byteCost, 1))
        cachedKeys.insert(filename)
        return result.image
    }

    func previewImage(for item: ClipItem) -> NSImage? {
        guard let filename = item.imageFilename else { return nil }
        let key = filename as NSString
        if let cached = previewCache.object(forKey: key) { return cached }
        guard let result = previewImageProvider(item) else { return nil }
        previewCache.setObject(result.image, forKey: key, cost: max(result.byteCost, 1))
        cachedKeys.insert(filename)
        return result.image
    }

    private func evictRemovedThumbnails(keeping active: Set<String>) {
        for key in cachedKeys where !active.contains(key) {
            let nsKey = key as NSString
            thumbnailCache.removeObject(forKey: nsKey)
            previewCache.removeObject(forKey: nsKey)
            cachedKeys.remove(key)
        }
    }

    private static func estimatedByteCost(of image: NSImage) -> Int {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return cgImage.bytesPerRow * cgImage.height
        }
        return Int(image.size.width * 2 * image.size.height * 2 * 4)
    }

    private static func loadRowThumbnail(at url: URL, targetSize: CGSize) -> (image: NSImage, byteCost: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return NSImage(contentsOf: url).map { ($0, estimatedByteCost(of: $0)) }
        }
        var maxEdge = Int(max(targetSize.width, targetSize.height))
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let pw = props[kCGImagePropertyPixelWidth] as? CGFloat,
           let ph = props[kCGImagePropertyPixelHeight] as? CGFloat,
           pw > 0, ph > 0 {
            let fillScale = max(targetSize.width / pw, targetSize.height / ph)
            let desiredLongest = ceil(max(pw, ph) * min(fillScale, 1.0))
            maxEdge = min(max(Int(desiredLongest), maxEdge), 2048)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return NSImage(contentsOf: url).map { ($0, estimatedByteCost(of: $0)) }
        }
        let finalCG = centerCrop(decoded, aspect: targetSize.width / targetSize.height) ?? decoded
        let cost = finalCG.bytesPerRow * finalCG.height
        let image = NSImage(cgImage: finalCG, size: NSSize(width: CGFloat(finalCG.width) / 2, height: CGFloat(finalCG.height) / 2))
        return (image, cost)
    }

    private static func centerCrop(_ image: CGImage, aspect targetAspect: CGFloat) -> CGImage? {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        guard w > 0, h > 0 else { return nil }
        let currentAspect = w / h
        if abs(currentAspect - targetAspect) < 0.05 { return image }
        let cropRect: CGRect
        if currentAspect > targetAspect {
            let newW = floor(h * targetAspect)
            cropRect = CGRect(x: floor((w - newW) / 2), y: 0, width: newW, height: h)
        } else {
            let newH = floor(w / targetAspect)
            cropRect = CGRect(x: 0, y: floor((h - newH) / 2), width: w, height: newH)
        }
        return image.cropping(to: cropRect)
    }

    private static func loadDownsampledThumbnail(at url: URL, maxPixelSize: Int) -> (image: NSImage, byteCost: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return NSImage(contentsOf: url).map { ($0, estimatedByteCost(of: $0)) }
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return NSImage(contentsOf: url).map { ($0, estimatedByteCost(of: $0)) }
        }
        let cost = cgImage.bytesPerRow * cgImage.height
        let image = NSImage(cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width) / 2, height: CGFloat(cgImage.height) / 2))
        return (image, cost)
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
