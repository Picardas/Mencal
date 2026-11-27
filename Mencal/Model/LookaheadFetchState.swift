import Foundation

/// Pure state machine tracking lookahead event fetches across key changes, cache hits,
/// cancellations, and late async completions.
nonisolated struct LookaheadFetchState<Key: Equatable & Sendable> {
    enum Action: Equatable, Sendable {
        case none
        case cancelOnly
        case startFetch(Key)
    }

    private(set) var committedKey: Key?
    private(set) var pendingKey: Key?
    private(set) var events: [Date: DayEvents] = [:]

    /// Reconciles the fetch state against `desired` and an optional synchronous `cached` lookup.
    /// Clears stale `events` immediately on key change or `nil` desired, and avoids cancelling
    /// when an in-flight fetch for `desired` is already pending.
    mutating func reconcile(desired: Key?, cached: [Date: DayEvents]? = nil) -> Action {
        guard let desired else {
            let hadPending = pendingKey != nil
            committedKey = nil
            pendingKey = nil
            events = [:]
            return hadPending ? .cancelOnly : .none
        }

        if committedKey == desired || pendingKey == desired {
            return .none
        }

        let hadPending = pendingKey != nil
        committedKey = nil
        pendingKey = nil
        events = [:]

        if let cached {
            committedKey = desired
            events = cached
            return hadPending ? .cancelOnly : .none
        }

        pendingKey = desired
        return .startFetch(desired)
    }

    /// Commits async `events` only if `key` matches the currently pending fetch.
    mutating func finish(key: Key, events: [Date: DayEvents]) -> Bool {
        guard pendingKey == key else { return false }
        pendingKey = nil
        committedKey = key
        self.events = events
        return true
    }

    /// Clears all committed, pending, and cached lookahead state.
    mutating func reset() {
        committedKey = nil
        pendingKey = nil
        events = [:]
    }
}
