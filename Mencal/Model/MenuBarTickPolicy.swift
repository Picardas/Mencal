/// Decides whether the menu bar's minute-resolution timer should run.
nonisolated enum MenuBarTickPolicy {
    /// Minute ticks run only while the screen is unlocked and either the menu bar shows the
    /// next-event countdown or the menu is currently tracking.
    static func shouldTickMinutes(
        displayMode: MenuBarDisplayMode,
        isMenuTracking: Bool,
        isScreenLocked: Bool
    ) -> Bool {
        !isScreenLocked && (displayMode == .nextEvent || isMenuTracking)
    }
}
