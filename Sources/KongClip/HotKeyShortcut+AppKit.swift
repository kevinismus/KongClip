import AppKit
import KongClipCore

extension HotKeyShortcut {
    init(event: NSEvent) {
        self.init(keyCode: UInt32(event.keyCode), carbonModifiers: Self.carbonModifiers(from: event.modifierFlags))
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        let flags = flags.intersection(.deviceIndependentFlagsMask)
        var mask: UInt32 = 0
        if flags.contains(.command) { mask |= commandMask }
        if flags.contains(.shift) { mask |= shiftMask }
        if flags.contains(.option) { mask |= optionMask }
        if flags.contains(.control) { mask |= controlMask }
        return mask
    }

    func matches(_ event: NSEvent) -> Bool {
        UInt32(event.keyCode) == keyCode && Self.carbonModifiers(from: event.modifierFlags) == carbonModifiers
    }

    var modifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if hasCommand { flags.insert(.command) }
        if hasShift { flags.insert(.shift) }
        if hasOption { flags.insert(.option) }
        if hasControl { flags.insert(.control) }
        return flags
    }

    /// The lowercase character an `NSMenuItem` needs to display this shortcut, or `nil` if it has none.
    var menuKeyEquivalent: String? {
        switch keyCode {
        case 49: return " "
        case 36, 76: return "\r"
        case 48: return "\t"
        case 51: return "\u{8}"
        case 117: return String(Character(UnicodeScalar(NSDeleteFunctionKey)!))
        case 53: return "\u{1b}"
        case 123: return String(Character(UnicodeScalar(NSLeftArrowFunctionKey)!))
        case 124: return String(Character(UnicodeScalar(NSRightArrowFunctionKey)!))
        case 125: return String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
        case 126: return String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        default: break
        }
        if let fKey = Self.functionKeyNumbers[keyCode],
           let scalar = UnicodeScalar(NSF1FunctionKey + fKey - 1) {
            return String(Character(scalar))
        }
        let label = keyLabel
        guard label.count == 1 else { return nil }
        return label.lowercased()
    }

    private static let functionKeyNumbers: [UInt32: Int] = [
        122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6, 98: 7, 100: 8, 101: 9, 109: 10,
        103: 11, 111: 12, 105: 13, 107: 14, 113: 15, 106: 16, 64: 17, 79: 18, 80: 19, 90: 20
    ]
}

extension ThemePreference {
    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
