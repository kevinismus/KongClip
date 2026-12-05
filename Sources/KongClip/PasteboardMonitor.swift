import AppKit
import KongClipCore

@MainActor
final class PasteboardMonitor {
    private let store: ClipStore
    private let pasteboard: NSPasteboard
    private var timer: Timer?
    private var lastChangeCount: Int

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
    }

    isolated deinit {
        timer?.invalidate()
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

        let snapshot = readSnapshot(types: types, source: source)
        guard pasteboard.changeCount == changeCount else { return }
        store.capture(snapshot, changeCount: changeCount)
    }

    private func readSnapshot(types: [String], source: String?) -> PasteboardSnapshot {
        let typeSet = Set(types)
        let hasFileURL = typeSet.contains(NSPasteboard.PasteboardType.fileURL.rawValue)
        var imageData: Data?
        if !hasFileURL {
            imageData = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
        }
        return PasteboardSnapshot(
            types: types,
            string: pasteboard.string(forType: .string),
            rtfData: pasteboard.data(forType: .rtf),
            htmlData: pasteboard.data(forType: .html),
            imageData: imageData,
            urlTitle: pasteboard.string(forType: NSPasteboard.PasteboardType("public.url-name")),
            sourceBundleID: source
        )
    }
}
