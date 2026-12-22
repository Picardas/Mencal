import AppKit
import Foundation
import SwiftUI

/// Mencal's dropdown calendar: a month grid and, when calendar access isn't
/// granted, an access prompt. The selected day's events and footer items are
/// native `NSMenu` items below it, built from what this view publishes.
struct CalendarMenuView: View {
    @Environment(DateTicker.self) private var ticker
    @Environment(CalendarStore.self) private var store
    @Environment(\.showDayEvents) private var showDayEvents
    @Environment(\.dismissMenu) private var dismissMenu
    @Environment(\.openDay) private var openDay
    @Environment(\.newEventOnDay) private var newEventOnDay
    @Environment(CalendarGestures.self) private var gestures
    @Environment(CalendarKeyBridge.self) private var keyBridge: CalendarKeyBridge?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.regionCalendar) private var regionCalendar

    @AppStorage(PrefKey.showWeekNumbers) private var showWeekNumbers = PrefDefault.showWeekNumbers
    @AppStorage(PrefKey.firstWeekday) private var firstWeekday = PrefDefault.firstWeekday
    @AppStorage(PrefKey.dimWeekends) private var dimWeekends = PrefDefault.dimWeekends
    @AppStorage(PrefKey.showAllDayEvents) private var showAllDayEvents = PrefDefault.showAllDayEvents
    @AppStorage(PrefKey.agendaRange) private var agendaRange = PrefDefault.agendaRange
    @AppStorage(PrefKey.calendarKeyboardNavigation) private var calendarKeyboardNavigation = PrefDefault.calendarKeyboardNavigation

    @State private var displayedMonth: Date
    @State private var selectedDay: Date
    @State private var eventsByDay: [Date: DayEvents] = [:]
    /// Extra days fetched beyond the grid when `agendaRange == .upcomingWeek` crosses month end.
    @State private var lookaheadState = LookaheadFetchState<LookaheadKey>()
    @State private var loadedKey: FetchKey?
    @State private var monthDirection: Edge = .trailing
    @State private var zoom = CalendarZoom.month
    /// Year or decade shown in pickers without moving the month grid or fetching events.
    @State private var pickerDate: Date
    /// Slide edge for stepped year/decade transitions; nil when zooming.
    @State private var periodEdge: Edge?
    @State private var loadTask: Task<Void, Never>?
    @State private var lookaheadTask: Task<Void, Never>?

    /// Starts on `now`'s month, with its day selected: the ticker's `now`, which is also what
    /// "today" is read from, so the two always agree.
    init(now: Date, calendar: Calendar) {
        let opening = CalendarNavigation.opening(now: now, calendar: calendar)
        _displayedMonth = State(initialValue: opening.displayedMonth)
        _selectedDay = State(initialValue: opening.selectedDay)
        _pickerDate = State(initialValue: opening.pickerDate)
    }

    static let horizontalPadding: CGFloat = 14
    static let topPadding: CGFloat = 10
    static let bottomPadding: CGFloat = 6
    private static let sectionSpacing: CGFloat = 12
    private var width: CGFloat {
        MonthGrid.width(showWeekNumbers: showWeekNumbers) + Self.horizontalPadding * 2
    }
    /// A new `Calendar` each time it's read; `body` reads it once and passes it on.
    private var calendar: Calendar { .mencal(firstWeekday: firstWeekday, base: regionCalendar) }
    private func today(in calendar: Calendar) -> Date { calendar.startOfDay(for: ticker.now) }
    private var animation: Animation { CalendarMotion.animation(reduceMotion: reduceMotion) }

    var body: some View {
        let calendar = calendar
        let today = today(in: calendar)
        // The grid's days once per body, for the grid and the fetch key.
        let days = EventLayout.gridDays(for: displayedMonth, calendar: calendar)
        let fetchKey = EventFetchPlan.key(
            days: days, selectedDay: selectedDay, calendar: calendar,
            revision: store.revision, showAllDayEvents: showAllDayEvents
        )
        VStack(alignment: .leading, spacing: Self.sectionSpacing) {
            MonthHeader(
                title: CalendarNavigation.title(
                    zoom: zoom, displayedMonth: displayedMonth, pickerDate: pickerDate, calendar: calendar
                ),
                zoom: zoom,
                isShowingToday: CalendarNavigation.isShowingToday(
                    zoom: zoom, displayedMonth: displayedMonth, selectedDay: selectedDay, today: today, calendar: calendar
                ),
                onZoomOut: zoomOut,
                onPrevious: { step(by: -1) },
                onToday: { jumpToToday(animated: true) },
                onNext: { step(by: 1) }
            )
            .accessibilityIdentifier("mencal.monthHeader")

            // The ZStack keeps the outgoing and incoming grids in one slot
            // during the push. The month grid stays laid out under the
            // pickers, so it sets their size and the calendar's height holds.
            ZStack {
                MonthGrid(
                    calendar: calendar,
                    month: displayedMonth,
                    days: days,
                    today: today,
                    selectedDay: $selectedDay,
                    eventsByDay: eventsByDay,
                    showWeekNumbers: showWeekNumbers,
                    dimWeekends: dimWeekends,
                    isInteractive: zoom == .month
                )
                .id(calendar.dateInterval(of: .month, for: displayedMonth)?.start)
                .transition(CalendarMotion.step(from: monthDirection, reduceMotion: reduceMotion).transition)
                .opacity(zoom == .month ? 1 : 0)
                .allowsHitTesting(zoom == .month)
                .disabled(zoom != .month)
                .accessibilityHidden(zoom != .month)

                if zoom != .month {
                    PeriodGrid(
                        items: CalendarNavigation.periodItems(
                            zoom: zoom, pickerDate: pickerDate, displayedMonth: displayedMonth, today: today, calendar: calendar
                        ),
                        onSelect: choose
                    )
                    .id(CalendarNavigation.periodID(zoom: zoom, pickerDate: pickerDate, calendar: calendar))
                    .transition((periodEdge.map { CalendarMotion.step(from: $0, reduceMotion: reduceMotion) }
                        ?? CalendarMotion.zoom(reduceMotion: reduceMotion)).transition)
                }
            }
            .clipped()

            if let prompt = AccessPromptContent(store.access) {
                Divider()
                AccessPrompt(content: prompt)
            }
        }
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.top, Self.topPadding)
        .padding(.bottom, Self.bottomPadding)
        .frame(width: width)
        // While the menu is open its height is held; keep the content pinned
        // to the top rather than centered if it would be shorter.
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        // Midnight or time-zone change while open: follow the new day when showing today, or realign
        // the viewed dates to the new time zone.
        .onChange(of: DayContext(today: today, timeZoneID: calendar.timeZone.identifier)) { old, new in
            handleDayContextChange(from: old, to: new)
        }
        // The view goes when the menu closes; a month still being read isn't needed any more.
        .onDisappear {
            loadTask?.cancel()
            loadTask = nil
            lookaheadTask?.cancel()
            lookaheadTask = nil
            lookaheadState.reset()
        }
        // Runs on the first layout, before the menu measures its items.
        .onChange(of: fetchKey, initial: true) { reloadEvents(key: fetchKey, days: days) }
        // A new day in the same grid needs no fetch. When a fetch is due
        // (the day left the grid, or the month changed with it), the reload
        // publishes instead, so consumers don't see stale events.
        .onChange(of: selectedDay) {
            if fetchKey == loadedKey {
                syncLookaheadAndPublish(calendar: calendar, today: today, fetchKey: fetchKey)
            }
        }
        // Which of today's events are finished or in progress.
        .onChange(of: ticker.now) {
            if fetchKey == loadedKey {
                syncLookaheadAndPublish(calendar: calendar, today: today, fetchKey: fetchKey)
            }
        }
        .onChange(of: agendaRange) {
            if fetchKey == loadedKey {
                syncLookaheadAndPublish(calendar: calendar, today: today, fetchKey: fetchKey)
            }
        }
        .onChange(of: store.isScreenLocked) { _, locked in
            if locked {
                loadTask?.cancel()
                loadTask = nil
                lookaheadTask?.cancel()
                lookaheadTask = nil
                eventsByDay = [:]
                lookaheadState.reset()
                loadedKey = nil
            }
        }
        // Swipes and scroll-wheel clicks over the calendar (see
        // CalendarHostingView).
        .onChange(of: gestures.serial) {
            let steps = gestures.takeSteps()
            if steps != 0 { step(by: steps) }
        }
        // Keyboard navigation forwarded from the menu.
        .onChange(of: keyBridge?.serial) {
            for key in keyBridge?.takeKeys() ?? [] {
                handleKey(key)
            }
        }
        .onChange(of: zoom, initial: true) {
            keyBridge?.currentZoom = zoom
        }
    }

    // MARK: - Navigation

    // The rules are CalendarNavigation's. Each change sets its direction first, outside the
    // animation, so the transition reads it, then makes the change inside the animation.

    private func zoomOut() {
        guard let next = CalendarNavigation.zoomOut(from: zoom, displayedMonth: displayedMonth, pickerDate: pickerDate)
        else { return }
        if next.pickerDate != pickerDate { pickerDate = next.pickerDate }
        periodEdge = nil
        withAnimation(animation) { zoom = next.zoom }
    }

    private func step(by offset: Int) {
        let step = CalendarNavigation.step(
            by: offset, zoom: zoom, displayedMonth: displayedMonth, pickerDate: pickerDate, calendar: calendar
        )
        switch step {
        case let .month(month, direction):
            monthDirection = Edge(direction)
            withAnimation(animation) {
                displayedMonth = month
            }
            postAnnouncement(
                CalendarNavigation.title(zoom: zoom, displayedMonth: month, pickerDate: pickerDate, calendar: calendar)
            )
        case let .period(date, direction):
            periodEdge = Edge(direction)
            withAnimation(animation) { pickerDate = date }
            postAnnouncement(
                CalendarNavigation.title(zoom: zoom, displayedMonth: displayedMonth, pickerDate: date, calendar: calendar)
            )
        case nil:
            return
        }
    }

    private func choose(_ item: Periods.Item) {
        switch CalendarNavigation.choose(item, zoom: zoom, displayedMonth: displayedMonth) {
        case .year(let year):
            periodEdge = nil
            withAnimation(animation) {
                pickerDate = year
                zoom = .year
            }
        case let .month(month, direction):
            monthDirection = Edge(direction)
            periodEdge = nil
            withAnimation(animation) {
                displayedMonth = month
                zoom = .month
            }
        }
    }

    private func handleKey(_ key: CalendarKey) {
        guard let action = CalendarKeyboard.action(
            for: key,
            zoom: zoom,
            isEnabled: calendarKeyboardNavigation,
            isRightToLeft: layoutDirection == .rightToLeft
        ) else { return }
        switch action {
        case .moveDay(let delta):
            moveSelectedDay(by: delta)
        case .stepPeriod(let delta):
            step(by: delta)
        case .jumpToToday:
            jumpToToday(animated: true)
        case .openSelected:
            dismissMenu()
            openDay(selectedDay)
        case .newEventSelected:
            dismissMenu()
            newEventOnDay(selectedDay)
        case .dismiss:
            dismissMenu()
        }
    }

    private func moveSelectedDay(by delta: Int) {
        let move = CalendarKeyboard.moveDay(
            from: selectedDay,
            by: delta,
            displayedMonth: displayedMonth,
            calendar: calendar
        )
        if let direction = move.direction {
            monthDirection = Edge(direction)
            withAnimation(animation) {
                displayedMonth = move.displayedMonth
                selectedDay = move.selectedDay
            }
        } else {
            withAnimation(CalendarMotion.selectionAnimation(reduceMotion: reduceMotion)) {
                selectedDay = move.selectedDay
            }
        }
        postAnnouncement(MonthGrid.spokenDate(move.selectedDay, calendar: calendar))
    }

    private func jumpToToday(animated: Bool) {
        let calendar = calendar
        let today = today(in: calendar)
        let move = CalendarNavigation.today(today, zoom: zoom, displayedMonth: displayedMonth, calendar: calendar)
        monthDirection = Edge(move.direction)
        periodEdge = nil
        withAnimation(animated ? (move.changesGrid ? animation : CalendarMotion.todayAnimation(reduceMotion: reduceMotion)) : nil) {
            displayedMonth = today
            selectedDay = today
            zoom = .month
        }
        if animated {
            postAnnouncement(MonthGrid.spokenDate(today, calendar: calendar))
        }
    }

    private func postAnnouncement(_ message: String) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ]
        )
    }

    private struct DayContext: Equatable {
        let today: Date
        let timeZoneID: String
    }

    private func handleDayContextChange(from old: DayContext, to new: DayContext) {
        let calendar = calendar
        if old.timeZoneID != new.timeZoneID, let oldTimeZone = TimeZone(identifier: old.timeZoneID) {
            var oldCalendar = calendar
            oldCalendar.timeZone = oldTimeZone
            let wasFollowingToday = CalendarNavigation.followsNewDay(
                oldToday: old.today, zoom: zoom, displayedMonth: displayedMonth, selectedDay: selectedDay,
                calendar: oldCalendar
            )
            selectedDay = Self.realignedDay(selectedDay, from: oldCalendar, to: calendar)
            displayedMonth = Self.realignedDay(displayedMonth, from: oldCalendar, to: calendar)
            pickerDate = Self.realignedDay(pickerDate, from: oldCalendar, to: calendar)
            if wasFollowingToday {
                jumpToToday(animated: false)
            }
        } else if CalendarNavigation.followsNewDay(
            oldToday: old.today, zoom: zoom, displayedMonth: displayedMonth, selectedDay: selectedDay, calendar: calendar
        ) {
            jumpToToday(animated: false)
        }
    }

    /// Realigns a calendar date from `oldCalendar` to the start of the same calendar day in
    /// `newCalendar` when the time zone changes.
    static func realignedDay(_ day: Date, from oldCalendar: Calendar, to newCalendar: Calendar) -> Date {
        guard oldCalendar.identifier == newCalendar.identifier else {
            return newCalendar.startOfDay(for: day)
        }
        let components = oldCalendar.dateComponents([.era, .year, .month, .day], from: day)
        return newCalendar.date(from: components).map(newCalendar.startOfDay(for:)) ?? newCalendar.startOfDay(for: day)
    }

    // MARK: - Events

    // The decisions are EventFetchPlan's; the view keeps the state and the read's task.

    /// Reads `store.revision`, so Observation re-runs `body` (and its `onChange(of: fetchKey)`) after
    /// a change.
    private func fetchKey(in calendar: Calendar) -> FetchKey? {
        EventFetchPlan.key(
            displayedMonth: displayedMonth, selectedDay: selectedDay, calendar: calendar,
            revision: store.revision, showAllDayEvents: showAllDayEvents
        )
    }

    /// Reads the grid's events and groups them by day. What's already cached (or empty when access
    /// isn't granted on first layout) is shown immediately; anything cold is read off the main
    /// thread, and a read overtaken by further navigation is dropped.
    private func reloadEvents(key: FetchKey?, days: [Date]) {
        let calendar = calendar
        guard let key else { return }
        loadTask?.cancel()
        if store.access != .granted, loadedKey == nil {
            show(key, days: days, grid: [], extraDay: nil, extraEvents: nil, calendar: calendar)
            return
        }
        let plan = EventFetchPlan.decide(
            key: key, loaded: loadedKey, eventsOn: { eventsByDay[$0] },
            isCached: { store.cachedEvents(in: $0) != nil }, calendar: calendar
        )
        let kept = plan.keptExtraDay

        if plan.read == .now, let grid = store.cachedEvents(in: key.grid) {
            if let extraInterval = plan.extraInterval {
                if let extraEvents = store.cachedEvents(in: extraInterval) {
                    show(key, days: days, grid: grid, extraDay: kept, extraEvents: extraEvents, calendar: calendar)
                    return
                }
            } else {
                show(key, days: days, grid: grid, extraDay: kept, extraEvents: nil, calendar: calendar)
                return
            }
        }
        let extraInterval = plan.extraInterval
        loadTask = Task {
            let grid = await store.loadEvents(in: key.grid)
            var extraEvents: [CalendarEvent]?
            if let extraInterval { extraEvents = await store.loadEvents(in: extraInterval) }
            let currentCalendar = self.calendar
            guard !Task.isCancelled, EventFetchPlan.isCurrent(key, current: fetchKey(in: currentCalendar)) else { return }
            show(key, days: days, grid: grid, extraDay: kept, extraEvents: extraEvents, calendar: currentCalendar)
        }
    }

    private func show(
        _ key: FetchKey,
        days: [Date],
        grid: [CalendarEvent],
        extraDay kept: DayEvents?,
        extraEvents: [CalendarEvent]?,
        calendar: Calendar
    ) {
        let buckets = EventFetchPlan.buckets(
            key: key, grid: grid, gridDays: days, kept: kept, extraEvents: extraEvents, calendar: calendar
        )
        eventsByDay = buckets
        loadedKey = key
        syncLookaheadAndPublish(from: buckets, calendar: calendar, today: today(in: calendar), fetchKey: key)
    }

    private nonisolated struct LookaheadKey: Equatable, Sendable {
        let interval: DateInterval
        let revision: Int
        let showAllDayEvents: Bool
        let timeZoneID: String
    }

    private func selectedUpcomingCount(for dayEvents: DayEvents?, today: Date) -> Int {
        guard let dayEvents else { return 0 }
        let pastCount = selectedDay == today ? dayEvents.events.filter { $0.end <= ticker.now }.count : 0
        return max(dayEvents.count - pastCount, 0)
    }

    private func desiredLookahead(
        calendar: Calendar,
        today: Date,
        fetchKey: FetchKey? = nil,
        buckets: [Date: DayEvents]? = nil
    ) -> (key: LookaheadKey, days: [Date])? {
        guard store.access == .granted,
              let loadedKey,
              (fetchKey ?? self.fetchKey(in: calendar)) == loadedKey
        else { return nil }

        let dayEvents = (buckets ?? eventsByDay)[selectedDay]
        let upcomingCount = selectedUpcomingCount(for: dayEvents, today: today)
        guard AgendaRange.shouldLookAhead(
            mode: agendaRange,
            selectedDay: selectedDay,
            today: today,
            selectedUpcomingCount: upcomingCount
        ) else { return nil }

        let windowDays = AgendaRange.windowDays(after: selectedDay, calendar: calendar)
        guard let interval = AgendaRange.missingInterval(
            for: windowDays,
            coveredBy: loadedKey.grid,
            calendar: calendar
        ) else { return nil }

        let missingDays = windowDays.filter { $0 < loadedKey.grid.start || $0 >= loadedKey.grid.end }
        let key = LookaheadKey(
            interval: interval,
            revision: loadedKey.revision,
            showAllDayEvents: loadedKey.showAllDayEvents,
            timeZoneID: calendar.timeZone.identifier
        )
        return (key, missingDays)
    }

    private func syncLookaheadAndPublish(
        from buckets: [Date: DayEvents]? = nil,
        calendar: Calendar,
        today: Date,
        fetchKey: FetchKey?
    ) {
        let desired = desiredLookahead(calendar: calendar, today: today, fetchKey: fetchKey, buckets: buckets)
        let cached: [Date: DayEvents]? = if let desired,
            lookaheadState.committedKey != desired.key,
            lookaheadState.pendingKey != desired.key,
            let events = store.cachedEvents(in: desired.key.interval) {
            Self.groupLookahead(
                events,
                dayStarts: desired.days,
                end: desired.key.interval.end,
                showAllDayEvents: desired.key.showAllDayEvents,
                calendar: calendar
            )
        } else {
            nil
        }

        switch lookaheadState.reconcile(desired: desired?.key, cached: cached) {
        case .none:
            break
        case .cancelOnly:
            lookaheadTask?.cancel()
            lookaheadTask = nil
        case .startFetch(let key):
            lookaheadTask?.cancel()
            let missingDays = desired?.days ?? []
            lookaheadTask = Task {
                let events = await store.loadEvents(in: key.interval)
                let currentCalendar = self.calendar
                let currentToday = self.today(in: currentCalendar)
                guard !Task.isCancelled,
                      self.desiredLookahead(calendar: currentCalendar, today: currentToday)?.key == key
                else { return }
                let grouped = Self.groupLookahead(
                    events,
                    dayStarts: missingDays,
                    end: key.interval.end,
                    showAllDayEvents: key.showAllDayEvents,
                    calendar: currentCalendar
                )
                guard self.lookaheadState.finish(key: key, events: grouped) else { return }
                self.lookaheadTask = nil
                self.publishSelectedDay()
            }
        }

        publishSelectedDay(from: buckets)
    }

    private static func groupLookahead(
        _ events: [CalendarEvent],
        dayStarts: [Date],
        end: Date,
        showAllDayEvents: Bool,
        calendar: Calendar
    ) -> [Date: DayEvents] {
        let shown = showAllDayEvents ? events : events.filter { !$0.isAllDayOrMultiDay(in: calendar) }
        return EventLayout.group(shown, dayStarts: dayStarts, end: end)
    }

    private func makeSelection(
        calendar: Calendar,
        today: Date,
        buckets: [Date: DayEvents]? = nil
    ) -> DaySelection {
        let dayEvents = store.access == .granted ? (buckets ?? eventsByDay)[selectedDay] ?? DayEvents() : nil
        let selectedUpcomingCount = selectedUpcomingCount(for: dayEvents, today: today)
        let upcomingDays: [AgendaRange.UpcomingDayGroup]
        if dayEvents != nil {
            let base = buckets ?? eventsByDay
            upcomingDays = AgendaRange.upcomingGroups(
                mode: agendaRange,
                selectedDay: selectedDay,
                today: today,
                selectedUpcomingCount: selectedUpcomingCount,
                eventsForDay: { base[$0] ?? lookaheadState.events[$0] },
                calendar: calendar
            )
        } else {
            upcomingDays = []
        }
        return DaySelection(
            day: selectedDay,
            today: today,
            now: ticker.now,
            calendar: calendar,
            events: dayEvents,
            width: width,
            upcomingDays: upcomingDays
        )
    }

    /// `buckets` is passed directly after a reload rather than read back from state.
    private func publishSelectedDay(from buckets: [Date: DayEvents]? = nil) {
        let calendar = calendar
        showDayEvents(makeSelection(calendar: calendar, today: today(in: calendar), buckets: buckets))
    }

}

private extension Edge {
    init(_ direction: CalendarNavigation.Direction) {
        self = direction == .forward ? .trailing : .leading
    }
}

// MARK: - Header

private struct MonthHeader: View {
    let title: String
    let zoom: CalendarZoom
    let isShowingToday: Bool
    let onZoomOut: () -> Void
    let onPrevious: () -> Void
    let onToday: () -> Void
    let onNext: () -> Void

    private static let arrowSize: CGFloat = 22

    private enum HeaderFocus: Hashable { case title, previous, today, next }

    @State private var isHoveringTitle = false
    @State private var isHoveringPrevious = false
    @State private var isHoveringToday = false
    @State private var isHoveringNext = false
    @FocusState private var focusedControl: HeaderFocus?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Today sits on the title's baseline; the arrows stay centered on
        // Today. Holds whatever the text sizes.
        HStack(alignment: .headerBaseline) {
            // Clicking the title zooms out: month → year → decade. At the
            // decade there's nothing further out, so it's plain text.
            Group {
                if zoom.zoomedOut != nil {
                    Button(action: onZoomOut) {
                        titleText
                            .background {
                                if isHoveringTitle || focusedControl == .title {
                                    Capsule().fill(.fill.secondary)
                                }
                            }
                            .overlay {
                                if focusedControl == .title {
                                    Capsule().strokeBorder(Color.accentColor, lineWidth: 2)
                                }
                            }
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .focused($focusedControl, equals: .title)
                    .onHover { isHoveringTitle = $0 }
                    .help(zoom == .month ? Text("Show Months") : Text("Show Years"))
                } else {
                    titleText
                }
            }
            .onChange(of: zoom) { isHoveringTitle = false }
            // Keeps the text where it was, aligned with the grid.
            .padding(.leading, -6)
            .alignmentGuide(.headerBaseline) { $0[.firstTextBaseline] }

            Spacer(minLength: 8)

            HStack(spacing: 2) {
                // Backward and forward flip for right-to-left languages.
                Button(action: onPrevious) {
                    Label(previousTitle, systemImage: "chevron.backward")
                        .frame(width: Self.arrowSize, height: Self.arrowSize)
                        .background {
                            if isHoveringPrevious || focusedControl == .previous {
                                Circle().fill(.fill.secondary)
                            }
                        }
                        .overlay {
                            if focusedControl == .previous {
                                Circle().strokeBorder(Color.accentColor, lineWidth: 2)
                            }
                        }
                        .contentShape(.circle)
                }
                .focused($focusedControl, equals: .previous)
                .onHover { isHoveringPrevious = $0 }
                .help(previousTitle)

                Button("Today", action: onToday)
                    .disabled(isShowingToday)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background {
                        if (isHoveringToday && !isShowingToday) || focusedControl == .today {
                            Capsule().fill(.fill.secondary)
                        }
                    }
                    .overlay {
                        if focusedControl == .today {
                            Capsule().strokeBorder(Color.accentColor, lineWidth: 2)
                        }
                    }
                    .contentShape(.capsule)
                    .focused($focusedControl, equals: .today)
                    .onHover { isHoveringToday = $0 }
                    .alignmentGuide(.headerBaseline) { $0[.firstTextBaseline] }

                Button(action: onNext) {
                    Label(nextTitle, systemImage: "chevron.forward")
                        .frame(width: Self.arrowSize, height: Self.arrowSize)
                        .background {
                            if isHoveringNext || focusedControl == .next {
                                Circle().fill(.fill.secondary)
                            }
                        }
                        .overlay {
                            if focusedControl == .next {
                                Circle().strokeBorder(Color.accentColor, lineWidth: 2)
                            }
                        }
                        .contentShape(.circle)
                }
                .focused($focusedControl, equals: .next)
                .onHover { isHoveringNext = $0 }
                .help(nextTitle)
            }
            .buttonStyle(.borderless)
            .labelStyle(.iconOnly)
            .font(.body.weight(.medium))
        }
    }

    /// Solid text color rather than the menu's vibrant style, which blends
    /// into the tinted glass: the same look as the city name in the Weather
    /// menu bar extra (black in light mode, white in dark).
    private var titleText: some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(Color(nsColor: .textColor))
            .contentTransition(CalendarMotion.titleTransition(reduceMotion: reduceMotion))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
    }

    private var previousTitle: LocalizedStringKey {
        switch zoom {
        case .month: "Previous Month"
        case .year: "Previous Year"
        case .decade: "Previous Decade"
        }
    }

    private var nextTitle: LocalizedStringKey {
        switch zoom {
        case .month: "Next Month"
        case .year: "Next Year"
        case .decade: "Next Decade"
        }
    }
}

private extension VerticalAlignment {
    /// The header's text baseline, shared by the title and Today across the
    /// header's nested stacks.
    enum HeaderBaseline: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions[.firstTextBaseline]
        }
    }

    static let headerBaseline = VerticalAlignment(HeaderBaseline.self)
}

// MARK: - Access

private struct AccessPrompt: View {
    let content: AccessPromptContent

    @Environment(CalendarStore.self) private var store
    @Environment(\.dismissMenu) private var dismissMenu

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar.badge.lock")
                // The system's title style at the large symbol scale.
                .font(.title)
                .imageScale(.large)
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.hierarchical)

            Text("See Your Events Here")
                .font(.headline)

            Text(content.message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Group {
                switch content.action {
                case .openPrivacySettings:
                    Button("Open Privacy Settings") {
                        dismissMenu()
                        SystemSettings.openCalendarPrivacy()
                    }
                case .requestAccess:
                    Button("Allow Calendar Access") {
                        // Close the menu first so the permission prompt isn't behind it.
                        dismissMenu()
                        NSApp.activate()
                        store.requestAccess()
                    }
                case nil:
                    EmptyView()
                }
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

/// What the menu says in place of events when it can't read them, and what its button does, for
/// each kind of calendar access.
struct AccessPromptContent {
    enum Action: Equatable {
        case requestAccess
        case openPrivacySettings
    }

    let message: LocalizedStringResource
    /// Nil when there's nothing the user can do here (access managed by an administrator).
    let action: Action?

    /// Nil when access is granted.
    init?(_ access: CalendarStore.Access) {
        switch access {
        case .granted:
            return nil
        case .notDetermined:
            message = "Mencal only reads your calendars. Changes are always made in your calendar app."
            action = .requestAccess
        case .denied:
            message = "Mencal needs access to your calendars. Turn it on in Privacy & Security, then reopen this menu."
            action = .openPrivacySettings
        case .writeOnly:
            message = "Mencal can only add events with this access, so it can't show them. Choose Full Access in Privacy & Security, then reopen this menu."
            action = .openPrivacySettings
        case .restricted:
            message = "Calendar access is managed by your administrator."
            action = nil
        }
    }
}

/// The calendar's transitions and animations, in one place, all following Reduce Motion. With it
/// on, nothing moves: slides, zooms and the rolling title become dissolves, as in Apple's apps, and
/// the selection mark fades from day to day.
enum CalendarMotion: Equatable {
    /// The next or previous month, year or decade pushes in from `Edge`.
    case slide(Edge)
    /// Zooming between the month grid and the pickers.
    case zoom
    /// Reduce Motion: the new content cross-fades with the old.
    case dissolve

    static func step(from edge: Edge, reduceMotion: Bool) -> CalendarMotion {
        reduceMotion ? .dissolve : .slide(edge)
    }

    static func zoom(reduceMotion: Bool) -> CalendarMotion {
        reduceMotion ? .dissolve : .zoom
    }

    var transition: AnyTransition {
        switch self {
        case .slide(let edge): .push(from: edge)
        case .zoom: .scale(scale: 0.92).combined(with: .opacity)
        case .dissolve: .opacity
        }
    }

    /// Stepping, zooming and picking; the system's default short fade with Reduce Motion.
    static func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .default : .snappy(duration: 0.28)
    }

    /// Back to today within the month already shown.
    static func todayAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .default : .smooth
    }

    /// The selection moving to another day (with Reduce Motion it fades rather than slides; see
    /// `CalendarCellMark`).
    static func selectionAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .default : .bouncy(duration: 0.3)
    }

    /// The title changing: its digits roll, or with Reduce Motion it cross-fades. The roll costs
    /// memory after long browsing.
    static func titleTransition(reduceMotion: Bool) -> ContentTransition {
        reduceMotion ? .opacity : .numericText()
    }
}
