import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct LookaheadFetchStateTests {
    private let calendar = gregorian("Europe/London")

    private func sampleEvents(on day: Date, title: String) -> [Date: DayEvents] {
        let start = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day)!
        let end = calendar.date(byAdding: .hour, value: 1, to: start)!
        var bucket = DayEvents()
        bucket.append(event(start, end, title: title), cap: EventLayout.maxEventsPerDay)
        return [day: bucket]
    }

    @Test func startsFetchAndCommitsMatchingCompletion() {
        var state = LookaheadFetchState<String>()
        let day = date(calendar, 2027, 3, 1)
        let events = sampleEvents(on: day, title: "Meeting")

        let initialAction = state.reconcile(desired: nil, cached: nil)
        #expect(initialAction == .none)

        let fetchAction = state.reconcile(desired: "k1", cached: nil)
        #expect(fetchAction == .startFetch("k1"))
        #expect(state.pendingKey == "k1")
        #expect(state.committedKey == nil)
        #expect(state.events.isEmpty)

        // Same key while pending does not cancel or restart.
        let repeatPendingAction = state.reconcile(desired: "k1", cached: nil)
        #expect(repeatPendingAction == .none)
        #expect(state.pendingKey == "k1")

        let committed = state.finish(key: "k1", events: events)
        #expect(committed)
        #expect(state.pendingKey == nil)
        #expect(state.committedKey == "k1")
        #expect(state.events == events)

        // Same key once committed does nothing.
        let repeatCommittedAction = state.reconcile(desired: "k1", cached: nil)
        #expect(repeatCommittedAction == .none)
        #expect(state.events == events)
    }

    @Test func clearsStaleEventsImmediatelyOnKeyChangeAndIgnoresStaleFinish() {
        var state = LookaheadFetchState<String>()
        let day1 = date(calendar, 2027, 3, 1)
        let events1 = sampleEvents(on: day1, title: "First")
        let day2 = date(calendar, 2027, 4, 1)
        let events2 = sampleEvents(on: day2, title: "Second")

        _ = state.reconcile(desired: "k1", cached: nil)
        let firstCommitted = state.finish(key: "k1", events: events1)
        #expect(firstCommitted)

        // Key change clears committed events immediately before the new fetch finishes.
        let nextAction = state.reconcile(desired: "k2", cached: nil)
        #expect(nextAction == .startFetch("k2"))
        #expect(state.events.isEmpty)
        #expect(state.committedKey == nil)
        #expect(state.pendingKey == "k2")

        // Late finish for k1 is ignored.
        let staleCommitted = state.finish(key: "k1", events: events1)
        #expect(!staleCommitted)
        #expect(state.pendingKey == "k2")
        #expect(state.events.isEmpty)

        let secondCommitted = state.finish(key: "k2", events: events2)
        #expect(secondCommitted)
        #expect(state.committedKey == "k2")
        #expect(state.events == events2)
    }

    @Test func cachedKeyCommitsImmediatelyAndCancelsObsoletePendingFetch() {
        var state = LookaheadFetchState<String>()
        let day1 = date(calendar, 2027, 3, 1)
        let events1 = sampleEvents(on: day1, title: "First")
        let day2 = date(calendar, 2027, 4, 1)
        let events2 = sampleEvents(on: day2, title: "Cached")

        let firstAction = state.reconcile(desired: "k1", cached: nil)
        #expect(firstAction == .startFetch("k1"))

        let cachedWhilePendingAction = state.reconcile(desired: "k2", cached: events2)
        #expect(cachedWhilePendingAction == .cancelOnly)
        #expect(state.pendingKey == nil)
        #expect(state.committedKey == "k2")
        #expect(state.events == events2)

        // Late completion for k1 cannot overwrite cached k2.
        let staleCommitted = state.finish(key: "k1", events: events1)
        #expect(!staleCommitted)
        #expect(state.committedKey == "k2")
        #expect(state.events == events2)

        // Cached hit when idle returns .none.
        let cachedWhileIdleAction = state.reconcile(desired: "k3", cached: events1)
        #expect(cachedWhileIdleAction == .none)
        #expect(state.committedKey == "k3")
        #expect(state.events == events1)
    }

    @Test func nilDesiredClearsEventsCancelsPendingAndResetClearsAll() {
        var state = LookaheadFetchState<String>()
        let day = date(calendar, 2027, 3, 1)
        let events = sampleEvents(on: day, title: "Meeting")

        _ = state.reconcile(desired: "k1", cached: nil)
        let cancelAction = state.reconcile(desired: nil, cached: nil)
        #expect(cancelAction == .cancelOnly)
        #expect(state.pendingKey == nil)
        #expect(state.committedKey == nil)
        #expect(state.events.isEmpty)

        let staleCommitted = state.finish(key: "k1", events: events)
        #expect(!staleCommitted)

        _ = state.reconcile(desired: "k2", cached: events)
        #expect(state.events == events)
        let clearAction = state.reconcile(desired: nil, cached: nil)
        #expect(clearAction == .none)
        #expect(state.committedKey == nil)
        #expect(state.events.isEmpty)

        _ = state.reconcile(desired: "k3", cached: nil)
        state.reset()
        #expect(state.pendingKey == nil)
        #expect(state.committedKey == nil)
        #expect(state.events.isEmpty)
    }
}
