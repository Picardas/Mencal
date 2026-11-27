import AppKit
import EventKit
import Foundation
import Testing
@testable import Mencal

/// Showing and closing Settings with a plain window that's never ordered in, and the steps that bring
/// it forward recorded instead of taken, so no window opens.
@MainActor
@Suite struct SettingsWindowControllerTests {
    private final class Recorder {
        var built = 0
        var broughtForward: [NSWindow] = []
    }

    private func withController(_ body: (SettingsWindowController, Recorder, NSWindow) -> Void) {
        withTestDefaults { defaults in
            let recorder = Recorder()
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            let controller = SettingsWindowController(
                ticker: DateTicker(center: NotificationCenter(), workspaceCenter: NotificationCenter()),
                store: CalendarStore(defaults: defaults, center: NotificationCenter()) { .denied },
                defaults: defaults,
                buildWindow: {
                    recorder.built += 1
                    return window
                },
                bringForward: { recorder.broughtForward.append($0) }
            )
            body(controller, recorder, window)
        }
    }

    private func makeRealWindow(defaults: UserDefaults) throws -> NSWindow {
        var captured: NSWindow?
        let controller = SettingsWindowController(
            ticker: DateTicker(center: NotificationCenter(), workspaceCenter: NotificationCenter()),
            store: CalendarStore(defaults: defaults, center: NotificationCenter()) { .denied },
            defaults: defaults,
            bringForward: { captured = $0 }
        )
        controller.show()
        return try #require(captured)
    }

    @Test func settingsNeverChangesTheActivationPolicy() {
        let policy = NSApp.activationPolicy()
        withController { controller, _, window in
            controller.show()
            // Opening Mencal again while Settings is open, then closing it.
            controller.show()
            #expect(NSApp.activationPolicy() == policy)
            window.close()
            #expect(NSApp.activationPolicy() == policy)
        }
        #expect(NSApp.activationPolicy() == policy)
    }

    @Test func showingSettingsAgainBringsTheSameWindowForward() {
        withController { controller, recorder, window in
            controller.show()
            controller.show()
            #expect(recorder.built == 1)
            #expect(recorder.broughtForward.count == 2)
            #expect(recorder.broughtForward.allSatisfy { $0 === window })
            #expect(window.delegate === controller)
            window.close()
        }
    }

    @Test func activeTabIsPersistedAndRestoredAndOnlyCalendarIsVerticallyResizable() throws {
        try withTestDefaults { defaults in
            let first = try makeRealWindow(defaults: defaults)
            let tabs = try #require(first.contentViewController as? NSTabViewController)
            #expect(tabs.tabViewItems.map { $0.identifier as? String } == ["general", "menuBar", "calendar"])
            #expect(tabs.selectedTabViewItemIndex == 0)
            #expect(!first.styleMask.contains(.resizable))

            tabs.selectedTabViewItemIndex = 2
            #expect(defaults.string(forKey: "settings.selectedTab") == "calendar")
            #expect(first.styleMask.contains(.resizable))
            #expect(first.contentMinSize == NSSize(width: SettingsPane.width, height: CalendarSettings.minHeight))
            #expect(first.contentMaxSize == NSSize(width: SettingsPane.width, height: CalendarSettings.maxHeight))

            tabs.selectedTabViewItemIndex = 1
            #expect(defaults.string(forKey: "settings.selectedTab") == "menuBar")
            #expect(!first.styleMask.contains(.resizable))

            tabs.selectedTabViewItemIndex = 2
            first.close()

            let second = try makeRealWindow(defaults: defaults)
            let restoredTabs = try #require(second.contentViewController as? NSTabViewController)
            #expect(restoredTabs.selectedTabViewItemIndex == 2)
            #expect(second.styleMask.contains(.resizable))
            second.close()
        }
    }

    @Test func restoringPositionUsesTopLeftOriginOnlyWithoutInflatingGeneralHeight() throws {
        try withTestDefaults { defaults in
            let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let savedX = Int(visible.minX + 80)
            let savedY = Int(visible.minY + 120)
            let savedHeight = 480
            defaults.set("general", forKey: "settings.selectedTab")
            defaults.set("\(savedX) \(savedY) 480 \(savedHeight) 0 0 1440 900 ", forKey: "NSWindow Frame Settings")

            let window = try makeRealWindow(defaults: defaults)
            #expect(abs(window.frame.minX - CGFloat(savedX)) < 1)
            #expect(abs(window.frame.maxY - CGFloat(savedY + savedHeight)) < 1)
            #expect(window.contentView?.frame.height ?? 0 < CalendarSettings.idealHeight)
            window.close()
        }
    }

    @Test func savedTopLeftParsesAutosaveStrings() {
        #expect(SettingsWindowController.savedTopLeft(from: "100 200 480 480 0 0 1440 900 ") == NSPoint(x: 100, y: 680))
        #expect(SettingsWindowController.savedTopLeft(from: "invalid") == nil)
        #expect(SettingsWindowController.savedTopLeft(from: "100 200 0 480") == nil)
    }

    private final class WeakWindowBox {
        weak var window: NSWindow?
        init(_ window: NSWindow) { self.window = window }
    }

    @Test func closingSettingsReleasesWindowAndReopenRebuildsFreshWindow() throws {
        try withTestDefaults { defaults in
            var buildCount = 0
            var broughtForward: [WeakWindowBox] = []
            let controller = SettingsWindowController(
                ticker: DateTicker(center: NotificationCenter(), workspaceCenter: NotificationCenter()),
                store: CalendarStore(defaults: defaults, center: NotificationCenter()) { .denied },
                defaults: defaults,
                buildWindow: {
                    buildCount += 1
                    let window = NSWindow(
                        contentRect: NSRect(x: -4000, y: -4000, width: 200, height: 100),
                        styleMask: [.titled, .closable],
                        backing: .buffered,
                        defer: true
                    )
                    window.isReleasedWhenClosed = false
                    return window
                },
                bringForward: { broughtForward.append(WeakWindowBox($0)) }
            )

            weak var weakFirst: NSWindow?
            try autoreleasepool {
                controller.show()
                controller.show()
                let first = try #require(broughtForward.first?.window)
                weakFirst = first
                #expect(buildCount == 1)
                #expect(broughtForward.count == 2)
                #expect(broughtForward[1].window === first)
                first.close()
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            #expect(weakFirst == nil)

            controller.show()
            let second = try #require(broughtForward.last?.window)
            defer { second.close() }
            #expect(buildCount == 2)
            #expect(broughtForward.count == 3)
            #expect(second !== weakFirst)

            // Also verify real window reconstruction after closing.
            let realFirst = try makeRealWindow(defaults: defaults)
            realFirst.close()
            let realSecond = try makeRealWindow(defaults: defaults)
            defer { realSecond.close() }
            #expect(realSecond !== realFirst)
        }
    }

    @Test func offScreenSavedFrameCentersWindowInsteadOfRestoringOffScreen() throws {
        try withTestDefaults { defaults in
            let screen = try #require(NSScreen.main ?? NSScreen.screens.first)
            defaults.set("general", forKey: "settings.selectedTab")
            defaults.set("-50000 -50000 480 480 0 0 1440 900 ", forKey: "NSWindow Frame Settings")

            let window = try makeRealWindow(defaults: defaults)
            defer { window.close() }

            #expect(NSScreen.screens.contains { $0.visibleFrame.intersects(window.frame) })
            #expect(window.frame.minX > -10_000)
            #expect(abs(window.frame.midX - screen.visibleFrame.midX) <= 4)
        }
    }

    @Test func windowTabsBindAppStorageToInjectedDefaultsNotStandard() throws {
        @MainActor func findSwitches(in view: NSView) -> [NSSwitch] {
            var switches: [NSSwitch] = []
            if let control = view as? NSSwitch {
                switches.append(control)
            }
            for subview in view.subviews {
                switches.append(contentsOf: findSwitches(in: subview))
            }
            return switches.sorted {
                $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY
            }
        }

        let standardKeys = [
            PrefKey.calendarKeyboardNavigation,
            PrefKey.showYear,
            PrefKey.showWeekNumbers,
            "settings.selectedTab",
            "NSWindow Frame Settings",
        ]
        let standardBefore = Dictionary(uniqueKeysWithValues: standardKeys.map {
            ($0, UserDefaults.standard.object(forKey: $0))
        })

        try withTestDefaults { defaults in
            let window = try makeRealWindow(defaults: defaults)
            window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
            window.orderBack(nil)
            defer { window.close() }

            #expect(window.frameAutosaveName.isEmpty)

            let tabs = try #require(window.contentViewController as? NSTabViewController)
            let contentView = try #require(window.contentView)

            // Tab 0 (General): toggle "Navigate calendar with keyboard"
            tabs.selectedTabViewItemIndex = 0
            contentView.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            let generalSwitches = findSwitches(in: contentView)
            let keyboardNavSwitch = try #require(generalSwitches.last)
            keyboardNavSwitch.performClick(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            #expect(defaults.object(forKey: PrefKey.calendarKeyboardNavigation) as? Bool == true)

            // Tab 1 (Menu Bar): toggle "Year"
            tabs.selectedTabViewItemIndex = 1
            contentView.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            let menuBarSwitches = findSwitches(in: contentView)
            let yearSwitch = try #require(menuBarSwitches.last)
            yearSwitch.performClick(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            #expect(defaults.object(forKey: PrefKey.showYear) as? Bool == true)

            // Tab 2 (Calendar): toggle "Show week numbers"
            tabs.selectedTabViewItemIndex = 2
            contentView.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            let calendarSwitches = findSwitches(in: contentView)
            let weekNumbersSwitch = try #require(calendarSwitches.first)
            weekNumbersSwitch.performClick(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            #expect(defaults.object(forKey: PrefKey.showWeekNumbers) as? Bool == true)
        }

        for key in standardKeys {
            let before = standardBefore[key] ?? nil
            let after = UserDefaults.standard.object(forKey: key)
            #expect(String(describing: before) == String(describing: after))
        }
    }
}
