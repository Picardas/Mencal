import CoreGraphics
import EventKit
import Foundation
import Testing
@testable import Mencal

@Suite struct EventReaderTests {
    /// Enumerates 1…5 as EventKit's callback does, stopping when told to; records what it offered.
    private final class Source {
        var offered: [Int] = []
        func enumerate(_ each: (Int) -> Bool) {
            for item in 1...5 {
                offered.append(item)
                if !each(item) { return }
            }
        }
    }

    private nonisolated static func resolveColors() -> (isMainThread: Bool, usesFallbackWhenNil: Bool, preservesSetColor: Bool) {
        let store = EKEventStore()
        let nilColorCalendar = EKCalendar(for: .event, eventStore: store)
        nilColorCalendar.cgColor = nil
        let fallbackResolved = EventReader.color(of: nilColorCalendar)

        let customColor = CGColor(srgbRed: 0.85, green: 0.25, blue: 0.15, alpha: 1)
        let coloredCalendar = EKCalendar(for: .event, eventStore: store)
        coloredCalendar.cgColor = customColor
        let customResolved = EventReader.color(of: coloredCalendar)

        return (
            Thread.isMainThread,
            fallbackResolved == EventReader.fallbackColor,
            customResolved == customColor
        )
    }

    @Test func aReadThatRunsToTheEndGivesEveryValueKept() async {
        let source = Source()
        let values = await Task {
            EventReader.collect(source.enumerate) { $0.isMultiple(of: 2) ? nil : $0 * 10 }
        }.value
        #expect(values == [10, 30, 50])
        #expect(source.offered == [1, 2, 3, 4, 5])
    }

    @Test func aCanceledReadReturnsNothing() async {
        let source = Source()
        let values = await Task {
            EventReader.collect(source.enumerate) { item -> Int? in
                if item == 2 { withUnsafeCurrentTask { $0?.cancel() } }
                return item
            }
        }.value
        #expect(values == nil)
        #expect(source.offered == [1, 2, 3])
    }

    @Test func usesCalendarCGColorWhenPresentAndFallbackOffMainThread() async {
        let result = await Task.detached { Self.resolveColors() }.value
        #expect(!result.isMainThread)
        #expect(result.usesFallbackWhenNil)
        #expect(result.preservesSetColor)
    }

    @Test func calendarsSortByAccountSourceIDAndTitle() {
        let color = CGColor(gray: 0, alpha: 1)
        let a = CalendarInfo(id: "1", title: "Work", account: "Exchange", color: color, sourceID: "s2")
        let b = CalendarInfo(id: "2", title: "Personal", account: "Exchange", color: color, sourceID: "s1")
        let c = CalendarInfo(id: "3", title: "Alpha", account: "Exchange", color: color, sourceID: "s1")
        let d = CalendarInfo(id: "4", title: "Home", account: "Apple", color: color, sourceID: "s9")
        #expect(EventReader.sorted([a, b, c, d]).map(\.id) == ["4", "3", "2", "1"])
    }

    @Test func valueExtractionGuardsMissingFieldsAndCopiesNotesURL() {
        let store = EKEventStore()
        let cal = EKCalendar(for: .event, eventStore: store)
        let color = CGColor(srgbRed: 0.2, green: 0.5, blue: 0.9, alpha: 1)
        let details = [cal.calendarIdentifier: EventReader.CalendarDetails(id: cal.calendarIdentifier, title: "Work", color: color)]

        let missingCalendar = EKEvent(eventStore: store)
        missingCalendar.startDate = Date(timeIntervalSince1970: 1_000)
        missingCalendar.endDate = Date(timeIntervalSince1970: 2_000)
        #expect(EventReader.value(of: missingCalendar, details: details) == nil)

        let missingDates = EKEvent(eventStore: store)
        missingDates.calendar = cal
        #expect(EventReader.value(of: missingDates, details: details) == nil)

        let valid = EKEvent(eventStore: store)
        valid.calendar = cal
        valid.title = "Standup"
        valid.startDate = Date(timeIntervalSince1970: 1_000)
        valid.endDate = Date(timeIntervalSince1970: 4_600)
        valid.location = "Room 2"
        valid.notes = "Join https://meet.google.com/abc-defg-hij"
        let copied = EventReader.value(of: valid, details: details)
        #expect(copied?.title == "Standup")
        #expect(copied?.calendarTitle == "Work")
        #expect(copied?.location == "Room 2")
        #expect(copied?.meetingURL?.absoluteString == "https://meet.google.com/abc-defg-hij")
    }

    @Test func participantStatusMapsCleanly() {
        #expect(EventReader.response(to: .accepted) == .accepted)
        #expect(EventReader.response(to: .declined) == .declined)
        #expect(EventReader.response(to: .tentative) == .tentative)
        #expect(EventReader.response(to: .pending) == .pending)
        #expect(EventReader.response(to: .unknown) == .other)
    }
}
