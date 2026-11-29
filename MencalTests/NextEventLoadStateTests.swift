import Foundation
import Testing
@testable import Mencal

@Suite struct NextEventLoadStateTests {
    private let today = NextEventLoadState.Key(
        interval: DateInterval(start: Date(timeIntervalSince1970: 1_795_651_200), duration: 86_400),
        revision: 3
    )
    private let tomorrow = NextEventLoadState.Key(
        interval: DateInterval(start: Date(timeIntervalSince1970: 1_795_737_600), duration: 86_400),
        revision: 3
    )

    @Test func aCanceledReadIsRetriedForTheSameKey() {
        var state = NextEventLoadState()
        let started = state.begin(today)
        state.cancel()
        #expect(started)
        #expect(state.pendingKey == nil)
        let restarted = state.begin(today)
        #expect(restarted)
        #expect(state.pendingKey == today)
    }

    @Test func aFinishedReadIsNotRepeatedForTheSameKey() {
        var state = NextEventLoadState()
        _ = state.begin(today)
        state.finish(today)
        #expect(state.pendingKey == nil)
        let repeated = state.begin(today)
        #expect(!repeated)
    }

    @Test func aReadInFlightIsNotStartedTwice() {
        var state = NextEventLoadState()
        _ = state.begin(today)
        let startedAgain = state.begin(today)
        #expect(!startedAgain)
        #expect(state.pendingKey == today)
    }

    @Test func aNewKeyStartsAReadWhileAnotherIsInFlight() {
        var state = NextEventLoadState()
        _ = state.begin(today)
        let started = state.begin(tomorrow)
        #expect(started)
        #expect(state.pendingKey == tomorrow)
        #expect(state.lastAttemptedKey == tomorrow)
    }

    @Test func cancelingWithNothingInFlightKeepsTheFinishedAttempt() {
        var state = NextEventLoadState()
        _ = state.begin(today)
        state.finish(today)
        state.cancel()
        let repeated = state.begin(today)
        #expect(!repeated)
    }

    @Test func aLateFinishForAnOldKeyIsIgnored() {
        var state = NextEventLoadState()
        _ = state.begin(today)
        _ = state.begin(tomorrow)
        state.finish(today)
        #expect(state.pendingKey == tomorrow)
    }

    @Test func resetAllowsAFinishedKeyToBeReadAgain() {
        var state = NextEventLoadState()
        _ = state.begin(today)
        state.finish(today)
        state.reset()
        let started = state.begin(today)
        #expect(started)
    }
}
