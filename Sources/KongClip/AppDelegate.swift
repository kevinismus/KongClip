import AppKit
import Combine
import KongClipCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: ClipStore?
    private var settings: AppSettings?
    private var panelController: PanelController?
    private var hotKeyManager: HotKeyManager?
    private var monitor: PasteboardMonitor?
    private var menuBar: MenuBarController?
    private var settingsWindow: SettingsWindowController?
    private var expiryTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.makeMainMenu()

        let settings = AppSettings()
        let store = ClipStore(persistence: HistoryPersistence())
        store.applySettings(settings.snapshot)
        store.load()
        let panelController = PanelController(store: store, settings: settings)
        let hotKeyManager = HotKeyManager { [weak panelController] in panelController?.toggle() }
        var initialShortcutError: String?
        if !hotKeyManager.register(shortcut: settings.snapshot.shortcut) {
            NSLog("KongClip: failed to register %@", settings.snapshot.shortcut.displayString)
            if settings.snapshot.shortcut != .defaultShortcut,
               hotKeyManager.register(shortcut: .defaultShortcut) {
                initialShortcutError = "\(settings.snapshot.shortcut.displayString) was unavailable at launch; using \(HotKeyShortcut.defaultShortcut.displayString) for this session."
            } else {
                initialShortcutError = "\(settings.snapshot.shortcut.displayString) could not be registered."
            }
        }
        let monitor = PasteboardMonitor(store: store)
        monitor.start()

        let settingsModel = SettingsModel(
            settings: settings,
            store: store,
            services: .live(hotKeyManager: hotKeyManager, persistence: store.persistence)
        )
        settingsModel.shortcutError = initialShortcutError
        let settingsWindow = SettingsWindowController(model: settingsModel)
        panelController.openSettings = { [weak settingsWindow] in settingsWindow?.show() }

        settings.$snapshot
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak store] snapshot in store?.applySettings(snapshot) }
            .store(in: &cancellables)

        let expiryTimer = Timer(timeInterval: 3600, repeats: true) { [weak store] _ in
            MainActor.assumeIsolated { store?.pruneExpired() }
        }
        expiryTimer.tolerance = 300
        RunLoop.main.add(expiryTimer, forMode: .common)

        let wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak store] _ in
            MainActor.assumeIsolated { store?.pruneExpired() }
        }

        self.store = store
        self.settings = settings
        self.panelController = panelController
        self.hotKeyManager = hotKeyManager
        self.monitor = monitor
        self.settingsWindow = settingsWindow
        self.expiryTimer = expiryTimer
        self.wakeObserver = wakeObserver
        self.menuBar = MenuBarController(
            store: store,
            settings: settings,
            openPanel: { [weak panelController] in panelController?.show() },
            openSettings: { [weak settingsWindow] in settingsWindow?.show() }
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        expiryTimer?.invalidate()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    /// A hidden main menu so text fields in the Settings window get Cut/Copy/Paste/Select All and ⌘W closes it.
    private static func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        // No ⌘Q here: the floating panel is often key, and ⌘Q there must not quit KongClip.
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu(title: "KongClip")
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        return mainMenu
    }
}
