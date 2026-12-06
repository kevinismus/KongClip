import AppKit
import ApplicationServices
import Carbon.HIToolbox
import KongClipCore

/// Provides `.tiff` on demand from PNG bytes only when the receiving app requests TIFF,
/// avoiding a synchronous 40-100 MB bitmap conversion on every image paste.
private final class LazyTIFFDataProvider: NSObject, NSPasteboardItemDataProvider {
    private let pngData: Data
    private let onFinish: () -> Void

    init(pngData: Data, onFinish: @escaping () -> Void) {
        self.pngData = pngData
        self.onFinish = onFinish
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        guard type == .tiff, let tiff = NSImage(data: pngData)?.tiffRepresentation else { return }
        item.setData(tiff, forType: .tiff)
    }

    func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {
        onFinish()
    }
}

@MainActor
struct PastePerformer {
    private static var activeTIFFProvider: LazyTIFFDataProvider?
    let store: ClipStore
    var pasteboard: NSPasteboard = .general

    @discardableResult
    func write(_ item: ClipItem, plainTextOnly: Bool) -> Int? {
        if case let .files(paths) = item.kind {
            let existingURLs = paths
                .map { URL(fileURLWithPath: $0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
            if !plainTextOnly, !existingURLs.isEmpty {
                pasteboard.clearContents()
                Self.activeTIFFProvider = nil
                guard pasteboard.writeObjects(existingURLs as [NSURL]) else { return nil }
                let changeCount = pasteboard.changeCount
                store.markSelfWrite(changeCount: changeCount)
                store.markUsed(id: item.id)
                return changeCount
            }
            return writeTransformed(paths.joined(separator: "\n"), itemID: item.id)
        }

        let pbItem = NSPasteboardItem()
        var pendingProvider: LazyTIFFDataProvider?

        switch item.kind {
        case let .text(plain, rtfData, htmlData):
            if !plainTextOnly {
                if let rtfData { pbItem.setData(rtfData, forType: .rtf) }
                if let htmlData { pbItem.setData(htmlData, forType: .html) }
            }
            pbItem.setString(plain, forType: .string)
        case let .url(urlString, _):
            if !plainTextOnly { pbItem.setString(urlString, forType: .URL) }
            pbItem.setString(urlString, forType: .string)
        case let .code(snippet):
            pbItem.setString(snippet, forType: .string)
        case let .image(filename, _, _, _, _):
            let fileURL = store.imageURL(for: item)
            if plainTextOnly {
                pbItem.setString(fileURL?.path ?? filename, forType: .string)
            } else if let png = store.pendingImageBytes(for: filename) ?? fileURL.flatMap({ try? Data(contentsOf: $0) }) {
                pbItem.setData(png, forType: .png)
                let provider = LazyTIFFDataProvider(pngData: png) {
                    Task { @MainActor in PastePerformer.activeTIFFProvider = nil }
                }
                pbItem.setDataProvider(provider, forTypes: [.tiff])
                pendingProvider = provider
            } else {
                // Fail cleanly before clearing the user's current clipboard.
                return nil
            }
        case .files:
            return nil
        }

        pasteboard.clearContents()
        Self.activeTIFFProvider = pendingProvider
        guard pasteboard.writeObjects([pbItem]) else {
            Self.activeTIFFProvider = nil
            return nil
        }
        let changeCount = pasteboard.changeCount
        store.markSelfWrite(changeCount: changeCount)
        store.markUsed(id: item.id)
        return changeCount
    }

    @discardableResult
    func writeTransformed(_ text: String, itemID: UUID) -> Int? {
        let pbItem = NSPasteboardItem()
        pbItem.setString(text, forType: .string)
        pasteboard.clearContents()
        Self.activeTIFFProvider = nil
        guard pasteboard.writeObjects([pbItem]) else { return nil }
        let changeCount = pasteboard.changeCount
        store.markSelfWrite(changeCount: changeCount)
        store.markUsed(id: itemID)
        return changeCount
    }

    static func activateAndPaste(
        into app: NSRunningApplication?,
        expectedChangeCount: Int,
        pasteboard: NSPasteboard = .general
    ) {
        guard let app, !app.isTerminated else { return }
        let targetPID = app.processIdentifier
        app.activate(options: [])
        guard AXIsProcessTrusted() else { return }
        let deadline = Date().addingTimeInterval(0.30)
        attemptPaste(into: app, targetPID: targetPID, expectedChangeCount: expectedChangeCount, pasteboard: pasteboard, deadline: deadline)
    }

    private static func attemptPaste(
        into app: NSRunningApplication,
        targetPID: pid_t,
        expectedChangeCount: Int,
        pasteboard: NSPasteboard,
        deadline: Date
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(25)) {
            guard AXIsProcessTrusted(),
                  !app.isTerminated,
                  pasteboard.changeCount == expectedChangeCount else { return }
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID {
                postCommandV(to: targetPID)
            } else if Date() < deadline {
                attemptPaste(
                    into: app,
                    targetPID: targetPID,
                    expectedChangeCount: expectedChangeCount,
                    pasteboard: pasteboard,
                    deadline: deadline
                )
            }
        }
    }

    private static func postCommandV(to pid: pid_t) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyCode = CGKeyCode(kVK_ANSI_V)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(8)) {
            up.postToPid(pid)
        }
    }
}
