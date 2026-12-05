import AppKit
import ApplicationServices
import Carbon.HIToolbox
import KongClipCore

@MainActor
struct PastePerformer {
    let store: ClipStore
    var pasteboard: NSPasteboard = .general

    @discardableResult
    func write(_ item: ClipItem, plainTextOnly: Bool) -> Int {
        pasteboard.clearContents()
        switch item.kind {
        case let .text(plain, rtfData, htmlData):
            if !plainTextOnly {
                if let rtfData { pasteboard.setData(rtfData, forType: .rtf) }
                if let htmlData { pasteboard.setData(htmlData, forType: .html) }
            }
            pasteboard.setString(plain, forType: .string)
        case let .url(urlString, _):
            if !plainTextOnly { pasteboard.setString(urlString, forType: .URL) }
            pasteboard.setString(urlString, forType: .string)
        case let .code(snippet):
            pasteboard.setString(snippet, forType: .string)
        case let .image(filename, _, _, _, _):
            let fileURL = store.imageURL(for: item)
            if plainTextOnly {
                pasteboard.setString(fileURL?.path ?? filename, forType: .string)
            } else if let fileURL, let png = try? Data(contentsOf: fileURL) {
                pasteboard.setData(png, forType: .png)
                if let tiff = NSImage(data: png)?.tiffRepresentation {
                    pasteboard.setData(tiff, forType: .tiff)
                }
            } else {
                pasteboard.setString(filename, forType: .string)
            }
        }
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
