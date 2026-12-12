import AppKit
import ApplicationServices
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
    @Published var autoPasteEnabled: Bool
    @Published var toast: Toast?
    @Published var openNonce: Int = 0
    @Published var pastePlainByDefault = false
    @Published var shortcutDisplay: String

    var onRowHover: (UUID, Bool) -> Void = { _, _ in }
    var onPaste: (ClipItem, Bool) -> Void = { _, _ in }
    var onTransformPaste: (ClipItem, ClipTransform) -> Void = { _, _ in }
    var onOpenExternal: (ClipItem) -> Void = { _ in }
    var onPasteOCR: (ClipItem) -> Void = { _ in }
    var onPasteNextQueue: () -> Void = {}
    private var appIconCache: [String: NSImage?] = [:]
    private var appNameCache: [String: String?] = [:]
    private let customThumbnailProvider: ((ClipItem) -> (image: NSImage, byteCost: Int)?)?
    private let customPreviewProvider: ((ClipItem) -> (image: NSImage, byteCost: Int)?)?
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
        autoPasteEnabled: Bool = true,
        shortcutDisplay: String = HotKeyShortcut.defaultShortcut.displayString,
        thumbnailProvider: ((ClipItem) -> NSImage?)? = nil,
        previewImageProvider: ((ClipItem) -> NSImage?)? = nil
    ) {
        self.store = store
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.autoPasteEnabled = autoPasteEnabled
        self.shortcutDisplay = shortcutDisplay
        if let thumbnailProvider {
            self.customThumbnailProvider = { item in
                thumbnailProvider(item).map { ($0, Self.estimatedByteCost(of: $0)) }
            }
        } else {
            self.customThumbnailProvider = nil
        }
        if let provider = previewImageProvider ?? thumbnailProvider {
            self.customPreviewProvider = { item in
                provider(item).map { ($0, Self.estimatedByteCost(of: $0)) }
            }
        } else {
            self.customPreviewProvider = nil
        }
        store.sourceAppName = { [weak self] in self?.sourceAppName(for: $0) }
        self.cacheCancellable = store.$items.sink { [weak self] items in
            self?.evictRemovedThumbnails(keeping: Set(items.compactMap(\.imageFilename)))
        }
    }

    var showsAccessibilityStrip: Bool { autoPasteEnabled && !isAccessibilityTrusted }

    var preferredHeight: CGFloat {
        PanelMetrics.panelHeight(
            pinned: store.filteredPinnedItems.map { ClipKindTag($0.kind) },
            recent: store.filteredRecentItems.map { ClipKindTag($0.kind) },
            showsAccessibilityStrip: showsAccessibilityStrip
        )
    }

    /// Synchronous cache lookup (never touches disk). Uses `customThumbnailProvider` when injected (e.g. previews).
    func cachedThumbnail(for item: ClipItem) -> NSImage? {
        guard let filename = item.imageFilename else { return nil }
        let key = filename as NSString
        if let cached = thumbnailCache.object(forKey: key) { return cached }
        if let customThumbnailProvider, let result = customThumbnailProvider(item) {
            thumbnailCache.setObject(result.image, forKey: key, cost: max(result.byteCost, 1))
            cachedKeys.insert(filename)
            return result.image
        }
        return nil
    }

    /// Decodes a row thumbnail off the main actor on cache miss.
    func loadThumbnail(for item: ClipItem) async -> NSImage? {
        if let cached = cachedThumbnail(for: item) { return cached }
        guard let filename = item.imageFilename else { return nil }
        let pendingBytes = store.pendingImageBytes(for: filename)
        let url = store.imageURL(for: item)
        guard pendingBytes != nil || url != nil else { return nil }

        let result: (image: NSImage, byteCost: Int)? = await Task.detached(priority: .userInitiated) {
            let target = CGSize(width: 560, height: 152)
            if let pendingBytes {
                return Self.loadRowThumbnail(from: pendingBytes, targetSize: target)
            }
            if let url {
                return Self.loadRowThumbnail(at: url, targetSize: target)
            }
            return nil
        }.value

        guard let result else { return nil }
        thumbnailCache.setObject(result.image, forKey: filename as NSString, cost: max(result.byteCost, 1))
        cachedKeys.insert(filename)
        return result.image
    }

    /// Synchronous cache lookup for the side preview popover.
    func cachedPreviewImage(for item: ClipItem) -> NSImage? {
        guard let filename = item.imageFilename else { return nil }
        let key = filename as NSString
        if let cached = previewCache.object(forKey: key) { return cached }
        if let customPreviewProvider, let result = customPreviewProvider(item) {
            previewCache.setObject(result.image, forKey: key, cost: max(result.byteCost, 1))
            cachedKeys.insert(filename)
            return result.image
        }
        return nil
    }

    /// Decodes a 900px preview off the main actor on cache miss.
    func loadPreviewImage(for item: ClipItem) async -> NSImage? {
        if let cached = cachedPreviewImage(for: item) { return cached }
        guard let filename = item.imageFilename else { return nil }
        let pendingBytes = store.pendingImageBytes(for: filename)
        let url = store.imageURL(for: item)
        guard pendingBytes != nil || url != nil else { return nil }

        let result: (image: NSImage, byteCost: Int)? = await Task.detached(priority: .userInitiated) {
            if let pendingBytes {
                return Self.loadDownsampledThumbnail(from: pendingBytes, maxPixelSize: 900)
            }
            if let url {
                return Self.loadDownsampledThumbnail(at: url, maxPixelSize: 900)
            }
            return nil
        }.value

        guard let result else { return nil }
        previewCache.setObject(result.image, forKey: filename as NSString, cost: max(result.byteCost, 1))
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

    private nonisolated static func estimatedByteCost(of image: NSImage) -> Int {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return cgImage.bytesPerRow * cgImage.height
        }
        return Int(image.size.width * 2 * image.size.height * 2 * 4)
    }

    private nonisolated static func loadRowThumbnail(at url: URL, targetSize: CGSize) -> (image: NSImage, byteCost: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return NSImage(contentsOf: url).map { ($0, estimatedByteCost(of: $0)) }
        }
        return decodeRowThumbnail(from: source, targetSize: targetSize)
            ?? NSImage(contentsOf: url).map { ($0, estimatedByteCost(of: $0)) }
    }

    private nonisolated static func loadRowThumbnail(from data: Data, targetSize: CGSize) -> (image: NSImage, byteCost: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return NSImage(data: data).map { ($0, estimatedByteCost(of: $0)) }
        }
        return decodeRowThumbnail(from: source, targetSize: targetSize)
            ?? NSImage(data: data).map { ($0, estimatedByteCost(of: $0)) }
    }

    private nonisolated static func decodeRowThumbnail(from source: CGImageSource, targetSize: CGSize) -> (image: NSImage, byteCost: Int)? {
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
            return nil
        }
        let finalCG = centerCrop(decoded, aspect: targetSize.width / targetSize.height) ?? decoded
        let cost = finalCG.bytesPerRow * finalCG.height
        let image = NSImage(cgImage: finalCG, size: NSSize(width: CGFloat(finalCG.width) / 2, height: CGFloat(finalCG.height) / 2))
        return (image, cost)
    }

    private nonisolated static func centerCrop(_ image: CGImage, aspect targetAspect: CGFloat) -> CGImage? {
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

    private nonisolated static func loadDownsampledThumbnail(at url: URL, maxPixelSize: Int) -> (image: NSImage, byteCost: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return NSImage(contentsOf: url).map { ($0, estimatedByteCost(of: $0)) }
        }
        return decodeDownsampledThumbnail(from: source, maxPixelSize: maxPixelSize)
            ?? NSImage(contentsOf: url).map { ($0, estimatedByteCost(of: $0)) }
    }

    private nonisolated static func loadDownsampledThumbnail(from data: Data, maxPixelSize: Int) -> (image: NSImage, byteCost: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return NSImage(data: data).map { ($0, estimatedByteCost(of: $0)) }
        }
        return decodeDownsampledThumbnail(from: source, maxPixelSize: maxPixelSize)
            ?? NSImage(data: data).map { ($0, estimatedByteCost(of: $0)) }
    }

    private nonisolated static func decodeDownsampledThumbnail(from source: CGImageSource, maxPixelSize: Int) -> (image: NSImage, byteCost: Int)? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let cost = cgImage.bytesPerRow * cgImage.height
        let image = NSImage(cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width) / 2, height: CGFloat(cgImage.height) / 2))
        return (image, cost)
    }

    func timeLabel(for item: ClipItem) -> String {
        item.isPinned ? "Pinned" : RelativeTime.label(for: item.lastUsedAt, now: store.currentDate)
    }

    func compactTimeLabel(for item: ClipItem) -> String {
        item.isPinned ? "Pinned" : RelativeTime.compactLabel(for: item.lastUsedAt, now: store.currentDate)
    }

    func sourceAppIcon(for bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let cached = appIconCache[bundleID] { return cached }
        if appIconCache.count > 64 { appIconCache.removeAll(keepingCapacity: true) }
        let icon: NSImage?
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let raw = NSWorkspace.shared.icon(forFile: url.path)
            raw.size = NSSize(width: 14, height: 14)
            icon = raw
        } else {
            icon = nil
        }
        appIconCache[bundleID] = icon
        return icon
    }

    func sourceAppName(for bundleID: String?) -> String? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let cached = appNameCache[bundleID] { return cached }
        if appNameCache.count > 64 { appNameCache.removeAll(keepingCapacity: true) }
        let name: String?
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            name = (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
        } else {
            name = nil
        }
        appNameCache[bundleID] = .some(name)
        return name
    }

    func paste(_ item: ClipItem, plainTextOnly: Bool) {
        store.selectedID = item.id
        onPaste(item, plainTextOnly)
    }

    func transformPaste(_ item: ClipItem, transform: ClipTransform) {
        store.selectedID = item.id
        onTransformPaste(item, transform)
    }

    func openExternal(_ item: ClipItem) {
        onOpenExternal(item)
    }

    func pasteOCR(_ item: ClipItem) {
        store.selectedID = item.id
        onPasteOCR(item)
    }

    func toggleInQueue(_ item: ClipItem) {
        store.toggleInPasteQueue(id: item.id)
    }

    func pasteNextFromQueue() {
        onPasteNextQueue()
    }

    func clearPasteQueue() {
        store.clearPasteQueue()
    }

    func togglePin(_ item: ClipItem) {
        store.togglePin(id: item.id)
        store.selectedID = item.id
    }

    func delete(_ item: ClipItem) {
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
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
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
