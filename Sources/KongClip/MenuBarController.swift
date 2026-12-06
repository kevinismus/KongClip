import AppKit
import ApplicationServices
import Combine
import KongClipCore
import ServiceManagement

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: ClipStore
    private let settings: AppSettings
    private let openPanel: () -> Void
    private let openSettings: () -> Void
    private let pasteNextQueue: () -> Void
    private var cancellables: Set<AnyCancellable> = []
    private var pauseUntilDate: Date?
    private var pauseTimer: Timer?

    private let pauseItem = NSMenuItem()
    private let queueMenuItem = NSMenuItem()
    private let accessibilityItem = NSMenuItem()
    private let loginItem = NSMenuItem()
    private let openItem = NSMenuItem()

    init(
        store: ClipStore,
        settings: AppSettings,
        activeShortcut: HotKeyShortcut?,
        openPanel: @escaping () -> Void,
        openSettings: @escaping () -> Void,
        pasteNextQueue: @escaping () -> Void = {}
    ) {
        self.store = store
        self.settings = settings
        self.openPanel = openPanel
        self.openSettings = openSettings
        self.pasteNextQueue = pasteNextQueue
        super.init()

        updateStatusIcon()

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        openItem.title = "Open Clipboard History"
        configure(openItem, action: #selector(openHistory))
        menu.addItem(openItem)
        let settingsItem = item("Settings…", action: #selector(showSettings))
        settingsItem.keyEquivalent = ","
        menu.addItem(settingsItem)
        menu.addItem(.separator())

        pauseItem.title = "Pause Capture"
        menu.addItem(pauseItem)

        queueMenuItem.title = "Paste Queue"
        menu.addItem(queueMenuItem)

        configure(accessibilityItem, action: #selector(openAccessibilitySettings))
        menu.addItem(accessibilityItem)
        configure(loginItem, action: #selector(toggleLaunchAtLogin))
        menu.addItem(loginItem)
        menu.addItem(.separator())

        menu.addItem(item("Clear Unpinned History", action: #selector(clearUnpinned)))
        menu.addItem(.separator())
        let quit = item("Quit KongClip", action: #selector(quit))
        quit.keyEquivalent = "q"
        menu.addItem(quit)

        statusItem.menu = menu
        refresh()
        updateActiveShortcut(activeShortcut)

        store.$isCapturePaused
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusIcon() }
            .store(in: &cancellables)
    }

    func updateActiveShortcut(_ shortcut: HotKeyShortcut?) {
        if let shortcut, let key = shortcut.menuKeyEquivalent {
            openItem.keyEquivalent = key
            openItem.keyEquivalentModifierMask = shortcut.modifierFlags
        } else {
            openItem.keyEquivalent = ""
            openItem.keyEquivalentModifierMask = []
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
    }

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        let symbol = store.isCapturePaused ? "clipboard" : "doc.on.clipboard"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: store.isCapturePaused ? "KongClip (Paused)" : "KongClip")
        button.image?.isTemplate = true
        button.appearsDisabled = store.isCapturePaused
    }

    private func refresh() {
        if store.isCapturePaused {
            pauseItem.submenu = nil
            if let until = pauseUntilDate, until > Date() {
                let mins = max(1, Int(ceil(until.timeIntervalSinceNow / 60)))
                pauseItem.title = "Resume Capture (Paused · \(mins)m left)"
            } else {
                pauseItem.title = "Resume Capture"
            }
            configure(pauseItem, action: #selector(resumeCapture))
        } else {
            pauseItem.title = "Pause Capture"
            pauseItem.action = nil
            pauseItem.target = nil
            let sub = NSMenu()
            sub.addItem(item("Pause for 5 Minutes", action: #selector(pause5Minutes)))
            sub.addItem(item("Pause for 15 Minutes", action: #selector(pause15Minutes)))
            sub.addItem(item("Pause Until Resumed", action: #selector(pauseIndefinitely)))
            pauseItem.submenu = sub
        }

        let queueCount = store.pasteQueue.count
        queueMenuItem.title = queueCount > 0 ? "Paste Queue (\(queueCount))" : "Paste Queue"
        let queueSub = NSMenu()
        let toggleRec = item(
            store.isQueueCaptureEnabled ? "Stop Recording Copies to Queue" : "Record New Copies to Queue",
            action: #selector(toggleQueueCapture)
        )
        toggleRec.state = store.isQueueCaptureEnabled ? .on : .off
        queueSub.addItem(toggleRec)
        let pasteNext = item("Paste Next Item (\(queueCount))", action: #selector(runPasteNextQueue))
        pasteNext.isEnabled = queueCount > 0
        queueSub.addItem(pasteNext)
        let clearQ = item("Clear Queue", action: #selector(clearQueue))
        clearQ.isEnabled = queueCount > 0 || store.isQueueCaptureEnabled
        queueSub.addItem(clearQ)
        queueMenuItem.submenu = queueSub

        let autoPasteEnabled = settings.snapshot.autoPaste
        let trusted = AXIsProcessTrusted()
        if !autoPasteEnabled {
            accessibilityItem.title = "Auto-Paste: Off (in Settings)"
            accessibilityItem.isEnabled = false
        } else if trusted {
            accessibilityItem.title = "Auto-Paste: Enabled"
            accessibilityItem.isEnabled = false
        } else {
            accessibilityItem.title = "Auto-Paste: Off — Open Accessibility Settings…"
            accessibilityItem.isEnabled = true
        }
        switch SMAppService.mainApp.status {
        case .enabled:
            loginItem.title = "Launch at Login"
            loginItem.state = .on
        case .requiresApproval:
            loginItem.title = "Launch at Login — Approve in System Settings…"
            loginItem.state = .mixed
        default:
            loginItem.title = "Launch at Login"
            loginItem.state = .off
        }
        updateStatusIcon()
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func configure(_ item: NSMenuItem, action: Selector) {
        item.action = action
        item.target = self
    }

    @objc private func openHistory() { openPanel() }

    @objc private func showSettings() { openSettings() }

    @objc private func pause5Minutes() { pause(for: 5 * 60) }

    @objc private func pause15Minutes() { pause(for: 15 * 60) }

    @objc private func pauseIndefinitely() { pause(for: nil) }

    @objc private func resumeCapture() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        pauseUntilDate = nil
        store.isCapturePaused = false
        refresh()
    }

    private func pause(for seconds: TimeInterval?) {
        pauseTimer?.invalidate()
        pauseTimer = nil
        store.isCapturePaused = true
        if let seconds {
            pauseUntilDate = Date().addingTimeInterval(seconds)
            let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.resumeCapture() }
            }
            RunLoop.main.add(timer, forMode: .common)
            pauseTimer = timer
        } else {
            pauseUntilDate = nil
        }
        refresh()
    }

    @objc private func toggleQueueCapture() {
        store.isQueueCaptureEnabled.toggle()
        refresh()
    }

    @objc private func runPasteNextQueue() {
        pasteNextQueue()
    }

    @objc private func clearQueue() {
        store.clearPasteQueue()
        refresh()
    }

    @objc private func openAccessibilitySettings() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLaunchAtLogin() {
        switch SMAppService.mainApp.status {
        case .requiresApproval:
            SMAppService.openSystemSettingsLoginItems()
            return
        case .enabled:
            do {
                try SMAppService.mainApp.unregister()
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = "Couldn’t change Launch at Login"
                alert.runModal()
            }
        default:
            do {
                try SMAppService.mainApp.register()
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = "Couldn’t change Launch at Login"
                alert.runModal()
            }
        }
        refresh()
    }

    @objc private func clearUnpinned() {
        store.clearUnpinned()
        store.dismissUndo()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
