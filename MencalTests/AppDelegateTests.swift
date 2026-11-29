import AppKit
import EventKit
import Foundation
import Testing
@testable import Mencal

/// What opening Mencal again does, through the delegate's `showSettings` parameter, so no window opens.
@MainActor
@Suite(.serialized) struct AppDelegateTests {
    @Test(arguments: [true, false])
    func openingMencalAgainShowsSettingsEvenWhenItsWindowIsVisible(hasVisibleWindows: Bool) {
        var shown = 0
        let delegate = AppDelegate { _ in shown += 1 }
        // Not NSApp, which stays nil outside the app until something creates the app object.
        let app = NSApplication.shared
        #expect(delegate.applicationShouldHandleReopen(app, hasVisibleWindows: hasVisibleWindows))
        #expect(shown == 1)
        // And again, with Settings now open.
        #expect(delegate.applicationShouldHandleReopen(app, hasVisibleWindows: true))
        #expect(shown == 2)
    }

    @Test func memoryPressureWarningAndCriticalForwardToCalendarStore() async throws {
        try await withTestDefaults { defaults in
            let now = Date()
            let reader = FakeEventReader(events: [
                event(now.addingTimeInterval(300), now.addingTimeInterval(1800), title: "Meeting"),
            ])
            reader.createStore()
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), reader: reader) { .fullAccess }
            let delegate = AppDelegate(store: store)
            let todayInterval = DateInterval(start: now.addingTimeInterval(-3600), end: now.addingTimeInterval(3600))

            store.menuWillOpen()
            _ = await store.loadEvents(in: todayInterval)
            store.menuDidClose()
            try #require(store.cachedEvents(in: todayInterval) != nil)

            // Non-critical memory warning clears cached events without resetting the EventKit store.
            delegate.memoryPressureChanged(critical: false)
            await store.awaitPendingReset()
            #expect(store.cachedEvents(in: todayInterval) == nil)
            #expect(store.cachedIntervals.isEmpty)
            #expect(reader.resets == 0)

            // Re-warm cache, then fire critical memory pressure while closed and idle.
            store.menuWillOpen()
            _ = await store.loadEvents(in: todayInterval)
            store.menuDidClose()
            try #require(store.cachedEvents(in: todayInterval) != nil)

            delegate.memoryPressureChanged(critical: true)
            await store.awaitPendingReset()
            #expect(store.cachedEvents(in: todayInterval) == nil)
            #expect(store.cachedIntervals.isEmpty)
            #expect(reader.resets == 1)

            // Critical pressure while the menu is open clears cache without tearing down the reader.
            store.menuWillOpen()
            defer { store.menuDidClose() }
            _ = await store.loadEvents(in: todayInterval)
            try #require(store.cachedEvents(in: todayInterval) != nil)

            delegate.memoryPressureChanged(critical: true)
            await store.awaitPendingReset()
            #expect(store.cachedEvents(in: todayInterval) == nil)
            #expect(reader.resets == 1)
        }
    }

    @Test func showSettingsInstallsMainMenuLazilyWhenEmpty() throws {
        _ = NSApplication.shared
        let originalMainMenu = NSApp.mainMenu
        let priorWindows = Set(NSApp.windows.map(ObjectIdentifier.init))
        let standardFrameKey = "NSWindow Frame Settings"
        let priorSavedFrame = UserDefaults.standard.object(forKey: standardFrameKey)
        let priorSelectedTab = UserDefaults.standard.object(forKey: "settings.selectedTab")

        defer {
            for window in NSApp.windows where !priorWindows.contains(ObjectIdentifier(window)) {
                window.setFrameAutosaveName("")
                window.close()
            }
            NSApp.mainMenu = originalMainMenu
            if let priorSavedFrame {
                UserDefaults.standard.set(priorSavedFrame, forKey: standardFrameKey)
            } else {
                UserDefaults.standard.removeObject(forKey: standardFrameKey)
            }
            if let priorSelectedTab {
                UserDefaults.standard.set(priorSelectedTab, forKey: "settings.selectedTab")
            } else {
                UserDefaults.standard.removeObject(forKey: "settings.selectedTab")
            }
        }

        try withTestDefaults { defaults in
            let store = CalendarStore(defaults: defaults, center: NotificationCenter()) { .denied }
            // A plain window that's never ordered in, and bringing it forward only counted.
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            var broughtForward = 0
            let delegate = AppDelegate(
                store: store,
                buildSettingsWindow: { window },
                bringSettingsForward: { _ in broughtForward += 1 }
            )

            // When mainMenu is nil, showSettings installs MainMenu.make().
            NSApp.mainMenu = nil
            delegate.showSettings(nil)
            let installedFromNil = try #require(NSApp.mainMenu)
            #expect(installedFromNil.items.count == 3)
            #expect(installedFromNil.items.map { $0.submenu?.title } == [
                "Mencal",
                String(localized: "Edit"),
                String(localized: "Window"),
            ])

            // Subsequent call when mainMenu already has items keeps the existing menu.
            delegate.showSettings(nil)
            #expect(NSApp.mainMenu === installedFromNil)

            // When mainMenu is a non-nil empty menu, showSettings installs MainMenu.make().
            NSApp.mainMenu = NSMenu()
            delegate.showSettings(nil)
            let installedFromEmpty = try #require(NSApp.mainMenu)
            #expect(installedFromEmpty.items.count == 3)
            #expect(broughtForward == 3)
        }
    }
}
