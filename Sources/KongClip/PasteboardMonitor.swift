import AppKit
import Darwin
import KongClipCore
import UniformTypeIdentifiers

@MainActor
final class PasteboardMonitor {
    private static let imagePasteboardTypes: [NSPasteboard.PasteboardType] = [
        .png,
        NSPasteboard.PasteboardType(UTType.jpeg.identifier),
        NSPasteboard.PasteboardType(UTType.heic.identifier),
        NSPasteboard.PasteboardType(UTType.webP.identifier),
        .tiff,
        NSPasteboard.PasteboardType(UTType.gif.identifier)
    ]
    private static let maxImageFileBytes = 40 * 1024 * 1024
    private static let maxQueuedBytes = 60 * 1024 * 1024
    private static let maxQueuedItems = 8
    private static let maxCopiedFiles = 100
    private static let fileJobFloorBytes = 2 * 1024 * 1024
    private static let offMainTextThreshold = 10_000
    private static let offMainRichThreshold = 50_000

    private struct WorkItem {
        let snapshot: PasteboardSnapshot
        let imageFileURL: URL?
        let changeCount: Int
        let capturedAt: Date
        let clearGen: Int
        let estimatedBytes: Int
        let screenImages: Bool
        let queueOrder: UInt64?
    }

    private let store: ClipStore
    private let pasteboard: NSPasteboard
    private var timer: Timer?
    private var lastChangeCount: Int
    private var pendingQueue: [WorkItem] = []
    private var queuedBytes = 0
    private var workerTask: Task<Void, Never>?

    init(store: ClipStore, pasteboard: NSPasteboard = .general) {
        self.store = store
        self.pasteboard = pasteboard
        self.lastChangeCount = pasteboard.changeCount
    }

    func start() {
        stop()
        lastChangeCount = pasteboard.changeCount
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        workerTask?.cancel()
        workerTask = nil
        for item in pendingQueue {
            if let order = item.queueOrder { store.finishPendingCopy(order: order) }
        }
        pendingQueue.removeAll()
        queuedBytes = 0
    }

    isolated deinit {
        timer?.invalidate()
        workerTask?.cancel()
    }

    private func poll() {
        let changeCount = pasteboard.changeCount
        guard changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount
        guard store.shouldCapture(changeCount: changeCount) else { return }

        guard let rawTypes = pasteboard.types else { return }
        let types = rawTypes.map(\.rawValue)
        let source = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard store.privacyFilter.allows(types: types, sourceBundleID: source) else { return }

        let capturedAt = store.currentDate
        let clearGen = store.clearGeneration
        let recordToQueue = store.isQueueCaptureEnabled
        let queueOrder: UInt64? = recordToQueue ? store.nextQueueOrder() : nil
        var (snapshot, imageFileURL) = readSnapshot(types: types, source: source)
        guard pasteboard.changeCount == changeCount else { return }

        // Strip oversized rich payloads before queueing so one huge copy cannot blow the memory budget.
        let maxRich = store.classifier.maxRichDataBytes
        if let rtf = snapshot.rtfData, rtf.count > maxRich { snapshot.rtfData = nil }
        if let html = snapshot.htmlData, html.count > maxRich { snapshot.htmlData = nil }
        if let img = snapshot.imageData, img.count > Self.maxImageFileBytes { snapshot.imageData = nil }

        let needsOffMain = snapshot.imageData != nil
            || imageFileURL != nil
            || (snapshot.string?.count ?? 0) > Self.offMainTextThreshold
            || (snapshot.rtfData?.count ?? 0) > Self.offMainRichThreshold
            || (snapshot.htmlData?.count ?? 0) > Self.offMainRichThreshold

        if needsOffMain {
            let payloadBytes = (snapshot.imageData?.count ?? 0)
                + (snapshot.string?.utf8.count ?? 0)
                + (snapshot.rtfData?.count ?? 0)
                + (snapshot.htmlData?.count ?? 0)
            let estimated = imageFileURL != nil ? max(payloadBytes, Self.fileJobFloorBytes) : payloadBytes
            guard estimated <= Self.maxQueuedBytes else { return }
            enqueueWork(WorkItem(
                snapshot: snapshot,
                imageFileURL: imageFileURL,
                changeCount: changeCount,
                capturedAt: capturedAt,
                clearGen: clearGen,
                estimatedBytes: estimated,
                screenImages: store.screenImagesBeforeSaving,
                queueOrder: queueOrder
            ))
        } else {
            guard store.privacyFilter.allows(snapshot),
                  let clip = store.classifier.classify(snapshot) else { return }
            store.ingest(
                clip,
                sourceBundleID: snapshot.sourceBundleID,
                capturedAt: capturedAt,
                enqueueInPasteQueue: recordToQueue,
                queueOrder: queueOrder
            )
        }
    }

    private func enqueueWork(_ item: WorkItem) {
        // Bound queued memory and item count by dropping oldest queued work when backlogged.
        while !pendingQueue.isEmpty && (pendingQueue.count >= Self.maxQueuedItems || queuedBytes + item.estimatedBytes > Self.maxQueuedBytes) {
            let dropped = pendingQueue.removeFirst()
            if let order = dropped.queueOrder { store.finishPendingCopy(order: order) }
            queuedBytes = max(0, queuedBytes - dropped.estimatedBytes)
        }
        if let order = item.queueOrder { store.beginPendingCopy(order: order) }
        pendingQueue.append(item)
        queuedBytes += item.estimatedBytes
        drainQueueIfNeeded()
    }

    private func drainQueueIfNeeded() {
        guard workerTask == nil, !pendingQueue.isEmpty else { return }
        let item = pendingQueue.removeFirst()
        queuedBytes = max(0, queuedBytes - item.estimatedBytes)
        let classifier = store.classifier
        let privacyFilter = store.privacyFilter
        let screenImages = item.screenImages || store.screenImagesBeforeSaving
        let maxBytes = Self.maxImageFileBytes

        workerTask = Task.detached(priority: .userInitiated) { [weak self] in
            var resolvedSnapshot = item.snapshot
            if let imageFileURL = item.imageFileURL {
                if let data = Self.readBoundedRegularFile(at: imageFileURL, maxBytes: maxBytes) {
                    resolvedSnapshot.imageData = data
                    resolvedSnapshot.imageTitle = imageFileURL.lastPathComponent
                }
            }
            let allowed = !Task.isCancelled && privacyFilter.allows(resolvedSnapshot)
            var clip = allowed ? classifier.classify(resolvedSnapshot) : nil
            if screenImages, clip?.imageData != nil {
                clip?.screenImage { OCRService.performOCR(imageData: $0, imageURL: nil) }
                if clip?.screenedText == nil { clip = nil }
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let order = item.queueOrder { self.store.finishPendingCopy(order: order) }
                self.workerTask = nil
                if !Task.isCancelled, let clip {
                    let isImage: Bool
                    if case .image = clip.kind { isImage = true } else { isImage = false }
                    if self.store.clearGeneration == item.clearGen,
                       self.store.shouldCapture(changeCount: item.changeCount),
                       self.store.privacyFilter.allows(types: resolvedSnapshot.types, sourceBundleID: resolvedSnapshot.sourceBundleID),
                       (!self.store.privacyFilter.ignoreDetectedSecrets || privacyFilter.ignoreDetectedSecrets || self.store.privacyFilter.allows(resolvedSnapshot)),
                       (!isImage || self.store.captureImages) {
                        self.store.ingest(
                            clip,
                            sourceBundleID: resolvedSnapshot.sourceBundleID,
                            capturedAt: item.capturedAt,
                            enqueueInPasteQueue: item.queueOrder != nil,
                            queueOrder: item.queueOrder
                        )
                    }
                }
                self.drainQueueIfNeeded()
            }
        }
    }

    private func readSnapshot(types: [String], source: String?) -> (PasteboardSnapshot, URL?) {
        let typeSet = Set(types)
        let hasFileURL = typeSet.contains(NSPasteboard.PasteboardType.fileURL.rawValue)
        var imageData: Data?
        var imageFileURL: URL?
        var filePaths: [String]?

        if hasFileURL {
            let copiedFiles = readFileURLsFromPasteboard()
            if store.captureImages,
               copiedFiles.count == 1,
               let single = copiedFiles.first,
               let utType = UTType(filenameExtension: single.pathExtension),
               utType.conforms(to: .image) {
                imageFileURL = single
            } else if !copiedFiles.isEmpty {
                if copiedFiles.count <= Self.maxCopiedFiles {
                    filePaths = copiedFiles.map(\.path)
                }
            } else if store.captureImages,
                      typeSet.contains(NSPasteboard.PasteboardType.png.rawValue)
                       || typeSet.contains(UTType.jpeg.identifier)
                       || typeSet.contains(UTType.heic.identifier)
                       || typeSet.contains(UTType.webP.identifier) {
                imageData = readInlineImageData(excludingTIFF: true)
            }
        } else if store.captureImages {
            imageData = readInlineImageData(excludingTIFF: false)
        }

        var text = pasteboard.string(forType: .string)
        if text == nil, typeSet.contains(NSPasteboard.PasteboardType.URL.rawValue),
           let rawURL = pasteboard.string(forType: .URL),
           ClipClassifier.webURL(from: rawURL) != nil {
            text = rawURL
        }

        let snapshot = PasteboardSnapshot(
            types: types,
            string: text,
            rtfData: pasteboard.data(forType: .rtf),
            htmlData: pasteboard.data(forType: .html),
            imageData: imageData,
            urlTitle: pasteboard.string(forType: NSPasteboard.PasteboardType("public.url-name")),
            filePaths: filePaths,
            sourceBundleID: source
        )
        return (snapshot, imageFileURL)
    }

    private func readInlineImageData(excludingTIFF: Bool) -> Data? {
        for type in Self.imagePasteboardTypes {
            if excludingTIFF && type == .tiff { continue }
            if let data = pasteboard.data(forType: type), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    private func readFileURLsFromPasteboard() -> [URL] {
        guard let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] else { return [] }
        return urls
    }

    private nonisolated static func readBoundedRegularFile(at url: URL, maxBytes: Int) -> Data? {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { _ = Darwin.close(fd) }

        var st = stat()
        guard Darwin.fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size > 0,
              st.st_size <= off_t(maxBytes) else { return nil }

        let limit = maxBytes + 1
        var data = Data()
        data.reserveCapacity(min(Int(st.st_size), maxBytes))
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while data.count < limit {
            let remaining = limit - data.count
            let toRead = min(chunk.count, remaining)
            let count = chunk.withUnsafeMutableBytes { buf in
                Darwin.read(fd, buf.baseAddress, toRead)
            }
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            data.append(chunk, count: count)
        }
        guard !data.isEmpty, data.count <= maxBytes else { return nil }
        return data
    }
}
