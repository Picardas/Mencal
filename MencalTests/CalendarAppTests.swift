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

    @Test(arguments: [
        "/System/Library/CoreServices/MacInCallService.app",
        "/system/library/coreservices/macincallservice.app/",
        "/System/Library/CoreServices/../CoreServices/MacInCallService.app",
    ])
    func acceptsProtectedCoreServicesAppPaths(path: String) {
        #expect(CalendarApp.isProtectedCoreServicesAppURL(URL(fileURLWithPath: path), appName: "MacInCallService.app"))
    }

    @Test(arguments: [
        "/System/Volumes/Data/System/Library/CoreServices/MacInCallService.app",
        "/System/Applications/FaceTime.app",
        "/Applications/MacInCallService.app",
    ])
    func rejectsUnprotectedCoreServicesAppPaths(path: String) {
        #expect(!CalendarApp.isProtectedCoreServicesAppURL(URL(fileURLWithPath: path), appName: "MacInCallService.app"))
    }

    @Test func rejectsNonFileAndSymlinkedCoreServicesAppURLs() throws {
        #expect(!CalendarApp.isProtectedCoreServicesAppURL(
            try #require(URL(string: "https://example.com/System/Library/CoreServices/MacInCallService.app")),
            appName: "MacInCallService.app"
        ))

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MencalCoreServicesSSV-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let targetApp = tempDir.appendingPathComponent("FakeCall.app", isDirectory: true)
        try FileManager.default.createDirectory(at: targetApp, withIntermediateDirectories: true)
        let symlinkApp = tempDir.appendingPathComponent("MacInCallService.app", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: symlinkApp, withDestinationURL: targetApp)
        #expect(!CalendarApp.isProtectedCoreServicesAppURL(symlinkApp, appName: "MacInCallService.app"))
    }

    @Test(arguments: [
        "/System/Library/CoreServices/MacInCallService.app",
        "/System/Applications/FaceTime.app",
        "/System/Applications/Phone.app",
    ])
    func faceTimeAudioAcceptsProtectedSystemHandlers(path: String) throws {
        let link = try #require(URL(string: "facetime-audio://user@example.com"))
        let expected = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        let resolved = MeetingLinkOpener.faceTimeAudioApplicationURL(
            for: link,
            systemHandler: { _ in URL(fileURLWithPath: path) },
            fileExists: { _ in false }
        )
        #expect(resolved == expected)
    }

    @Test func faceTimeAudioRejectsUntrustedHandlerAndFallsBackSafely() throws {
        let link = try #require(URL(string: "facetime-audio://user@example.com"))
        let fallbackPath = URL(fileURLWithPath: "/System/Library/CoreServices/MacInCallService.app")
            .resolvingSymlinksInPath().standardizedFileURL

        let withFallback = MeetingLinkOpener.faceTimeAudioApplicationURL(
            for: link,
            systemHandler: { _ in URL(fileURLWithPath: "/Applications/FakeCall.app") },
            fileExists: { $0 == fallbackPath.path }
        )
        #expect(withFallback == fallbackPath)

        let withoutFallback = MeetingLinkOpener.faceTimeAudioApplicationURL(
            for: link,
            systemHandler: { _ in URL(fileURLWithPath: "/Applications/FakeCall.app") },
            fileExists: { _ in false }
        )
        #expect(withoutFallback == nil)

        let noHandlerNoFallback = MeetingLinkOpener.faceTimeAudioApplicationURL(
            for: link,
            systemHandler: { _ in nil },
            fileExists: { _ in false }
        )
        #expect(noHandlerNoFallback == nil)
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

    @Test func dayLinkFormatsUTCGregorianDateAndRejectsInvalidDates() throws {
        #expect(try #require(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: 0))).absoluteString
            == "ical://date/2001-01-01_00-00-00?method=show&view=day")
        #expect(try #require(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: 816_912_000.75))).absoluteString
            == "ical://date/2026-11-21_00-00-00?method=show&view=day")
        #expect(try #require(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: -86_400))).absoluteString
            == "ical://date/2000-12-31_00-00-00?method=show&view=day")
        #expect(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: .nan)) == nil)
        #expect(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: .infinity)) == nil)
        #expect(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: -.infinity)) == nil)

        let gmt = gregorian("GMT")
        let yearZero = try #require(gmt.date(from: DateComponents(era: 0, year: 1, month: 12, day: 31)))
        let yearTenThousand = try #require(gmt.date(from: DateComponents(era: 1, year: 10_000, month: 1, day: 1)))
        #expect(CalendarApp.dayLink(for: yearZero) == nil)
        #expect(CalendarApp.dayLink(for: yearTenThousand) == nil)
    }

    @Test(arguments: [
        ("Asia/Tokyo", 2026, 12, 2),
        ("Pacific/Auckland", 2026, 12, 2),
        ("Europe/Berlin", 2026, 12, 2),
        ("Europe/London", 2026, 12, 2),
        ("Europe/London", 2027, 7, 15),
        ("America/New_York", 2026, 12, 2),
        ("America/Santiago", 2026, 9, 6),
        ("Pacific/Pago_Pago", 2026, 12, 2),
    ])
    func dayLinkRoundTripsAsCalendarAppExpects(zone: String, year: Int, month: Int, dayOfMonth: Int) throws {
        let calendar = gregorian(zone)
        let localDay = calendar.startOfDay(for: date(calendar, year, month, dayOfMonth))
        let link = try #require(CalendarApp.dayLink(for: localDay))
        #expect(link.scheme == "ical")
        #expect(link.host() == "date")
        #expect(link.query() == "method=show&view=day")

        let stamp = link.path().trimmingPrefix("/")
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.locale = Locale(identifier: "en_US_POSIX")
        let parsed = try #require(parser.date(from: String(stamp)))
        #expect(parsed == localDay)
        #expect(calendar.isDate(parsed, inSameDayAs: localDay))
    }

    // MARK: - New event ICS template

    @Test func newEventICSUsesStrictCRLFAndNoInvitationFields() throws {
        let utc = gregorian("GMT")
        let day = date(utc, 2026, 11, 21)
        let now = date(utc, 2026, 11, 21, 9, 30).addingTimeInterval(45)
        let ics = try #require(CalendarApp.newEventICS(
            for: day,
            timeZone: utc.timeZone,
            uid: "TEST-UID-1",
            now: now,
            title: "New Event"
        ))

        #expect(ics.hasSuffix("\r\n"))
        let withoutCRLF = ics.replacingOccurrences(of: "\r\n", with: "")
        #expect(!withoutCRLF.contains("\n"))
        #expect(!withoutCRLF.contains("\r"))

        let lines = ics.components(separatedBy: "\r\n").dropLast()
        #expect(Array(lines) == [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//Picardas//Mencal//EN",
            "BEGIN:VEVENT",
            "UID:TEST-UID-1@mencal.local",
            "DTSTAMP:20261121T093045Z",
            "DTSTART;VALUE=DATE:20261121",
            "DTEND;VALUE=DATE:20261122",
            "SUMMARY:New Event",
            "END:VEVENT",
            "END:VCALENDAR",
        ])
        #expect(!lines.contains { $0.hasPrefix("METHOD:") })
        #expect(!lines.contains { $0.hasPrefix("ORGANIZER:") || $0.hasPrefix("ORGANIZER;") })
        #expect(!lines.contains { $0.hasPrefix("ATTENDEE:") || $0.hasPrefix("ATTENDEE;") })
    }

    @Test(arguments: [
        ("GMT", 2026, 1, 31, "20260131", "20260201"),
        ("GMT", 2026, 12, 31, "20261231", "20270101"),
        ("GMT", 2028, 2, 28, "20280228", "20280229"),
        ("GMT", 2028, 2, 29, "20280229", "20280301"),
        ("Asia/Tokyo", 2026, 12, 2, "20261202", "20261203"),
        ("Pacific/Auckland", 2026, 12, 2, "20261202", "20261203"),
        ("America/New_York", 2026, 12, 2, "20261202", "20261203"),
        ("Pacific/Pago_Pago", 2026, 12, 2, "20261202", "20261203"),
        ("America/Santiago", 2026, 9, 6, "20260906", "20260907"),
    ])
    func newEventICSDatesHandleBoundariesTimeZonesAndDST(
        zone: String,
        year: Int,
        month: Int,
        dayOfMonth: Int,
        expectedStart: String,
        expectedEnd: String
    ) throws {
        let calendar = gregorian(zone)
        let localDay = calendar.startOfDay(for: date(calendar, year, month, dayOfMonth))
        let ics = try #require(CalendarApp.newEventICS(for: localDay, timeZone: calendar.timeZone, uid: "u", now: localDay))
        let lines = ics.components(separatedBy: "\r\n")
        #expect(lines.contains("DTSTART;VALUE=DATE:\(expectedStart)"))
        #expect(lines.contains("DTEND;VALUE=DATE:\(expectedEnd)"))
    }

    @Test func newEventICSEscapesSummaryAndSanitizesUID() throws {
        let utc = gregorian("GMT")
        let day = date(utc, 2026, 5, 10)
        let ics = try #require(CalendarApp.newEventICS(
            for: day,
            timeZone: utc.timeZone,
            uid: "bad\r\nUID\t\u{0007}\u{007F}\u{200B}123",
            now: day,
            title: "Plan\\Review, Part 1; Next\r\nLine\nEnd"
        ))
        let lines = ics.components(separatedBy: "\r\n")
        #expect(lines.contains("UID:badUID123@mencal.local"))
        #expect(lines.contains("SUMMARY:Plan\\\\Review\\, Part 1\\; Next Line End"))

        let emptyUIDICS = try #require(CalendarApp.newEventICS(
            for: day,
            timeZone: utc.timeZone,
            uid: "\r\n\u{0000}\u{200B}",
            now: day,
            title: "New Event"
        ))
        let uidLine = try #require(emptyUIDICS.components(separatedBy: "\r\n").first { $0.hasPrefix("UID:") })
        let uidValue = String(uidLine.dropFirst("UID:".count))
        #expect(uidValue.hasSuffix("@mencal.local"))
        #expect(uidValue.count > "@mencal.local".count)
    }

    @Test func newEventICSRejectsInvalidDates() throws {
        let utc = gregorian("GMT")
        let valid = date(utc, 2026, 11, 21)
        #expect(CalendarApp.newEventICS(for: Date(timeIntervalSinceReferenceDate: .nan), timeZone: utc.timeZone, now: valid) == nil)
        #expect(CalendarApp.newEventICS(for: Date(timeIntervalSinceReferenceDate: .infinity), timeZone: utc.timeZone, now: valid) == nil)
        #expect(CalendarApp.newEventICS(for: valid, timeZone: utc.timeZone, now: Date(timeIntervalSinceReferenceDate: .nan)) == nil)
        #expect(CalendarApp.newEventICS(for: valid, timeZone: utc.timeZone, now: Date(timeIntervalSinceReferenceDate: -.infinity)) == nil)

        let yearZero = try #require(utc.date(from: DateComponents(era: 0, year: 1, month: 12, day: 31)))
        let lastValidDay = try #require(utc.date(from: DateComponents(era: 1, year: 9999, month: 12, day: 31)))
        #expect(CalendarApp.newEventICS(for: yearZero, timeZone: utc.timeZone, now: valid) == nil)
        #expect(CalendarApp.newEventICS(for: lastValidDay, timeZone: utc.timeZone, now: valid) == nil)
        #expect(CalendarApp.newEventICS(for: valid, timeZone: utc.timeZone, now: yearZero) == nil)
    }

    @Test func appSupportsICSVerifiesAppleAndThirdPartyHandlers() {
        #expect(CalendarApp.appSupportsICS(.appleCalendar, icsHandlers: { [] }))

        let fakeApple = CalendarApp(
            bundleID: "com.apple.iCal",
            url: URL(fileURLWithPath: "/Applications/FakeCalendar.app"),
            name: "Calendar"
        )
        #expect(!CalendarApp.appSupportsICS(fakeApple, icsHandlers: { [fakeApple.url] }))

        let thirdParty = app("com.example.fantastical")
        #expect(CalendarApp.appSupportsICS(thirdParty, icsHandlers: { [thirdParty.url] }))
        #expect(!CalendarApp.appSupportsICS(thirdParty, icsHandlers: { [app("com.example.other").url] }))
    }

    @Test func cleanupNewEventTemplatesRespectsAgeExtensionAndMissingDirectory() throws {
        let missingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MencalMissingICS-\(UUID().uuidString)", isDirectory: true)
        CalendarApp.cleanupNewEventTemplates(olderThan: nil, in: missingDir)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MencalICS-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let oldICS = tempDir.appendingPathComponent("old.ics")
        let freshICS = tempDir.appendingPathComponent("fresh.ics")
        let keepTXT = tempDir.appendingPathComponent("notes.txt")
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

        try Data("old".utf8).write(to: oldICS)
        try Data("fresh".utf8).write(to: freshICS)
        try Data("keep".utf8).write(to: keepTXT)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-120)], ofItemAtPath: oldICS.path)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-10)], ofItemAtPath: freshICS.path)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-120)], ofItemAtPath: keepTXT.path)

        CalendarApp.cleanupNewEventTemplates(olderThan: 60, in: tempDir, now: now)
        #expect(!FileManager.default.fileExists(atPath: oldICS.path))
        #expect(FileManager.default.fileExists(atPath: freshICS.path))
        #expect(FileManager.default.fileExists(atPath: keepTXT.path))

        CalendarApp.cleanupNewEventTemplates(olderThan: nil, in: tempDir, now: now)
        #expect(!FileManager.default.fileExists(atPath: freshICS.path))
        #expect(FileManager.default.fileExists(atPath: keepTXT.path))
    }

    @Test func openNewEventWritesTemplateAndSchedulesCleanupOnSuccess() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MencalOpenICS-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let utc = gregorian("GMT")
        let day = date(utc, 2026, 11, 21)
        let openedURL = Mutex<URL?>(nil)
        let cleanedURL = Mutex<URL?>(nil)
        let fellBack = Mutex(false)

        CalendarApp.openNewEvent(
            for: .appleCalendar,
            on: day,
            timeZone: utc.timeZone,
            directory: tempDir,
            icsHandlers: { [] },
            fileOpener: { url, _, done in
                openedURL.withLock { $0 = url }
                done(nil)
            },
            fallback: { _, _ in
                fellBack.withLock { $0 = true }
            },
            scheduleCleanup: { url in
                cleanedURL.withLock { $0 = url }
            }
        )

        let fileURL = try #require(openedURL.withLock { $0 })
        #expect(cleanedURL.withLock { $0 } == fileURL)
        #expect(!fellBack.withLock { $0 })
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(content.contains("DTSTART;VALUE=DATE:20261121\r\n"))
        #expect(content.contains("DTEND;VALUE=DATE:20261122\r\n"))
    }

    @Test func openNewEventDeletesTemplateAndFallsBackOnOpenFailure() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MencalOpenICSError-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let utc = gregorian("GMT")
        let day = date(utc, 2026, 11, 21)
        let openedURL = Mutex<URL?>(nil)
        let cleaned = Mutex(false)
        let fellBack = Mutex(false)

        CalendarApp.openNewEvent(
            for: .appleCalendar,
            on: day,
            timeZone: utc.timeZone,
            directory: tempDir,
            icsHandlers: { [] },
            fileOpener: { url, _, done in
                openedURL.withLock { $0 = url }
                done(Failed())
            },
            fallback: { _, _ in
                fellBack.withLock { $0 = true }
            },
            scheduleCleanup: { _ in
                cleaned.withLock { $0 = true }
            }
        )

        #expect(fellBack.withLock { $0 })
        #expect(!cleaned.withLock { $0 })
        if let fileURL = openedURL.withLock({ $0 }) {
            #expect(!FileManager.default.fileExists(atPath: fileURL.path))
        }
    }

    @Test func openNewEventSkipsTemplateWhenAppCannotHandleICS() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MencalOpenICSNoHandler-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let thirdParty = app("com.example.noics")
        let opened = Mutex(false)
        let fellBack = Mutex(false)

        CalendarApp.openNewEvent(
            for: thirdParty,
            on: date(gregorian("GMT"), 2026, 11, 21),
            directory: tempDir,
            icsHandlers: { [] },
            fileOpener: { _, _, done in
                opened.withLock { $0 = true }
                done(nil)
            },
            fallback: { _, _ in
                fellBack.withLock { $0 = true }
            },
            scheduleCleanup: { _ in }
        )

        #expect(!opened.withLock { $0 })
        #expect(fellBack.withLock { $0 })
        #expect(!FileManager.default.fileExists(atPath: tempDir.path))
    }

    @Test func newEventTitleReflectsTodayAndOtherDays() {
        var calendar = gregorian("GMT")
        calendar.locale = Locale(identifier: "en_US")
        let today = date(calendar, 2026, 11, 21)
        let otherDay = date(calendar, 2026, 11, 25)
        #expect(CalendarApp.appleCalendar.newEventTitle(for: today, today: today, calendar: calendar) == "New Event Today…")
        let otherTitle = CalendarApp.appleCalendar.newEventTitle(for: otherDay, today: today, calendar: calendar)
        #expect(otherTitle.hasPrefix("New Event on "))
        #expect(otherTitle.hasSuffix("…"))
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
