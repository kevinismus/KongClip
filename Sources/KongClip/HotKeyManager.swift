import Carbon.HIToolbox
import KongClipCore

@MainActor
final class HotKeyManager {
    private var controller: HotKeyRegistrationController<EventHotKeyRef>!
    private var handlerRef: EventHandlerRef?
    private var nextHotKeyID: UInt32 = 1
    private let onPress: @MainActor () -> Void

    var shortcut: HotKeyShortcut? { controller.shortcut }
    var activeShortcut: HotKeyShortcut? { controller.activeShortcut }
    var onActiveShortcutChange: (@MainActor (HotKeyShortcut?) -> Void)? {
        get { controller.onActiveShortcutChange }
        set { controller.onActiveShortcutChange = newValue }
    }

    init(onPress: @escaping @MainActor () -> Void) {
        self.onPress = onPress
        self.controller = HotKeyRegistrationController(
            register: { [weak self] shortcut in
                guard let self, self.installHandlerIfNeeded() else { return nil }
                return self.registerHotKey(shortcut)
            },
            unregister: { ref in
                UnregisterEventHotKey(ref)
            }
        )
    }

    /// Registers `shortcut` as the active global hotkey and clears any active suspension.
    @discardableResult
    func register(shortcut newShortcut: HotKeyShortcut) -> Bool {
        controller.register(shortcut: newShortcut)
    }

    /// Temporarily releases the hotkey, for example while the shortcut recorder listens for a new chord.
    func suspend() {
        controller.suspend()
    }

    @discardableResult
    func resume() -> Bool {
        controller.resume()
    }

    func unregister() {
        controller.unregister()
        if let handlerRef { RemoveEventHandler(handlerRef) }
        handlerRef = nil
    }

    private func installHandlerIfNeeded() -> Bool {
        if handlerRef != nil { return true }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated { manager.onPress() }
            return noErr
        }, 1, &eventType, userData, &handlerRef)
        return status == noErr
    }

    private func registerHotKey(_ shortcut: HotKeyShortcut) -> EventHotKeyRef? {
        let hotKeyID = EventHotKeyID(signature: OSType(0x4B43_4C50), id: nextHotKeyID)
        nextHotKeyID &+= 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        return status == noErr ? ref : nil
    }

    isolated deinit {
        unregister()
    }
}
