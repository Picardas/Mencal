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

    @Test func appleCalendarRejectsNonSSVPaths() throws {
        #expect(CalendarApp.isProtectedAppleCalendarURL(URL(fileURLWithPath: "/System/Applications/Calendar.app")))
        #expect(CalendarApp.isProtectedAppleCalendarURL(URL(fileURLWithPath: "/system/applications/calendar.app/")))
        #expect(!CalendarApp.isProtectedAppleCalendarURL(URL(fileURLWithPath: "/System/Volumes/Data/Applications/Calendar.app")))
        #expect(!CalendarApp.isProtectedAppleCalendarURL(URL(fileURLWithPath: "/System/Applications/Calendar.app/../Other.app")))
        #expect(!CalendarApp.isProtectedAppleCalendarURL(URL(fileURLWithPath: "/Applications/Calendar.app")))
        let webURL = try #require(URL(string: "https://example.com/System/Applications/Calendar.app"))
        #expect(!CalendarApp.isProtectedAppleCalendarURL(webURL))
    }

    @Test func onlyCalendarAppsAreOffered() {
        // Calendar's import helper also opens calendar files, but isn't a
        // calendar app.
        #expect(!CalendarApp.compatible.contains { $0.bundleID == "com.apple.CalendarFileHandler" })
    }

    @Test func appleCalendarKeepsItsWording() {
        let calendar = CalendarApp.appleCalendar
        #expect(calendar.openTitle == String(localized: "Open Calendar"))
        #expect(calendar.moreEventsTitle(3) == String(localized: "\(3) more events in Calendar"))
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

    // MARK: - The day link

    @Test func theDayLinkUsesCalshowReferenceDateSeconds() throws {
        let london = gregorian("Europe/London")
        let day = date(london, 2026, 11, 20)
        let link = try #require(CalendarApp.dayLink(for: day))
        #expect(link.scheme == "calshow")
        #expect(link.absoluteString == "calshow:\(Int64(day.timeIntervalSinceReferenceDate))")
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
