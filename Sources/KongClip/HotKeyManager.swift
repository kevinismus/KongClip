import Carbon.HIToolbox
import KongClipCore

@MainActor
final class HotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var nextHotKeyID: UInt32 = 1
    private let onPress: @MainActor () -> Void
    private(set) var shortcut: HotKeyShortcut?
    private var isSuspended = false

    init(onPress: @escaping @MainActor () -> Void) {
        self.onPress = onPress
    }

    /// Registers `shortcut` as the global hotkey. On failure the previous registration stays active.
    @discardableResult
    func register(shortcut newShortcut: HotKeyShortcut) -> Bool {
        guard newShortcut.isValid else { return false }
        if newShortcut == shortcut, hotKeyRef != nil || isSuspended { return true }
        guard installHandlerIfNeeded() else { return false }
        if isSuspended {
            guard let ref = registerHotKey(newShortcut) else { return false }
            UnregisterEventHotKey(ref)
            shortcut = newShortcut
            return true
        }
        guard let newRef = registerHotKey(newShortcut) else { return false }
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = newRef
        shortcut = newShortcut
        return true
    }

    /// Temporarily releases the hotkey, for example while the shortcut recorder listens for a new chord.
    func suspend() {
        guard !isSuspended else { return }
        isSuspended = true
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
    }

    @discardableResult
    func resume() -> Bool {
        guard isSuspended else { return hotKeyRef != nil }
        isSuspended = false
        guard let shortcut else { return true }
        hotKeyRef = registerHotKey(shortcut)
        return hotKeyRef != nil
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        hotKeyRef = nil
        handlerRef = nil
        shortcut = nil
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
