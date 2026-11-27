import Testing
@testable import Mencal

/// Menu lifecycle transitions in `MenuOpeningState`.
@Suite struct MenuOpeningStateTests {
    @Test func ordinaryMenuCyclePreparesOpensClosesAndReleases() {
        var state = MenuOpeningState()
        #expect(!state.isTracking && !state.isPrepared && !state.hasView && state.generation == 0)

        #expect(state.needsUpdate() == [.prepare])
        #expect(!state.isTracking && state.isPrepared && state.hasView && state.generation == 1)

        // Repeated needsUpdate before opening does not rebuild.
        #expect(state.needsUpdate() == [])
        #expect(state.generation == 1)

        // Opening uses the prepared view without rebuilding.
        #expect(state.willOpen() == [])
        #expect(state.isTracking && state.isPrepared && state.hasView && state.generation == 1)

        #expect(state.didClose() == [])
        #expect(!state.isTracking && !state.isPrepared && state.hasView)

        #expect(state.afterClosing(generation: 1) == [.releaseOpening])
        #expect(!state.isTracking && !state.isPrepared && !state.hasView)
    }

    @Test func willOpenWithoutPriorNeedsUpdatePreparesImmediately() {
        var state = MenuOpeningState()
        #expect(state.willOpen() == [.prepare])
        #expect(state.isTracking && state.isPrepared && state.hasView && state.generation == 1)
    }

    @Test func unopenedPreparationIsDiscardedOnlyForMatchingGeneration() {
        var state = MenuOpeningState()
        #expect(state.needsUpdate() == [.prepare])
        #expect(state.afterPreparing(generation: 1) == [.discardView])
        #expect(!state.isPrepared && !state.hasView)

        // Once opened, afterPreparing does not discard the live view.
        #expect(state.needsUpdate() == [.prepare])
        let liveGen = state.generation
        #expect(state.willOpen() == [])
        #expect(state.afterPreparing(generation: liveGen) == [])
        #expect(state.hasView)

        // Closing and preparing again supersedes earlier generation's afterPreparing.
        _ = state.didClose()
        #expect(state.needsUpdate() == [.prepare])
        #expect(state.generation == liveGen + 1)
        #expect(state.afterPreparing(generation: liveGen) == [])
        #expect(state.isPrepared && state.hasView)
    }

    @Test func reopeningBeforeDeferredReleaseIgnoresStaleClosingGeneration() {
        var state = MenuOpeningState()
        _ = state.willOpen()
        _ = state.didClose()

        #expect(state.needsUpdate() == [.prepare])
        #expect(state.generation == 2)
        #expect(state.afterClosing(generation: 1) == [])
        #expect(state.isPrepared && state.hasView)

        _ = state.willOpen()
        _ = state.didClose()
        #expect(state.afterClosing(generation: 2) == [.releaseOpening])
        #expect(!state.hasView)
    }

    @Test func rapidCloseReopenCloseIgnoresEarlierGenerationEvenWhileClosed() {
        var state = MenuOpeningState()
        _ = state.willOpen()
        _ = state.didClose()
        _ = state.willOpen()
        _ = state.didClose()

        #expect(state.afterClosing(generation: 1) == [])
        #expect(state.hasView)

        #expect(state.afterClosing(generation: 2) == [.releaseOpening])
        #expect(!state.hasView)
    }

    @Test func needsUpdateWhileTrackingDoesNothing() {
        var state = MenuOpeningState()
        #expect(state.willOpen() == [.prepare])
        let liveGeneration = state.generation
        #expect(state.isTracking)

        #expect(state.needsUpdate() == [])
        #expect(state.isTracking)
        #expect(state.isPrepared)
        #expect(state.hasView)
        #expect(state.generation == liveGeneration)
    }
}
