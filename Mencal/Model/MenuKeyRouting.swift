import Foundation

/// Pure keyboard routing rules for key presses while the status menu is tracking.
nonisolated enum MenuKeyRouting {
    /// Classification of the currently highlighted `NSMenuItem`, if any.
    enum HighlightedItemKind: Equatable, Sendable {
        case none
        case disclosure
        case eventRow
        case scrollContainer
        case nativeItem(hasSubmenu: Bool)
    }

    /// Routing decision for a key-down event during menu tracking.
    enum Decision: Equatable, Sendable {
        case toggleDisclosure
        case openEvent
        case stepScroll(Int)
        case sendToCalendar(CalendarKey)
        case passToMenu
    }

    private static let returnKeyCode: UInt16 = 36
    private static let spaceKeyCode: UInt16 = 49
    private static let keypadEnterKeyCode: UInt16 = 76
    private static let downArrowKeyCode: UInt16 = 125
    private static let upArrowKeyCode: UInt16 = 126

    /// Decides whether an incoming key-down event activates a highlighted custom menu row,
    /// drives the calendar grid, or passes through to `NSMenu`.
    static func decide(
        keyCode: UInt16,
        characters: String?,
        hasCommand: Bool,
        hasControl: Bool,
        hasOption: Bool,
        hasShift: Bool = false,
        highlighted: HighlightedItemKind,
        calendarKeyboardEnabled: Bool,
        zoom: CalendarZoom,
        isRightToLeft: Bool
    ) -> Decision {
        if !hasCommand, !hasControl, !hasOption {
            switch highlighted {
            case .disclosure where keyCode == returnKeyCode || keyCode == keypadEnterKeyCode || keyCode == spaceKeyCode:
                return .toggleDisclosure
            case .eventRow where keyCode == returnKeyCode || keyCode == keypadEnterKeyCode:
                return .openEvent
            case .scrollContainer where keyCode == downArrowKeyCode:
                return .stepScroll(1)
            case .scrollContainer where keyCode == upArrowKeyCode:
                return .stepScroll(-1)
            case .scrollContainer where keyCode == returnKeyCode || keyCode == keypadEnterKeyCode:
                return .openEvent
            case .none, .disclosure, .eventRow, .scrollContainer, .nativeItem:
                break
            }
        }

        guard calendarKeyboardEnabled else { return .passToMenu }

        guard let key = CalendarKey.from(
            keyCode: keyCode,
            characters: characters,
            hasCommand: hasCommand,
            hasControl: hasControl,
            hasOption: hasOption,
            hasShift: hasShift
        ), key != .escape else {
            return .passToMenu
        }

        if highlighted != .none {
            switch key {
            case .returnKey, .optionReturnKey, .upArrow, .downArrow, .escape:
                return .passToMenu
            case .leftArrow, .rightArrow, .character:
                if case .nativeItem(hasSubmenu: true) = highlighted {
                    return .passToMenu
                }
            }
        }

        guard CalendarKeyboard.action(
            for: key,
            zoom: zoom,
            isEnabled: true,
            isRightToLeft: isRightToLeft
        ) != nil else {
            return .passToMenu
        }

        return .sendToCalendar(key)
    }
}
