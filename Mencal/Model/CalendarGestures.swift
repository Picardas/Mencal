import Foundation
import Observation

/// Swipes and scroll-wheel clicks over the calendar, passed from AppKit
/// (which receives them) to CalendarMenuView (which acts on them). Steps add
/// up until the view takes them, so clicks arriving between two updates
/// aren't lost and a fast-spinning wheel moves in one go.
@Observable
final class CalendarGestures {
    /// Maximum steps queued at once, so a burst of clicks or wheel spins can't jump dozens of months.
    static let maxPendingSteps = 3
    /// Minimum time between scroll-wheel steps in the same direction.
    static let wheelCooldown: TimeInterval = 0.08

    /// Changes with every step, so the view sees each one.
    private(set) var serial = 0
    @ObservationIgnored private var pendingSteps = 0
    @ObservationIgnored private var lastWheelDirection = 0
    @ObservationIgnored private var lastWheelTimestamp: TimeInterval?

    /// Next (+1) or previous (-1) month, year or decade.
    func step(_ offset: Int) {
        guard offset != 0 else { return }
        pendingSteps = min(max(pendingSteps + offset, -Self.maxPendingSteps), Self.maxPendingSteps)
        serial += 1
    }

    /// A scroll-wheel step at `timestamp`, dropping rapid repeats in the same direction within
    /// `wheelCooldown` while letting direction reversals through immediately.
    func wheelStep(_ offset: Int, at timestamp: TimeInterval) {
        guard offset != 0 else { return }
        let direction = offset > 0 ? 1 : -1
        if direction == lastWheelDirection,
           let lastWheelTimestamp,
           timestamp - lastWheelTimestamp < Self.wheelCooldown {
            return
        }
        lastWheelDirection = direction
        lastWheelTimestamp = timestamp
        step(offset)
    }

    /// The steps since the last call.
    func takeSteps() -> Int {
        defer { pendingSteps = 0 }
        return pendingSteps
    }
}
