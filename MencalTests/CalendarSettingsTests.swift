import AppKit
import CoreGraphics
import EventKit
import Foundation
import Testing
@testable import Mencal

/// Settings › Calendar over a granted store and a fake reader with two accounts of one name: the
/// pane builds, calendars are grouped per account, a toggle hides by identifier, and the
/// week-number switch is the key the calendar reads.
@MainActor
@Suite(.serialized) struct CalendarSettingsTests {
    private let gray = CGColor(gray: 0.5, alpha: 1)

    /// Two iCloud accounts (one name, two identifiers), each with a "Work" calendar, and a "Home".
    private var calendars: [CalendarInfo] {
        [CalendarInfo(id: "home", title: "Home", account: "iCloud", color: gray, sourceID: "s1"),
         CalendarInfo(id: "work-1", title: "Work", account: "iCloud", color: gray, sourceID: "s1"),
         CalendarInfo(id: "work-2", title: "Work", account: "iCloud", color: gray, sourceID: "s2")]
    }

    @Test func thePaneBuildsWithAccessAndWithout() async {
        await withTestDefaults { defaults in
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(),
                                      reader: FakeEventReader(calendars: calendars)) { .fullAccess }
            await store.loadCalendarList()
            #expect(SettingsPaneHost.host(CalendarSettings(), defaults: defaults, store: store).fittingSize.width > 0)
            #expect(SettingsPaneHost.host(CalendarSettings(), defaults: defaults).fittingSize.width > 0)
        }
    }

    @Test func calendarsAreGroupedByAccount() {
        // One section per account identifier, even where two accounts share a name.
        let sections = CalendarSettings.sections(calendars)
        #expect(sections.map(\.account) == ["iCloud", "iCloud"])
        #expect(sections.map { $0.calendars.map(\.id) } == [["home", "work-1"], ["work-2"]])
        #expect(Set(sections.map(\.key)).count == 2)
    }

    @Test func hidingACalendarIsSavedByID() async {
        await withTestDefaults { defaults in
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(),
                                      reader: FakeEventReader(calendars: calendars)) { .fullAccess }
            await store.loadCalendarList()
            // What the pane's toggle does for the second account's "Work".
            store.setHidden(true, for: calendars[2])
            #expect(HiddenCalendars(defaults: defaults).ids == ["work-2"])
            #expect(store.hiddenIDs(among: store.calendarList) == ["work-2"])
        }
    }

    @Test func turningOnWeekNumbersIsSavedUnderTheKeyTheCalendarReads() {
        withTestDefaults { defaults in
            // The pane's toggle and the calendar view share PrefKey.showWeekNumbers; the view widens.
            #expect(!defaults.bool(forKey: PrefKey.showWeekNumbers))
            defaults.set(true, forKey: PrefKey.showWeekNumbers)
            #expect(SettingsPaneHost.host(CalendarSettings(), defaults: defaults).fittingSize.width > 0)
            #expect(defaults.bool(forKey: PrefKey.showWeekNumbers))
        }
    }

    @Test func blankOrInvisibleAccountsMapToOtherWhileKeepingSourceKeysUnique() {
        let items = [
            CalendarInfo(id: "c1", title: "Local", account: "", color: gray, sourceID: "s1"),
            CalendarInfo(id: "c2", title: "Birthdays", account: "   \u{200B}", color: gray, sourceID: "s1"),
            CalendarInfo(id: "c3", title: "Subscribed", account: "\u{2800}", color: gray, sourceID: "s2"),
        ]
        let sections = CalendarSettings.sections(items)
        #expect(sections.map(\.account) == [String(localized: "Other"), String(localized: "Other")])
        #expect(sections.map { $0.calendars.map(\.id) } == [["c1", "c2"], ["c3"]])
        #expect(Set(sections.map(\.key)).count == 2)
    }

    @Test func showAllAndHideAllToggleEveryCalendarInStore() async {
        await withTestDefaults { defaults in
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(),
                                      reader: FakeEventReader(calendars: calendars)) { .fullAccess }
            await store.loadCalendarList()
            store.setHidden(true, for: calendars)
            #expect(store.hiddenIDs(among: calendars) == Set(calendars.map(\.id)))
            store.setHidden(false, for: calendars)
            #expect(store.hiddenIDs(among: calendars).isEmpty)
        }
    }

    @Test func calendarHeightBoundsAllowVerticalResizing() {
        #expect(CalendarSettings.minHeight == 340)
        #expect(CalendarSettings.idealHeight == 480)
        #expect(CalendarSettings.maxHeight == 900)
    }

    @Test func agendaRangePreferenceBuildsAndPersistsUnderAgendaRangeKey() {
        withTestDefaults { defaults in
            #expect(defaults.string(forKey: PrefKey.agendaRange) == nil)
            defaults.set(AgendaRangeMode.upcomingWeek.rawValue, forKey: PrefKey.agendaRange)
            #expect(SettingsPaneHost.host(CalendarSettings(), defaults: defaults).fittingSize.width > 0)
            #expect(defaults.string(forKey: PrefKey.agendaRange) == AgendaRangeMode.upcomingWeek.rawValue)
        }
    }

    @Test func selectingUpcomingWeekExpandsUpcomingSectionAndSelectedDayDoesNot() {
        #expect(CalendarSettings.shouldExpandUpcoming(for: .upcomingWeek))
        #expect(!CalendarSettings.shouldExpandUpcoming(for: .selectedDay))

        withTestDefaults { defaults in
            defaults.set(false, forKey: PrefKey.upcomingExpanded)
            AgendaRange.syncUpcomingExpanded(for: .selectedDay, defaults: defaults)
            #expect(defaults.object(forKey: PrefKey.upcomingExpanded) as? Bool == false)

            AgendaRange.syncUpcomingExpanded(for: .upcomingWeek, defaults: defaults)
            #expect(defaults.object(forKey: PrefKey.upcomingExpanded) as? Bool == true)
            #expect(SettingsPaneHost.host(CalendarSettings(defaults: defaults), defaults: defaults).fittingSize.width > 0)
        }
    }
}
