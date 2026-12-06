import AppKit
import Combine
import Darwin
import KongClipCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: ClipStore?
    private var settings: AppSettings?
    private var ocrService: OCRService?
    private var panelController: PanelController?
    private var hotKeyManager: HotKeyManager?
    private var monitor: PasteboardMonitor?
    private var menuBar: MenuBarController?
    private var settingsWindow: SettingsWindowController?
    private var expiryTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var instanceLockFD: Int32 = -1
    private var cancellables: Set<AnyCancellable> = []

    private static let hasLaunchedBeforeKey = "kongclip.hasLaunchedBefore.v1"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let persistence = HistoryPersistence()
        switch acquireInstanceLock(in: persistence) {
        case .acquired:
            break
        case .alreadyRunning:
            if let bundleID = Bundle.main.bundleIdentifier {
                let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                    .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
                others.first?.activate()
            }
            NSLog("KongClip: another instance already owns %@", persistence.storageDirectory.path)
            NSApp.terminate(nil)
            return
        case let .failed(reason):
            NSLog("KongClip: could not lock storage directory %@ (%@); exiting to prevent data corruption", persistence.storageDirectory.path, reason)
            NSApp.terminate(nil)
            return
        }

        NSApp.mainMenu = Self.makeMainMenu()

        let settings = AppSettings()
        let store = ClipStore(persistence: persistence, persistSynchronously: false)
        store.applySettings(settings.snapshot)
        store.load()
        let ocrService = OCRService { [weak store] itemID, text in
            store?.updateOCRText(text, for: itemID)
        }
        store.onImageIngested = { [weak ocrService, weak store] item, data in
            let url = store?.imageURL(for: item)
            ocrService?.enqueue(itemID: item.id, imageData: data, imageURL: url)
        }
        let panelController = PanelController(store: store, settings: settings, ocrService: ocrService)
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

        let menuBar = MenuBarController(
            store: store,
            settings: settings,
            activeShortcut: hotKeyManager.activeShortcut,
            openPanel: { [weak panelController] in panelController?.show() },
            openSettings: { [weak settingsWindow] in settingsWindow?.show() },
            pasteNextQueue: { [weak panelController] in panelController?.pasteNextFromQueue() }
        )
        hotKeyManager.onActiveShortcutChange = { [weak menuBar] shortcut in
            menuBar?.updateActiveShortcut(shortcut)
        }

        self.store = store
        self.settings = settings
        self.ocrService = ocrService
        self.panelController = panelController
        self.hotKeyManager = hotKeyManager
        self.monitor = monitor
        self.settingsWindow = settingsWindow
        self.expiryTimer = expiryTimer
        self.wakeObserver = wakeObserver
        self.menuBar = menuBar

        if !UserDefaults.standard.bool(forKey: Self.hasLaunchedBeforeKey) {
            UserDefaults.standard.set(true, forKey: Self.hasLaunchedBeforeKey)
            DispatchQueue.main.async { [weak panelController] in
                panelController?.show()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panelController?.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        expiryTimer?.invalidate()
        monitor?.stop()
        ocrService?.stop()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        store?.flushPersistence()
        if instanceLockFD >= 0 {
            _ = Darwin.close(instanceLockFD)
            instanceLockFD = -1
        }
    }

    private enum InstanceLockResult {
        case acquired
        case alreadyRunning
        case failed(String)
    }

    private func acquireInstanceLock(in persistence: HistoryPersistence) -> InstanceLockResult {
        do {
            try persistence.prepareDirectories()
        } catch {
            return .failed(error.localizedDescription)
        }
        let lockURL = persistence.storageDirectory.appendingPathComponent(".kongclip.lock")
        let fd = Darwin.open(
            lockURL.path,
            O_CREAT | O_RDWR | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK,
            mode_t(HistoryPersistence.filePermissions)
        )
        if fd >= 0 {
            instanceLockFD = fd
            return .acquired
        }
        if errno == EWOULDBLOCK {
            return .alreadyRunning
        }
        return .failed(String(cString: strerror(errno)))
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
