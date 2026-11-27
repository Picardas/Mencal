import CoreGraphics
import Foundation
import Testing
@testable import Mencal

@Suite struct CalendarEventTests {
    private let calendar = ICSFixture.calendar
    private let blue = CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)

    private func record(
        title: String? = "Meeting", location: String? = nil, start: Date? = nil, end: Date? = nil,
        isCanceled: Bool = false, isDeclined: Bool = false
    ) -> EventRecord {
        let start = start ?? date(calendar, 2026, 11, 20, 9)
        return EventRecord(
            calendarItemIdentifier: "id", title: title, location: location,
            start: start, end: end ?? start.addingTimeInterval(3600), isAllDay: false,
            isCanceled: isCanceled, isDeclinedByCurrentUser: isDeclined
        )
    }

    private func shown(_ record: EventRecord) -> CalendarEvent? {
        CalendarEvent(record, calendarID: "work", calendarTitle: "Work", color: blue)
    }

    // MARK: - The hide rule

    @Test func canceledEventsAreHidden() {
        #expect(shown(record(isCanceled: true)) == nil)
    }

    @Test func invitationsTheUserDeclinedAreHidden() {
        #expect(shown(record(isDeclined: true)) == nil)
    }

    @Test func invitationsDeclinedBySomeoneElseStay() throws {
        let fixture = try ICSFixture(text: """
            BEGIN:VCALENDAR\r
            VERSION:2.0\r
            X-WR-CALNAME:Test\r
            X-APPLE-CALENDAR-COLOR:#1BADF8\r
            BEGIN:VEVENT\r
            UID:declined-by-someone-else\r
            SUMMARY:Planning\r
            DTSTART:20261120T090000\r
            DTEND:20261120T100000\r
            ORGANIZER;CN=Organiser:mailto:organiser@example.com\r
            ATTENDEE;CN=Someone;PARTSTAT=DECLINED:mailto:someone@example.com\r
            ATTENDEE;CN=You;PARTSTAT=ACCEPTED:mailto:\(ICSFixture.userAddress)\r
            END:VEVENT\r
            END:VCALENDAR\r

            """)
        #expect(fixture.events.map(\.title) == ["Planning"])
    }

    @Test func otherEventsStay() {
        let event = shown(record())
        #expect(event?.title == "Meeting")
        #expect(event?.calendarID == "work")
        #expect(event?.calendarTitle == "Work")
    }

    @Test(.needsCommittedFixtures) func canceledEventsAndDeclinedInvitationsAreHiddenInTheTestCalendars() throws {
        let fixture = try ICSFixture.committed("05")
        let hidden = fixture.records.filter { $0.isCanceled || $0.isDeclinedByCurrentUser }
        // 05 has one of each.
        #expect(hidden.filter(\.isCanceled).count == 1)
        #expect(hidden.filter(\.isDeclinedByCurrentUser).count == 1)
        let events = fixture.events
        #expect(events.count == fixture.records.count - 2)
        let hiddenTitles = Set(hidden.compactMap(\.title))
        #expect(!events.contains { hiddenTitles.contains($0.title) })
    }

    // MARK: - Text and times

    @Test func aMissingOrBlankTitleIsUntitled() {
        #expect(shown(record(title: nil))?.title == String(localized: "Untitled"))
        #expect(shown(record(title: ""))?.title == String(localized: "Untitled"))
        #expect(shown(record(title: " \t \u{200B} "))?.title == String(localized: "Untitled"))
    }

    @Test func textIsMadeSafeToDisplay() {
        let event = shown(record(title: "Two\nlines \u{202E}reversed", location: "  \n "))
        #expect(event?.title == DisplayText.line("Two\nlines \u{202E}reversed"))
        #expect(event?.title.contains("\n") == false)
        // A location with nothing visible is no location.
        #expect(event?.location == nil)
    }

    @Test func anEndBeforeTheStartBecomesTheStart() {
        let start = date(calendar, 2026, 11, 20, 15)
        let event = shown(record(start: start, end: date(calendar, 2026, 11, 20, 14)))
        #expect(event?.start == start)
        #expect(event?.end == start)
    }

    // MARK: - From a source's raw values

    @Test func onlyTheUsersOwnDeclineHidesAnInvitation() {
        let me = { Attendee(isCurrentUser: true, response: $0) }
        let guest = { Attendee(isCurrentUser: false, response: $0) }
        #expect(EventRecord.isDeclinedByCurrentUser([guest(.accepted), me(.declined)]))
        // Someone else declining, or the user answering otherwise, hides nothing.
        #expect(!EventRecord.isDeclinedByCurrentUser([guest(.declined), me(.accepted)]))
        #expect(!EventRecord.isDeclinedByCurrentUser([me(.tentative), me(.pending), me(.other)]))
        #expect(!EventRecord.isDeclinedByCurrentUser([guest(.declined)]))
        #expect(!EventRecord.isDeclinedByCurrentUser([Attendee]()))
        // End to end: the declined invitation isn't shown.
        let start = date(calendar, 2026, 11, 20, 9)
        let declined = EventRecord(calendarItemIdentifier: "id", title: "Invite", location: nil, start: start,
                                   end: start.addingTimeInterval(3600), isAllDay: false, isCanceled: false,
                                   isDeclinedByCurrentUser: { EventRecord.isDeclinedByCurrentUser([guest(.accepted), me(.declined)]) })
        #expect(declined.flatMap(shown) == nil)
    }

    @Test func anItemWithoutAStartOrEndIsSkipped() {
        let start = date(calendar, 2026, 11, 20, 9)
        let make = { (start: Date?, end: Date?) in
            EventRecord(calendarItemIdentifier: "id", title: "Meeting", location: nil, start: start, end: end,
                        isAllDay: false, isCanceled: false, isDeclinedByCurrentUser: { false })
        }
        #expect(make(nil, start) == nil)
        #expect(make(start, nil) == nil)
        #expect(make(start, start.addingTimeInterval(3600)).flatMap(shown)?.title == "Meeting")
    }

    @Test func aCanceledEventsAttendeesAreNotRead() {
        let start = date(calendar, 2026, 11, 20, 9)
        var asked = 0
        let canceled = EventRecord(calendarItemIdentifier: "id", title: "Gone", location: nil, start: start,
                                   end: start.addingTimeInterval(3600), isAllDay: false, isCanceled: true,
                                   isDeclinedByCurrentUser: { asked += 1; return false },
                                   url: { asked += 1; return URL(string: "https://zoom.us/j/123") },
                                   notes: { asked += 1; return "https://zoom.us/j/123" })
        #expect(asked == 0)
        #expect(canceled?.isDeclinedByCurrentUser == false)
        #expect(canceled.flatMap(shown) == nil)
    }

    @Test func aDeclinedEventsURLAndNotesAreNotRead() {
        let start = date(calendar, 2026, 11, 20, 9)
        var metadataReads = 0
        let declined = EventRecord(
            calendarItemIdentifier: "id", title: "Declined", location: nil, start: start,
            end: start.addingTimeInterval(3600), isAllDay: false, isCanceled: false,
            isDeclinedByCurrentUser: { true },
            url: { metadataReads += 1; return URL(string: "https://zoom.us/j/123") },
            notes: { metadataReads += 1; return "https://zoom.us/j/123" },
            participation: { metadataReads += 1; return .accepted }
        )
        #expect(metadataReads == 0)
        #expect(declined?.url == nil)
        #expect(declined?.notes == nil)
        #expect(declined.flatMap(shown) == nil)
    }

    @Test func participationStatusMapsCurrentUsersResponse() {
        let me = { Attendee(isCurrentUser: true, response: $0) }
        let guest = { Attendee(isCurrentUser: false, response: $0) }

        #expect(EventRecord.currentUserParticipation([guest(.tentative), me(.accepted)]) == (false, .accepted))
        #expect(EventRecord.currentUserParticipation([guest(.accepted), me(.tentative)]) == (false, .tentative))
        #expect(EventRecord.currentUserParticipation([me(.pending)]) == (false, .pending))
        #expect(EventRecord.currentUserParticipation([me(.declined)]) == (true, .unknown))
        #expect(EventRecord.currentUserParticipation([me(.other)]) == (false, .unknown))
        #expect(EventRecord.currentUserParticipation([guest(.accepted)]) == (false, .unknown))
        #expect(EventRecord.currentUserParticipation([Attendee]()) == (false, .unknown))
    }

    @Test func meetingURLUsesRawLocationEvenWhenDisplayLocationTruncates() {
        let start = date(calendar, 2026, 11, 20, 9)
        let longPrefix = String(repeating: "Room ", count: 60)
        let link = "https://us02web.zoom.us/j/987654321"
        let record = EventRecord(
            calendarItemIdentifier: "id", title: "Sync", location: longPrefix + link,
            start: start, end: start.addingTimeInterval(3600),
            isAllDay: false, isCanceled: false, isDeclinedByCurrentUser: false,
            participation: .tentative
        )
        let event = shown(record)
        #expect(event?.participation == .tentative)
        #expect(event?.meetingURL == URL(string: link))
        #expect(event?.location?.hasSuffix("…") == true)
    }

    @Test func inProgressChecksHalfOpenTimedIntervalAndExcludesAllDay() {
        let start = date(calendar, 2026, 11, 20, 9)
        let end = date(calendar, 2026, 11, 20, 10)
        let timed = event(start, end)
        #expect(!timed.isInProgress(at: start.addingTimeInterval(-1)))
        #expect(timed.isInProgress(at: start))
        #expect(timed.isInProgress(at: start.addingTimeInterval(1800)))
        #expect(!timed.isInProgress(at: end))
        #expect(!timed.isInProgress(at: end.addingTimeInterval(1)))

        let zeroLength = event(start, start)
        #expect(!zeroLength.isInProgress(at: start))

        let allDay = event(date(calendar, 2026, 11, 20), date(calendar, 2026, 11, 20, 23, 59), allDay: true)
        #expect(!allDay.isInProgress(at: start))
    }
}
