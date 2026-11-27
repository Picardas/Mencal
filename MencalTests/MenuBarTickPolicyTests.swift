import Testing
@testable import Mencal

@Suite struct MenuBarTickPolicyTests {
    @Test(arguments: [
        (MenuBarDisplayMode.date, false, false, false),
        (MenuBarDisplayMode.date, true, false, true),
        (MenuBarDisplayMode.date, false, true, false),
        (MenuBarDisplayMode.date, true, true, false),
        (MenuBarDisplayMode.iconOnly, false, false, false),
        (MenuBarDisplayMode.iconOnly, true, false, true),
        (MenuBarDisplayMode.iconOnly, false, true, false),
        (MenuBarDisplayMode.iconOnly, true, true, false),
        (MenuBarDisplayMode.nextEvent, false, false, true),
        (MenuBarDisplayMode.nextEvent, true, false, true),
        (MenuBarDisplayMode.nextEvent, false, true, false),
        (MenuBarDisplayMode.nextEvent, true, true, false),
    ])
    func minuteTicksFollowDisplayModeMenuTrackingAndScreenLock(
        displayMode: MenuBarDisplayMode,
        isMenuTracking: Bool,
        isScreenLocked: Bool,
        expected: Bool
    ) {
        #expect(
            MenuBarTickPolicy.shouldTickMinutes(
                displayMode: displayMode,
                isMenuTracking: isMenuTracking,
                isScreenLocked: isScreenLocked
            ) == expected
        )
    }
}
