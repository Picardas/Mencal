import Foundation

/// Events already read, by interval, until calendar data changes. A few months' grids: enough for
/// reopening and stepping back and forth, without holding a huge feed's events indefinitely.
/// The interval containing today is never evicted, since the next opening shows it.
nonisolated struct EventCache: Sendable {
    static let maxEntries = 4

    /// Most recently used last.
    private var entries: [(interval: DateInterval, events: [CalendarEvent])] = []

    var intervals: [DateInterval] { entries.map(\.interval) }

    /// The events read for exactly `interval`, if any; marks it as most recently used.
    mutating func events(in interval: DateInterval) -> [CalendarEvent]? {
        guard let index = entries.firstIndex(where: { $0.interval == interval }) else { return nil }
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.events
    }

    /// Keeps `events` for `interval`, making room by dropping the least recently used interval that
    /// doesn't contain `now`.
    mutating func remember(_ events: [CalendarEvent], for interval: DateInterval, now: Date) {
        entries.removeAll { $0.interval == interval }
        if entries.count >= Self.maxEntries,
           let oldest = entries.firstIndex(where: { !$0.interval.contains(now) }) {
            entries.remove(at: oldest)
        }
        entries.append((interval, events))
    }

    /// Keeps only the intervals containing `now`: what the next opening shows.
    mutating func trim(keepingIntervalsContaining now: Date) {
        entries.removeAll { !$0.interval.contains(now) }
    }

    mutating func removeAll() {
        entries.removeAll()
    }
}
