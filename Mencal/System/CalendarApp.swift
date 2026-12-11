import AppKit
import Foundation
import os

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

    /// Shows a calendar day in Apple's Calendar using its `calshow:` URL.
    /// Other calendar apps have no standard way to jump to a day, so they're
    /// just opened.
    func show(day: Date) {
        openAppleCalendarURL(Self.dayLink(for: day))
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

    /// Deep link to open `date` in Apple's Calendar (`calshow:<seconds since 2001-01-01>`).
    static func dayLink(for date: Date) -> URL? {
        let interval = date.timeIntervalSinceReferenceDate
        guard interval.isFinite,
              interval >= Double(Int64.min),
              interval < Double(Int64.max)
        else { return nil }
        return URL(string: "calshow:\(Int64(interval))")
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
    private static let zoomBundleID = "us.zoom.xos"

    /// `NSWorkspace`'s pinned URL opener used outside tests.
    /// Pins `facetime`/`facetime-audio` to SSV-verified FaceTime.app and `zoommtg` to `us.zoom.xos`.
    static let workspaceOpener: Opener = { url, done in
        let scheme = url.scheme?.lowercased()
        let configuration = NSWorkspace.OpenConfiguration()
        switch scheme {
        case "facetime", "facetime-audio":
            let resolved = faceTimeURL.resolvingSymlinksInPath().standardizedFileURL
            guard CalendarApp.isProtectedSystemAppURL(resolved, appName: "FaceTime.app") else {
                done(NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError))
                return
            }
            NSWorkspace.shared.open([url], withApplicationAt: resolved, configuration: configuration) { _, error in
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
