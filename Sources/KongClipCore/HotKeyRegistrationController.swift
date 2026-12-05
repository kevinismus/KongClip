import Foundation

/// State machine for global hotkey registration, suspension during shortcut recording,
/// and recovery on failed commits. Generic over the platform registration token so
/// `KongClipCore` stays free of Carbon while all transitions remain unit-testable.
@MainActor
public final class HotKeyRegistrationController<Token> {
    private var activeToken: Token?
    private let registerToken: (HotKeyShortcut) -> Token?
    private let unregisterToken: (Token) -> Void
    public private(set) var shortcut: HotKeyShortcut?
    public private(set) var isSuspended = false
    public var onActiveShortcutChange: (@MainActor (HotKeyShortcut?) -> Void)?

    public var activeShortcut: HotKeyShortcut? {
        activeToken != nil ? shortcut : nil
    }

    public init(
        register: @escaping (HotKeyShortcut) -> Token?,
        unregister: @escaping (Token) -> Void
    ) {
        self.registerToken = register
        self.unregisterToken = unregister
    }

    /// Commits `newShortcut` as the active registration and clears suspension on success.
    /// On failure, the previous registration (or suspended state) stays unchanged.
    @discardableResult
    public func register(shortcut newShortcut: HotKeyShortcut) -> Bool {
        guard newShortcut.isValid else { return false }
        if newShortcut == shortcut, activeToken != nil { return true }
        guard let newToken = registerToken(newShortcut) else { return false }
        if let activeToken { unregisterToken(activeToken) }
        activeToken = newToken
        shortcut = newShortcut
        isSuspended = false
        onActiveShortcutChange?(newShortcut)
        return true
    }

    public func suspend() {
        guard !isSuspended else { return }
        isSuspended = true
        if let activeToken { unregisterToken(activeToken) }
        activeToken = nil
        onActiveShortcutChange?(nil)
    }

    @discardableResult
    public func resume() -> Bool {
        guard isSuspended else { return activeToken != nil }
        isSuspended = false
        guard let shortcut else {
            onActiveShortcutChange?(nil)
            return true
        }
        activeToken = registerToken(shortcut)
        onActiveShortcutChange?(activeShortcut)
        return activeToken != nil
    }

    public func unregister() {
        if let activeToken { unregisterToken(activeToken) }
        activeToken = nil
        shortcut = nil
        isSuspended = false
        onActiveShortcutChange?(nil)
    }
}
