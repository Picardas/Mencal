import AppKit
import Foundation
import Synchronization
import Testing
@testable import Mencal

@MainActor
@Suite(.serialized) struct CalendarAppTests {
    @Test func appleCalendarIsAlwaysOfferedFirst() throws {
        let first = try #require(CalendarApp.compatible.first)
        #expect(first.isAppleCalendar)
        #expect(CalendarApp.isProtectedAppleCalendarURL(first.url))
    }

    @Test(arguments: [
        "/System/Applications/Calendar.app",
        "/system/applications/calendar.app/",
        "/System/Applications/../Applications/Calendar.app",
    ])
    func acceptsProtectedSystemCalendarPaths(path: String) {
        #expect(CalendarApp.isProtectedAppleCalendarURL(URL(fileURLWithPath: path)))
    }

    @Test(arguments: [
        "/System/Volumes/Data/Applications/Calendar.app",
        "/System/Volumes/Data/System/Applications/Calendar.app",
        "/System/Applications/Calendar.app/../Other.app",
        "/System/Applications/Utilities/Terminal.app",
        "/Applications/Calendar.app",
        "/Users/Shared/Calendar.app",
    ])
    func rejectsWritableOrTraversalCalendarPaths(path: String) {
        #expect(!CalendarApp.isProtectedAppleCalendarURL(URL(fileURLWithPath: path)))
    }

    @Test func rejectsNonFileAndSymlinkedCalendarURLs() throws {
        #expect(!CalendarApp.isProtectedAppleCalendarURL(try #require(URL(string: "https://example.com/System/Applications/Calendar.app"))))
        #expect(!CalendarApp.isProtectedAppleCalendarURL(try #require(URL(string: "ical://ekevent/123"))))

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MencalSSV-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let targetApp = tempDir.appendingPathComponent("FakeCalendar.app", isDirectory: true)
        try FileManager.default.createDirectory(at: targetApp, withIntermediateDirectories: true)
        let symlinkApp = tempDir.appendingPathComponent("Calendar.app", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: symlinkApp, withDestinationURL: targetApp)
        #expect(!CalendarApp.isProtectedAppleCalendarURL(symlinkApp))
    }

    @Test func onlyCalendarAppsAreOffered() {
        // Calendar's import helper also opens calendar files, but isn't a
        // calendar app.
        #expect(!CalendarApp.compatible.contains { $0.bundleID == "com.apple.CalendarFileHandler" })
    }

    @Test(arguments: ["com.example.no-such-calendar", "com.apple.CalendarFileHandler", "com.apple.TextEdit"])
    func aChosenAppThatCantOpenCalendarsFallsBackToTheDefault(bundleID: String) {
        withTestDefaults { defaults in
            defaults.set(bundleID, forKey: PrefKey.calendarApp)
            #expect(CalendarApp.current(defaults: defaults) == CalendarApp.systemDefault)
        }
    }

    @Test func noChoiceFollowsTheDefault() {
        withTestDefaults { defaults in
            #expect(CalendarApp.current(defaults: defaults) == CalendarApp.systemDefault)
        }
    }

    @Test func choosingAppleCalendarGivesAppleCalendar() {
        withTestDefaults { defaults in
            defaults.set("com.apple.iCal", forKey: PrefKey.calendarApp)
            #expect(CalendarApp.current(defaults: defaults).isAppleCalendar)
        }
    }

    @Test func everyOfferedAppCanBeChosen() {
        withTestDefaults { defaults in
            for app in CalendarApp.compatible {
                defaults.set(app.bundleID, forKey: PrefKey.calendarApp)
                #expect(CalendarApp.current(defaults: defaults) == app)
            }
        }
    }

    // MARK: - The event link

    @Test func theEventLinkEncodesEverythingButUnreservedCharacters() throws {
        let london = gregorian("Europe/London")
        let start = date(london, 2027, 1, 15, 9)
        let shown = event(start, start.addingTimeInterval(3_600), itemID: "a/b?c#d%e+f g-h._~Z9")
        let link = try #require(CalendarApp.eventLink(for: shown))
        #expect(link.absoluteString
            == "ical://ekevent/20270115T090000Z/a%2Fb%3Fc%23d%25e%2Bf%20g-h._~Z9?method=show&options=more")
    }

    @Test func aRepeatingEventsOccurrenceIsItsUTCStart() throws {
        // 00:30 in London in summer (UTC+1) is 23:30 the day before in UTC.
        let london = gregorian("Europe/London")
        let start = date(london, 2027, 7, 15, 0, 30)
        let link = try #require(CalendarApp.eventLink(for: event(start, start.addingTimeInterval(1_800), itemID: "id")))
        #expect(link.absoluteString.hasPrefix("ical://ekevent/20270714T233000Z/id?"))
    }

    /// The link for an all-day event on `day` (midnight to midnight) in `zone`.
    private func allDayLink(_ zone: String, _ year: Int, _ month: Int, _ day: Int, days: Int = 1) throws -> String {
        let calendar = gregorian(zone)
        let start = date(calendar, year, month, day)
        let end = try #require(calendar.date(byAdding: .day, value: days, to: start))
        let shown = event(start, end, allDay: true, itemID: "id")
        return try #require(CalendarApp.eventLink(for: shown, timeZone: calendar.timeZone)).absoluteString
    }

    @Test(arguments: [
        "Asia/Tokyo", "Pacific/Auckland", "Pacific/Kiritimati", "Europe/Berlin",
        "Europe/London", "America/New_York", "Pacific/Pago_Pago",
    ])
    func anAllDayEventLinksToItsOwnDateAtMidnightUTC(zone: String) throws {
        // Calendar reads only the date: 2 Dec, whatever the 2 Dec's midnight is in UTC.
        #expect(try allDayLink(zone, 2026, 12, 2) == "ical://ekevent/20261202T000000Z/id?method=show&options=more")
    }

    @Test func anAllDayEventEastOfUTCDoesntLinkToTheDayBefore() throws {
        // Midnight on 2 Dec in Tokyo is 15:00 on 1 Dec in UTC, the day Calendar would open.
        let tokyo = gregorian("Asia/Tokyo")
        #expect(date(tokyo, 2026, 12, 2).formatted(.iso8601).hasPrefix("2026-12-01T15:00:00"))
        #expect(try allDayLink("Asia/Tokyo", 2026, 12, 2).hasPrefix("ical://ekevent/20261202T000000Z/"))
        // Thursday 10 Dec, an occurrence of a weekly all-day event: Calendar finds none on the 9th.
        #expect(try allDayLink("Asia/Tokyo", 2026, 12, 10).hasPrefix("ical://ekevent/20261210T000000Z/"))
        #expect(try allDayLink("Pacific/Auckland", 2026, 12, 10).hasPrefix("ical://ekevent/20261210T000000Z/"))
    }

    @Test func anAllDayEventInLondonInSummerIsEastOfUTCToo() throws {
        // British Summer Time is UTC+1: 15 Jul starts at 23:00 on the 14th in UTC.
        #expect(try allDayLink("Europe/London", 2027, 7, 15).hasPrefix("ical://ekevent/20270715T000000Z/"))
    }

    @Test func anAllDayEventKeepsItsDateAcrossAClockChange() throws {
        // Auckland goes from UTC+12 to UTC+13 at 02:00 on 27 Sep 2026, London from UTC+1
        // to UTC+0 at 02:00 on 25 Oct 2026, New York from UTC-5 to UTC-4 on 8 Mar 2026.
        #expect(try allDayLink("Pacific/Auckland", 2026, 9, 27).hasPrefix("ical://ekevent/20260927T000000Z/"))
        #expect(try allDayLink("Pacific/Auckland", 2026, 9, 28).hasPrefix("ical://ekevent/20260928T000000Z/"))
        #expect(try allDayLink("Europe/London", 2026, 10, 25).hasPrefix("ical://ekevent/20261025T000000Z/"))
        #expect(try allDayLink("Europe/London", 2026, 10, 26).hasPrefix("ical://ekevent/20261026T000000Z/"))
        #expect(try allDayLink("America/New_York", 2026, 3, 8).hasPrefix("ical://ekevent/20260308T000000Z/"))
        // Santiago skips midnight on 6 Sep 2026: the day, and the event, starts at 01:00.
        #expect(try allDayLink("America/Santiago", 2026, 9, 6).hasPrefix("ical://ekevent/20260906T000000Z/"))
    }

    @Test func aMultiDayAllDayEventLinksToItsFirstDay() throws {
        // 2 to 4 Dec, from whichever of its days it's opened.
        #expect(try allDayLink("Asia/Tokyo", 2026, 12, 2, days: 3).hasPrefix("ical://ekevent/20261202T000000Z/"))
        #expect(try allDayLink("America/New_York", 2026, 12, 2, days: 3).hasPrefix("ical://ekevent/20261202T000000Z/"))
    }

    @Test func anAllDayEventUsesTheSystemTimeZoneByDefault() throws {
        let calendar = gregorian(TimeZone.current.identifier)
        let start = date(calendar, 2026, 12, 2)
        let shown = event(start, start.addingTimeInterval(86_400), allDay: true, itemID: "id")
        #expect(CalendarApp.eventLink(for: shown) == CalendarApp.eventLink(for: shown, timeZone: .current))
        #expect(try #require(CalendarApp.eventLink(for: shown)).absoluteString.hasPrefix("ical://ekevent/20261202T000000Z/"))
    }

    @Test func aTimedEventStillLinksToItsUTCStartInAnyTimeZone() throws {
        // 08:00 on 2 Dec in Tokyo is 23:00 on 1 Dec in UTC; the time zone passed doesn't matter.
        let tokyo = gregorian("Asia/Tokyo")
        let start = date(tokyo, 2026, 12, 2, 8)
        for end in [start.addingTimeInterval(3_600), date(tokyo, 2026, 12, 4, 18)] {
            let shown = event(start, end, itemID: "id")
            for zone in ["Asia/Tokyo", "America/New_York", "GMT"] {
                let link = try #require(CalendarApp.eventLink(for: shown, timeZone: gregorian(zone).timeZone))
                #expect(link.absoluteString == "ical://ekevent/20261201T230000Z/id?method=show&options=more")
            }
        }
    }

    // MARK: - The day link

    @Test func dayLinkUsesReferenceDateSecondsAndRejectsNonFiniteDates() throws {
        #expect(try #require(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: 0))).absoluteString == "calshow:0")
        #expect(try #require(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: 816_912_000.75))).absoluteString == "calshow:816912000")
        #expect(try #require(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: -86_400))).absoluteString == "calshow:-86400")
        #expect(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: .nan)) == nil)
        #expect(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: .infinity)) == nil)
        #expect(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: -.infinity)) == nil)
    }

    // MARK: - Opening, with fallbacks

    private struct Failed: Error {}

    private func app(_ id: String) -> CalendarApp {
        CalendarApp(bundleID: id, url: URL(fileURLWithPath: "/Applications/\(id).app"), name: id)
    }

    /// Opens through an opener that fails for `failing` and records every attempt, in order.
    private func attempts(opening first: CalendarApp, fallbacks: [CalendarApp], failing: Set<String>) -> [String] {
        let tried = Mutex<[String]>([])
        CalendarApp.open(first, fallbacks: fallbacks) { app, done in
            tried.withLock { $0.append(app.bundleID) }
            done(failing.contains(app.bundleID) ? Failed() : nil)
        }
        return tried.withLock { $0 }
    }

    @Test func aFailedOpenFallsBackToTheDefaultThenAppleCalendar() {
        let chosen = app("com.example.chosen")
        let defaultApp = app("com.example.default")
        #expect(attempts(opening: chosen, fallbacks: [defaultApp, .appleCalendar], failing: [chosen.bundleID, defaultApp.bundleID])
            == [chosen.bundleID, defaultApp.bundleID, "com.apple.iCal"])
        // The first that opens ends it.
        #expect(attempts(opening: chosen, fallbacks: [defaultApp, .appleCalendar], failing: [chosen.bundleID])
            == [chosen.bundleID, defaultApp.bundleID])
        #expect(attempts(opening: chosen, fallbacks: [defaultApp, .appleCalendar], failing: [])
            == [chosen.bundleID])
    }

    @Test func theFallbacksSkipTheAppThatFailed() {
        // The chosen app is also the default: it isn't tried twice.
        let chosen = app("com.example.chosen")
        #expect(attempts(opening: chosen, fallbacks: [chosen, .appleCalendar], failing: [chosen.bundleID])
            == [chosen.bundleID, "com.apple.iCal"])
        // Everything fails: each is tried once, then it stops.
        #expect(attempts(opening: .appleCalendar, fallbacks: [chosen, .appleCalendar], failing: [chosen.bundleID, "com.apple.iCal"])
            == ["com.apple.iCal", chosen.bundleID])
    }
}
