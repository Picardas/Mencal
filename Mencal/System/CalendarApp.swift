import AppKit
import Dispatch
import Foundation
import os
import UniformTypeIdentifiers

/// The calendar app that everything which isn't read-only is handed to: the
/// one chosen in Settings, otherwise the Mac's default calendar app (the one
/// that opens calendar links, as set in Calendar › Settings › General),
/// otherwise Apple's Calendar. Only apps macOS offers for calendar links can
/// be chosen, so it's always a real calendar app.
nonisolated struct CalendarApp: Identifiable, Equatable, Sendable {
    let bundleID: String
    let url: URL
    /// The app's name as Finder shows it.
    let name: String

    var id: String { bundleID }

    /// Apple's Calendar, which alone can open a specific event.
    var isAppleCalendar: Bool { bundleID == Self.appleCalendarID }

    private static let appleCalendarID = "com.apple.iCal"
    private static let appleCalendarURL = URL(fileURLWithPath: "/System/Applications/Calendar.app")
    /// Any calendar subscription link: macOS answers with the apps that open
    /// these, as Calendar's own "Default calendar app" setting lists them.
    private static let calendarLink = URL(string: "webcal://example.com")!

    private static let log = Logger(category: "CalendarApp")

    /// Internal for tests, which make apps that aren't installed.
    init(bundleID: String, url: URL, name: String) {
        self.bundleID = bundleID
        self.url = url
        self.name = name
    }

    /// Whether `url` resolves to a protected system app on the Signed System Volume rather than a
    /// writable path (such as `/System/Volumes/Data/...`) or another app claiming its identifier.
    nonisolated static func isProtectedSystemAppURL(_ url: URL, appName: String) -> Bool {
        guard url.isFileURL else { return false }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        return isProtectedResolvedSystemAppURL(resolved, appName: appName)
    }

    /// Whether `url` resolves to a protected system app under `/System/Library/CoreServices` on
    /// the Signed System Volume rather than a writable path or another app claiming its identifier.
    nonisolated static func isProtectedCoreServicesAppURL(_ url: URL, appName: String) -> Bool {
        guard url.isFileURL else { return false }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        return resolved.pathComponents.map { $0.lowercased() } == ["/", "system", "library", "coreservices", appName.lowercased()]
    }

    private nonisolated static func isProtectedResolvedSystemAppURL(_ resolved: URL, appName: String) -> Bool {
        resolved.pathComponents.map { $0.lowercased() } == ["/", "system", "applications", appName.lowercased()]
    }

    /// Whether `url` resolves to Apple's Calendar on the Signed System Volume rather than a
    /// writable path (such as `/System/Volumes/Data/...`) or another app claiming its identifier.
    nonisolated static func isProtectedAppleCalendarURL(_ url: URL) -> Bool {
        isProtectedSystemAppURL(url, appName: "Calendar.app")
    }

    private init?(url: URL) {
        guard url.isFileURL else { return nil }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        if Self.isProtectedResolvedSystemAppURL(resolved, appName: "Calendar.app") {
            self.init(
                bundleID: Self.appleCalendarID,
                url: resolved,
                name: FileManager.default.displayName(atPath: resolved.path)
            )
            return
        }
        guard let bundleID = Bundle(url: resolved)?.bundleIdentifier,
              // Calendar's import helper isn't a calendar app.
              bundleID != "com.apple.CalendarFileHandler",
              bundleID != Self.appleCalendarID
        else { return nil }
        self.init(bundleID: bundleID, url: resolved, name: FileManager.default.displayName(atPath: resolved.path))
    }

    static let appleCalendar: CalendarApp = CalendarApp(url: appleCalendarURL)
        ?? CalendarApp(bundleID: appleCalendarID, url: appleCalendarURL, name: String(localized: "Calendar"))

    /// The apps macOS offers for calendar links: Apple's Calendar first,
    /// then the others by name.
    static var compatible: [CalendarApp] {
        var seen: Set = [appleCalendarID]
        let others = NSWorkspace.shared.urlsForApplications(toOpen: calendarLink)
            .compactMap(CalendarApp.init(url:))
            .filter { seen.insert($0.bundleID).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return [appleCalendar] + others
    }

    /// The Mac's default calendar app. Looked up each time: macOS doesn't
    /// announce changes to it.
    static var systemDefault: CalendarApp {
        NSWorkspace.shared.urlForApplication(toOpen: calendarLink).flatMap(CalendarApp.init(url:)) ?? appleCalendar
    }

    /// The app to use now: the one chosen in Settings while it's still
    /// installed and offered for calendar links, otherwise the default.
    static var current: CalendarApp { current(defaults: .standard) }

    /// `current`, with the settings read from `defaults`. Only the chosen app's own copies are
    /// looked at (rather than a `Bundle` built for every calendar app), and the first of them that
    /// macOS offers for calendar links is used, so a second copy of the app doesn't count against it.
    static func current(defaults: UserDefaults) -> CalendarApp {
        current(chosenBundleID: defaults.string(forKey: PrefKey.calendarApp) ?? PrefDefault.calendarApp)
    }

    static func current(chosenBundleID chosen: String) -> CalendarApp {
        guard !chosen.isEmpty else { return systemDefault }
        if chosen == appleCalendarID { return appleCalendar }
        let workspace = NSWorkspace.shared
        let copies = Set(workspace.urlsForApplications(withBundleIdentifier: chosen).map(\.standardizedFileURL))
        guard let url = workspace.urlsForApplications(toOpen: calendarLink).first(where: { copies.contains($0.standardizedFileURL) }),
              let app = CalendarApp(url: url), app.bundleID == chosen
        else { return systemDefault }
        return app
    }

    // MARK: - Opening

    /// Opens the app. If it can't be opened (it's been removed since, say), the Mac's default
    /// calendar app is opened instead, and failing that Apple's Calendar.
    func open() {
        Self.open(self, fallbacks: [Self.systemDefault, Self.appleCalendar])
    }

    /// Opens an app and calls back, on any thread, with the error if it couldn't be opened.
    typealias Opener = @Sendable (CalendarApp, @escaping @Sendable ((any Error)?) -> Void) -> Void

    /// NSWorkspace's: the app opener every caller but the tests uses.
    static let workspaceOpener: Opener = { app, done in
        NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            done(error)
        }
    }

    /// Opens `app`, then each of `fallbacks` in turn while opening fails, skipping `app` itself.
    /// The opener is a parameter for the tests.
    static func open(_ app: CalendarApp, fallbacks: [CalendarApp], opener: @escaping Opener = workspaceOpener) {
        opener(app) { error in
            guard let error else { return }
            logFailure(opening: app, error)
            let rest = fallbacks.filter { $0 != app }
            guard let next = rest.first else { return }
            open(next, fallbacks: Array(rest.dropFirst()), opener: opener)
        }
    }

    private static func logFailure(opening app: CalendarApp, _ error: any Error) {
        let error = error as NSError
        // Which app the user chose is theirs: private. Whether it was Apple's tells support which path failed.
        log.error("""
            Couldn't open \(app.bundleID, privacy: .private) (Apple's Calendar: \(app.isAppleCalendar, privacy: .public)): \
            \(error.domain, privacy: .public) \(error.code, privacy: .public)
            """)
    }

    /// Shows one occurrence in Apple's Calendar, using its `ical://ekevent/`
    /// URL (undocumented but long-standing); the date in it picks the right
    /// occurrence of a repeating event (see `eventLink(for:timeZone:)`). The
    /// URL goes to Calendar explicitly, never to another app that might claim
    /// `ical://`. Other calendar apps have no standard way to show an event,
    /// so they're just opened, and no event details are sent to them.
    func show(_ event: CalendarEvent) {
        openAppleCalendarURL(Self.eventLink(for: event))
    }

    /// Shows a calendar day in Apple's Calendar in Day view using its `ical://date/` URL.
    /// Other calendar apps have no standard way to jump to a day, so they're
    /// just opened.
    func show(day: Date) {
        openAppleCalendarURL(Self.dayLink(for: day))
    }

    // MARK: - New event template handoff

    /// How long temporary `.ics` templates stay on disk so the target calendar app can read them
    /// before Mencal cleans them up.
    static let newEventTemplateCleanupDelay: TimeInterval = 60

    /// Sandbox temporary directory holding short-lived `.ics` new-event templates.
    static var defaultNewEventTemplateDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("NewEventTemplates", isDirectory: true)
    }

    /// Applications macOS reports as capable of opening `.ics` calendar files.
    static func defaultICSHandlers() -> [URL] {
        guard let icsType = UTType("com.apple.ical.ics") ?? UTType(filenameExtension: "ics") else {
            return []
        }
        return NSWorkspace.shared.urlsForApplications(toOpen: icsType)
    }

    /// Whether `app` can safely receive a temporary `.ics` template: Apple's Calendar only when
    /// pinned to the Signed System Volume, or a third-party app listed by LaunchServices as an
    /// `.ics` handler.
    static func appSupportsICS(_ app: CalendarApp, icsHandlers: () -> [URL] = defaultICSHandlers) -> Bool {
        if app.isAppleCalendar {
            return isProtectedAppleCalendarURL(app.url)
        }
        guard app.url.isFileURL else { return false }
        let resolvedApp = app.url.resolvingSymlinksInPath().standardizedFileURL
        return icsHandlers().contains { handler in
            handler.isFileURL && handler.resolvingSymlinksInPath().standardizedFileURL == resolvedApp
        }
    }

    /// Builds a minimal, data-free RFC 5545 all-day `VEVENT` template for `day` (no `METHOD`,
    /// `ORGANIZER`, or `ATTENDEE`) so a calendar app can open its editor on that date.
    static func newEventICS(
        for day: Date,
        timeZone: TimeZone = .autoupdatingCurrent,
        uid: String = UUID().uuidString,
        now: Date = .now,
        title: String = String(localized: "New Event")
    ) -> String? {
        guard day.timeIntervalSinceReferenceDate.isFinite,
              now.timeIntervalSinceReferenceDate.isFinite
        else { return nil }

        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone

        let startComponents = gregorian.dateComponents([.era, .year, .month, .day], from: day)
        guard startComponents.era == 1,
              let startYear = startComponents.year, (1...9999).contains(startYear),
              let startMonth = startComponents.month,
              let startDay = startComponents.day,
              let startMidnight = gregorian.date(from: DateComponents(era: 1, year: startYear, month: startMonth, day: startDay)),
              let nextDayDate = gregorian.date(byAdding: .day, value: 1, to: startMidnight)
        else { return nil }

        let endComponents = gregorian.dateComponents([.era, .year, .month, .day], from: nextDayDate)
        guard endComponents.era == 1,
              let endYear = endComponents.year, (1...9999).contains(endYear),
              let endMonth = endComponents.month,
              let endDay = endComponents.day
        else { return nil }

        let stampComponents = utcGregorian.dateComponents([.era, .year, .month, .day, .hour, .minute, .second], from: now)
        guard stampComponents.era == 1,
              let stampYear = stampComponents.year, (1...9999).contains(stampYear),
              let stampMonth = stampComponents.month,
              let stampDay = stampComponents.day,
              let stampHour = stampComponents.hour,
              let stampMinute = stampComponents.minute,
              let stampSecond = stampComponents.second
        else { return nil }

        let dtstart = String(format: "%04d%02d%02d", locale: nil, startYear, startMonth, startDay)
        let dtend = String(format: "%04d%02d%02d", locale: nil, endYear, endMonth, endDay)
        let dtstamp = String(
            format: "%04d%02d%02dT%02d%02d%02dZ",
            locale: nil,
            stampYear, stampMonth, stampDay, stampHour, stampMinute, stampSecond
        )

        let filteredUID = String(uid.unicodeScalars.filter {
            !$0.properties.isDefaultIgnorableCodePoint
                && $0.value >= 0x20
                && $0.value != 0x7F
                && !($0.value >= 0x80 && $0.value <= 0x9F)
        })
        let safeUID = filteredUID.isEmpty ? UUID().uuidString : filteredUID

        let escapedTitle = title
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")

        return [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//Picardas//Mencal//EN",
            "BEGIN:VEVENT",
            "UID:\(safeUID)@mencal.local",
            "DTSTAMP:\(dtstamp)",
            "DTSTART;VALUE=DATE:\(dtstart)",
            "DTEND;VALUE=DATE:\(dtend)",
            "SUMMARY:\(escapedTitle)",
            "END:VEVENT",
            "END:VCALENDAR",
        ].joined(separator: "\r\n") + "\r\n"
    }

    /// Removes temporary `.ics` templates from `directory`. When `maxAge` is `nil`, every `.ics`
    /// file in `directory` is removed; otherwise only files older than `maxAge` seconds (or whose
    /// modification date can't be read) are removed. Missing directories are ignored.
    static func cleanupNewEventTemplates(
        olderThan maxAge: TimeInterval? = nil,
        in directory: URL = defaultNewEventTemplateDirectory,
        now: Date = .now
    ) {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: []
        ) else { return }

        for entry in entries where entry.pathExtension.lowercased() == "ics" {
            if let maxAge {
                let modified = try? entry.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                if let modified, now.timeIntervalSince(modified) < maxAge {
                    continue
                }
            }
            try? FileManager.default.removeItem(at: entry)
        }
    }

    /// Opens a temporary file with `app` and calls back, on any thread, with any error.
    typealias FileOpener = @Sendable (URL, CalendarApp, @escaping @Sendable ((any Error)?) -> Void) -> Void

    /// `NSWorkspace`'s pinned file opener used outside tests.
    static let workspaceFileOpener: FileOpener = { fileURL, app, done in
        NSWorkspace.shared.open([fileURL], withApplicationAt: app.url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            done(error)
        }
    }

    /// Removes a handed-off `.ics` template after `newEventTemplateCleanupDelay`.
    static let defaultCleanupScheduler: @Sendable (URL) -> Void = { fileURL in
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + newEventTemplateCleanupDelay) {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    /// Hands a minimal all-day `.ics` template for `day` to this calendar app so the user can
    /// create an event there while Mencal remains read-only.
    func newEvent(on day: Date, timeZone: TimeZone = .autoupdatingCurrent) {
        Self.openNewEvent(for: self, on: day, timeZone: timeZone)
    }

    /// Writes a temporary `.ics` template for `day` and opens it with `app`, falling back to
    /// `fallback` if `app` can't handle `.ics` files, the template can't be built or written, or
    /// opening fails. Parameters are injectable for tests.
    static func openNewEvent(
        for app: CalendarApp,
        on day: Date,
        timeZone: TimeZone = .autoupdatingCurrent,
        directory: URL = defaultNewEventTemplateDirectory,
        icsHandlers: () -> [URL] = defaultICSHandlers,
        fileOpener: @escaping FileOpener = workspaceFileOpener,
        fallback: @escaping @Sendable (CalendarApp, Date) -> Void = { app, day in
            app.isAppleCalendar ? app.show(day: day) : app.open()
        },
        scheduleCleanup: @escaping @Sendable (URL) -> Void = defaultCleanupScheduler
    ) {
        guard appSupportsICS(app, icsHandlers: icsHandlers),
              let ics = newEventICS(for: day, timeZone: timeZone)
        else {
            fallback(app, day)
            return
        }

        cleanupNewEventTemplates(olderThan: newEventTemplateCleanupDelay, in: directory)

        let fileURL = directory.appendingPathComponent("NewEvent-\(UUID().uuidString).ics")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(ics.utf8).write(to: fileURL, options: .atomic)
        } catch {
            logFailure(opening: app, error)
            fallback(app, day)
            return
        }

        fileOpener(fileURL, app) { error in
            if let error {
                logFailure(opening: app, error)
                try? FileManager.default.removeItem(at: fileURL)
                fallback(app, day)
            } else {
                scheduleCleanup(fileURL)
            }
        }
    }

    private func openAppleCalendarURL(_ link: URL?) {
        guard isAppleCalendar, let link else { return open() }
        NSWorkspace.shared.open([link], withApplicationAt: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            Self.logFailure(opening: self, error)
            self.open()
        }
    }

    /// `ical://ekevent/<occurrence>/<identifier>?method=show&options=more`. A timed event's
    /// occurrence is its start in UTC (`20270714T233000Z`). An all-day event's is its own date at
    /// midnight, written with a `Z` all the same (`20261202T000000Z`): Calendar reads only the date
    /// of that, so its UTC start, which is the day before anywhere east of UTC, would open the day
    /// before, or no occurrence at all of a repeating event. The date is the one the event's start
    /// falls on in `timeZone`, the system's, where EventKit puts all-day events and Mencal shows
    /// them; tests pass their own. Internal for tests.
    static func eventLink(for event: CalendarEvent, timeZone: TimeZone = .autoupdatingCurrent) -> URL? {
        let occurrence: String
        if event.isAllDay {
            let day = event.start.formatted(
                Date.ISO8601FormatStyle(dateSeparator: .omitted, timeZone: timeZone).year().month().day()
            )
            occurrence = "\(day)T000000Z"
        } else {
            occurrence = event.start.formatted(
                Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted, timeZone: .gmt)
            )
        }
        guard let identifier = event.calendarItemIdentifier.addingPercentEncoding(withAllowedCharacters: identifierCharacters)
        else { return nil }
        return URL(string: "ical://ekevent/\(occurrence)/\(identifier)?method=show&options=more")
    }

    private static let utcGregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// Deep link to open `date` in Apple's Calendar in Day view (`ical://date/<yyyy-MM-dd_HH-mm-ss>?method=show&view=day`).
    /// Formatted as UTC Gregorian POSIX digits to match Calendar.app's `dateFromDateString:` parser;
    /// macOS Calendar does not claim the iOS-only `calshow:` scheme.
    static func dayLink(for date: Date) -> URL? {
        guard date.timeIntervalSinceReferenceDate.isFinite else { return nil }
        let components = utcGregorian.dateComponents([.era, .year, .month, .day, .hour, .minute, .second], from: date)
        guard components.era == 1,
              let year = components.year, (1...9999).contains(year),
              let month = components.month,
              let day = components.day,
              let hour = components.hour,
              let minute = components.minute,
              let second = components.second
        else { return nil }
        let stamp = String(
            format: "%04d-%02d-%02d_%02d-%02d-%02d",
            locale: nil,
            year, month, day, hour, minute, second
        )
        return URL(string: "ical://date/\(stamp)?method=show&view=day")
    }

    /// RFC 3986 unreserved characters; everything else in an identifier is
    /// percent-encoded, so it can't add to the URL's path or query.
    private static let identifierCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    // MARK: - Wording

    // Apple's Calendar keeps its existing wording (and translations); other
    // apps are named.

    var openTitle: String {
        isAppleCalendar ? String(localized: "Open Calendar") : String(localized: "Open \(name)")
    }

    var newEventTitle: String {
        String(localized: "New Event…")
    }

    func newEventTitle(for day: Date, today: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: today) {
            return String(localized: "New Event Today…")
        }
        let locale: Locale = if let calLocale = calendar.locale, !calLocale.identifier.isEmpty {
            calLocale
        } else {
            .autoupdatingCurrent
        }
        let style = Date.FormatStyle(
            locale: locale,
            calendar: calendar,
            timeZone: calendar.timeZone
        ).day().month(.abbreviated)
        return String(localized: "New Event on \(day.formatted(style))…")
    }

    func moreEventsTitle(_ count: Int) -> String {
        isAppleCalendar
            ? String(localized: "\(count) more events in Calendar")
            : String(localized: "\(count) more events in \(name)")
    }

    var editingNote: String {
        isAppleCalendar
            ? String(localized: "Mencal only reads your calendars. Add or change events in Calendar.")
            : String(localized: "Mencal only reads your calendars. Add or change events in \(name).")
    }
}

extension Logger {
    /// Mencal's logger for one type. The subsystem is the release bundle ID in every build, so
    /// one `log stream --predicate 'subsystem == "com.picardas.Mencal"'` sees all of them.
    nonisolated init(category: String) {
        self.init(subsystem: "com.picardas.Mencal", category: category)
    }
}

/// Opens panes of System Settings.
enum SystemSettings {
    nonisolated private static let log = Logger(category: "SystemSettings")
    private static let systemSettingsURL = URL(fileURLWithPath: "/System/Applications/System Settings.app")

    /// Privacy & Security › Calendars, by the pane's current identifier (checked on
    /// macOS 27.2, where the legacy `com.apple.preference.security` form still works too).
    static func openCalendarPrivacy() {
        let resolved = systemSettingsURL.resolvingSymlinksInPath().standardizedFileURL
        guard CalendarApp.isProtectedSystemAppURL(resolved, appName: "System Settings.app"),
              let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Calendars")
        else { return }
        NSWorkspace.shared.open([url], withApplicationAt: resolved, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            let nsError = error as NSError
            log.error("Couldn't open Privacy & Security: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)")
        }
    }
}

/// Validates and opens meeting URLs asynchronously via `NSWorkspace`.
enum MeetingLinkOpener {
    typealias Opener = @MainActor (URL, @escaping @Sendable ((any Error)?) -> Void) -> Void

    private nonisolated static let log = Logger(category: "MeetingLink")
    private static let faceTimeURL = URL(fileURLWithPath: "/System/Applications/FaceTime.app")
    private static let faceTimeAudioURL = URL(fileURLWithPath: "/System/Library/CoreServices/MacInCallService.app")
    private static let zoomBundleID = "us.zoom.xos"

    private static func isProtectedFaceTimeAudioAppURL(_ resolved: URL) -> Bool {
        CalendarApp.isProtectedCoreServicesAppURL(resolved, appName: "MacInCallService.app")
            || CalendarApp.isProtectedSystemAppURL(resolved, appName: "FaceTime.app")
            || CalendarApp.isProtectedSystemAppURL(resolved, appName: "Phone.app")
    }

    /// Resolves the SSV-protected handler for `facetime-audio:` URLs. Prefers the system's
    /// registered handler when it lives on the Signed System Volume (macOS 27 routes
    /// `facetime-audio:` to `/System/Library/CoreServices/MacInCallService.app` rather than
    /// `FaceTime.app`), otherwise falls back to SSV-verified `MacInCallService.app` if present.
    static func faceTimeAudioApplicationURL(
        for url: URL,
        systemHandler: (URL) -> URL? = { NSWorkspace.shared.urlForApplication(toOpen: $0) },
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> URL? {
        if let handler = systemHandler(url) {
            let resolved = handler.resolvingSymlinksInPath().standardizedFileURL
            if isProtectedFaceTimeAudioAppURL(resolved) {
                return resolved
            }
        }
        let fallback = faceTimeAudioURL.resolvingSymlinksInPath().standardizedFileURL
        guard CalendarApp.isProtectedCoreServicesAppURL(fallback, appName: "MacInCallService.app"),
              fileExists(fallback.path)
        else { return nil }
        return fallback
    }

    /// `NSWorkspace`'s pinned URL opener used outside tests.
    /// Pins `facetime` to SSV-verified `FaceTime.app`, `facetime-audio` to the SSV-verified macOS
    /// audio-calling handler (`MacInCallService.app` / `FaceTime.app` / `Phone.app`), and `zoommtg`
    /// to `us.zoom.xos`.
    static let workspaceOpener: Opener = { url, done in
        let scheme = url.scheme?.lowercased()
        let configuration = NSWorkspace.OpenConfiguration()
        switch scheme {
        case "facetime":
            let resolved = faceTimeURL.resolvingSymlinksInPath().standardizedFileURL
            guard CalendarApp.isProtectedSystemAppURL(resolved, appName: "FaceTime.app") else {
                done(NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError))
                return
            }
            NSWorkspace.shared.open([url], withApplicationAt: resolved, configuration: configuration) { _, error in
                done(error)
            }
        case "facetime-audio":
            guard let appURL = faceTimeAudioApplicationURL(for: url) else {
                done(NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError))
                return
            }
            NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration) { _, error in
                done(error)
            }
        case "zoommtg":
            guard let zoomURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: zoomBundleID) else {
                done(NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError))
                return
            }
            NSWorkspace.shared.open([url], withApplicationAt: zoomURL, configuration: configuration) { _, error in
                done(error)
            }
        default:
            NSWorkspace.shared.open(url, configuration: configuration) { _, error in
                done(error)
            }
        }
    }

    /// Validates `url` with `MeetingLink.validated(_:)` and opens it via `opener`.
    /// Returns `true` when `url` is allowlisted and dispatched, or `false` when rejected.
    @discardableResult
    static func open(_ url: URL, opener: @escaping Opener = workspaceOpener) -> Bool {
        guard let valid = MeetingLink.validated(url) else {
            log.error("Refused to open untrusted meeting URL")
            return false
        }
        opener(valid) { error in
            guard let error else { return }
            let nsError = error as NSError
            log.error("Couldn't open meeting link: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)")
        }
        return true
    }
}
