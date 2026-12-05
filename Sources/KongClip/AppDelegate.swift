import AppKit
import KongClipCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: ClipStore?
    private var panelController: PanelController?
    private var hotKeyManager: HotKeyManager?
    private var monitor: PasteboardMonitor?
    private var menuBar: MenuBarController?
    private var expiryTimer: Timer?
    private var wakeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store = ClipStore(persistence: HistoryPersistence())
        store.load()
        let panelController = PanelController(store: store)
        let hotKeyManager = HotKeyManager { [weak panelController] in panelController?.toggle() }
        if !hotKeyManager.register() {
            NSLog("KongClip: failed to register Control-Option-V")
        }
        let monitor = PasteboardMonitor(store: store)
        monitor.start()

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
        self.panelController = panelController
        self.hotKeyManager = hotKeyManager
        self.monitor = monitor
        self.expiryTimer = expiryTimer
        self.wakeObserver = wakeObserver
        self.menuBar = MenuBarController(store: store) { [weak panelController] in panelController?.show() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        expiryTimer?.invalidate()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }
}
