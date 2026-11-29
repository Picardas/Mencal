import Foundation

/// Tracks the menu bar's next-event read: one read per (today, revision) key, never repeated once
/// it finished, but retried if it was canceled before finishing.
nonisolated struct NextEventLoadState: Equatable, Sendable {
    struct Key: Equatable, Sendable {
        let interval: DateInterval
        let revision: Int
    }

    private(set) var pendingKey: Key?
    private(set) var lastAttemptedKey: Key?

    /// Whether to start a read for `key`; when true, records it as pending and attempted.
    mutating func begin(_ key: Key) -> Bool {
        guard pendingKey != key, lastAttemptedKey != key else { return false }
        pendingKey = key
        lastAttemptedKey = key
        return true
    }

    /// The read for `key` finished: it stays attempted. Ignored unless `key` is pending.
    mutating func finish(_ key: Key) {
        guard pendingKey == key else { return }
        pendingKey = nil
    }

    /// Cancels the in-flight read, if any. A canceled read never ran, so it doesn't count as an
    /// attempt and the same key may be read again.
    mutating func cancel() {
        if let pendingKey, pendingKey == lastAttemptedKey {
            lastAttemptedKey = nil
        }
        pendingKey = nil
    }

    /// Calendar data, access, or the lock state changed, or a cached read answered: any key may
    /// be read again.
    mutating func reset() {
        lastAttemptedKey = nil
    }
}
