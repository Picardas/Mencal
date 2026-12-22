import AppKit
import CoreGraphics
import EventKit
import Foundation
import SwiftUI
import Testing
@testable import Mencal

/// The calendar view off-screen, as StatusItemController prepares it: built, laid out once, then
/// measured and read through the day it publishes.
@MainActor
@Suite struct CalendarMenuViewTests {
    final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    struct Opening {
        let view: NSView
        let selection: DaySelection?
    }

    private let region: Calendar = {
        var calendar = Locale(identifier: "en_GB").calendar
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    final class Kept {
        let view: NSView
        let gestures: CalendarGestures
        let keyBridge: CalendarKeyBridge
        var published: [DaySelection] = []
        var dismissedCount = 0
        var openedDays: [Date] = []
        var newEventDays: [Date] = []

        init(view: NSView, gestures: CalendarGestures, keyBridge: CalendarKeyBridge) {
            self.view = view
            self.gestures = gestures
            self.keyBridge = keyBridge
        }

        func step(_ months: Int) {
            gestures.step(months)
            view.layoutSubtreeIfNeeded()
        }

        func press(_ key: CalendarKey) {
            keyBridge.send(key)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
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
            CalendarMenuView(now: now, calendar: regionState.calendar)
                .environment(\.regionCalendar, regionState.calendar)
        }
    }

    private func open(ticker: DateTicker, defaults: UserDefaults) -> Opening {
        let kept = openKept(ticker: ticker, defaults: defaults)
        return Opening(view: kept.view, selection: kept.published.last)
    }

    private func openKept(
        ticker: DateTicker,
        defaults: UserDefaults,
        store given: CalendarStore? = nil,
        layoutDirection: LayoutDirection = .leftToRight
    ) -> Kept {
        let store = given ?? CalendarStore(
            defaults: defaults, center: NotificationCenter(), distributedCenter: NotificationCenter(),
            workspaceCenter: NotificationCenter(), authorizationStatus: { .denied }, isSessionLocked: { false }
        )
        let gestures = CalendarGestures()
        let keyBridge = CalendarKeyBridge()
        var kept: Kept?
        let view = NSHostingView(rootView: CalendarMenuView(now: ticker.now, calendar: region)
            .environment(ticker).environment(store).environment(gestures).environment(keyBridge)
            .environment(\.regionCalendar, region)
            .environment(\.layoutDirection, layoutDirection)
            .environment(\.showDayEvents, ShowDayEventsAction { kept?.published.append($0) })
            .environment(\.dismissMenu, DismissMenuAction { kept?.dismissedCount += 1 })
            .environment(\.openDay, OpenDayAction { kept?.openedDays.append($0) })
            .environment(\.newEventOnDay, NewEventOnDayAction { kept?.newEventDays.append($0) })
            .defaultAppStorage(defaults))
        kept = Kept(view: view, gestures: gestures, keyBridge: keyBridge)
        view.layoutSubtreeIfNeeded()
        if given != nil { store.menuWillOpen() }
        return kept!
    }

    private func settled(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + mainActorWaitLimit
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(15)) }
        try await Task.sleep(for: .milliseconds(80))
    }

    private func reached(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + mainActorWaitLimit
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    private func grantedStore(_ defaults: UserDefaults, _ reader: FakeEventReader) -> CalendarStore {
        CalendarStore(
            defaults: defaults, center: NotificationCenter(), distributedCenter: NotificationCenter(),
            workspaceCenter: NotificationCenter(), reader: reader,
            authorizationStatus: { .fullAccess }, isSessionLocked: { false }
        )
    }

    private func titles(_ selection: DaySelection?) -> [String]? {
        selection?.events.map { $0.events.map(\.title) }
    }

    private func ticker(_ clock: Clock) -> DateTicker {
        DateTicker(center: NotificationCenter(), workspaceCenter: NotificationCenter()) { clock.now }
    }

    private var opening: Date { date(region, 2027, 2, 14, 9) }
    private var meeting: CalendarEvent {
        event(date(region, 2027, 2, 14, 10), date(region, 2027, 2, 14, 11), title: "Meeting")
    }
    private var openingDay: DateInterval { DateInterval(start: date(region, 2027, 2, 14), end: date(region, 2027, 2, 15)) }

    private func withGrantedSession(
        now: Date? = nil,
        events: [CalendarEvent]? = nil,
        configure: (UserDefaults) -> Void = { _ in },
        _ body: (UserDefaults, FakeEventReader, CalendarStore, Kept) async throws -> Void
    ) async throws {
        try await withTestDefaults { defaults in
            configure(defaults)
            let reader = FakeEventReader(events: events ?? [meeting])
            let store = grantedStore(defaults, reader)
            defer { store.menuDidClose() }
            let kept = openKept(ticker: ticker(Clock(now ?? opening)), defaults: defaults, store: store)
            try await body(defaults, reader, store, kept)
        }
    }

    @Test func openingWeekNumbersAndMidnightFollowDefaultsAndClock() throws {
        try withTestDefaults { defaults in
            let first = try #require(open(ticker: ticker(Clock(date(region, 2027, 2, 14, 9))), defaults: defaults).selection)
            #expect(first.day == date(region, 2027, 2, 14) && first.today == first.day && first.calendar.firstWeekday == 2 && first.events == nil)

            let testTicker = ticker(Clock(date(region, 2026, 11, 20, 10)))
            defaults.set(false, forKey: PrefKey.showWeekNumbers)
            let without = open(ticker: testTicker, defaults: defaults)
            defaults.set(true, forKey: PrefKey.showWeekNumbers)
            let with = open(ticker: testTicker, defaults: defaults)
            #expect(without.view.fittingSize.width == 294 && with.view.fittingSize.width == 316)
            #expect(with.view.fittingSize.width - without.view.fittingSize.width == MonthGrid.weekColumnWidth)
            #expect(without.selection?.width == 294 && with.selection?.width == 316)

            let midnight = date(region, 2026, 3, 1)
            let clock = Clock(midnight.addingTimeInterval(-1))
            let midTicker = ticker(clock)
            let before = try #require(open(ticker: midTicker, defaults: defaults).selection)
            #expect(before.day == region.startOfDay(for: clock.now))
            clock.now = midnight.addingTimeInterval(1)
            midTicker.refresh()
            let after = try #require(open(ticker: midTicker, defaults: defaults).selection)
            #expect(after.day == midnight && after.today == midnight)
        }
    }

    @Test func steppingWithoutAccessWaitsForReadAndDropsOvertakenReads() async throws {
        try await withTestDefaults { defaults in
            let kept = openKept(ticker: ticker(Clock(date(region, 2027, 2, 14, 9))), defaults: defaults)
            #expect(kept.published.count == 1)
            kept.step(1)
            #expect(kept.published.count == 1)
            try await settled { kept.published.count >= 2 }
            #expect(kept.published.count == 2 && kept.published.last?.day == date(region, 2027, 2, 14))

            let second = openKept(ticker: ticker(Clock(date(region, 2027, 2, 14, 9))), defaults: defaults)
            second.step(1)
            second.step(1)
            try await settled { second.published.count >= 2 }
            #expect(second.published.count == 2)
        }
    }

    @Test func coldReadStepCacheAndHiddenCalendarReloadWorkThroughReader() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(events: [meeting])
            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            reader.hold(at: gate)
            let store = grantedStore(defaults, reader)
            let kept = openKept(ticker: ticker(Clock(opening)), defaults: defaults, store: store)

            try await reached { gate.arrived == 1 }
            #expect(kept.published.isEmpty)
            gate.open()
            try await settled { kept.published.count >= 1 }
            #expect(titles(kept.published.last) == ["Meeting"] && reader.reads.count == 1)

            // Unread March read waits off-main; back to cached February reads nothing.
            let stepGate = FakeEventReader.Gate()
            defer { stepGate.open() }
            reader.hold(at: stepGate)
            kept.step(1)
            try await reached { stepGate.arrived == 1 }
            #expect(reader.reads.count == 2 && kept.published.count == 1)
            stepGate.open()
            try await settled { kept.published.count >= 2 }
            #expect(kept.published.last?.day == date(region, 2027, 2, 14) && titles(kept.published.last) == ["Meeting"])

            let readsBeforeStepBack = reader.reads
            kept.step(-1)
            #expect(kept.published.count == 3 && reader.reads == readsBeforeStepBack)

            // Outside grid keeps its events until a calendar change triggers reload.
            kept.step(1)
            try await settled { kept.published.count >= 4 }
            #expect(titles(kept.published.last) == ["Meeting"] && reader.readCount(of: openingDay) == 0)
            store.setHidden(true, for: CalendarInfo(id: "other", title: "Other", account: "", color: CGColor(gray: 0, alpha: 1)))
            kept.view.layoutSubtreeIfNeeded()
            try await settled { reader.readCount(of: openingDay) >= 1 && kept.published.count >= 5 }
            #expect(reader.readCount(of: openingDay) == 1 && titles(kept.published.last) == ["Meeting"])
        }
    }

    @Test func reopeningOnUnchangedTodayReadsNothing() async throws {
        try await withTestDefaults { defaults in
            let clock = Clock(Date())
            let reader = FakeEventReader()
            let store = grantedStore(defaults, reader)
            let first = openKept(ticker: ticker(clock), defaults: defaults, store: store)
            try await settled { first.published.count >= 1 }
            store.menuDidClose()
            let reads = reader.reads
            let reopened = openKept(ticker: ticker(clock), defaults: defaults, store: store)
            #expect(reads.count == 1 && reader.reads == reads && reopened.published.count == 1)
        }
    }

    @Test func realignedDayPreservesCalendarDayAcrossTimeZones() {
        let london = gregorian("Europe/London"), newYork = gregorian("America/New_York"), tokyo = gregorian("Asia/Tokyo")
        #expect(CalendarMenuView.realignedDay(date(london, 2027, 2, 14), from: london, to: newYork) == date(newYork, 2027, 2, 14))
        #expect(CalendarMenuView.realignedDay(date(newYork, 2027, 3, 1), from: newYork, to: tokyo) == date(tokyo, 2027, 3, 1))
        #expect(CalendarMenuView.realignedDay(date(london, 2027, 2, 14), from: london, to: london) == date(london, 2027, 2, 14))
    }

    @Test func upcomingWeekLookaheadSurvivesMinuteTickWhilePendingAndPublishesOnceWhenCached() async throws {
        try await withTestDefaults { defaults in
            defaults.set(AgendaRangeMode.upcomingWeek.rawValue, forKey: PrefKey.agendaRange)
            let clock = Clock(date(region, 2026, 3, 31, 9))
            let apr2 = event(date(region, 2026, 4, 2, 10), date(region, 2026, 4, 2, 11), title: "In Grid")
            let apr6 = event(date(region, 2026, 4, 6, 14), date(region, 2026, 4, 6, 15), title: "Beyond Grid")
            let reader = FakeEventReader(events: [apr2, apr6])
            let store = grantedStore(defaults, reader)
            store.menuWillOpen()
            _ = await store.loadEvents(in: DateInterval(start: date(region, 2026, 2, 23), end: date(region, 2026, 4, 6)))

            let gate = FakeEventReader.Gate(); defer { gate.open() }
            reader.hold(at: gate)
            let testTicker = ticker(clock)
            let kept = openKept(ticker: testTicker, defaults: defaults, store: store)
            #expect(kept.published.last?.upcomingDays.flatMap(\.events).map(\.title) == ["In Grid"])

            let lookahead = DateInterval(start: date(region, 2026, 4, 6), end: date(region, 2026, 4, 8))
            try await reached { gate.arrived == 1 }
            clock.now = clock.now.addingTimeInterval(60)
            testTicker.refresh()
            kept.view.layoutSubtreeIfNeeded()
            #expect(kept.published.count == 2 && reader.readCount(of: lookahead) == 1)

            gate.open()
            try await settled { kept.published.count >= 3 }
            #expect(kept.published.last?.upcomingDays.flatMap(\.events).map(\.title) == ["In Grid", "Beyond Grid"])

            let readsBeforeReopen = reader.reads
            let reopened = openKept(ticker: testTicker, defaults: defaults, store: store)
            #expect(reopened.published.count == 1 && reader.reads == readsBeforeReopen)
            #expect(reopened.published.last?.upcomingDays.flatMap(\.events).map(\.title) == ["In Grid", "Beyond Grid"])
        }
    }

    @Test func showAllDayEventsToggleBothWaysAcrossAllThreeSurfacesAndDotPriority() async throws {
        let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1), blue = CGColor(red: 0, green: 0, blue: 1, alpha: 1)
        let orange = CGColor(red: 1, green: 0.5, blue: 0, alpha: 1), yellow = CGColor(red: 1, green: 1, blue: 0, alpha: 1)
        func ev(_ id: String, cal: String, color: CGColor, s: Date, e: Date, allDay: Bool = false) -> CalendarEvent {
            CalendarEvent(calendarItemIdentifier: id, calendarID: cal, calendarTitle: cal, title: id, start: s, end: e, isAllDay: allDay, location: nil, color: color)
        }
        let inGridDay = date(region, 2026, 4, 2)
        let dataset = [
            ev("Today All-Day", cal: "cal-allday", color: yellow, s: date(region, 2026, 3, 31), e: date(region, 2026, 4, 1), allDay: true),
            ev("Today Timed", cal: "cal-timed-1", color: red, s: date(region, 2026, 3, 31, 10), e: date(region, 2026, 3, 31, 11)),
            ev("In-Grid All-Day", cal: "cal-allday", color: yellow, s: inGridDay, e: date(region, 2026, 4, 3), allDay: true),
            ev("In-Grid Multi-Day", cal: "cal-multi", color: orange, s: date(region, 2026, 4, 2, 8), e: date(region, 2026, 4, 3, 9)),
            ev("In-Grid Timed 1", cal: "cal-timed-1", color: red, s: date(region, 2026, 4, 2, 9), e: date(region, 2026, 4, 2, 10)),
            ev("In-Grid Timed 2", cal: "cal-timed-2", color: blue, s: date(region, 2026, 4, 2, 11), e: date(region, 2026, 4, 2, 12)),
            ev("Beyond-Grid All-Day", cal: "cal-allday", color: yellow, s: date(region, 2026, 4, 6), e: date(region, 2026, 4, 7), allDay: true),
            ev("Beyond-Grid Timed", cal: "cal-timed-1", color: red, s: date(region, 2026, 4, 6, 14), e: date(region, 2026, 4, 6, 15)),
        ]
        try await withGrantedSession(now: date(region, 2026, 3, 31, 9), events: dataset, configure: {
            $0.set(false, forKey: PrefKey.showAllDayEvents)
            $0.set(AgendaRangeMode.upcomingWeek.rawValue, forKey: PrefKey.agendaRange)
        }) { defaults, _, store, kept in
            try await settled { kept.published.last?.upcomingDays.count == 2 }
            @MainActor func gridDots(showAllDay: Bool) throws -> [CGColor] {
                let days = EventLayout.gridDays(for: date(region, 2026, 3, 1), calendar: region)
                let key = try #require(EventFetchPlan.key(days: days, selectedDay: date(region, 2026, 3, 31), calendar: region, revision: store.revision, showAllDayEvents: showAllDay))
                return EventFetchPlan.buckets(key: key, grid: dataset, gridDays: days, kept: nil, extraEvents: nil, calendar: region)[inGridDay]?.dotColors(in: region) ?? []
            }

            let initial = try #require(kept.published.last)
            #expect(titles(initial) == ["Today Timed"] && initial.events?.dotColors(in: initial.calendar) == [red])
            #expect(try gridDots(showAllDay: false) == [red, blue])
            #expect(initial.upcomingDays.flatMap(\.events).map(\.title) == ["In-Grid Timed 1", "In-Grid Timed 2", "Beyond-Grid Timed"])

            let beforeShow = kept.published.count
            defaults.set(true, forKey: PrefKey.showAllDayEvents)
            try await Task.sleep(for: .milliseconds(40)); kept.view.layoutSubtreeIfNeeded()
            try await settled { kept.published.count > beforeShow && kept.published.last?.upcomingDays.flatMap(\.events).count == 6 }
            let shown = try #require(kept.published.last)
            #expect(titles(shown) == ["Today All-Day", "Today Timed"] && shown.events?.dotColors(in: shown.calendar) == [red, yellow])
            #expect(try gridDots(showAllDay: true) == [red, blue, orange])

            let beforeHide = kept.published.count
            defaults.set(false, forKey: PrefKey.showAllDayEvents)
            try await Task.sleep(for: .milliseconds(40)); kept.view.layoutSubtreeIfNeeded()
            try await settled { kept.published.count > beforeHide && kept.published.last?.upcomingDays.flatMap(\.events).count == 3 }
            #expect(titles(kept.published.last) == ["Today Timed"] && kept.published.last?.events?.dotColors(in: region) == [red])
        }
    }

    @Test func agendaRangeAndFirstWeekdayAndWeekNumberTogglesUpdateLive() async throws {
        let apr2 = event(date(region, 2026, 4, 2, 10), date(region, 2026, 4, 2, 11), title: "In Grid")
        let apr6 = event(date(region, 2026, 4, 6, 14), date(region, 2026, 4, 6, 15), title: "Beyond Grid")
        try await withGrantedSession(now: date(region, 2026, 3, 31, 9), events: [apr2, apr6], configure: {
            $0.set(AgendaRangeMode.selectedDay.rawValue, forKey: PrefKey.agendaRange)
        }) { defaults, _, _, kept in
            try await settled { !kept.published.isEmpty }
            #expect(kept.published.last?.upcomingDays.isEmpty == true)

            defaults.set(AgendaRangeMode.upcomingWeek.rawValue, forKey: PrefKey.agendaRange)
            try await Task.sleep(for: .milliseconds(40)); kept.view.layoutSubtreeIfNeeded()
            try await settled { kept.published.last?.upcomingDays.count == 2 }
            #expect(kept.published.last?.upcomingDays.flatMap(\.events).map(\.title) == ["In Grid", "Beyond Grid"])

            defaults.set(AgendaRangeMode.selectedDay.rawValue, forKey: PrefKey.agendaRange)
            try await Task.sleep(for: .milliseconds(40)); kept.view.layoutSubtreeIfNeeded()
            try await settled { kept.published.last?.upcomingDays.isEmpty == true }
        }

        try await withGrantedSession(now: date(region, 2026, 11, 1, 9), events: [], configure: {
            $0.set(0, forKey: PrefKey.firstWeekday)
        }) { defaults, reader, _, kept in
            try await settled { !kept.published.isEmpty }
            #expect(kept.published.last?.calendar.firstWeekday == 2)
            defaults.set(1, forKey: PrefKey.firstWeekday)
            try await Task.sleep(for: .milliseconds(40)); kept.view.layoutSubtreeIfNeeded()
            try await settled { kept.published.last?.calendar.firstWeekday == 1 }
            #expect(reader.reads.contains(DateInterval(start: date(region, 2026, 11, 1), end: date(region, 2026, 12, 13))))
            defaults.set(0, forKey: PrefKey.firstWeekday)
            try await Task.sleep(for: .milliseconds(40)); kept.view.layoutSubtreeIfNeeded()
            try await settled { kept.published.last?.calendar.firstWeekday == 2 }
            #expect(EventLayout.gridDays(for: kept.published.last!.day, calendar: kept.published.last!.calendar).first == date(region, 2026, 10, 26))

            defaults.set(false, forKey: PrefKey.showWeekNumbers)
            try await settled { kept.view.layoutSubtreeIfNeeded(); return kept.view.fittingSize.width == 294 }
            #expect(kept.view.fittingSize.width == 294)
            defaults.set(true, forKey: PrefKey.showWeekNumbers)
            try await settled { kept.view.layoutSubtreeIfNeeded(); return kept.view.fittingSize.width == 316 }
            #expect(kept.view.fittingSize.width == 316)
        }
    }

    @Test func keyboardBridgeNavigationHonorsPreferenceToggleBothWaysAndRTL() {
        withTestDefaults { defaults in
            defaults.set(false, forKey: PrefKey.calendarKeyboardNavigation)
            let clock = Clock(date(region, 2026, 11, 20, 10))
            let kept = openKept(ticker: ticker(clock), defaults: defaults)

            for key: CalendarKey in [.rightArrow, .leftArrow, .upArrow, .downArrow, .character("t"), .character("["), .character("]"), .returnKey, .optionReturnKey] {
                kept.press(key)
            }
            #expect(kept.published.last?.day == date(region, 2026, 11, 20) && kept.openedDays.isEmpty && kept.newEventDays.isEmpty && kept.dismissedCount == 0)
            kept.press(.escape)
            #expect(kept.dismissedCount == 1)

            defaults.set(true, forKey: PrefKey.calendarKeyboardNavigation)
            kept.press(.rightArrow); #expect(kept.published.last?.day == date(region, 2026, 11, 21))
            kept.press(.downArrow);  #expect(kept.published.last?.day == date(region, 2026, 11, 28))
            kept.press(.leftArrow);  #expect(kept.published.last?.day == date(region, 2026, 11, 27))
            kept.press(.upArrow);    #expect(kept.published.last?.day == date(region, 2026, 11, 20))
            let beforeStep = kept.published.count
            kept.press(.character("]"))
            kept.press(.character("["))
            #expect(kept.published.count >= beforeStep)
            kept.press(.rightArrow)
            kept.press(.character("t"))
            #expect(kept.published.last?.day == date(region, 2026, 11, 20))
            kept.press(.returnKey)
            #expect(kept.dismissedCount == 2 && kept.openedDays == [date(region, 2026, 11, 20)] && kept.newEventDays.isEmpty)
            kept.press(.optionReturnKey)
            #expect(kept.dismissedCount == 3 && kept.openedDays == [date(region, 2026, 11, 20)] && kept.newEventDays == [date(region, 2026, 11, 20)])

            defaults.set(false, forKey: PrefKey.calendarKeyboardNavigation)
            kept.press(.rightArrow)
            #expect(kept.published.last?.day == date(region, 2026, 11, 20))

            defaults.set(true, forKey: PrefKey.calendarKeyboardNavigation)
            let rtlKept = openKept(ticker: ticker(clock), defaults: defaults, layoutDirection: .rightToLeft)
            rtlKept.press(.leftArrow);  #expect(rtlKept.published.last?.day == date(region, 2026, 11, 21))
            rtlKept.press(.rightArrow); #expect(rtlKept.published.last?.day == date(region, 2026, 11, 20))
        }
    }

    @Test func midnightAndTimeZoneChangeWhileOpenFollowsTodayAndStaysOnBrowsedDay() async throws {
        try await withTestDefaults { defaults in
            defaults.set(true, forKey: PrefKey.calendarKeyboardNavigation)
            let midnight = date(region, 2026, 3, 2), clock = Clock(midnight.addingTimeInterval(-10)), testTicker = ticker(clock)
            let kept = openKept(ticker: testTicker, defaults: defaults)
            #expect(kept.published.last?.day == date(region, 2026, 3, 1))

            clock.now = midnight.addingTimeInterval(10); testTicker.refresh()
            try await reached { kept.view.layoutSubtreeIfNeeded(); return kept.published.last?.day == date(region, 2026, 3, 2) }
            kept.keyBridge.send(.rightArrow)
            try await reached { kept.view.layoutSubtreeIfNeeded(); return kept.published.last?.day == date(region, 2026, 3, 3) }
            clock.now = date(region, 2026, 3, 4, 0, 10); testTicker.refresh()
            try await reached { kept.view.layoutSubtreeIfNeeded(); return kept.published.last?.today == date(region, 2026, 3, 4) }
            #expect(kept.published.last?.day == date(region, 2026, 3, 3))

            let london = gregorian("Europe/London"), tokyo = gregorian("Asia/Tokyo"), newYork = gregorian("America/New_York")
            let tzTicker = ticker(Clock(date(london, 2027, 2, 14, 23, 30))), regionState = RegionState(london), keyBridge = CalendarKeyBridge()
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), distributedCenter: NotificationCenter(), workspaceCenter: NotificationCenter(), authorizationStatus: { .denied }, isSessionLocked: { false })
            var tzPublished: [DaySelection] = []
            let tzView = NSHostingView(rootView: RegionWrapperView(now: tzTicker.now, regionState: regionState)
                .environment(tzTicker).environment(store).environment(CalendarGestures()).environment(keyBridge)
                .environment(\.showDayEvents, ShowDayEventsAction { tzPublished.append($0) }).defaultAppStorage(defaults))
            tzView.setFrameSize(tzView.fittingSize); tzView.layoutSubtreeIfNeeded()
            #expect(tzPublished.last?.day == date(london, 2027, 2, 14))

            regionState.calendar = tokyo; tzTicker.refresh()
            try await reached { tzView.needsLayout = true; tzView.layoutSubtreeIfNeeded(); return tzPublished.last?.day == date(tokyo, 2027, 2, 15) }
            keyBridge.send(.rightArrow)
            try await reached { tzView.layoutSubtreeIfNeeded(); return tzPublished.last?.day == date(tokyo, 2027, 2, 16) }
            regionState.calendar = newYork; tzTicker.refresh()
            try await reached { tzView.needsLayout = true; tzView.layoutSubtreeIfNeeded(); return tzPublished.last?.day == date(newYork, 2027, 2, 16) }
            #expect(tzPublished.last?.today == date(newYork, 2027, 2, 14))
        }
    }

    @Test func monthGridSpokenDateAndPrecomputedDaysMatchReferenceFormatting() {
        func expected(_ day: Date, _ calendar: Calendar) -> String {
            day.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).day().month(.wide).year())
        }
        let london = gregorian("Europe/London")
        for day in [date(london, 2026, 11, 20), date(london, 2027, 2, 28), date(london, 2026, 3, 29)] {
            #expect(MonthGrid.spokenDate(day, calendar: london) == expected(day, london))
        }
        var japanese = Calendar(identifier: .japanese); japanese.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        var hebrew = Calendar(identifier: .hebrew); hebrew.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        let sample = Date(timeIntervalSince1970: 1_795_348_800)
        #expect(MonthGrid.spokenDate(sample, calendar: japanese) == expected(sample, japanese))
        #expect(MonthGrid.spokenDate(sample, calendar: hebrew) == expected(sample, hebrew))
        #expect(MonthGrid.spokenDate(sample, calendar: japanese) != MonthGrid.spokenDate(sample, calendar: hebrew))

        let days = EventLayout.gridDays(for: date(london, 2026, 11, 1), calendar: london)
        let selected = date(london, 2026, 11, 20)
        #expect(EventFetchPlan.key(days: days, selectedDay: selected, calendar: london, revision: 3, showAllDayEvents: true)
            == EventFetchPlan.key(displayedMonth: date(london, 2026, 11, 1), selectedDay: selected, calendar: london, revision: 3, showAllDayEvents: true))
    }
}
