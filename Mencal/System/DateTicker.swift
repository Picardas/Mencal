import AppKit
import Foundation
import Observation

/// The current date for the UI.
///
/// By default no timers run: `now` is refreshed only when macOS reports the day, clock, time zone
/// or region changed, on wake, and when the menu opens (`refresh()`). When minute ticks are
/// enabled (for next-event countdowns in the menu bar), `now` also ticks at each minute boundary.
@Observable
final class DateTicker {
    private(set) var now: Date

    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let sleep: (Duration) async throws -> Void
    @ObservationIgnored private var observations: [NotificationCenter.ObservationToken] = []
    @ObservationIgnored private var dayChanges: Task<Void, Never>?
    @ObservationIgnored private var minuteTask: Task<Void, Never>?
    @ObservationIgnored private var isMinuteTicksEnabled = false
    @ObservationIgnored private var lastTimeZoneID: String
    @ObservationIgnored private var lastLocaleID: String

    /// The centers, clock and sleep are parameters so tests can drive them.
    init(
        center: NotificationCenter = .default,
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        clock: @escaping () -> Date = Date.init,
        sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0, tolerance: .seconds(1)) }
    ) {
        self.clock = clock
        self.sleep = sleep
        now = clock()
        lastTimeZoneID = TimeZone.current.identifier
        lastLocaleID = Locale.current.identifier
        observations = [
            center.addObserver(of: Date.self, for: .systemClockDidChange) { [weak self] _ in self?.refresh() },
            center.addObserver(of: TimeZone.self, for: .systemTimeZoneDidChange) { [weak self] _ in self?.refresh() },
            center.addObserver(of: Locale.self, for: .currentLocaleDidChange) { [weak self] _ in self?.refresh() },
            workspaceCenter.addObserver(of: NSWorkspace.shared, for: .didWake) { [weak self] _ in self?.handleWake() },
        ]
        // The day change is an asynchronous message, read on the main actor until the ticker goes.
        dayChanges = Task { [weak self] in
            for await _ in center.messages(of: Calendar.self, for: .calendarDayChanged) { self?.refresh() }
        }
    }

    isolated deinit {
        dayChanges?.cancel()
        minuteTask?.cancel()
    }

    /// Enables or disables minute-boundary ticks (active only while enabled).
    func setMinuteTicksEnabled(_ enabled: Bool) {
        guard enabled != isMinuteTicksEnabled else { return }
        isMinuteTicksEnabled = enabled
        if enabled {
            restartMinuteTicks()
        } else {
            minuteTask?.cancel()
            minuteTask = nil
        }
    }

    func refresh() {
        lastTimeZoneID = TimeZone.current.identifier
        lastLocaleID = Locale.current.identifier
        let next = clock()
        if next != now {
            now = next
        }
        if isMinuteTicksEnabled {
            restartMinuteTicks()
        }
    }

    private func handleWake() {
        let next = clock()
        let currentTZ = TimeZone.current.identifier
        let currentLocale = Locale.current.identifier
        if Self.minuteBucket(of: next) != Self.minuteBucket(of: now)
            || currentTZ != lastTimeZoneID
            || currentLocale != lastLocaleID {
            lastTimeZoneID = currentTZ
            lastLocaleID = currentLocale
            now = next
        }
        if isMinuteTicksEnabled {
            restartMinuteTicks()
        }
    }

    private nonisolated static func minuteBucket(of date: Date) -> Int64 {
        Int64(floor(date.timeIntervalSinceReferenceDate / 60))
    }

    /// Duration from `date` until the start of the next minute.
    nonisolated static func durationUntilNextMinute(from date: Date) -> Duration {
        let seconds = date.timeIntervalSinceReferenceDate
        let nextMinute = (floor(seconds / 60) + 1) * 60
        let remaining = nextMinute - seconds
        let milliseconds = max(1, min(60_000, Int64((remaining * 1000).rounded(.up))))
        return .milliseconds(milliseconds)
    }

    private func restartMinuteTicks() {
        minuteTask?.cancel()
        let clock = self.clock
        let sleep = self.sleep
        minuteTask = Task { [weak self] in
            while !Task.isCancelled {
                guard self?.isMinuteTicksEnabled == true else { return }
                let delay = Self.durationUntilNextMinute(from: clock())
                do {
                    try await sleep(delay)
                } catch {
                    return
                }
                guard !Task.isCancelled, let ticker = self, ticker.isMinuteTicksEnabled else { return }
                let next = clock()
                if next != ticker.now {
                    ticker.now = next
                }
            }
        }
    }
}
