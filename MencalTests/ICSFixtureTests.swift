import CoreGraphics
import Foundation
import Testing
@testable import Mencal

/// The test-only `.ics` reader reads what the generator writes, and refuses everything else.
@Suite struct ICSFixtureTests {
    private let calendar = ICSFixture.calendar

    private func fixture(_ eventLines: [String], misalignedStart: ICSFixture.MisalignedStart = .fail) throws -> ICSFixture {
        let lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Mencal//Test Data//EN", "CALSCALE:GREGORIAN",
                     "METHOD:PUBLISH", "X-WR-CALNAME:Mencal Test – Work\\, mostly", "X-APPLE-CALENDAR-COLOR:#1BADF8",
                     "BEGIN:VEVENT", "UID:event@mencal.test", "DTSTAMP:20261119T231820Z"]
            + eventLines + ["END:VEVENT", "END:VCALENDAR"]
        return try ICSFixture(text: lines.joined(separator: "\r\n") + "\r\n", misalignedStart: misalignedStart)
    }

    private func timed(_ extra: String..., start: String = "20261120T090000", end: String = "20261120T100000") throws -> ICSFixture {
        try fixture(["SUMMARY:Meeting", "DTSTART:\(start)", "DTEND:\(end)"] + extra)
    }

    @Test func foldedLinesAndTextEscapesAreRead() throws {
        // Folded between a letter and its combining accent, as the generator folds at 75 octets.
        let read = try fixture([
            "SUMMARY:Caf", " \u{301} one\\, two\\; three\\\\ four\\nfive",
            "LOCATION:Room 4.02", "DTSTART:20261120T090000", "DTEND:20261120T100000",
        ])
        #expect(read.records.first?.title == "Caf\u{301} one, two; three\\ four\nfive")
        #expect(read.records.first?.location == "Room 4.02")
    }

    @Test func theCalendarsNameAndColorAreRead() throws {
        let read = try timed()
        #expect(read.name == "Mencal Test – Work, mostly")
        #expect(read.color == CGColor(srgbRed: 0x1B / 255, green: 0xAD / 255, blue: 0xF8 / 255, alpha: 1))
    }

    @Test func floatingTimesAreWallClockTimesInThePinnedZone() throws {
        // 09:00 in London in July is 08:00 UTC.
        let record = try #require(try timed(start: "20260705T090000", end: "20260705T100000").records.first)
        #expect(record.start == Date(timeIntervalSince1970: 1_783_238_400))
        #expect(record.end.timeIntervalSince(record.start) == 3600)
        #expect(!record.isAllDay)
    }

    @Test func utcTimesAreAbsolute() throws {
        let record = try #require(try timed(start: "20261124T140000Z", end: "20261124T150000Z").records.first)
        #expect(record.start == Date(timeIntervalSince1970: 1_795_528_800))
    }

    @Test func allDayEventsEndAtTheLastSecondOfTheirLastDay() throws {
        let read = try fixture(["SUMMARY:Weekend away", "DTSTART;VALUE=DATE:20261122", "DTEND;VALUE=DATE:20261126"])
        let record = try #require(read.records.first)
        #expect(record.isAllDay)
        #expect(record.start == date(calendar, 2026, 11, 22))
        #expect(record.end == date(calendar, 2026, 11, 26).addingTimeInterval(-1))
    }

    @Test func canceledAndDeclinedAreRead() throws {
        #expect(try timed("STATUS:CANCELLED").records.first?.isCanceled == true)
        let declined = try timed("ATTENDEE;CN=You;PARTSTAT=DECLINED:mailto:\(ICSFixture.userAddress)")
        #expect(declined.records.first?.isDeclinedByCurrentUser == true)
        let someoneElse = try timed("ATTENDEE;CN=Sam;PARTSTAT=DECLINED:mailto:sam@example.com")
        #expect(someoneElse.records.first?.isDeclinedByCurrentUser == false)
    }

    @Test func weeklyRulesRecurByWallClockDateAcrossDaylightSaving() throws {
        // British Summer Time starts on 29 March 2026; every occurrence stays at 09:00.
        let read = try timed("RRULE:FREQ=WEEKLY;BYDAY=MO,WE;COUNT=5", start: "20260323T090000", end: "20260323T091500")
        let starts = read.records.map(\.start)
        #expect(starts == [
            date(calendar, 2026, 3, 23, 9), date(calendar, 2026, 3, 25, 9), date(calendar, 2026, 3, 30, 9),
            date(calendar, 2026, 4, 1, 9), date(calendar, 2026, 4, 6, 9),
        ])
        #expect(read.records.allSatisfy { $0.end.timeIntervalSince($0.start) == 15 * 60 })
        #expect(Set(read.records.map(\.calendarItemIdentifier)) == ["event@mencal.test"])
    }

    @Test func anIntervalSkipsWeeks() throws {
        let read = try timed("RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO;COUNT=3", start: "20261102T100000", end: "20261102T110000")
        #expect(read.records.map(\.start) == [
            date(calendar, 2026, 11, 2, 10), date(calendar, 2026, 11, 16, 10), date(calendar, 2026, 11, 30, 10),
        ])
    }

    @Test func weeklyAndYearlyRulesWithoutDaysRepeatTheStartDay() throws {
        let weekly = try fixture(["SUMMARY:Bin day", "DTSTART;VALUE=DATE:20261120", "DTEND;VALUE=DATE:20261121",
                                  "RRULE:FREQ=WEEKLY;COUNT=3"])
        #expect(weekly.records.map(\.start) == [date(calendar, 2026, 11, 20), date(calendar, 2026, 11, 27), date(calendar, 2026, 12, 4)])
        let yearly = try fixture(["SUMMARY:Birthday", "DTSTART;VALUE=DATE:20261119", "DTEND;VALUE=DATE:20261120",
                                  "RRULE:FREQ=YEARLY;COUNT=3"])
        #expect(yearly.records.map(\.start) == [date(calendar, 2026, 11, 19), date(calendar, 2027, 11, 19), date(calendar, 2028, 11, 19)])
        #expect(yearly.records.allSatisfy { $0.end == calendar.date(byAdding: .day, value: 1, to: $0.start)!.addingTimeInterval(-1) })
    }

    @Test func aStartOffItsRulesDaysThrows() throws {
        // 1 October 2026 is a Thursday.
        #expect(throws: ICSFixture.Failure.self) {
            try timed("RRULE:FREQ=WEEKLY;BYDAY=TU;COUNT=3", start: "20261001T140000", end: "20261001T143000")
        }
        // Read as the generator now writes it, for a busy year made before.
        let read = try fixture(["SUMMARY:1:1", "DTSTART:20261001T140000", "DTEND:20261001T143000",
                                "RRULE:FREQ=WEEKLY;BYDAY=TU;COUNT=2"], misalignedStart: .startOnFirstRuleDay)
        #expect(read.records.map(\.start) == [date(calendar, 2026, 10, 6, 14), date(calendar, 2026, 10, 13, 14)])
    }

    @Test(arguments: [
        "EXDATE:20261127T090000", "RDATE:20261128T090000", "RECURRENCE-ID:20261127T090000", "DURATION:PT1H",
        "STATUS:CONFIRMED", "STATUS:TENTATIVE", "RRULE:FREQ=WEEKLY;UNTIL=20261231T000000Z",
        "RRULE:FREQ=DAILY;COUNT=3", "RRULE:FREQ=WEEKLY;BYDAY=FR", "SUMMARY;LANGUAGE=en:Meeting again",
        "ATTENDEE;ROLE=REQ-PARTICIPANT:mailto:sam@example.com", "TRANSP:OPAQUE", "BEGIN:VALARM",
    ])
    func anythingElseThrows(line: String) {
        #expect(throws: ICSFixture.Failure.self) { try timed(line) }
    }

    @Test func aTimeInAnotherZoneThrows() {
        #expect(throws: ICSFixture.Failure.self) {
            try fixture(["SUMMARY:Meeting", "DTSTART;TZID=America/New_York:20261120T090000", "DTEND:20261120T100000"])
        }
    }

    @Test(.needsCommittedFixtures, arguments: [("01", 11), ("02", 7), ("03", 12), ("04", 10), ("05", 1511)])
    func everyCommittedFixtureReads(prefix: String, events: Int) throws {
        let read = try ICSFixture.committed(prefix)
        #expect(read.name.hasPrefix("Mencal Test – "))
        // Recurring series add occurrences.
        #expect(Set(read.records.map(\.calendarItemIdentifier)).count == events)
    }

    @Test(.notInSandbox("the busy year (06–08) is read from .build/fixtures"), .needsBusyYear) func theBusyYearReads() throws {
        // About 4,500 occurrences, says the generator.
        #expect(try ICSFixture.busyYearEvents().count > 4_000)
    }
}
