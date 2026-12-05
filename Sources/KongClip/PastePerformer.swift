import AppKit
import ApplicationServices
import Carbon.HIToolbox
import KongClipCore

@MainActor
struct PastePerformer {
    let store: ClipStore
    var pasteboard: NSPasteboard = .general

    @discardableResult
    func write(_ item: ClipItem, plainTextOnly: Bool) -> Int? {
        let pbItem = NSPasteboardItem()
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
            } else if let fileURL, let png = try? Data(contentsOf: fileURL) {
                pbItem.setData(png, forType: .png)
                if let tiff = NSImage(data: png)?.tiffRepresentation {
                    pbItem.setData(tiff, forType: .tiff)
                }
            } else {
                pbItem.setString(filename, forType: .string)
            }
        }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([pbItem]) else { return nil }
        let changeCount = pasteboard.changeCount
        store.markSelfWrite(changeCount: changeCount)
        store.markUsed(id: item.id)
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
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(45)) {
            guard AXIsProcessTrusted(),
                  !app.isTerminated,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID,
                  pasteboard.changeCount == expectedChangeCount else { return }
            postCommandV(to: targetPID)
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
        up.postToPid(pid)
    }
}
