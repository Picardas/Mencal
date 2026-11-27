import Foundation

/// What `CalendarStore` reads calendars and events through. The app's one conformer is
/// `EventReader`, an actor on its own serial queue that owns the EventKit store; tests inject
/// `FakeEventReader`, so they can read events without calendar access or EventKit.
///
/// Every call is asynchronous so EventKit work stays off the main thread.
nonisolated protocol EventReading: Sendable {
    /// All calendars, sorted by account, then title.
    func calendars() async -> [CalendarInfo]
    /// Event occurrences overlapping `interval` in the calendars not hidden, in display order;
    /// nil if the read was canceled.
    func events(in interval: DateInterval, hidden: HiddenCalendars) async -> [CalendarEvent]?
    /// Resets the store if one has been created, so it sees data granted since; true if it had.
    func resetIfCreated() async -> Bool
    /// Asks for "Full Access" to events: macOS has no read-only level.
    func requestFullAccess() async throws -> Bool
}
