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
    private var cancellables: Set<AnyCancellable> = []

    private let pauseItem = NSMenuItem()
    private let accessibilityItem = NSMenuItem()
    private let loginItem = NSMenuItem()
    private let openItem = NSMenuItem()

    init(
        store: ClipStore,
        settings: AppSettings,
        activeShortcut: HotKeyShortcut?,
        openPanel: @escaping () -> Void,
        openSettings: @escaping () -> Void
    ) {
        self.store = store
        self.settings = settings
        self.openPanel = openPanel
        self.openSettings = openSettings
        super.init()

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "KongClip")
            button.image?.isTemplate = true
        }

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

        configure(pauseItem, action: #selector(togglePause))
        menu.addItem(pauseItem)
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

    private func refresh() {
        pauseItem.title = store.isCapturePaused ? "Resume Capture" : "Pause Capture"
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

    @objc private func togglePause() {
        store.isCapturePaused.toggle()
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
