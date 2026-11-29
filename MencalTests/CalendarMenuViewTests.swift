import AppKit
import CoreGraphics
import EventKit
import Foundation
import SwiftUI
import Testing
@testable import Mencal

/// The calendar view off-screen, as StatusItemController prepares it: built, laid out once, then
/// measured and read through the day it publishes. Everything it reads is injected: the ticker
/// (on a fixed clock, with private notification centers), a store that never has calendar
/// access, the region, and the settings (a fresh defaults suite).
@MainActor
@Suite struct CalendarMenuViewTests {
    final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    /// What one opening shows.
    struct Opening {
        let view: NSView
        let selection: DaySelection?
    }

    /// The region every test here uses: widths are constants, so one region is enough.
    private let region: Calendar = {
        var calendar = Locale(identifier: "en_GB").calendar
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    /// Builds the view as StatusItemController does.
    private func open(ticker: DateTicker, defaults: UserDefaults) -> Opening {
        final class Published { var selection: DaySelection? }
        let published = Published()
        let store = CalendarStore(defaults: defaults, center: NotificationCenter()) { .denied }
        let view = NSHostingView(rootView: CalendarMenuView(now: ticker.now, calendar: region, calendarApp: .appleCalendar)
            .environment(ticker).environment(store).environment(CalendarGestures())
            .environment(\.regionCalendar, region)
            .environment(\.showDayEvents, ShowDayEventsAction { published.selection = $0 })
            .defaultAppStorage(defaults))
        view.layoutSubtreeIfNeeded()
        return Opening(view: view, selection: published.selection)
    }

    /// A view kept open, as the menu keeps it, with every day it published in order.
    final class Kept {
        let view: NSView
        let gestures: CalendarGestures
        let keyBridge: CalendarKeyBridge
        var published: [DaySelection] = []
        var dismissedCount = 0
        var openedDays: [Date] = []
        init(view: NSView, gestures: CalendarGestures, keyBridge: CalendarKeyBridge) {
            self.view = view
            self.gestures = gestures
            self.keyBridge = keyBridge
        }

        /// A scroll-wheel step over the calendar, then the layout that acts on it.
        func step(_ months: Int) {
            gestures.step(months)
            view.layoutSubtreeIfNeeded()
        }
    }

    @Observable
    final class RegionState {
        var calendar: Calendar
        init(_ calendar: Calendar) { self.calendar = calendar }
    }

    private struct RegionWrapperView: View {
        let now: Date
        let regionState: RegionState
        var body: some View {
            CalendarMenuView(now: now, calendar: regionState.calendar, calendarApp: .appleCalendar)
                .environment(\.regionCalendar, regionState.calendar)
        }
    }

    /// Builds the view as StatusItemController does and keeps it, counting what it publishes. With
    /// no `store`, one without access; a given store is told the menu opened, as the controller does
    /// after the first layout.
    private func openKept(
        ticker: DateTicker,
        defaults: UserDefaults,
        store given: CalendarStore? = nil,
        layoutDirection: LayoutDirection = .leftToRight
    ) -> Kept {
        let store = given ?? CalendarStore(defaults: defaults, center: NotificationCenter()) { .denied }
        let gestures = CalendarGestures()
        let keyBridge = CalendarKeyBridge()
        var kept: Kept?
        let view = NSHostingView(rootView: CalendarMenuView(now: ticker.now, calendar: region, calendarApp: .appleCalendar)
            .environment(ticker).environment(store).environment(gestures).environment(keyBridge)
            .environment(\.regionCalendar, region)
            .environment(\.layoutDirection, layoutDirection)
            .environment(\.showDayEvents, ShowDayEventsAction { kept?.published.append($0) })
            .environment(\.dismissMenu, DismissMenuAction { kept?.dismissedCount += 1 })
            .environment(\.openDay, OpenDayAction { kept?.openedDays.append($0) })
            .defaultAppStorage(defaults))
        kept = Kept(view: view, gestures: gestures, keyBridge: keyBridge)
        view.layoutSubtreeIfNeeded()
        if given != nil { store.menuWillOpen() }
        return kept!
    }

    /// Hosts `rootView` in a borderless window that's never ordered in, so nothing appears on
    /// screen; it still lays out and renders with `cacheDisplay`.
    private func hostInOffScreenWindow<Content: View>(
        _ rootView: Content
    ) throws -> (window: NSWindow, view: NSHostingView<Content>) {
        let hostingView = NSHostingView(rootView: rootView)
        let size = hostingView.fittingSize
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: max(size.width, 294), height: max(size.height, 200)),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        return (window, hostingView)
    }

    private func findFocusRings(in view: NSView) -> [NSView] {
        var result: [NSView] = []
        if String(describing: type(of: view)).contains("FocusRingView") {
            result.append(view)
        }
        for subview in view.subviews {
            result.append(contentsOf: findFocusRings(in: subview))
        }
        return result
    }

    private func findAccessibilityElement(identifier: String, in root: AnyObject) -> AnyObject? {
        if let element = root as? NSAccessibilityProtocol {
            if element.accessibilityIdentifier() == identifier {
                return root
            }
            for child in element.accessibilityChildren() ?? [] {
                if let match = findAccessibilityElement(identifier: identifier, in: child as AnyObject) {
                    return match
                }
            }
        }
        return nil
    }

    /// Waits until `condition` holds (up to `mainActorWaitLimit`), then a little longer, so a
    /// second, unwanted publish would show too.
    private func settled(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + mainActorWaitLimit
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(300))
    }

    /// Waits until `condition` holds, up to `mainActorWaitLimit`; for a step that must be reached
    /// before the test goes on.
    private func reached(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + mainActorWaitLimit
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    /// A store with calendar access, reading through `reader`.
    private func grantedStore(_ defaults: UserDefaults, _ reader: FakeEventReader) -> CalendarStore {
        CalendarStore(defaults: defaults, center: NotificationCenter(), reader: reader) { .fullAccess }
    }

    /// The titles of the events a published day lists.
    private func titles(_ selection: DaySelection?) -> [String]? {
        selection?.events.map { $0.events.map(\.title) }
    }

    private func ticker(_ clock: Clock) -> DateTicker {
        DateTicker(center: NotificationCenter(), workspaceCenter: NotificationCenter()) { clock.now }
    }

    @Test func theMenuOpensOnTheClocksMonth() throws {
        try withTestDefaults { defaults in
            let clock = Clock(date(region, 2027, 2, 14, 9))
            let selection = try #require(open(ticker: ticker(clock), defaults: defaults).selection)
            #expect(selection.day == date(region, 2027, 2, 14))
            #expect(selection.today == selection.day)
            #expect(selection.calendar.firstWeekday == 2)
            // No calendar access: no events, only the prompt.
            #expect(selection.events == nil)
        }
    }

    @Test func weekNumbersWidenTheCalendarByTheirColumnOnly() {
        withTestDefaults { defaults in
            let ticker = ticker(Clock(date(region, 2026, 11, 20, 10)))
            defaults.set(false, forKey: PrefKey.showWeekNumbers)
            let without = open(ticker: ticker, defaults: defaults)
            defaults.set(true, forKey: PrefKey.showWeekNumbers)
            let with = open(ticker: ticker, defaults: defaults)
            #expect(without.view.fittingSize.width == 294)
            #expect(with.view.fittingSize.width == 316)
            #expect(with.view.fittingSize.width - without.view.fittingSize.width == MonthGrid.weekColumnWidth)
            // Event titles are fitted to the same width.
            #expect(without.selection?.width == 294)
            #expect(with.selection?.width == 316)
        }
    }

    @Test func acrossMidnightTheCalendarOpensOnTheTickersDayWithTodayDimmed() throws {
        try withTestDefaults { defaults in
            let midnight = date(region, 2026, 3, 1)
            // Just before midnight, and far from the real date, so the view can only have this
            // day from the ticker.
            let clock = Clock(midnight.addingTimeInterval(-1))
            let ticker = ticker(clock)
            let before = try #require(open(ticker: ticker, defaults: defaults).selection)
            #expect(before.day == region.startOfDay(for: clock.now))
            #expect(before.day == before.today)

            // Past midnight, with no calendarDayChanged: each opening refreshes the ticker first.
            clock.now = midnight.addingTimeInterval(1)
            ticker.refresh()
            let after = try #require(open(ticker: ticker, defaults: defaults).selection)
            #expect(after.day == midnight)
            #expect(after.day == after.today)
        }
    }

    // MARK: - The event path (against a store without access)

    @Test func steppingToAnotherMonthPublishesOnlyOnceItsReadEnds() async throws {
        try await withTestDefaults { defaults in
            let kept = openKept(ticker: ticker(Clock(date(region, 2027, 2, 14, 9))), defaults: defaults)
            // The first layout reads now and publishes before the menu measures it.
            #expect(kept.published.count == 1)

            // March isn't read yet: it's read off the main thread, so nothing is published until then.
            kept.step(1)
            #expect(kept.published.count == 1)
            try await settled { kept.published.count >= 2 }
            #expect(kept.published.count == 2)
            // The selected day stays the opening's, now outside the grid.
            #expect(kept.published.last?.day == date(region, 2027, 2, 14))
        }
    }

    @Test func aReadOvertakenByFurtherNavigationIsDropped() async throws {
        try await withTestDefaults { defaults in
            let kept = openKept(ticker: ticker(Clock(date(region, 2027, 2, 14, 9))), defaults: defaults)
            // Two steps, each acted on before either month's read has run: March's read is
            // overtaken by April's, so only April's publishes.
            kept.step(1)
            kept.step(1)
            #expect(kept.published.count == 1)
            try await settled { kept.published.count >= 2 }
            #expect(kept.published.count == 2)
        }
    }

    // MARK: - The event path with access (through a fake reader)

    /// Sunday 14 February 2027, 9:00, with a meeting at 10.
    private var opening: Date { date(region, 2027, 2, 14, 9) }
    private var meeting: CalendarEvent {
        event(date(region, 2027, 2, 14, 10), date(region, 2027, 2, 14, 11), title: "Meeting")
    }
    private var openingDay: DateInterval { DateInterval(start: date(region, 2027, 2, 14), end: date(region, 2027, 2, 15)) }

    @Test func theSelectedDaysEventsArePublished() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(events: [meeting])
            let kept = openKept(ticker: ticker(Clock(opening)), defaults: defaults, store: grantedStore(defaults, reader))
            try await settled { kept.published.count >= 1 }
            #expect(kept.published.count == 1)
            #expect(titles(kept.published.last) == ["Meeting"])
        }
    }

    @Test func openingOnColdCacheReadsOnceInBackground() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(events: [meeting])
            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            reader.hold(at: gate)
            let kept = openKept(ticker: ticker(Clock(opening)), defaults: defaults, store: grantedStore(defaults, reader))
            // Cold opening reads off the main thread: nothing is published while held.
            try await reached { gate.arrived == 1 }
            #expect(kept.published.isEmpty)
            gate.open()
            try await settled { kept.published.count >= 1 }
            #expect(reader.reads.count == 1)
            #expect(reader.reads.first?.contains(openingDay.start) == true)
        }
    }

    @Test func steppingToAnUnreadMonthPublishesOnceTheReadEnds() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(events: [meeting])
            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            let kept = openKept(ticker: ticker(Clock(opening)), defaults: defaults, store: grantedStore(defaults, reader))
            try await settled { kept.published.count >= 1 }
            reader.hold(at: gate)
            kept.step(1)
            // March is being read off the main thread: nothing is published while it's held.
            try await reached { gate.arrived == 1 }
            #expect(reader.reads.count == 2)
            #expect(kept.published.count == 1)
            gate.open()
            try await settled { kept.published.count >= 2 }
            #expect(kept.published.count == 2)
            // Still the opening's day, with its events.
            #expect(kept.published.last?.day == date(region, 2027, 2, 14))
            #expect(titles(kept.published.last) == ["Meeting"])
        }
    }

    @Test func aMonthAlreadyReadPublishesAtOnce() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(events: [meeting])
            let kept = openKept(ticker: ticker(Clock(opening)), defaults: defaults, store: grantedStore(defaults, reader))
            try await settled { kept.published.count >= 1 }
            kept.step(1)
            try await settled { kept.published.count >= 2 }
            let reads = reader.reads
            // Back to February, read at the opening: shown in the same layout, reading nothing.
            kept.step(-1)
            #expect(kept.published.count == 3)
            #expect(reader.reads == reads)
            #expect(titles(kept.published.last) == ["Meeting"])
        }
    }

    @Test func theSelectedDayOutsideTheGridKeepsItsEvents() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(events: [meeting])
            let store = grantedStore(defaults, reader)
            let kept = openKept(ticker: ticker(Clock(opening)), defaults: defaults, store: store)
            try await settled { kept.published.count >= 1 }
            // In March's grid, 14 February is outside it: its events are kept, not read again.
            kept.step(1)
            try await settled { kept.published.count >= 2 }
            #expect(titles(kept.published.last) == ["Meeting"])
            #expect(reader.readCount(of: openingDay) == 0)

            // After a change (any calendar hidden or shown), the day is read again.
            let other = CalendarInfo(id: "other", title: "Other", account: "", color: CGColor(gray: 0, alpha: 1))
            store.setHidden(true, for: other)
            kept.view.layoutSubtreeIfNeeded()
            try await settled { reader.readCount(of: openingDay) >= 1 && kept.published.count >= 3 }
            #expect(reader.readCount(of: openingDay) == 1)
            #expect(kept.published.count == 3)
            #expect(titles(kept.published.last) == ["Meeting"])
        }
    }

    @Test func reopeningOnUnchangedCalendarsReadsNothing() async throws {
        try await withTestDefaults { defaults in
            // Today, as the store keeps only the grid containing the real date once the menu closes.
            let clock = Clock(Date())
            let reader = FakeEventReader()
            let store = grantedStore(defaults, reader)
            let first = openKept(ticker: ticker(clock), defaults: defaults, store: store)
            try await settled { first.published.count >= 1 }
            store.menuDidClose()
            let reads = reader.reads
            let reopened = openKept(ticker: ticker(clock), defaults: defaults, store: store)
            #expect(reads.count == 1)
            #expect(reader.reads == reads)
            #expect(reopened.published.count == 1)
        }
    }

    @Test func realignedDayPreservesCalendarDayAcrossTimeZones() {
        let london = gregorian("Europe/London")
        let newYork = gregorian("America/New_York")
        let tokyo = gregorian("Asia/Tokyo")

        // Moving west: midnight in London would be the previous evening in New York without realignment.
        let londonDay = date(london, 2027, 2, 14)
        #expect(CalendarMenuView.realignedDay(londonDay, from: london, to: newYork) == date(newYork, 2027, 2, 14))

        // Moving east: midnight in New York realigns to the same calendar day in Tokyo.
        let newYorkDay = date(newYork, 2027, 3, 1)
        #expect(CalendarMenuView.realignedDay(newYorkDay, from: newYork, to: tokyo) == date(tokyo, 2027, 3, 1))

        // Same time zone: stays at the start of the same day.
        #expect(CalendarMenuView.realignedDay(londonDay, from: london, to: london) == londonDay)
    }

    @Test func upcomingWeekLookaheadSurvivesMinuteTickWhilePendingAndPublishesOnceWhenCached() async throws {
        try await withTestDefaults { defaults in
            defaults.set(AgendaRangeMode.upcomingWeek.rawValue, forKey: PrefKey.agendaRange)
            let clock = Clock(date(region, 2026, 3, 31, 9))
            let apr2 = event(date(region, 2026, 4, 2, 10), date(region, 2026, 4, 2, 11), title: "In Grid")
            let apr6 = event(date(region, 2026, 4, 6, 14), date(region, 2026, 4, 6, 15), title: "Beyond Grid")
            let reader = FakeEventReader(events: [apr2, apr6])
            let store = grantedStore(defaults, reader)
            let marchGrid = DateInterval(start: date(region, 2026, 2, 23), end: date(region, 2026, 4, 6))
            let lookaheadInterval = DateInterval(start: date(region, 2026, 4, 6), end: date(region, 2026, 4, 8))

            // Warm the grid while the menu is open so CalendarStore caches past-dated test intervals.
            store.menuWillOpen()
            _ = await store.loadEvents(in: marchGrid)

            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            reader.hold(at: gate)

            let testTicker = ticker(clock)
            let kept = openKept(ticker: testTicker, defaults: defaults, store: store)
            #expect(kept.published.count == 1)
            #expect(kept.published.last?.upcomingDays.flatMap(\.events).map(\.title) == ["In Grid"])

            try await reached { gate.arrived == 1 }
            #expect(reader.readCount(of: lookaheadInterval) == 1)

            // A minute tick for the same day must not cancel or restart the pending lookahead fetch.
            clock.now = clock.now.addingTimeInterval(60)
            testTicker.refresh()
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.published.count == 2)
            #expect(reader.readCount(of: lookaheadInterval) == 1)

            gate.open()
            try await settled { kept.published.count >= 3 }
            #expect(kept.published.count == 3)
            #expect(kept.published.last?.upcomingDays.flatMap(\.events).map(\.title) == ["In Grid", "Beyond Grid"])
            #expect(reader.readCount(of: lookaheadInterval) == 1)

            // Reopening when both grid and lookahead intervals are cached publishes once with all groups.
            let readsBeforeReopen = reader.reads
            let reopened = openKept(ticker: testTicker, defaults: defaults, store: store)
            #expect(reopened.published.count == 1)
            #expect(reopened.published.last?.upcomingDays.flatMap(\.events).map(\.title) == ["In Grid", "Beyond Grid"])
            #expect(reader.reads == readsBeforeReopen)
        }
    }

    @Test func showAllDayEventsToggleBothWaysAcrossAllThreeSurfacesAndDotPriority() async throws {
        try await withTestDefaults { defaults in
            defaults.set(false, forKey: PrefKey.showAllDayEvents)
            defaults.set(AgendaRangeMode.upcomingWeek.rawValue, forKey: PrefKey.agendaRange)

            let clock = Clock(date(region, 2026, 3, 31, 9))
            let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
            let blue = CGColor(red: 0, green: 0, blue: 1, alpha: 1)
            let orange = CGColor(red: 1, green: 0.5, blue: 0, alpha: 1)
            let yellow = CGColor(red: 1, green: 1, blue: 0, alpha: 1)

            func makeEvent(
                _ start: Date,
                _ end: Date,
                title: String,
                calendarID: String,
                color: CGColor,
                allDay: Bool = false
            ) -> CalendarEvent {
                CalendarEvent(
                    calendarItemIdentifier: UUID().uuidString,
                    calendarID: calendarID,
                    calendarTitle: calendarID,
                    title: title,
                    start: start,
                    end: end,
                    isAllDay: allDay,
                    location: nil,
                    color: color
                )
            }

            let todayTimed = makeEvent(date(region, 2026, 3, 31, 10), date(region, 2026, 3, 31, 11), title: "Today Timed", calendarID: "timed-1", color: red)
            let todayAllDay = makeEvent(date(region, 2026, 3, 31), date(region, 2026, 4, 1), title: "Today All-Day", calendarID: "allday", color: yellow, allDay: true)

            let inGridDay = date(region, 2026, 4, 2)
            let inGridAllDay = makeEvent(inGridDay, date(region, 2026, 4, 3), title: "In-Grid All-Day", calendarID: "allday", color: yellow, allDay: true)
            let inGridMultiDay = makeEvent(date(region, 2026, 4, 2, 8), date(region, 2026, 4, 3, 9), title: "In-Grid Multi-Day", calendarID: "multi", color: orange)
            let inGridTimed1 = makeEvent(date(region, 2026, 4, 2, 10), date(region, 2026, 4, 2, 11), title: "In-Grid Timed 1", calendarID: "timed-1", color: red)
            let inGridTimed2 = makeEvent(date(region, 2026, 4, 2, 12), date(region, 2026, 4, 2, 13), title: "In-Grid Timed 2", calendarID: "timed-2", color: blue)

            let beyondGridDay = date(region, 2026, 4, 6)
            let beyondGridAllDay = makeEvent(beyondGridDay, date(region, 2026, 4, 7), title: "Beyond-Grid All-Day", calendarID: "allday", color: yellow, allDay: true)
            let beyondGridTimed = makeEvent(date(region, 2026, 4, 6, 14), date(region, 2026, 4, 6, 15), title: "Beyond-Grid Timed", calendarID: "timed-1", color: red)

            let dataset = [
                todayAllDay, todayTimed,
                inGridAllDay, inGridMultiDay, inGridTimed1, inGridTimed2,
                beyondGridAllDay, beyondGridTimed,
            ]
            let reader = FakeEventReader(events: dataset)
            let store = grantedStore(defaults, reader)
            defer { store.menuDidClose() }

            let kept = openKept(ticker: ticker(clock), defaults: defaults, store: store)
            try await settled {
                kept.published.last?.upcomingDays.count == 2
            }

            @MainActor func monthGridDotColors(on day: Date, showAllDay: Bool) throws -> [CGColor] {
                let month = date(region, 2026, 3, 1)
                let days = EventLayout.gridDays(for: month, calendar: region)
                let key = try #require(EventFetchPlan.key(
                    days: days, selectedDay: date(region, 2026, 3, 31), calendar: region, revision: store.revision, showAllDayEvents: showAllDay
                ))
                let buckets = EventFetchPlan.buckets(
                    key: key, grid: dataset, gridDays: days, kept: nil, extraEvents: nil, calendar: region
                )
                let grid = MonthGrid(
                    calendar: region,
                    month: month,
                    days: days,
                    today: date(region, 2026, 3, 31),
                    selectedDay: .constant(date(region, 2026, 3, 31)),
                    eventsByDay: buckets,
                    showWeekNumbers: false,
                    dimWeekends: true,
                    isInteractive: true
                )
                return grid.dotColors(for: day)
            }

            // 1) showAllDayEvents == false: Today, MonthGrid dots, and in-grid/beyond-grid Upcoming exclude all-day & multi-day.
            let initial = try #require(kept.published.last)
            #expect(titles(initial) == ["Today Timed"])
            #expect(initial.events?.dotColors(in: initial.calendar) == [red])
            #expect(try monthGridDotColors(on: inGridDay, showAllDay: false) == [red, blue])
            #expect(initial.upcomingDays.flatMap(\.events).map(\.title) == [
                "In-Grid Timed 1",
                "In-Grid Timed 2",
                "Beyond-Grid Timed",
            ])

            // 2) Toggle false -> true live: all three surfaces include all-day & multi-day, and dot priority puts timed first.
            let countBeforeShowAll = kept.published.count
            defaults.set(true, forKey: PrefKey.showAllDayEvents)
            try await Task.sleep(for: .milliseconds(50))
            kept.view.layoutSubtreeIfNeeded()
            try await settled {
                kept.published.count > countBeforeShowAll
                    && kept.published.last?.upcomingDays.flatMap(\.events).count == 6
            }

            let shownAll = try #require(kept.published.last)
            #expect(titles(shownAll) == ["Today All-Day", "Today Timed"])
            #expect(shownAll.events?.dotColors(in: shownAll.calendar) == [red, yellow])
            #expect(try monthGridDotColors(on: inGridDay, showAllDay: true) == [red, blue, orange])
            // The multi-day event is listed once, on its first day, leaving room for Beyond-Grid Timed.
            #expect(shownAll.upcomingDays.flatMap(\.events).map(\.title) == [
                "In-Grid All-Day",
                "In-Grid Multi-Day",
                "In-Grid Timed 1",
                "In-Grid Timed 2",
                "Beyond-Grid All-Day",
                "Beyond-Grid Timed",
            ])

            // 3) Toggle true -> false live: all three surfaces filter out all-day & multi-day again.
            let countBeforeHideAll = kept.published.count
            defaults.set(false, forKey: PrefKey.showAllDayEvents)
            try await Task.sleep(for: .milliseconds(50))
            kept.view.layoutSubtreeIfNeeded()
            try await settled {
                kept.published.count > countBeforeHideAll
                    && kept.published.last?.upcomingDays.flatMap(\.events).count == 3
            }

            let hiddenAgain = try #require(kept.published.last)
            #expect(titles(hiddenAgain) == ["Today Timed"])
            #expect(hiddenAgain.events?.dotColors(in: hiddenAgain.calendar) == [red])
            #expect(try monthGridDotColors(on: inGridDay, showAllDay: false) == [red, blue])
            #expect(hiddenAgain.upcomingDays.flatMap(\.events).map(\.title) == [
                "In-Grid Timed 1",
                "In-Grid Timed 2",
                "Beyond-Grid Timed",
            ])
        }
    }

    @Test func agendaRangeToggleBothWaysAddsAndRemovesUpcomingDaysLive() async throws {
        try await withTestDefaults { defaults in
            defaults.set(AgendaRangeMode.selectedDay.rawValue, forKey: PrefKey.agendaRange)
            let clock = Clock(date(region, 2026, 3, 31, 9))
            let apr2 = event(date(region, 2026, 4, 2, 10), date(region, 2026, 4, 2, 11), title: "In Grid")
            let apr6 = event(date(region, 2026, 4, 6, 14), date(region, 2026, 4, 6, 15), title: "Beyond Grid")
            let store = grantedStore(defaults, FakeEventReader(events: [apr2, apr6]))
            defer { store.menuDidClose() }

            let kept = openKept(ticker: ticker(clock), defaults: defaults, store: store)
            try await settled { !kept.published.isEmpty }
            #expect(kept.published.last?.upcomingDays.isEmpty == true)

            defaults.set(AgendaRangeMode.upcomingWeek.rawValue, forKey: PrefKey.agendaRange)
            try await Task.sleep(for: .milliseconds(50))
            kept.view.layoutSubtreeIfNeeded()
            try await settled { kept.published.last?.upcomingDays.count == 2 }
            #expect(kept.published.last?.upcomingDays.flatMap(\.events).map(\.title) == ["In Grid", "Beyond Grid"])

            defaults.set(AgendaRangeMode.selectedDay.rawValue, forKey: PrefKey.agendaRange)
            try await Task.sleep(for: .milliseconds(50))
            kept.view.layoutSubtreeIfNeeded()
            try await settled { kept.published.last?.upcomingDays.isEmpty == true }
            #expect(kept.published.last?.upcomingDays.isEmpty == true)
        }
    }

    @Test func firstWeekdayChangeUpdatesSelectionCalendarAndGridBoundsBothWays() async throws {
        try await withTestDefaults { defaults in
            defaults.set(0, forKey: PrefKey.firstWeekday)
            // Sunday 1 November 2026: Monday-first grid begins Oct 26; Sunday-first grid begins Nov 1.
            let clock = Clock(date(region, 2026, 11, 1, 9))
            let reader = FakeEventReader()
            let store = grantedStore(defaults, reader)
            defer { store.menuDidClose() }

            let kept = openKept(ticker: ticker(clock), defaults: defaults, store: store)
            try await settled { !kept.published.isEmpty }

            let initial = try #require(kept.published.last)
            #expect(initial.calendar.firstWeekday == 2)
            #expect(EventLayout.gridDays(for: initial.day, calendar: initial.calendar).first == date(region, 2026, 10, 26))

            // Switch firstWeekday to Sunday (1).
            defaults.set(1, forKey: PrefKey.firstWeekday)
            try await Task.sleep(for: .milliseconds(50))
            kept.view.layoutSubtreeIfNeeded()
            try await settled { kept.published.last?.calendar.firstWeekday == 1 }

            let sundayFirst = try #require(kept.published.last)
            #expect(sundayFirst.calendar.firstWeekday == 1)
            #expect(EventLayout.gridDays(for: sundayFirst.day, calendar: sundayFirst.calendar).first == date(region, 2026, 11, 1))
            #expect(reader.reads.contains(DateInterval(start: date(region, 2026, 11, 1), end: date(region, 2026, 12, 13))))

            // Switch firstWeekday back to Region Default (0 -> Monday 2).
            defaults.set(0, forKey: PrefKey.firstWeekday)
            try await Task.sleep(for: .milliseconds(50))
            kept.view.layoutSubtreeIfNeeded()
            try await settled { kept.published.last?.calendar.firstWeekday == 2 }

            let restored = try #require(kept.published.last)
            #expect(restored.calendar.firstWeekday == 2)
            #expect(EventLayout.gridDays(for: restored.day, calendar: restored.calendar).first == date(region, 2026, 10, 26))
        }
    }

    @Test func showWeekNumbersToggleBothWaysWidensAndShrinksLiveView() {
        withTestDefaults { defaults in
            defaults.set(false, forKey: PrefKey.showWeekNumbers)
            let clock = Clock(date(region, 2026, 11, 20, 10))
            let kept = openKept(ticker: ticker(clock), defaults: defaults)

            #expect(kept.view.fittingSize.width == 294)

            defaults.set(true, forKey: PrefKey.showWeekNumbers)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.view.fittingSize.width == 316)

            defaults.set(false, forKey: PrefKey.showWeekNumbers)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.view.fittingSize.width == 294)
        }
    }

    @Test func dimWeekendsToggleBothWaysUpdatesMonthGridRendering() throws {
        try withTestDefaults { defaults in
            defaults.set(true, forKey: PrefKey.dimWeekends)
            let clock = Clock(date(region, 2026, 11, 20, 10))
            let ticker = ticker(clock)
            let store = CalendarStore(defaults: defaults, center: NotificationCenter()) { .denied }
            let gestures = CalendarGestures()
            let rootView = CalendarMenuView(now: ticker.now, calendar: region, calendarApp: .appleCalendar)
                .environment(ticker)
                .environment(store)
                .environment(gestures)
                .environment(\.regionCalendar, region)
                .defaultAppStorage(defaults)

            let hosted = try hostInOffScreenWindow(rootView)
            defer { hosted.window.close() }

            @MainActor func snapshot() throws -> Data {
                hosted.view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                hosted.window.displayIfNeeded()
                let rep = try #require(hosted.view.bitmapImageRepForCachingDisplay(in: hosted.view.bounds))
                hosted.view.cacheDisplay(in: hosted.view.bounds, to: rep)
                return try #require(rep.tiffRepresentation)
            }

            let dimmed = try snapshot()

            defaults.set(false, forKey: PrefKey.dimWeekends)
            let undimmed = try snapshot()
            #expect(undimmed != dimmed)

            defaults.set(true, forKey: PrefKey.dimWeekends)
            let redimmed = try snapshot()
            #expect(redimmed == dimmed)
        }
    }

    @Test func keyboardBridgeNavigationHonorsPreferenceToggleBothWaysAndRTL() {
        withTestDefaults { defaults in
            defaults.set(false, forKey: PrefKey.calendarKeyboardNavigation)
            let clock = Clock(date(region, 2026, 11, 20, 10))
            let kept = openKept(ticker: ticker(clock), defaults: defaults)
            #expect(kept.published.last?.day == date(region, 2026, 11, 20))

            // Disabled: navigation keys and Return do nothing; Escape still dismisses.
            for key: CalendarKey in [.rightArrow, .leftArrow, .upArrow, .downArrow, .character("t"), .character("["), .character("]"), .returnKey] {
                kept.keyBridge.send(key)
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                kept.view.layoutSubtreeIfNeeded()
            }
            #expect(kept.published.last?.day == date(region, 2026, 11, 20))
            #expect(kept.openedDays.isEmpty)
            #expect(kept.dismissedCount == 0)

            kept.keyBridge.send(.escape)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.dismissedCount == 1)

            // Enabled: arrows move day/week, [ / ] step months, T jumps to today, Return dismisses & opens day.
            defaults.set(true, forKey: PrefKey.calendarKeyboardNavigation)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()

            kept.keyBridge.send(.rightArrow)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.published.last?.day == date(region, 2026, 11, 21))

            kept.keyBridge.send(.downArrow)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.published.last?.day == date(region, 2026, 11, 28))

            kept.keyBridge.send(.leftArrow)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.published.last?.day == date(region, 2026, 11, 27))

            kept.keyBridge.send(.upArrow)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.published.last?.day == date(region, 2026, 11, 20))

            kept.keyBridge.send(.character("]"))
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            let afterStepForward = kept.published.count
            kept.keyBridge.send(.character("["))
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.published.count >= afterStepForward)

            kept.keyBridge.send(.rightArrow)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.published.last?.day == date(region, 2026, 11, 21))

            kept.keyBridge.send(.character("t"))
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.published.last?.day == date(region, 2026, 11, 20))

            kept.keyBridge.send(.returnKey)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.dismissedCount == 2)
            #expect(kept.openedDays == [date(region, 2026, 11, 20)])

            // Disabled again: arrow keys stop moving selection.
            defaults.set(false, forKey: PrefKey.calendarKeyboardNavigation)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            kept.keyBridge.send(.rightArrow)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.published.last?.day == date(region, 2026, 11, 20))

            // RTL: leftArrow advances +1 day and rightArrow retreats -1 day.
            defaults.set(true, forKey: PrefKey.calendarKeyboardNavigation)
            let rtlKept = openKept(ticker: ticker(clock), defaults: defaults, layoutDirection: .rightToLeft)
            rtlKept.keyBridge.send(.leftArrow)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            rtlKept.view.layoutSubtreeIfNeeded()
            #expect(rtlKept.published.last?.day == date(region, 2026, 11, 21))

            rtlKept.keyBridge.send(.rightArrow)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            rtlKept.view.layoutSubtreeIfNeeded()
            #expect(rtlKept.published.last?.day == date(region, 2026, 11, 20))
        }
    }

    @Test func midnightAndTimeZoneChangeWhileOpenFollowsTodayAndStaysOnBrowsedDay() async throws {
        try await withTestDefaults { defaults in
            defaults.set(true, forKey: PrefKey.calendarKeyboardNavigation)

            // Part A: Midnight rollover while open.
            let midnight = date(region, 2026, 3, 2)
            let clock = Clock(midnight.addingTimeInterval(-10))
            let testTicker = ticker(clock)
            let kept = openKept(ticker: testTicker, defaults: defaults)
            #expect(kept.published.last?.day == date(region, 2026, 3, 1))
            #expect(kept.published.last?.today == date(region, 2026, 3, 1))

            // Cross midnight while following today -> jumps to the new today.
            clock.now = midnight.addingTimeInterval(10)
            testTicker.refresh()
            try await reached {
                kept.view.layoutSubtreeIfNeeded()
                return kept.published.last?.day == date(region, 2026, 3, 2)
            }
            #expect(kept.published.last?.today == date(region, 2026, 3, 2))

            // Browse away from today, then cross the next midnight -> stays on browsed day.
            kept.keyBridge.send(.rightArrow)
            try await reached {
                kept.view.layoutSubtreeIfNeeded()
                return kept.published.last?.day == date(region, 2026, 3, 3)
            }

            clock.now = date(region, 2026, 3, 4, 0, 10)
            testTicker.refresh()
            try await reached {
                kept.view.layoutSubtreeIfNeeded()
                return kept.published.last?.today == date(region, 2026, 3, 4)
            }
            #expect(kept.published.last?.day == date(region, 2026, 3, 3))

            // Part B: Time-zone change while open.
            let london = gregorian("Europe/London")
            let tokyo = gregorian("Asia/Tokyo")
            let newYork = gregorian("America/New_York")
            let utcLateNight = date(london, 2027, 2, 14, 23, 30)
            let tzClock = Clock(utcLateNight)
            let tzTicker = ticker(tzClock)
            let regionState = RegionState(london)
            let keyBridge = CalendarKeyBridge()
            let gestures = CalendarGestures()
            let store = CalendarStore(defaults: defaults, center: NotificationCenter()) { .denied }
            var tzPublished: [DaySelection] = []

            let tzView = NSHostingView(
                rootView: RegionWrapperView(now: tzTicker.now, regionState: regionState)
                    .environment(tzTicker)
                    .environment(store)
                    .environment(gestures)
                    .environment(keyBridge)
                    .environment(\.showDayEvents, ShowDayEventsAction { tzPublished.append($0) })
                    .defaultAppStorage(defaults)
            )
            tzView.setFrameSize(tzView.fittingSize)
            tzView.layoutSubtreeIfNeeded()
            #expect(tzPublished.last?.day == date(london, 2027, 2, 14))
            #expect(tzPublished.last?.today == date(london, 2027, 2, 14))

            // Shift to Tokyo while following today -> jumps to Tokyo's Feb 15.
            regionState.calendar = tokyo
            tzTicker.refresh()
            try await reached {
                tzView.needsLayout = true
                tzView.layoutSubtreeIfNeeded()
                return tzPublished.last?.day == date(tokyo, 2027, 2, 15)
            }
            #expect(tzPublished.last?.today == date(tokyo, 2027, 2, 15))

            // Browse to Feb 16 in Tokyo, then shift to New York -> realigns browsed day to Feb 16 in New York.
            keyBridge.send(.rightArrow)
            try await reached {
                tzView.layoutSubtreeIfNeeded()
                return tzPublished.last?.day == date(tokyo, 2027, 2, 16)
            }

            regionState.calendar = newYork
            tzTicker.refresh()
            try await reached {
                tzView.needsLayout = true
                tzView.layoutSubtreeIfNeeded()
                return tzPublished.last?.day == date(newYork, 2027, 2, 16)
            }
            #expect(tzPublished.last?.today == date(newYork, 2027, 2, 14))
        }
    }

    @Test func calendarMenuViewTopSpacingIsCompactWithoutExcessiveMargin() throws {
        #expect(CalendarMenuView.topPadding == 10)
        #expect(CalendarMenuView.bottomPadding == 6)
        #expect(CalendarMenuView.topPadding < CalendarMenuView.horizontalPadding)

        try withTestDefaults { defaults in
            let clock = Clock(date(region, 2026, 11, 20, 10))
            let ticker = ticker(clock)
            let store = CalendarStore(defaults: defaults, center: NotificationCenter()) { .denied }
            let gestures = CalendarGestures()
            let rootView = CalendarMenuView(now: ticker.now, calendar: region, calendarApp: .appleCalendar)
                .environment(ticker)
                .environment(store)
                .environment(gestures)
                .environment(\.regionCalendar, region)
                .defaultAppStorage(defaults)

            let hosted = try hostInOffScreenWindow(rootView)
            defer { hosted.window.close() }

            let headerControls = findFocusRings(in: hosted.view).filter {
                $0.frame.width != MonthGrid.dayColumnWidth
            }
            try #require(!headerControls.isEmpty)

            let topControl = try #require(headerControls.min {
                $0.convert($0.bounds, to: hosted.view).minY < $1.convert($1.bounds, to: hosted.view).minY
            })
            let topMargin = topControl.convert(topControl.bounds, to: hosted.view).minY
            #expect(topMargin >= CalendarMenuView.topPadding - 1)
            #expect(topMargin <= CalendarMenuView.topPadding + 4)

            if let axHeader = findAccessibilityElement(identifier: "mencal.monthHeader", in: hosted.view),
               let element = axHeader as? NSAccessibilityProtocol {
                let frame = element.accessibilityFrame()
                let winRect = hosted.window.convertFromScreen(frame)
                let viewRect = hosted.view.convert(winRect, from: nil)
                #expect(viewRect.minY >= CalendarMenuView.topPadding - 1)
                #expect(viewRect.minY <= CalendarMenuView.topPadding + 4)
            }
        }
    }
}
