import Foundation

/// A global keyboard shortcut stored as a Carbon virtual key code plus Carbon modifier flags.
public struct HotKeyShortcut: Codable, Equatable, Hashable, Sendable {
    // Carbon modifier masks (Events.h). Duplicated here so KongClipCore stays free of Carbon.
    public static let commandMask: UInt32 = 1 << 8
    public static let shiftMask: UInt32 = 1 << 9
    public static let optionMask: UInt32 = 1 << 11
    public static let controlMask: UInt32 = 1 << 12
    public static let supportedModifierMask: UInt32 = commandMask | shiftMask | optionMask | controlMask

    public static let defaultShortcut = HotKeyShortcut(keyCode: 9, carbonModifiers: controlMask | optionMask)

    public var keyCode: UInt32
    public var carbonModifiers: UInt32

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers & Self.supportedModifierMask
    }

    public var hasControl: Bool { carbonModifiers & Self.controlMask != 0 }
    public var hasOption: Bool { carbonModifiers & Self.optionMask != 0 }
    public var hasShift: Bool { carbonModifiers & Self.shiftMask != 0 }
    public var hasCommand: Bool { carbonModifiers & Self.commandMask != 0 }

    public var modifierGlyphs: String {
        var glyphs = ""
        if hasControl { glyphs += "⌃" }
        if hasOption { glyphs += "⌥" }
        if hasShift { glyphs += "⇧" }
        if hasCommand { glyphs += "⌘" }
        return glyphs
    }

    public var keyLabel: String { Self.keyLabel(for: keyCode) }

    public var displayString: String { modifierGlyphs + keyLabel }

    public var isValid: Bool { validationError == nil }

    public var validationError: String? {
        if Self.modifierKeyCodes.contains(keyCode) { return "Add a key to the modifiers." }
        guard hasControl || hasOption || hasCommand else {
            return "Use at least one of ⌃, ⌥ or ⌘."
        }
        if hasCommand, !hasControl, !hasOption {
            if Self.reservedCommandKeyCodes.contains(keyCode) {
                return "\(displayString) is reserved by macOS."
            }
            if !hasShift, Self.reservedEditCommandKeyCodes.contains(keyCode) {
                return "\(displayString) conflicts with system editing shortcuts."
            }
            if Self.reservedPanelCommandKeyCodes.contains(keyCode) {
                return "\(displayString) conflicts with a KongClip panel shortcut."
            }
        }
        return nil
    }

    /// Key codes for ⌘Q, ⌘W, ⌘H, ⌘Tab and ⌘Space; with only ⌘ (and optionally ⇧) these clash with system shortcuts.
    static let reservedCommandKeyCodes: Set<UInt32> = [12, 13, 4, 48, 49]

    /// Key codes for ⌘C, ⌘V, ⌘X, ⌘A, ⌘Z (without ⇧/⌃/⌥); ⌘V would also intercept KongClip's own auto-paste.
    static let reservedEditCommandKeyCodes: Set<UInt32> = [8, 9, 7, 0, 6]

    /// Key codes for KongClip's own panel commands: ⌘1–⌘9, ⌘P, ⌘⌫, ⌘⌦, ⌘,.
    static let reservedPanelCommandKeyCodes: Set<UInt32> = [18, 19, 20, 21, 23, 22, 26, 28, 25, 35, 51, 117, 43]

    static let modifierKeyCodes: Set<UInt32> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    static func keyLabel(for keyCode: UInt32) -> String {
        if let label = keyLabels[keyCode] { return label }
        return "Key \(keyCode)"
    }

    static let keyLabels: [UInt32: String] = [
        0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F", 5: "G", 4: "H", 34: "I",
        38: "J", 40: "K", 37: "L", 46: "M", 45: "N", 31: "O", 35: "P", 12: "Q",
        15: "R", 1: "S", 17: "T", 32: "U", 9: "V", 13: "W", 7: "X", 16: "Y", 6: "Z",
        29: "0", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9",
        27: "-", 24: "=", 33: "[", 30: "]", 42: "\\", 41: ";", 39: "'", 43: ",", 47: ".", 44: "/", 50: "`",
        49: "Space", 36: "Return", 76: "Enter", 48: "Tab", 51: "Delete", 117: "⌦", 53: "Esc",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"
    ]
}
