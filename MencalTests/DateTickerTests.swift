import AppKit
import Foundation
import Synchronization
import Testing
@testable import Mencal

@MainActor
@Suite struct DateTickerTests {
    final class FakeClock {
        var now = Date(timeIntervalSince1970: 0)
    }

    final class FakeSleeper {
        nonisolated final class Wait: @unchecked Sendable {
            let duration: Duration

            private enum State {
                case pending(CheckedContinuation<Void, any Error>)
                case finished(cancelled: Bool)
            }

            private let state: Mutex<State>

            init(duration: Duration, continuation: CheckedContinuation<Void, any Error>) {
                self.duration = duration
                self.state = Mutex(.pending(continuation))
            }

            var isCancelled: Bool {
                state.withLock {
                    if case .finished(let cancelled) = $0 { return cancelled }
                    return false
                }
            }

            func resume() {
                let continuation = state.withLock { state -> CheckedContinuation<Void, any Error>? in
                    guard case .pending(let continuation) = state else { return nil }
                    state = .finished(cancelled: false)
                    return continuation
                }
                continuation?.resume()
            }

            func cancel() {
                let continuation = state.withLock { state -> CheckedContinuation<Void, any Error>? in
                    guard case .pending(let continuation) = state else { return nil }
                    state = .finished(cancelled: true)
                    return continuation
                }
                continuation?.resume(throwing: CancellationError())
            }
        }

        private(set) var waits: [Wait] = []
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func sleep(_ duration: Duration) async throws {
            if Task.isCancelled { throw CancellationError() }
            let box = Mutex<Wait?>(nil)
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                    let wait = Wait(duration: duration, continuation: continuation)
                    box.withLock { $0 = wait }
                    waits.append(wait)
                    let pending = waiters
                    waiters.removeAll()
                    pending.forEach { $0.resume() }
                    if Task.isCancelled {
                        wait.cancel()
                    }
                }
            } onCancel: {
                box.withLock { $0 }?.cancel()
            }
        }

        func waitForSleepCount(_ count: Int) async {
            while waits.count < count {
                await withCheckedContinuation { continuation in
                    waiters.append(continuation)
                }
            }
        }
    }

    @Test(arguments: [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange,
                      NSLocale.currentLocaleDidChangeNotification])
    func aSystemChangeRefreshesTheDate(name: Notification.Name) {
        let center = NotificationCenter()
        let clock = FakeClock()
        let ticker = DateTicker(center: center, workspaceCenter: NotificationCenter()) { clock.now }
        clock.now = Date(timeIntervalSince1970: 86_400)
        center.post(name: name, object: nil)
        #expect(ticker.now == clock.now)
    }

    @Test func wakingRefreshesTheDate() {
        let workspace = NotificationCenter()
        let clock = FakeClock()
        let ticker = DateTicker(center: NotificationCenter(), workspaceCenter: workspace) { clock.now }
        clock.now = Date(timeIntervalSince1970: 86_400)
        workspace.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
        #expect(ticker.now == clock.now)
    }

    @Test func nothingElseChangesIt() {
        let clock = FakeClock()
        let ticker = DateTicker(center: NotificationCenter(), workspaceCenter: NotificationCenter()) { clock.now }
        clock.now = Date(timeIntervalSince1970: 86_400)
        #expect(ticker.now == Date(timeIntervalSince1970: 0))
    }

    @Test func theDayChangingRefreshesTheDate() async throws {
        let center = NotificationCenter()
        let clock = FakeClock()
        let ticker = DateTicker(center: center, workspaceCenter: NotificationCenter()) { clock.now }
        clock.now = Date(timeIntervalSince1970: 86_400)
        // The day change arrives as an asynchronous message, read by a task on the main actor, which
        // the app's other tests share: wait up to `mainActorWaitLimit`.
        let deadline = ContinuousClock.now + mainActorWaitLimit
        while ticker.now != clock.now, ContinuousClock.now < deadline {
            // Posted again until the ticker's message loop, started in its init, is listening.
            center.post(name: .NSCalendarDayChanged, object: nil)
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(ticker.now == clock.now, "NSCalendarDayChanged on the ticker's center didn't refresh it in time")
    }

    @Test func durationUntilNextMinuteAlignsToMinuteBoundary() {
        #expect(DateTicker.durationUntilNextMinute(from: Date(timeIntervalSince1970: 0)) == .seconds(60))
        #expect(DateTicker.durationUntilNextMinute(from: Date(timeIntervalSince1970: 15)) == .seconds(45))
        #expect(DateTicker.durationUntilNextMinute(from: Date(timeIntervalSince1970: 59)) == .seconds(1))
        #expect(DateTicker.durationUntilNextMinute(from: Date(timeIntervalSince1970: 59.5)) == .milliseconds(500))
        #expect(DateTicker.durationUntilNextMinute(from: Date(timeIntervalSince1970: 59.9999)) == .milliseconds(1))
    }

    @Test func minuteTicksAreInactiveUntilEnabled() async {
        let clock = FakeClock()
        clock.now = Date(timeIntervalSince1970: 15)
        let sleeper = FakeSleeper()
        let ticker = DateTicker(
            center: NotificationCenter(),
            workspaceCenter: NotificationCenter(),
            clock: { clock.now },
            sleep: { try await sleeper.sleep($0) }
        )

        await Task.yield()
        #expect(sleeper.waits.isEmpty)

        ticker.setMinuteTicksEnabled(true)
        await sleeper.waitForSleepCount(1)
        #expect(sleeper.waits[0].duration == .seconds(45))

        // Calling enable again when already enabled keeps the current wait intact.
        ticker.setMinuteTicksEnabled(true)
        await Task.yield()
        #expect(sleeper.waits.count == 1)
        #expect(!sleeper.waits[0].isCancelled)

        // Completing the wait updates `now` and schedules the next minute.
        clock.now = Date(timeIntervalSince1970: 60)
        sleeper.waits[0].resume()
        await sleeper.waitForSleepCount(2)
        #expect(ticker.now == Date(timeIntervalSince1970: 60))
        #expect(sleeper.waits[1].duration == .seconds(60))

        // Disabling cancels the active wait and stops scheduling more.
        ticker.setMinuteTicksEnabled(false)
        await Task.yield()
        #expect(sleeper.waits[1].isCancelled)
        #expect(sleeper.waits.count == 2)
    }

    @Test(arguments: [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange])
    func systemTimeChangesRestartMinuteTicksCleanlyWhenEnabled(name: Notification.Name) async {
        let center = NotificationCenter()
        let clock = FakeClock()
        clock.now = Date(timeIntervalSince1970: 10)
        let sleeper = FakeSleeper()
        let ticker = DateTicker(
            center: center,
            workspaceCenter: NotificationCenter(),
            clock: { clock.now },
            sleep: { try await sleeper.sleep($0) }
        )

        ticker.setMinuteTicksEnabled(true)
        await sleeper.waitForSleepCount(1)
        #expect(sleeper.waits[0].duration == .seconds(50))

        clock.now = Date(timeIntervalSince1970: 145)
        center.post(name: name, object: nil)
        await sleeper.waitForSleepCount(2)
        #expect(sleeper.waits[0].isCancelled)
        #expect(ticker.now == Date(timeIntervalSince1970: 145))
        #expect(sleeper.waits[1].duration == .seconds(35))
    }

    @Test func wakeRestartsMinuteTicksCleanlyWhenEnabled() async {
        let workspace = NotificationCenter()
        let clock = FakeClock()
        clock.now = Date(timeIntervalSince1970: 10)
        let sleeper = FakeSleeper()
        let ticker = DateTicker(
            center: NotificationCenter(),
            workspaceCenter: workspace,
            clock: { clock.now },
            sleep: { try await sleeper.sleep($0) }
        )

        ticker.setMinuteTicksEnabled(true)
        await sleeper.waitForSleepCount(1)

        clock.now = Date(timeIntervalSince1970: 320)
        workspace.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
        await sleeper.waitForSleepCount(2)
        #expect(sleeper.waits[0].isCancelled)
        #expect(ticker.now == Date(timeIntervalSince1970: 320))
        #expect(sleeper.waits[1].duration == .seconds(40))
    }

    @Test func dayChangeRestartsMinuteTicksCleanlyWhenEnabled() async {
        let center = NotificationCenter()
        let clock = FakeClock()
        clock.now = Date(timeIntervalSince1970: 10)
        let sleeper = FakeSleeper()
        let ticker = DateTicker(
            center: center,
            workspaceCenter: NotificationCenter(),
            clock: { clock.now },
            sleep: { try await sleeper.sleep($0) }
        )

        ticker.setMinuteTicksEnabled(true)
        await sleeper.waitForSleepCount(1)

        clock.now = Date(timeIntervalSince1970: 86_420)
        let deadline = ContinuousClock.now + mainActorWaitLimit
        while sleeper.waits.count < 2, ContinuousClock.now < deadline {
            center.post(name: .NSCalendarDayChanged, object: nil)
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(sleeper.waits.count >= 2)
        #expect(sleeper.waits[0].isCancelled)
        #expect(ticker.now == Date(timeIntervalSince1970: 86_420))
        #expect(sleeper.waits[1].duration == .seconds(40))
    }

    @Test func deinitCancelsMinuteTask() async {
        let clock = FakeClock()
        let sleeper = FakeSleeper()
        var ticker: DateTicker? = DateTicker(
            center: NotificationCenter(),
            workspaceCenter: NotificationCenter(),
            clock: { clock.now },
            sleep: { try await sleeper.sleep($0) }
        )
        ticker?.setMinuteTicksEnabled(true)
        await sleeper.waitForSleepCount(1)

        ticker = nil
        await Task.yield()
        #expect(sleeper.waits[0].isCancelled)
    }

    @Test(arguments: [
        (MenuBarDisplayMode.date, true, false, false, false, false),
        (MenuBarDisplayMode.date, true, true, false, false, true),
        (MenuBarDisplayMode.iconOnly, true, false, false, false, false),
        (MenuBarDisplayMode.iconOnly, true, true, false, false, true),
        (MenuBarDisplayMode.nextEvent, false, false, false, false, false),
        (MenuBarDisplayMode.nextEvent, false, true, false, false, true),
        (MenuBarDisplayMode.nextEvent, true, false, false, false, true),
        (MenuBarDisplayMode.nextEvent, true, true, true, false, false),
        (MenuBarDisplayMode.nextEvent, true, false, false, true, false),
        (MenuBarDisplayMode.date, true, true, false, true, false),
    ])
    func minuteTicksFollowDisplayModeNextEventTrackingLockAndSleep(
        displayMode: MenuBarDisplayMode,
        hasNextEvent: Bool,
        isMenuTracking: Bool,
        isScreenLocked: Bool,
        isAsleep: Bool,
        expected: Bool
    ) {
        #expect(
            MenuBarTickPolicy.shouldTickMinutes(
                displayMode: displayMode,
                hasNextEvent: hasNextEvent,
                isMenuTracking: isMenuTracking,
                isScreenLocked: isScreenLocked,
                isAsleep: isAsleep
            ) == expected
        )
    }
}
