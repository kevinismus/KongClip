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

    private let store: ClipStore
    private let pasteboard: NSPasteboard
    private var timer: Timer?
    private var lastChangeCount: Int
    private var inFlightTasks: [UUID: Task<Void, Never>] = [:]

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
        for task in inFlightTasks.values { task.cancel() }
        inFlightTasks.removeAll()
    }

    isolated deinit {
        timer?.invalidate()
        for task in inFlightTasks.values { task.cancel() }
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
        let (snapshot, imageFileURL) = readSnapshot(types: types, source: source)
        guard pasteboard.changeCount == changeCount else { return }

        if snapshot.imageData != nil || imageFileURL != nil {
            let classifier = store.classifier
            let store = self.store
            let taskID = UUID()
            let maxBytes = Self.maxImageFileBytes
            inFlightTasks[taskID] = Task.detached(priority: .userInitiated) { [weak self] in
                var resolvedSnapshot = snapshot
                if let imageFileURL {
                    if let data = Self.readBoundedRegularFile(at: imageFileURL, maxBytes: maxBytes) {
                        resolvedSnapshot.imageData = data
                        resolvedSnapshot.imageTitle = imageFileURL.lastPathComponent
                    }
                }
                guard !Task.isCancelled, let clip = classifier.classify(resolvedSnapshot) else {
                    await MainActor.run { _ = self?.inFlightTasks.removeValue(forKey: taskID) }
                    return
                }
                await MainActor.run {
                    _ = self?.inFlightTasks.removeValue(forKey: taskID)
                    let isImage: Bool
                    if case .image = clip.kind { isImage = true } else { isImage = false }
                    guard !Task.isCancelled,
                          store.clearGeneration == clearGen,
                          store.shouldCapture(changeCount: changeCount),
                          store.privacyFilter.allows(resolvedSnapshot),
                          (!isImage || store.captureImages) else { return }
                    store.ingest(clip, sourceBundleID: resolvedSnapshot.sourceBundleID, capturedAt: capturedAt)
                }
            }
        } else {
            store.capture(snapshot, changeCount: changeCount)
        }
    }

    private func readSnapshot(types: [String], source: String?) -> (PasteboardSnapshot, URL?) {
        let typeSet = Set(types)
        let hasFileURL = typeSet.contains(NSPasteboard.PasteboardType.fileURL.rawValue)
        var imageData: Data?
        var imageFileURL: URL?

        if store.captureImages {
            if hasFileURL {
                imageFileURL = readImageFileURLFromPasteboard()
                if imageFileURL == nil,
                   typeSet.contains(NSPasteboard.PasteboardType.png.rawValue)
                    || typeSet.contains(UTType.jpeg.identifier)
                    || typeSet.contains(UTType.heic.identifier)
                    || typeSet.contains(UTType.webP.identifier) {
                    imageData = readInlineImageData(excludingTIFF: true)
                }
            } else {
                imageData = readInlineImageData(excludingTIFF: false)
            }
        }

        let snapshot = PasteboardSnapshot(
            types: types,
            string: pasteboard.string(forType: .string),
            rtfData: pasteboard.data(forType: .rtf),
            htmlData: pasteboard.data(forType: .html),
            imageData: imageData,
            urlTitle: pasteboard.string(forType: NSPasteboard.PasteboardType("public.url-name")),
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

    private func readImageFileURLFromPasteboard() -> URL? {
        guard let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL],
            urls.count == 1,
            let url = urls.first,
            let utType = UTType(filenameExtension: url.pathExtension),
            utType.conforms(to: .image) else { return nil }
        return url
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
