import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import Mencal

/// True in Xcode's test host, which runs the tests inside the sandboxed app; false in the harness
/// (`Tools/test-unit.sh`), which isn't sandboxed.
nonisolated var isSandboxedTestHost: Bool { ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil }

extension Trait where Self == ConditionTrait {
    /// Skips a test or suite in Xcode's sandboxed test host, where `why` says what it needs that the
    /// sandbox refuses; it runs in the harness (`Tools/test-unit.sh`).
    static func notInSandbox(_ why: Comment, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        .enabled(if: !isSandboxedTestHost, Comment(rawValue: "sandboxed test host: " + why.rawValue),
                 sourceLocation: sourceLocation)
    }
}

/// How long a test waits for a step that needs the main actor. Every suite runs in parallel and
/// shares it, so in a full run a step can wait seconds behind other suites' work: about 6.5 s at
/// worst in the SwiftPM harness, and more under the Thread Sanitizer. A wait ends as soon as its
/// step is reached, so this only limits how long a test that's stuck takes to fail.
nonisolated let mainActorWaitLimit: Duration = .seconds(30)

/// A throwaway defaults suite for one test, named by the absolute path of a plist in a folder of its
/// own in the temporary directory (the sandbox container's, in Xcode's test host), never in Library/Preferences: cfprefsd writes a
/// removed suite back to disk about ten seconds later, so a deleted `MencalTests.<UUID>.plist` there
/// comes back, empty. `remove()` empties the suite and deletes its folder, which that late write-back
/// doesn't re-create; only a write to `defaults` after `remove()` would. With `KEEP_TEST_DEFAULTS=1`
/// it keeps every suite and prints where.
nonisolated struct TestDefaults {
    let defaults: UserDefaults
    /// The suite's name: the plist's absolute path, without `.plist`.
    let name: String
    let folder: URL

    /// Whether suites are kept for inspection (`KEEP_TEST_DEFAULTS=1`).
    static let keepsSuites = ProcessInfo.processInfo.environment["KEEP_TEST_DEFAULTS"] == "1"

    init() {
        folder = FileManager.default.temporaryDirectory
            .appending(path: "MencalTests.\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            Issue.record("Couldn't create a test defaults folder: \(error)")
        }
        name = folder.appending(path: "defaults").path
        defaults = UserDefaults(suiteName: name)!
    }

    /// Empties the suite and deletes its folder, unless suites are kept.
    func remove() {
        if Self.keepsSuites {
            print("KEEP_TEST_DEFAULTS: kept \(name).plist")
            return
        }
        defaults.removePersistentDomain(forName: name)
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            Issue.record("Couldn't remove test defaults at \(folder.path): \(error)")
        }
    }
}

/// A fresh, empty defaults suite, removed when `body` returns (see `TestDefaults`).
func withTestDefaults<T>(_ body: (UserDefaults) throws -> T) rethrows -> T {
    let suite = TestDefaults()
    defer { suite.remove() }
    return try body(suite.defaults)
}

/// The async form of `withTestDefaults(_:)`.
func withTestDefaults<T>(_ body: (UserDefaults) async throws -> T) async rethrows -> T {
    let suite = TestDefaults()
    defer { suite.remove() }
    return try await body(suite.defaults)
}

func gregorian(_ timeZone: String, firstWeekday: Int = 2) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: timeZone)!
    calendar.firstWeekday = firstWeekday
    return calendar
}

func date(_ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

func event(
    _ start: Date, _ end: Date, allDay: Bool = false, title: String = "Event",
    itemID: String = UUID().uuidString, calendarID: String = "calendar"
) -> CalendarEvent {
    CalendarEvent(
        calendarItemIdentifier: itemID, calendarID: calendarID,
        calendarTitle: "Calendar", title: title, start: start, end: end,
        isAllDay: allDay, location: nil, color: CGColor(red: 0, green: 0, blue: 1, alpha: 1)
    )
}

/// A reader for `CalendarStore` with canned calendars and events, which counts every read by
/// interval and can hold its asynchronous reads at a gate, so a test sees exactly what was read,
/// when, and how. No EventKit: a granted store with it never reads a real calendar.
nonisolated final class FakeEventReader: EventReading {
    private struct State {
        var calendars: [CalendarInfo] = []
        var events: [CalendarEvent] = []
        var reads: [DateInterval] = []
        var hasStore = false
        var resets = 0
        var finishedAsyncReads = 0
        var calendarListReads = 0
        var calendarsGate: Gate?
        var heldCalendarReads = 0
        var resetGate: Gate?
        var gate: Gate?
    }

    private let state = Mutex(State())

    init(events: [CalendarEvent] = [], calendars: [CalendarInfo] = []) {
        state.withLock {
            $0.events = events
            $0.calendars = calendars
        }
    }

    var reads: [DateInterval] { state.withLock { $0.reads } }
    var resets: Int { state.withLock { $0.resets } }
    /// Calendar lists read.
    var calendarListReads: Int { state.withLock { $0.calendarListReads } }
    /// Asynchronous reads that have returned, canceled or not.
    var finishedAsyncReads: Int { state.withLock { $0.finishedAsyncReads } }

    /// How many times exactly `interval` was read.
    func readCount(of interval: DateInterval) -> Int { reads.count { $0 == interval } }

    /// Makes the store's next reset find a store (as after an opening or Settings).
    func createStore() { state.withLock { $0.hasStore = true } }

    /// Holds every asynchronous read from now until `gate.open()`. Every test that closes one
    /// opens it again, so no read outlives its test.
    func hold(at gate: Gate) { state.withLock { $0.gate = gate } }

    /// Holds every reset until `releaseResets()`.
    func holdResets(at gate: Gate) { state.withLock { $0.resetGate = gate } }
    func releaseResets() { state.withLock { $0.resetGate }?.open() }

    func resetIfCreated() async -> Bool {
        let gate = state.withLock { $0.resetGate }
        await gate?.pass()
        return state.withLock { state in
            guard state.hasStore else { return false }
            state.resets += 1
            return true
        }
    }

    func calendars() async -> [CalendarInfo] {
        let gate = state.withLock { $0.calendarsGate }
        if let gate {
            state.withLock { $0.heldCalendarReads += 1 }
            await gate.pass()
        }
        return state.withLock { state in
            state.calendarListReads += 1
            return state.calendars
        }
    }

    /// Holds every asynchronous calendar-list read until `releaseCalendars()`.
    func holdCalendars(at gate: Gate) { state.withLock { $0.calendarsGate = gate } }
    func releaseCalendars() { state.withLock { $0.calendarsGate }?.open() }
    /// Calendar-list reads that reached the gate.
    var heldCalendarReads: Int { state.withLock { $0.heldCalendarReads } }

    /// As EventReader's: nil when the read's task is canceled before it ends.
    func events(in interval: DateInterval, hidden: HiddenCalendars) async -> [CalendarEvent]? {
        let gate = state.withLock { state in
            state.reads.append(interval)
            return state.gate
        }
        await gate?.pass()
        defer { state.withLock { $0.finishedAsyncReads += 1 } }
        guard !Task.isCancelled else { return nil }
        return shown(in: interval, hidden: hidden)
    }

    func requestFullAccess() async throws -> Bool { true }

    private func shown(in interval: DateInterval, hidden: HiddenCalendars) -> [CalendarEvent] {
        let (events, calendars) = state.withLock { ($0.events, $0.calendars) }
        // Every calendar the reader knows of: the listed ones, and each event's (unnamed if unlisted).
        var identities = calendars.map(\.identity)
        for id in Set(events.map(\.calendarID)) where !identities.contains(where: { $0.id == id }) {
            identities.append(CalendarIdentity(id: id, sourceID: "", account: "", title: ""))
        }
        let hiddenIDs = hidden.hiddenIDs(among: identities)
        return events
            .filter { $0.start < interval.end && ($0.end > interval.start || $0.start >= interval.start) }
            .filter { !hiddenIDs.contains($0.calendarID) }
            .sorted(by: CalendarStore.displayOrder)
    }

    /// Holds whoever passes it until it's opened; open from then on.
    nonisolated final class Gate: Sendable {
        private let state = Mutex<(isOpen: Bool, waiting: [CheckedContinuation<Void, Never>], arrived: Int)>(
            (false, [], 0)
        )

        /// How many have reached the gate, held or not.
        var arrived: Int { state.withLock { $0.arrived } }

        func pass() async {
            await withCheckedContinuation { continuation in
                let isOpen = state.withLock { state in
                    state.arrived += 1
                    if !state.isOpen { state.waiting.append(continuation) }
                    return state.isOpen
                }
                if isOpen { continuation.resume() }
            }
        }

        func open() {
            let waiting = state.withLock { state in
                state.isOpen = true
                defer { state.waiting = [] }
                return state.waiting
            }
            waiting.forEach { $0.resume() }
        }
    }
}
