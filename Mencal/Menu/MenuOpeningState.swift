/// Pure state machine governing when `StatusItemController` builds, keeps, and releases the
/// calendar view and opening items. Discards unopened preparations on the next default-mode turn,
/// and defers post-close release to the next main-queue turn so mid-action closes complete cleanly
/// (stale cleanups are ignored via `generation`).
nonisolated struct MenuOpeningState: Equatable, Sendable {
    enum Effect: Equatable, Sendable {
        case prepare
        case discardView
        case releaseOpening
    }

    private(set) var isTracking = false
    private(set) var isPrepared = false
    private(set) var hasView = false
    /// Monotonically increasing counter used to ignore stale deferred cleanups.
    private(set) var generation = 0

    mutating func needsUpdate() -> [Effect] {
        guard !isTracking, !isPrepared else { return [] }
        return prepared()
    }

    mutating func willOpen() -> [Effect] {
        isTracking = true
        if !hasView {
            return prepared()
        }
        if !isPrepared {
            isPrepared = true
            generation += 1
        }
        return []
    }

    /// The default-mode turn after a preparation.
    mutating func afterPreparing(generation: Int) -> [Effect] {
        guard !isTracking, hasView, isPrepared, generation == self.generation else { return [] }
        isPrepared = false
        hasView = false
        return [.discardView]
    }

    mutating func didClose() -> [Effect] {
        isTracking = false
        isPrepared = false
        return []
    }

    /// The main-queue turn after a close.
    mutating func afterClosing(generation: Int) -> [Effect] {
        guard !isTracking, hasView, !isPrepared, generation == self.generation else { return [] }
        hasView = false
        return [.releaseOpening]
    }

    private mutating func prepared() -> [Effect] {
        isPrepared = true
        hasView = true
        generation += 1
        return [.prepare]
    }
}
