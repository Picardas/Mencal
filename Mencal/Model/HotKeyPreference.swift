import Foundation

/// Modifier flags for Mencal's optional global keyboard shortcut.
nonisolated struct HotKeyModifiers: OptionSet, Hashable, Sendable {
    let rawValue: UInt32

    static let command = HotKeyModifiers(rawValue: 1 << 0)
    static let option = HotKeyModifiers(rawValue: 1 << 1)
    static let control = HotKeyModifiers(rawValue: 1 << 2)
    static let shift = HotKeyModifiers(rawValue: 1 << 3)

    static let all: HotKeyModifiers = [.command, .option, .control, .shift]
    /// Modifiers that can anchor a global shortcut (Shift alone is not allowed).
    static let primary: HotKeyModifiers = [.command, .option, .control]
}

/// User preference for the optional global keyboard shortcut that toggles Mencal.
/// Disabled by default; persisted in `UserDefaults`.
nonisolated struct HotKeyPreference: Equatable, Sendable {
    var isEnabled: Bool
    var keyCode: UInt16
    var modifiers: HotKeyModifiers

    static let enabledKey = "general.hotKey.enabled"
    static let keyCodeKey = "general.hotKey.keyCode"
    static let modifiersKey = "general.hotKey.modifiers"

    /// Default shortcut when enabled: `⌃⌥M` (Control + Option + M).
    static let defaultShortcut = HotKeyPreference(
        isEnabled: true,
        keyCode: 46,
        modifiers: [.control, .option]
    )

    /// Default state: global shortcut turned off, pre-populated with `defaultShortcut`'s key combo.
    static let disabled = HotKeyPreference(
        isEnabled: false,
        keyCode: defaultShortcut.keyCode,
        modifiers: defaultShortcut.modifiers
    )

    /// Valid when at least one of Command, Option, or Control is set and `keyCode` names a non-modifier key.
    var isValid: Bool {
        !modifiers.isDisjoint(with: .primary) && Self.keyName(for: keyCode) != nil
    }

    /// Human-readable shortcut string in macOS modifier order (`⌃⌥⇧⌘` + key name), or empty if invalid.
    var displayString: String {
        guard let name = Self.keyName(for: keyCode) else { return "" }
        var result = ""
        if modifiers.contains(.control) { result.append("⌃") }
        if modifiers.contains(.option) { result.append("⌥") }
        if modifiers.contains(.shift) { result.append("⇧") }
        if modifiers.contains(.command) { result.append("⌘") }
        result.append(name)
        return result
    }

    static func load(from defaults: UserDefaults = .standard) -> HotKeyPreference {
        let hasEnabled = defaults.object(forKey: enabledKey) != nil
        let hasKeyCode = defaults.object(forKey: keyCodeKey) != nil
        let hasModifiers = defaults.object(forKey: modifiersKey) != nil
        guard hasEnabled || hasKeyCode || hasModifiers else { return .disabled }

        let isEnabled = defaults.bool(forKey: enabledKey)
        let keyCode: UInt16
        if hasKeyCode {
            let stored = defaults.integer(forKey: keyCodeKey)
            keyCode = (0...Int(UInt16.max)).contains(stored) ? UInt16(stored) : defaultShortcut.keyCode
        } else {
            keyCode = defaultShortcut.keyCode
        }

        let modifiers: HotKeyModifiers
        if hasModifiers {
            let stored = defaults.integer(forKey: modifiersKey)
            if stored >= 0, let raw = UInt32(exactly: stored) {
                modifiers = HotKeyModifiers(rawValue: raw).intersection(.all)
            } else {
                modifiers = []
            }
        } else {
            modifiers = defaultShortcut.modifiers
        }

        return HotKeyPreference(isEnabled: isEnabled, keyCode: keyCode, modifiers: modifiers)
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: Self.enabledKey)
        defaults.set(Int(keyCode), forKey: Self.keyCodeKey)
        defaults.set(Int(modifiers.intersection(.all).rawValue), forKey: Self.modifiersKey)
    }

    /// Display label for a macOS virtual key code (ANSI layout), or `nil` for bare modifiers / unknown codes.
    static func keyName(for keyCode: UInt16) -> String? {
        keyNames[keyCode]
    }

    private static let keyNames: [UInt16: String] = [
        // Letters
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        31: "O", 32: "U", 34: "I", 35: "P",
        37: "L", 38: "J", 40: "K",
        45: "N", 46: "M",
        // Digits
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7", 28: "8", 29: "0",
        // Punctuation
        24: "=", 27: "-", 30: "]", 33: "[", 39: "'", 41: ";", 42: "\\", 43: ",", 44: "/", 47: ".", 50: "`",
        // Whitespace & editing
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 76: "⌤", 117: "⌦",
        // Navigation
        115: "↖", 116: "⇞", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        // Function keys
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        // Keypad
        65: ".", 67: "*", 69: "+", 75: "/", 78: "-", 81: "=",
        82: "0", 83: "1", 84: "2", 85: "3", 86: "4", 87: "5", 88: "6", 89: "7", 91: "8", 92: "9",
    ]
}
