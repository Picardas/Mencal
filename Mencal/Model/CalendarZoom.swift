import Foundation

/// How far the calendar is zoomed out. Clicking the title steps out a level,
/// as in Windows' clock calendar: month → year (pick a month) → decade (pick
/// a year).
nonisolated enum CalendarZoom: Sendable {
    case month, year, decade

    var zoomedOut: CalendarZoom? {
        switch self {
        case .month: .year
        case .year: .decade
        case .decade: nil
        }
    }
}
