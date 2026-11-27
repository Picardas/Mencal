import CoreGraphics
import Foundation

/// The selected day and its events, which StatusItemController shows as
/// menu items below the calendar.
struct DaySelection {
    let day: Date
    let today: Date
    let now: Date
    let calendar: Calendar
    /// Nil when calendar access isn't granted.
    let events: DayEvents?
    /// The calendar view's width, which event titles are shortened to fit.
    let width: CGFloat
    /// Lookahead upcoming day groups when `agendaRange == .upcomingWeek`.
    let upcomingDays: [AgendaRange.UpcomingDayGroup]

    init(
        day: Date,
        today: Date,
        now: Date,
        calendar: Calendar,
        events: DayEvents?,
        width: CGFloat,
        upcomingDays: [AgendaRange.UpcomingDayGroup] = []
    ) {
        self.day = day
        self.today = today
        self.now = now
        self.calendar = calendar
        self.events = events
        self.width = width
        self.upcomingDays = upcomingDays
    }

    /// Today's finished events are "earlier"; other days show everything as
    /// upcoming.
    var split: (past: [CalendarEvent], upcoming: [CalendarEvent]) {
        let events = events?.events ?? []
        guard day == today else { return ([], events) }
        return (events.filter { $0.end <= now }, events.filter { $0.end > now })
    }

    private var inProgressFlags: [Bool] {
        guard day == today else { return [] }
        return split.upcoming.map { $0.isInProgress(at: now) }
    }

    /// Whether this shows the same menu items as `other`, so the
    /// menu needn't rebuild them (and reset the highlight, close an open
    /// submenu or shift rows under the pointer) after a sync that changed
    /// nothing visible here.
    func showsSameItems(as other: DaySelection) -> Bool {
        day == other.day && today == other.today && width == other.width
            && calendar == other.calendar && events == other.events
            && split.past.count == other.split.past.count
            && inProgressFlags == other.inProgressFlags
            && upcomingDays == other.upcomingDays
    }
}
