import CoreGraphics
import Foundation
import Testing
@testable import Mencal

/// A test-only reader for the `.ics` files `Tools/fixtures/calendars/generate_test_calendars.py`
/// writes, so the test calendars' rules run headless through Mencal's own pipeline (records, then
/// `CalendarEvent`, `EventLayout.group`, `DaySelection`, `DayAgendaLogic`), without EventKit.
///
/// It reads only what the generator writes, and throws on anything else, so it can never quietly
/// count fewer events:
/// - folded lines and text escapes; `X-WR-CALNAME` and `X-APPLE-CALENDAR-COLOR`;
/// - floating times (read in `zone`, a pinned zone), UTC times and all-day dates, with all-day
///   events ending at 23:59:59 on their last day, as EventKit gives them;
/// - `STATUS:CANCELLED`, and `PARTSTAT=DECLINED` on the fixtures' user's own `ATTENDEE`;
/// - weekly rules (`INTERVAL`, `BYDAY`, `COUNT`) and yearly ones (`INTERVAL`, `COUNT`), expanded by
///   wall-clock date in `zone`, so daylight saving doesn't move them. A `DTSTART` on a day its rule
///   doesn't recur on throws (RFC 5545 leaves it undefined).
///
/// Ignored, as they change nothing Mencal shows: `VERSION`, `PRODID`, `CALSCALE` (Gregorian only),
/// `METHOD`, `DTSTAMP`, `DESCRIPTION` and `ORGANIZER`. `UID` is the event's identifier, shared by
/// its occurrences as in EventKit. Anything else (`EXDATE`, `RDATE`, `RECURRENCE-ID`, `TZID`,
/// `DURATION`, another `STATUS`, another component or rule part) throws.
nonisolated struct ICSFixture {
    enum Failure: Error, CustomStringConvertible {
        case malformed(String)
        case unsupported(String)
        /// A series whose `DTSTART` isn't on a day its rule recurs on.
        case startNotOnRuleDay(uid: String)

        var description: String {
            switch self {
            case .malformed(let detail): "malformed: \(detail)"
            case .unsupported(let detail): "not supported by ICSFixture: \(detail)"
            case .startNotOnRuleDay(let uid): "DTSTART isn't on a day its rule recurs on (\(uid))"
            }
        }
    }

    /// How to read a series whose `DTSTART` isn't on a day its rule recurs on.
    enum MisalignedStart {
        case fail
        /// As if it started on the first day it recurs on, as the generator writes series since
        /// "Start each generated series on a day it recurs on". Only for a busy year made before.
        case startOnFirstRuleDay
    }

    /// The zone floating times are read in, so results don't depend on the Mac's zone.
    static let zone = TimeZone(identifier: "Europe/London")!
    /// The fixtures' user ("You" in 05's declined invitation).
    static let userAddress = "you@example.com"

    /// A Gregorian calendar in `zone`, for building the days tests look at.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }

    let name: String
    let color: CGColor
    /// Every occurrence, recurring series expanded, hidden ones included.
    let records: [EventRecord]

    /// The events Mencal shows, as `EventReader` makes them, in display order.
    var events: [CalendarEvent] {
        records
            .compactMap { CalendarEvent($0, calendarID: name, calendarTitle: DisplayText.line(name), color: color) }
            .sorted(by: CalendarStore.displayOrder)
    }

    /// One day's events, grouped as the menu groups them.
    @MainActor static func dayEvents(_ events: [CalendarEvent], on day: Date) -> DayEvents {
        let next = EventLayout.nextDay(after: day, calendar: calendar)
        return EventLayout.group(events, dayStarts: [day], end: next)[day] ?? DayEvents()
    }

    init(contentsOf url: URL, misalignedStart: MisalignedStart = .fail) throws {
        try self.init(data: Data(contentsOf: url), misalignedStart: misalignedStart)
    }

    init(text: String, misalignedStart: MisalignedStart = .fail) throws {
        try self.init(data: Data(text.utf8), misalignedStart: misalignedStart)
    }

    init(data: Data, misalignedStart: MisalignedStart = .fail) throws {
        let lines = try Self.unfold(data)
        guard lines.count >= 2, lines.first == "BEGIN:VCALENDAR", lines.last == "END:VCALENDAR" else {
            throw Failure.malformed("not one VCALENDAR")
        }
        var name: String?
        var color: CGColor?
        var records: [EventRecord] = []
        var event: [ContentLine]?
        for line in lines.dropFirst().dropLast() {
            let content = try Self.contentLine(line)
            if var current = event {
                if content.name == "END" {
                    guard content.value == "VEVENT" else { throw Failure.malformed("END:\(content.value) in a VEVENT") }
                    records += try Self.occurrences(of: current, misalignedStart: misalignedStart)
                    event = nil
                } else if content.name == "BEGIN" {
                    throw Failure.unsupported("BEGIN:\(content.value) inside a VEVENT")
                } else {
                    current.append(content)
                    event = current
                }
                continue
            }
            guard content.parameters.isEmpty else { throw Failure.unsupported("parameters on \(content.name)") }
            switch content.name {
            case "BEGIN":
                guard content.value == "VEVENT" else { throw Failure.unsupported("BEGIN:\(content.value)") }
                event = []
            case "VERSION":
                guard content.value == "2.0" else { throw Failure.unsupported("VERSION:\(content.value)") }
            case "CALSCALE":
                guard content.value == "GREGORIAN" else { throw Failure.unsupported("CALSCALE:\(content.value)") }
            case "PRODID", "METHOD":
                break
            case "X-WR-CALNAME":
                name = try Self.text(content.value)
            case "X-APPLE-CALENDAR-COLOR":
                color = try Self.color(content.value)
            default:
                throw Failure.unsupported("calendar property \(content.name)")
            }
        }
        guard event == nil else { throw Failure.malformed("a VEVENT isn't ended") }
        guard let name, let color else { throw Failure.malformed("no X-WR-CALNAME or color") }
        self.name = name
        self.color = color
        self.records = records
    }

    // MARK: - Finding the files

    /// `Tools/fixtures/calendars`, found by walking up from this file (the harness links it beside
    /// its own `Tests` folder); nil where it can't be read.
    static let committedFolder: URL? = {
        var folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while folder.pathComponents.count > 1 {
            let candidate = folder.appending(path: "Tools/fixtures/calendars", directoryHint: .isDirectory)
            if FileManager.default.isReadableFile(atPath: candidate.appending(path: "01-mencal-work.ics").path) {
                return candidate
            }
            folder.deleteLastPathComponent()
        }
        return nil
    }()

    /// The committed file whose name starts with `prefix` ("03", say).
    static func committed(_ prefix: String) throws -> ICSFixture {
        guard let folder = committedFolder else { throw Failure.malformed("the committed fixtures can't be read") }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        guard let file = names.first(where: { $0.hasPrefix(prefix + "-") && $0.hasSuffix(".ics") }) else {
            throw Failure.malformed("no fixture \(prefix)-*.ics")
        }
        return try ICSFixture(contentsOf: folder.appending(path: file))
    }

    /// The generated busy year (06–08) in `$MENCAL_FIXTURES_DIR` or `.build/fixtures`, or nil if
    /// any of it is missing.
    static let busyYearFiles: [URL]? = {
        let names = ["06-mencal-busy-work.ics", "07-mencal-busy-team.ics", "08-mencal-busy-home.ics"]
        func readableFiles(in folder: URL) -> [URL]? {
            let files = names.map { folder.appending(path: $0) }
            return files.allSatisfy { FileManager.default.isReadableFile(atPath: $0.path) } ? files : nil
        }
        if let dir = ProcessInfo.processInfo.environment["MENCAL_FIXTURES_DIR"], !dir.isEmpty {
            return readableFiles(in: URL(fileURLWithPath: dir))
        }
        var folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while folder.pathComponents.count > 1 {
            let candidate = folder.appending(path: ".build/fixtures", directoryHint: .isDirectory)
            if let files = readableFiles(in: candidate) { return files }
            folder.deleteLastPathComponent()
        }
        return nil
    }()

    /// The busy year's events, all three calendars together. A busy year made before the
    /// generator started each series on a day it recurs on is read as the generator now writes it.
    static func busyYearEvents() throws -> [CalendarEvent] {
        guard let files = busyYearFiles else { throw Failure.malformed("the busy year isn't generated") }
        return try files
            .flatMap { try ICSFixture(contentsOf: $0, misalignedStart: .startOnFirstRuleDay).events }
            .sorted(by: CalendarStore.displayOrder)
    }

    // MARK: - Lines

    private struct ContentLine {
        let name: String
        let parameters: [String: String]
        let value: String
    }

    /// Splits at line ends and joins folded lines, on bytes: a fold can fall between a letter
    /// and its combining marks, where a `String` would see one character.
    private static func unfold(_ data: Data) throws -> [String] {
        var lines: [[UInt8]] = []
        for var raw in data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false) {
            if raw.last == UInt8(ascii: "\r") { raw = raw.dropLast() }
            if let first = raw.first, first == UInt8(ascii: " ") || first == UInt8(ascii: "\t") {
                guard !lines.isEmpty else { throw Failure.malformed("a folded first line") }
                lines[lines.count - 1] += raw.dropFirst()
            } else if !raw.isEmpty {
                lines.append(Array(raw))
            }
        }
        return try lines.map { bytes in
            guard let line = String(validating: bytes, as: UTF8.self) else { throw Failure.malformed("not UTF-8") }
            return line
        }
    }

    /// `NAME;PARAM=value;…:value`, read by Unicode scalar for the same reason as `unfold`.
    private static func contentLine(_ line: String) throws -> ContentLine {
        let scalars = Array(line.unicodeScalars)
        var index = 0
        var inQuotes = false
        var head = String.UnicodeScalarView()
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "\"" { inQuotes.toggle() }
            if scalar == ":" && !inQuotes { break }
            head.append(scalar)
            index += 1
        }
        guard index < scalars.count else { throw Failure.malformed("no value: \(line.prefix(40))") }
        var value = String.UnicodeScalarView()
        value.append(contentsOf: scalars[(index + 1)...])
        let parts = String(head).split(separator: ";", omittingEmptySubsequences: false)
        var parameters: [String: String] = [:]
        for part in parts.dropFirst() {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { throw Failure.malformed("parameter \(part)") }
            parameters[String(pair[0]).uppercased()] = String(pair[1]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return ContentLine(name: String(parts[0]).uppercased(), parameters: parameters, value: String(value))
    }

    /// RFC 5545 text: `\\`, `\;`, `\,` and `\n` (or `\N`).
    private static func text(_ value: String) throws -> String {
        var result = String.UnicodeScalarView()
        var iterator = value.unicodeScalars.makeIterator()
        while let scalar = iterator.next() {
            guard scalar == "\\" else { result.append(scalar); continue }
            switch iterator.next() {
            case "\\": result.append("\\")
            case ";": result.append(";")
            case ",": result.append(",")
            case "n", "N": result.append("\n")
            case let other: throw Failure.malformed("text escape \\\(other.map(String.init) ?? "")")
            }
        }
        return String(result)
    }

    private static func color(_ value: String) throws -> CGColor {
        guard value.count == 7, value.hasPrefix("#"), let rgb = UInt32(value.dropFirst(), radix: 16) else {
            throw Failure.malformed("color \(value)")
        }
        func channel(_ shift: UInt32) -> CGFloat { CGFloat((rgb >> shift) & 0xFF) / 255 }
        return CGColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
    }

    // MARK: - Times

    /// A day by its date alone, for stepping through dates with no zone involved.
    private struct Day: Comparable {
        let date: Date

        static let arithmetic: Calendar = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            return calendar
        }()

        init?(year: Int, month: Int, day: Int) {
            let components = DateComponents(year: year, month: month, day: day)
            guard let date = Self.arithmetic.date(from: components),
                  Self.arithmetic.dateComponents([.year, .month, .day], from: date) == components
            else { return nil }
            self.date = date
        }

        private init(date: Date) { self.date = date }

        var components: DateComponents { Self.arithmetic.dateComponents([.year, .month, .day], from: date) }
        /// Monday = 0 … Sunday = 6.
        var weekday: Int { (Self.arithmetic.component(.weekday, from: date) + 5) % 7 }

        func adding(days: Int) -> Day { Day(date: Self.arithmetic.date(byAdding: .day, value: days, to: date)!) }
        func days(to other: Day) -> Int { Self.arithmetic.dateComponents([.day], from: date, to: other.date).day! }
        static func < (a: Day, b: Day) -> Bool { a.date < b.date }
    }

    private enum Stamp {
        case allDay(Day)
        /// A wall-clock time, in `zone`.
        case floating(Day, hour: Int, minute: Int, second: Int)
        case utc(Date)

        var day: Day? {
            switch self {
            case .allDay(let day), .floating(let day, _, _, _): day
            case .utc: nil
            }
        }

        /// The same wall-clock time `days` later.
        func shifted(by days: Int) -> Stamp {
            switch self {
            case .allDay(let day): .allDay(day.adding(days: days))
            case let .floating(day, hour, minute, second): .floating(day.adding(days: days), hour: hour, minute: minute, second: second)
            case .utc(let date): .utc(date)
            }
        }

        func date() throws -> Date {
            var components: DateComponents
            switch self {
            case .utc(let date): return date
            case .allDay(let day): components = day.components
            case let .floating(day, hour, minute, second):
                components = day.components
                components.hour = hour
                components.minute = minute
                components.second = second
            }
            guard let date = ICSFixture.calendar.date(from: components) else { throw Failure.malformed("time \(components)") }
            return date
        }
    }

    private static func stamp(_ content: ContentLine) throws -> Stamp {
        guard content.parameters.keys.allSatisfy({ $0 == "VALUE" }) else {
            throw Failure.unsupported("parameters on \(content.name): \(content.parameters.keys.sorted())")
        }
        let value = content.value
        func number(_ range: Range<Int>) throws -> Int {
            let scalars = Array(value.unicodeScalars)
            guard range.upperBound <= scalars.count,
                  let number = Int(String(String.UnicodeScalarView(scalars[range]))) else {
                throw Failure.malformed("\(content.name):\(value)")
            }
            return number
        }
        guard let day = Day(year: try number(0..<4), month: try number(4..<6), day: try number(6..<8)) else {
            throw Failure.malformed("\(content.name):\(value)")
        }
        if content.parameters["VALUE"] == "DATE" {
            guard value.unicodeScalars.count == 8 else { throw Failure.malformed("\(content.name):\(value)") }
            return .allDay(day)
        }
        guard content.parameters["VALUE"] == nil || content.parameters["VALUE"] == "DATE-TIME",
              value.unicodeScalars.count == 15 || (value.unicodeScalars.count == 16 && value.hasSuffix("Z")),
              Array(value.unicodeScalars)[8] == "T"
        else { throw Failure.unsupported("\(content.name):\(value) with \(content.parameters)") }
        let (hour, minute, second) = (try number(9..<11), try number(11..<13), try number(13..<15))
        guard value.hasSuffix("Z") else { return .floating(day, hour: hour, minute: minute, second: second) }
        var components = day.components
        components.hour = hour
        components.minute = minute
        components.second = second
        guard let date = Day.arithmetic.date(from: components) else { throw Failure.malformed("\(content.name):\(value)") }
        return .utc(date)
    }

    // MARK: - Events

    private static func occurrences(of lines: [ContentLine], misalignedStart: MisalignedStart) throws -> [EventRecord] {
        var seen = Set<String>()
        var uid: String?, title: String?, location: String?
        var start: Stamp?, end: Stamp?
        var rule: String?
        var isCanceled = false
        var isDeclined = false
        for content in lines {
            // ATTENDEE can repeat; nothing else the generator writes does.
            guard content.name == "ATTENDEE" || seen.insert(content.name).inserted else {
                throw Failure.unsupported("\(content.name) twice in one VEVENT")
            }
            if !["DTSTART", "DTEND", "ATTENDEE", "ORGANIZER"].contains(content.name), !content.parameters.isEmpty {
                throw Failure.unsupported("parameters on \(content.name)")
            }
            switch content.name {
            case "UID": uid = content.value
            case "DTSTAMP", "DESCRIPTION": break
            case "ORGANIZER":
                guard content.parameters.keys.allSatisfy({ $0 == "CN" }) else { throw Failure.unsupported("ORGANIZER parameters") }
            case "SUMMARY": title = try text(content.value)
            case "LOCATION": location = try text(content.value)
            case "DTSTART": start = try stamp(content)
            case "DTEND": end = try stamp(content)
            case "RRULE": rule = content.value
            case "STATUS":
                guard content.value == "CANCELLED" else { throw Failure.unsupported("STATUS:\(content.value)") }
                isCanceled = true
            case "ATTENDEE":
                guard content.parameters.keys.allSatisfy({ ["CN", "PARTSTAT"].contains($0) }) else {
                    throw Failure.unsupported("ATTENDEE parameters \(content.parameters.keys.sorted())")
                }
                let address = content.value.lowercased()
                if address == "mailto:" + userAddress, content.parameters["PARTSTAT"]?.uppercased() == "DECLINED" {
                    isDeclined = true
                }
            default:
                throw Failure.unsupported("event property \(content.name)")
            }
        }
        guard let uid, let start, let end else { throw Failure.malformed("a VEVENT without UID, DTSTART or DTEND") }
        let isAllDay: Bool
        switch (start, end) {
        case (.allDay, .allDay): isAllDay = true
        case (.floating, .floating), (.utc, .utc): isAllDay = false
        default: throw Failure.unsupported("DTSTART and DTEND of different kinds (\(uid))")
        }

        var offsets = [0]
        if let rule {
            guard let startDay = start.day else { throw Failure.unsupported("a rule on UTC times (\(uid))") }
            offsets = try expand(rule, from: startDay, uid: uid, misalignedStart: misalignedStart)
        }
        return try offsets.map { offset in
            let occurrenceStart = try start.shifted(by: offset).date()
            var occurrenceEnd = try end.shifted(by: offset).date()
            // EventKit ends all-day events at 23:59:59 on their last day; DTEND is the day after.
            if isAllDay { occurrenceEnd.addTimeInterval(-1) }
            return EventRecord(
                calendarItemIdentifier: uid, title: title, location: location,
                start: occurrenceStart, end: occurrenceEnd, isAllDay: isAllDay,
                isCanceled: isCanceled, isDeclinedByCurrentUser: isDeclined
            )
        }
    }

    private static let weekdayCodes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]

    /// The occurrences' offsets in days from `start` (DTSTART's day), in order. Each occurrence
    /// keeps DTSTART's and DTEND's wall-clock times.
    private static func expand(
        _ rule: String, from start: Day, uid: String, misalignedStart: MisalignedStart
    ) throws -> [Int] {
        var parts: [String: String] = [:]
        for part in rule.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard pair.count == 2, parts.updateValue(String(pair[1]), forKey: String(pair[0])) == nil else {
                throw Failure.malformed("RRULE:\(rule)")
            }
        }
        guard Set(parts.keys).isSubset(of: ["FREQ", "INTERVAL", "BYDAY", "COUNT"]) else {
            throw Failure.unsupported("RRULE:\(rule)")
        }
        let interval = try parts["INTERVAL"].map { value in
            guard let number = Int(value), number > 0 else { throw Failure.malformed("RRULE:\(rule)") }
            return number
        } ?? 1
        guard let countText = parts["COUNT"], let count = Int(countText), count > 0 else {
            throw Failure.unsupported("a rule without COUNT: RRULE:\(rule)")
        }

        switch parts["FREQ"] {
        case "WEEKLY":
            let weekdays = try parts["BYDAY"].map { list in
                try list.split(separator: ",").map { code in
                    guard let index = weekdayCodes.firstIndex(of: String(code)) else { throw Failure.unsupported("BYDAY \(code)") }
                    return index
                }
            }.map { Set($0) } ?? [start.weekday]
            var first = start
            if !weekdays.contains(start.weekday) {
                guard misalignedStart == .startOnFirstRuleDay else { throw Failure.startNotOnRuleDay(uid: uid) }
                first = (1..<7).lazy.map { start.adding(days: $0) }.first { weekdays.contains($0.weekday) }!
            }
            // Weeks start on Monday (RFC 5545's default WKST); every `interval`th week from the first's.
            let weekStart = first.adding(days: -first.weekday)
            var offsets: [Int] = []
            var week = 0
            while offsets.count < count {
                for weekday in weekdays.sorted() {
                    let day = weekStart.adding(days: week * 7 + weekday)
                    if day >= first, offsets.count < count { offsets.append(start.days(to: day)) }
                }
                week += interval
            }
            return offsets
        case "YEARLY":
            guard parts["BYDAY"] == nil else { throw Failure.unsupported("RRULE:\(rule)") }
            let components = start.components
            var offsets: [Int] = []
            var year = 0
            while offsets.count < count {
                // A day that doesn't exist in a year (29 February) is skipped, as RFC 5545 says.
                if let day = Day(year: components.year! + year, month: components.month!, day: components.day!) {
                    offsets.append(start.days(to: day))
                }
                year += interval
                guard year < 10_000 else { throw Failure.malformed("RRULE:\(rule)") }
            }
            return offsets
        default:
            throw Failure.unsupported("RRULE:\(rule)")
        }
    }
}

extension Trait where Self == ConditionTrait {
    /// The committed `.ics` fixtures can be read: always in the harness (`Tools/test-unit.sh`), and in
    /// Xcode's test host where its sandbox allows.
    static var needsCommittedFixtures: Self {
        .enabled(
            if: ICSFixture.committedFolder != nil,
            "SKIPPED: Tools/fixtures/calendars can't be read here (a sandboxed test host); these run with Tools/test-unit.sh"
        )
    }

    /// The generated busy year (06–08) is in `.build/fixtures`, outside the sandbox: never read
    /// in Xcode's test host (`notInSandbox`), and only once generated.
    static var needsBusyYear: Self {
        .enabled(
            if: ICSFixture.busyYearFiles != nil,
            "SKIPPED: the busy year (06–08) isn't in .build/fixtures; generate it with generate_test_calendars.py --busy-year"
        )
    }
}
