import Foundation
import Observation

/// A keyboard event relevant to navigating or dismissing the calendar menu.
nonisolated enum CalendarKey: Equatable, Hashable, Sendable {
    case leftArrow
    case rightArrow
    case upArrow
    case downArrow
    case returnKey
    case escape
    case character(String)

    // Hardware-independent macOS virtual key codes (HIToolbox/Events.h).
    private static let returnKeyCode: UInt16 = 36
    private static let escapeKeyCode: UInt16 = 53
    private static let keypadEnterKeyCode: UInt16 = 76
    private static let leftArrowKeyCode: UInt16 = 123
    private static let rightArrowKeyCode: UInt16 = 124
    private static let downArrowKeyCode: UInt16 = 125
    private static let upArrowKeyCode: UInt16 = 126

    /// Translates a macOS virtual key code and character payload into a `CalendarKey`.
    /// Shortcuts carrying Command, Control, or Option are ignored so system and menu commands pass through.
    static func from(
        keyCode: UInt16,
        characters: String?,
        hasCommand: Bool = false,
        hasControl: Bool = false,
        hasOption: Bool = false,
        hasShift: Bool = false
    ) -> CalendarKey? {
        guard !hasCommand, !hasControl else { return nil }
        _ = hasShift

        if hasOption {
            guard let characters, !characters.isEmpty else { return nil }
            let normalized = characters.lowercased()
            guard normalized == "[" || normalized == "]" else { return nil }
            return .character(normalized)
        }

        switch keyCode {
        case leftArrowKeyCode: return .leftArrow
        case rightArrowKeyCode: return .rightArrow
        case downArrowKeyCode: return .downArrow
        case upArrowKeyCode: return .upArrow
        case returnKeyCode, keypadEnterKeyCode: return .returnKey
        case escapeKeyCode: return .escape
        default: break
        }

        guard let characters, !characters.isEmpty else { return nil }
        let normalized = characters.lowercased()
        guard normalized == "t" || normalized == "[" || normalized == "]" else { return nil }
        return .character(normalized)
    }
}

/// What a `CalendarKey` does in the calendar menu.
nonisolated enum CalendarKeyAction: Equatable, Hashable, Sendable {
    /// Moves the selected day by `offset` days, advancing the displayed month if needed.
    case moveDay(Int)
    /// Steps the displayed month, year, or decade by `offset`.
    case stepPeriod(Int)
    /// Returns to today's month and selects today.
    case jumpToToday
    /// Opens the selected day in the user's calendar app.
    case openSelected
    /// Closes the calendar menu.
    case dismiss
}

/// Pure keyboard mapping and day-stepping rules for the calendar menu.
nonisolated enum CalendarKeyboard {
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: PrefKey.calendarKeyboardNavigation) as? Bool
            ?? PrefDefault.calendarKeyboardNavigation
    }

    /// Maps a `CalendarKey` to its action at the given zoom level, or `nil` if unhandled.
    static func action(
        for key: CalendarKey,
        zoom: CalendarZoom,
        isEnabled: Bool = true,
        isRightToLeft: Bool = false
    ) -> CalendarKeyAction? {
        if !isEnabled {
            return key == .escape ? .dismiss : nil
        }
        let horizontalStep = isRightToLeft ? -1 : 1
        switch key {
        case .escape:
            return .dismiss
        case .returnKey:
            return zoom == .month ? .openSelected : nil
        case .leftArrow:
            return zoom == .month ? .moveDay(-horizontalStep) : .stepPeriod(-horizontalStep)
        case .rightArrow:
            return zoom == .month ? .moveDay(horizontalStep) : .stepPeriod(horizontalStep)
        case .upArrow:
            return zoom == .month ? .moveDay(-7) : nil
        case .downArrow:
            return zoom == .month ? .moveDay(7) : nil
        case .character(let raw):
            switch raw.lowercased() {
            case "t": return .jumpToToday
            case "[": return .stepPeriod(-1)
            case "]": return .stepPeriod(1)
            default: return nil
            }
        }
    }

    /// Moves `selectedDay` by `offset` days in `calendar`. When the new day falls outside
    /// `displayedMonth`, returns the new month's start and slide direction; otherwise keeps
    /// `displayedMonth` and returns a `nil` direction.
    static func moveDay(
        from selectedDay: Date,
        by offset: Int,
        displayedMonth: Date,
        calendar: Calendar
    ) -> (selectedDay: Date, displayedMonth: Date, direction: CalendarNavigation.Direction?) {
        let startDay = calendar.startOfDay(for: selectedDay)
        let movedDay = calendar.date(byAdding: .day, value: offset, to: startDay)
            .map { calendar.startOfDay(for: $0) } ?? startDay

        if calendar.isDate(movedDay, equalTo: displayedMonth, toGranularity: .month) {
            return (selectedDay: movedDay, displayedMonth: displayedMonth, direction: nil)
        }

        let newMonth = calendar.dateInterval(of: .month, for: movedDay)?.start ?? movedDay
        let currentMonth = calendar.dateInterval(of: .month, for: displayedMonth)?.start ?? displayedMonth
        let direction: CalendarNavigation.Direction = newMonth < currentMonth ? .backward : .forward
        return (selectedDay: movedDay, displayedMonth: newMonth, direction: direction)
    }
}

/// Passes keyboard events from the AppKit menu host to the SwiftUI calendar view.
@Observable
final class CalendarKeyBridge {
    /// Increments on every `send(_:)` so the view observes each key press.
    private(set) var serial = 0
    @ObservationIgnored var currentZoom: CalendarZoom = .month
    @ObservationIgnored private var pendingKeys: [CalendarKey] = []

    func send(_ key: CalendarKey) {
        pendingKeys.append(key)
        serial += 1
    }

    /// Returns and clears all pending keys in arrival order.
    func takeKeys() -> [CalendarKey] {
        defer { pendingKeys.removeAll() }
        return pendingKeys
    }

    /// Returns and removes the next pending key.
    func takeKey() -> CalendarKey? {
        guard !pendingKeys.isEmpty else { return nil }
        return pendingKeys.removeFirst()
    }
}
