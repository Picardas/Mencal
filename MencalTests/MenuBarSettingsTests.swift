import AppKit
import EventKit
import Foundation
import Testing
@testable import Mencal

/// Settings › Menu Bar: the pane builds from a fresh suite, and what it saves is what the menu bar
/// item reads (MenuBarFormat), as typed.
@MainActor
@Suite(.serialized) struct MenuBarSettingsTests {
    @Test func thePaneBuildsWithTheStandardAndACustomFormat() {
        withTestDefaults { defaults in
            #expect(SettingsPaneHost.host(MenuBarSettings(), defaults: defaults).fittingSize.width > 0)
            defaults.set(true, forKey: PrefKey.useCustomFormat)
            #expect(SettingsPaneHost.host(MenuBarSettings(), defaults: defaults).fittingSize.width > 0)
        }
    }

    @Test(arguments: MenuBarDisplayMode.allCases)
    func thePaneBuildsInAllDisplayModes(mode: MenuBarDisplayMode) {
        withTestDefaults { defaults in
            defaults.set(mode.rawValue, forKey: PrefKey.displayMode)
            let size = SettingsPaneHost.host(MenuBarSettings(), defaults: defaults).fittingSize
            #expect(size.width > 0)
            #expect(size.height > 0)
        }
    }

    @Test func nextEventPreviewBuildsWithCachedEvents() async {
        await withTestDefaults { defaults in
            defaults.set(MenuBarDisplayMode.nextEvent.rawValue, forKey: PrefKey.displayMode)
            let fixedNow = date(Calendar.autoupdatingCurrent, 2026, 11, 20, 12, 0)
            let upcoming = event(fixedNow.addingTimeInterval(600), fixedNow.addingTimeInterval(2400), title: "Standup")
            let reader = FakeEventReader(events: [upcoming])
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), reader: reader) { .fullAccess }
            let ticker = DateTicker(
                center: NotificationCenter(),
                workspaceCenter: NotificationCenter(),
                clock: { fixedNow }
            )
            _ = await store.loadEvents(in: StatusItemController.todayInterval(for: fixedNow))
            let size = SettingsPaneHost.host(
                MenuBarSettings(),
                defaults: defaults,
                store: store,
                ticker: ticker
            ).fittingSize
            #expect(size.width > 0)
            #expect(size.height > 0)
        }
    }

    @Test func nextEventPreviewBuildsWhenScreenIsLocked() async {
        await withTestDefaults { defaults in
            defaults.set(MenuBarDisplayMode.nextEvent.rawValue, forKey: PrefKey.displayMode)
            let fixedNow = date(Calendar.autoupdatingCurrent, 2026, 11, 20, 12, 0)
            let upcoming = event(fixedNow.addingTimeInterval(600), fixedNow.addingTimeInterval(2400), title: "Standup")
            let reader = FakeEventReader(events: [upcoming])
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), reader: reader) { .fullAccess }
            let ticker = DateTicker(
                center: NotificationCenter(),
                workspaceCenter: NotificationCenter(),
                clock: { fixedNow }
            )
            _ = await store.loadEvents(in: StatusItemController.todayInterval(for: fixedNow))
            store.screenDidLock()
            let size = SettingsPaneHost.host(
                MenuBarSettings(),
                defaults: defaults,
                store: store,
                ticker: ticker
            ).fittingSize
            #expect(size.width > 0)
            #expect(size.height > 0)
        }
    }

    @Test func aCustomFormatIsSavedAsTyped() {
        withTestDefaults { defaults in
            // As the pane's TextField writes it: the pattern, untrimmed, under its key.
            defaults.set(true, forKey: PrefKey.useCustomFormat)
            defaults.set("EEE d  MMM ", forKey: PrefKey.customFormat)
            let format = MenuBarFormat(defaults: defaults)
            #expect(format.useCustomFormat)
            #expect(format.customFormat == "EEE d  MMM ")
        }
    }

    @Test func displayModeIsSavedAndReadByMenuBarFormat() {
        withTestDefaults { defaults in
            for mode in MenuBarDisplayMode.allCases {
                defaults.set(mode.rawValue, forKey: PrefKey.displayMode)
                #expect(MenuBarFormat(defaults: defaults).displayMode == mode)
            }
        }
    }
}
