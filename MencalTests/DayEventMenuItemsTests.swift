import AppKit
import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct DayEventMenuItemsTests {
    let calendar = gregorian("Europe/London")
    private let blue = CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)

    private final class Target: NSObject {
        @objc func open(_ sender: Any?) {}
    }

    private nonisolated final class HighlightedMenuItem: NSMenuItem {
        var forceHighlighted = false
        override var isHighlighted: Bool { forceHighlighted }
    }

    private func makeEvent(
        _ id: String = UUID().uuidString,
        title: String = "Meeting",
        calendarTitle: String = "Work",
        hour: Int = 10,
        dayOffset: Int = 0,
        minute: Int = 0,
        duration: TimeInterval = 3600,
        location: String? = nil,
        participation: ParticipationStatus = .accepted,
        meetingURL: URL? = nil
    ) -> CalendarEvent {
        let start = date(calendar, 2026, 11, 20 + dayOffset, hour, minute)
        return CalendarEvent(
            calendarItemIdentifier: id,
            calendarID: "cal-\(calendarTitle)",
            calendarTitle: calendarTitle,
            title: title,
            start: start,
            end: start.addingTimeInterval(duration),
            isAllDay: false,
            location: location,
            color: blue,
            participation: participation,
            meetingURL: meetingURL
        )
    }

    private func parts(
        _ events: [CalendarEvent],
        now: Date,
        cap: Int = EventLayout.maxEventsPerDay,
        maxLimit: Int = DayEventMenuItems.maxShownEvents,
        isUpcomingExpanded: Bool = true,
        isEarlierExpanded: Bool = false,
        namesCalendar: Bool = false,
        width: CGFloat = 296,
        upcomingDays: [AgendaRange.UpcomingDayGroup] = [],
        onOpenEvent: ((CalendarEvent) -> Void)? = nil,
        onJoinMeeting: ((URL) -> Void)? = nil,
        onToggleEarlier: ((NSMenuItem, Bool, @escaping () -> DayEventMenuItems.DisclosureRows) -> Void)? = nil,
        onToggleUpcoming: ((NSMenuItem, Bool, @escaping () -> DayEventMenuItems.DisclosureRows) -> Void)? = nil
    ) -> DayEventMenuItems.Parts? {
        let day = calendar.startOfDay(for: now)
        var dayEvents = DayEvents()
        for entry in events { dayEvents.append(entry, cap: cap) }
        let selection = DaySelection(
            day: day, today: day, now: now, calendar: calendar,
            events: dayEvents, width: width, upcomingDays: upcomingDays
        )
        return DayEventMenuItems.parts(
            for: selection,
            maxLimit: maxLimit,
            isUpcomingExpanded: isUpcomingExpanded,
            isEarlierExpanded: isEarlierExpanded,
            namesCalendar: namesCalendar,
            fitter: TextFitter(menuWidth: width),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: Target(),
            openEvent: #selector(Target.open(_:)),
            openCalendar: #selector(Target.open(_:)),
            onOpenEvent: onOpenEvent,
            onJoinMeeting: onJoinMeeting,
            onToggleEarlier: onToggleEarlier,
            onToggleUpcoming: onToggleUpcoming
        )
    }

    private func items(
        _ events: [CalendarEvent],
        now: Date,
        cap: Int = EventLayout.maxEventsPerDay,
        limit: Int = DayEventMenuItems.maxShownEvents,
        isUpcomingExpanded: Bool = true,
        namesCalendar: Bool = false,
        upcomingDays: [AgendaRange.UpcomingDayGroup] = [],
        onOpenEvent: ((CalendarEvent) -> Void)? = nil,
        onJoinMeeting: ((URL) -> Void)? = nil,
        onToggleEarlier: ((NSMenuItem, Bool, @escaping () -> DayEventMenuItems.DisclosureRows) -> Void)? = nil,
        onToggleUpcoming: ((NSMenuItem, Bool, @escaping () -> DayEventMenuItems.DisclosureRows) -> Void)? = nil
    ) -> [NSMenuItem] {
        parts(
            events, now: now, cap: cap, maxLimit: limit,
            isUpcomingExpanded: isUpcomingExpanded, namesCalendar: namesCalendar,
            upcomingDays: upcomingDays, onOpenEvent: onOpenEvent, onJoinMeeting: onJoinMeeting,
            onToggleEarlier: onToggleEarlier, onToggleUpcoming: onToggleUpcoming
        )?.items(limit: limit) ?? []
    }

    private func upcomingGroup(_ dayOffset: Int, title: String, events: [CalendarEvent]) -> AgendaRange.UpcomingDayGroup {
        AgendaRange.UpcomingDayGroup(day: date(calendar, 2026, 11, 20 + dayOffset), title: title, events: events)
    }

    @Test func finishedEventsUseInlineDisclosureAndRememberExpandedState() throws {
        var toggled: [Bool] = []
        var revealedPast: [NSMenuItem] = []
        let now = date(calendar, 2026, 11, 20, 12)
        let menu = items(
            [makeEvent(title: "Morning Sync", hour: 9), makeEvent(title: "Afternoon", hour: 14)],
            now: now,
            onToggleEarlier: { _, expanded, build in
                toggled.append(expanded)
                if expanded, revealedPast.isEmpty { revealedPast = build().allItems }
            }
        )
        #expect(menu.count == 3)
        let disclosure = try #require(menu[1].view as? MenuDisclosureItemView)
        #expect(!menu[1].hasSubmenu && !disclosure.isExpanded)
        #expect(disclosure.accessibilityLabel() == String(localized: "\(1) earlier events"))
        #expect(disclosure.accessibilityValue() as? String == String(localized: "Collapsed"))
        #expect((menu[2].view as? EventMenuItemView)?.isPast == false)

        #expect(disclosure.accessibilityPerformPress())
        #expect(disclosure.isExpanded && toggled == [true])
        #expect(disclosure.accessibilityValue() as? String == String(localized: "Expanded"))
        #expect((revealedPast.first?.view as? EventMenuItemView)?.isPast == true)

        let expanded = try #require(parts([makeEvent(title: "Past", hour: 9), makeEvent(title: "Later", hour: 14)], now: now, isEarlierExpanded: true))
        #expect((expanded.earlierDisclosure.first?.view as? MenuDisclosureItemView)?.isExpanded == true)
        #expect(expanded.earlierRows?().count == 1)
        let noneFinished = try #require(parts([makeEvent(title: "Later", hour: 14)], now: now, isEarlierExpanded: true))
        #expect(!noneFinished.isEarlierExpanded && noneFinished.earlierRows == nil)
    }

    @Test func earlierOverflowShowsMostRecentRowsBelowSubmenu() throws {
        var earlierRows: DayEventMenuItems.DisclosureRows?
        let menu = items(
            (8..<14).map { makeEvent(title: "Past \($0)", hour: $0) } + [makeEvent(title: "Later", hour: 16)],
            now: date(calendar, 2026, 11, 20, 15),
            onToggleEarlier: { _, expanded, build in if expanded { earlierRows = build() } }
        )
        _ = (menu[1].view as? MenuDisclosureItemView)?.accessibilityPerformPress()
        let rows = try #require(earlierRows)
        let fitted = rows.items(2)
        #expect(fitted[0].title == DayAgendaLogic.moreEarlierLabel(count: 4))
        #expect(fitted.dropFirst().map { ($0.representedObject as? CalendarEvent)?.title } == ["Past 12", "Past 13"])
        let overflow = try #require(fitted.first?.submenu)
        overflow.delegate?.menuNeedsUpdate?(overflow)
        #expect(overflow.items.map(\.title) == ["Past 8", "Past 9", "Past 10", "Past 11"])
        #expect(rows.items(0).map(\.title) == [DayAgendaLogic.moreEarlierLabel(count: 6)])
    }

    @Test func upcomingRowsAndGroupsHandleBoundariesEmptyGroupsAndLookaheadCounts() throws {
        let groups = [
            upcomingGroup(1, title: "Tomorrow", events: [makeEvent(title: "Sat 1", hour: 9, dayOffset: 1), makeEvent(title: "Sat 2", hour: 11, dayOffset: 1)]),
            upcomingGroup(2, title: "Sunday", events: [makeEvent(title: "Sun 1", hour: 9, dayOffset: 2), makeEvent(title: "Sun 2", hour: 11, dayOffset: 2)]),
        ]
        var upcomingRows: DayEventMenuItems.DisclosureRows?
        let now = date(calendar, 2026, 11, 20, 12)
        let menu = items([], now: now, isUpcomingExpanded: false, upcomingDays: groups,
                         onToggleUpcoming: { _, expanded, build in if expanded { upcomingRows = build() } })
        let disclosure = try #require(menu.last?.view as? MenuDisclosureItemView)
        _ = disclosure.accessibilityPerformPress()
        let rows = try #require(upcomingRows)
        #expect(rows.count == 4 && rows.allItems.count == 6)
        #expect(rows.items(0).isEmpty)
        #expect(rows.items(2).compactMap { ($0.representedObject as? CalendarEvent)?.title } == ["Sat 1", "Sat 2"])
        #expect(rows.items(3).map { $0.view is UpcomingDayHeaderView } == [true, false, false, true, false])

        // Empty leading group skips orphan header and assigns firstHeight (20 pt) to first non-empty group.
        let mixed = try #require(parts([], now: now, upcomingDays: [upcomingGroup(1, title: "Empty", events: []), groups[1]]))
        let mixedHeaders = mixed.visibleUpcomingItems().filter { $0.view is UpcomingDayHeaderView }
        #expect(mixedHeaders.count == 1 && mixedHeaders[0].view?.frame.height == 20)
        let allEmpty = try #require(parts([], now: now, upcomingDays: [upcomingGroup(1, title: "Empty", events: [])]))
        #expect(allEmpty.upcomingSeparator == nil && allEmpty.upcomingDisclosure == nil)

        // Scrollable builder enforces minViewportHeight and includes every event across groups.
        let metrics = MenuHeightMetrics.measure()
        #expect(rows.scrollableItems?(40, metrics) == nil)
        let scrolled = try #require(rows.scrollableItems?(90, metrics))
        let scrollView = try #require(scrolled.first?.view as? UpcomingScrollMenuItemView)
        #expect(scrollView.viewportHeight == 90 && scrollView.rowViews.count == 4 && scrollView.headerViews.count == 2)

        // Multi-day event counts once in Upcoming header.
        let today = date(calendar, 2026, 11, 20)
        let multi = event(date(calendar, 2026, 11, 21), date(calendar, 2026, 11, 25), allDay: true, title: "Vacation")
        let days = [today] + AgendaRange.windowDays(after: today, calendar: calendar)
        let grouped = EventLayout.group([multi, makeEvent(title: "Dentist", dayOffset: 3)], dayStarts: days, end: EventLayout.nextDay(after: days.last!, calendar: calendar))
        let multiGroups = AgendaRange.upcomingGroups(mode: .upcomingWeek, selectedDay: today, today: today, selectedUpcomingCount: 0, eventsByDay: grouped, calendar: calendar)
        let multiMenu = items([], now: now, isUpcomingExpanded: false, upcomingDays: multiGroups)
        #expect((multiMenu.last?.view as? MenuDisclosureItemView)?.accessibilityLabel() == String(localized: "Upcoming") + DayAgendaLogic.upcomingDetail(count: 2))
    }

    @Test func upcomingScrollViewBoundsSelectionHoverClicksAndBeyondCap() throws {
        func send(_ type: NSEvent.EventType, at point: CGPoint, in view: NSView, window: NSWindow) throws {
            let ev = try #require(NSEvent.mouseEvent(
                with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
            ))
            switch type {
            case .leftMouseDown: view.mouseDown(with: ev)
            case .leftMouseDragged: view.mouseDragged(with: ev)
            case .leftMouseUp: view.mouseUp(with: ev)
            default: break
            }
        }

        let now = date(calendar, 2026, 11, 20, 12)
        let groups = [
            upcomingGroup(1, title: "Tomorrow", events: [makeEvent(title: "Sat 1", hour: 9, dayOffset: 1), makeEvent(title: "Sat 2", hour: 11, dayOffset: 1)]),
            upcomingGroup(2, title: "Sunday", events: [makeEvent(title: "Sun 1", hour: 9, dayOffset: 2), makeEvent(title: "Sun 2", hour: 11, dayOffset: 2)]),
        ]
        var opened: [CalendarEvent] = []
        let metrics = MenuHeightMetrics.measure()
        let built = try #require(parts([], now: now, isUpcomingExpanded: true, upcomingDays: groups, onOpenEvent: { opened.append($0) }))
        let scrollItem = try #require(built.scrollableUpcomingItems(maxBodyHeight: 84, metrics: metrics)?.first)
        let scroller = try #require(scrollItem.view as? UpcomingScrollMenuItemView)
        #expect(scroller.contentHeight == 156)

        // Nested rows must NOT inherit enclosingMenuItem?.isHighlighted from the scroll container item.
        let highlightedItem = HighlightedMenuItem(title: "", action: nil, keyEquivalent: "")
        highlightedItem.view = scroller
        let scrollMenu = NSMenu()
        scrollMenu.addItem(highlightedItem)
        #expect(scroller.rowViews.allSatisfy { !$0.showsHighlight })
        #expect(scroller.rowViews.allSatisfy { $0.enclosingMenuItem === highlightedItem })
        highlightedItem.forceHighlighted = true
        #expect(scroller.rowViews.allSatisfy { !$0.showsHighlight })
        highlightedItem.forceHighlighted = false
        scrollMenu.removeItem(highlightedItem)
        highlightedItem.view = nil
        scrollItem.view = scroller

        // Scroll bounds and edge rules at top, middle, bottom, and after setViewportHeight.
        #expect(!scroller.canScrollUp && scroller.canScrollDown)
        #expect(scroller.topEdgeRuleHidden && !scroller.bottomEdgeRuleHidden)
        scroller.scrollToOffsetY(20)
        #expect(scroller.canScrollUp && scroller.canScrollDown)
        #expect(!scroller.topEdgeRuleHidden && !scroller.bottomEdgeRuleHidden)
        scroller.scrollToOffsetY(999)
        #expect(scroller.canScrollUp && !scroller.canScrollDown)
        #expect(!scroller.topEdgeRuleHidden && scroller.bottomEdgeRuleHidden)
        scroller.setViewportHeight(200)
        #expect(scroller.viewportHeight == 200 && !scroller.canScrollUp && !scroller.canScrollDown)
        scroller.setViewportHeight(84)
        scroller.scrollToOffsetY(0)

        // Keyboard stepping, boundary exits, activation, and hover clearing keyboard selection.
        scroller.selectBoundary(fromBottom: false)
        #expect(scroller.selectedIndex == 0 && scroller.rowViews[0].isMenuHighlighted)
        #expect(!scroller.stepSelection(by: -1) && scroller.selectedIndex == nil)
        #expect(scroller.stepSelection(by: 1) && scroller.selectedIndex == 0)
        #expect(scroller.stepSelection(by: 1) && scroller.selectedIndex == 1)
        #expect(scroller.stepSelection(by: 1) && scroller.selectedIndex == 2)
        #expect(scroller.stepSelection(by: 1) && scroller.selectedIndex == 3)
        #expect(!scroller.stepSelection(by: 1) && scroller.selectedIndex == nil)
        scroller.selectBoundary(fromBottom: true)
        #expect(scroller.selectedIndex == 3 && scroller.activateSelectedEvent())
        #expect(opened.map(\.title) == ["Sun 2"])

        let enterEvent = try #require(NSEvent.enterExitEvent(
            with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        ))
        scroller.rowViews[1].mouseEntered(with: enterEvent)
        #expect(scroller.selectedIndex == nil && scroller.rowViews[1].isHovered && !scroller.rowViews[3].isMenuHighlighted)

        // Mouse click & drag-cancel inside window.
        _ = NSApplication.shared
        let win = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 296, height: 84),
                           styleMask: [.borderless], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.contentView = scroller
        scroller.layoutSubtreeIfNeeded()
        defer { win.close() }
        let targetRow = scroller.rowViews[0]
        let inside = CGPoint(x: targetRow.bounds.midX, y: targetRow.bounds.midY)
        let outside = CGPoint(x: -20, y: -20)
        try send(.leftMouseDown, at: inside, in: targetRow, window: win)
        try send(.leftMouseDragged, at: outside, in: targetRow, window: win)
        try send(.leftMouseUp, at: outside, in: targetRow, window: win)
        #expect(opened.count == 1)
        try send(.leftMouseDown, at: inside, in: targetRow, window: win)
        try send(.leftMouseUp, at: inside, in: targetRow, window: win)
        #expect(opened.map(\.title) == ["Sun 2", "Sat 1"])

        // beyondCap counted in header and appended as native calendarLinkItem in both modes.
        let capped = [AgendaRange.UpcomingDayGroup(
            day: date(calendar, 2026, 11, 21), title: "Tomorrow",
            events: [makeEvent(title: "Sat 1", hour: 9, dayOffset: 1), makeEvent(title: "Sat 2", hour: 11, dayOffset: 1)],
            beyondCap: 3
        )]
        let cappedParts = try #require(parts([], now: now, isUpcomingExpanded: true, upcomingDays: capped))
        #expect((cappedParts.upcomingDisclosure?.view as? MenuDisclosureItemView)?.accessibilityLabel() == String(localized: "Upcoming") + DayAgendaLogic.upcomingDetail(count: 5))
        #expect(cappedParts.items(limit: 8).last?.title == CalendarApp.appleCalendar.moreEventsTitle(3))
        let cappedScroll = try #require(cappedParts.scrollableUpcomingItems(maxBodyHeight: 80, metrics: metrics))
        #expect(cappedScroll.count == 2 && cappedScroll[1].title == CalendarApp.appleCalendar.moreEventsTitle(3))
        #expect((cappedScroll[0].view as? UpcomingScrollMenuItemView)?.viewportHeight == floor(80 - metrics.standardItemHeight))

        let capOnly = [AgendaRange.UpcomingDayGroup(day: date(calendar, 2026, 11, 21), title: "Tomorrow", events: [], beyondCap: 4)]
        let capOnlyParts = try #require(parts([], now: now, isUpcomingExpanded: true, upcomingDays: capOnly))
        #expect(capOnlyParts.items(limit: 8).last?.title == CalendarApp.appleCalendar.moreEventsTitle(4))
        #expect(capOnlyParts.scrollableUpcomingItems(maxBodyHeight: 100, metrics: metrics) == nil)
    }

    @Test func upcomingScrollWidthClampingRTLAndHundredEventBuild() throws {
        let longTitle = String(repeating: "QuarterlyArchitectureAlignmentSyncWithoutSpaces_", count: 5)
        let longLoc = String(repeating: "BuildingFortyTwoNorthWingConferenceRoomAlpha_", count: 5)
        let longEvent = makeEvent(title: longTitle, hour: 9, dayOffset: 1, location: longLoc)
        let header = UpcomingDayHeaderView(full: "الخميس ٢٦ نوفمبر ٢٠٢٦", emphasizedRange: nil, width: 294, isFirst: true)
        let row = UpcomingEventMenuItemView(event: longEvent, dayLabel: "Tomorrow", timeText: "09:00", venueText: longLoc, namesCalendar: true, width: 294) { _ in }
        let scroller = UpcomingScrollMenuItemView(groups: [(header: header, rows: [row])], width: 294, viewportHeight: 58, minViewportHeight: 58)
        scroller.userInterfaceLayoutDirection = .rightToLeft
        scroller.layoutSubtreeIfNeeded()
        #expect(scroller.fittingSize.width <= 294.5)
        #expect(header.userInterfaceLayoutDirection == .rightToLeft && row.userInterfaceLayoutDirection == .rightToLeft)

        let now = date(calendar, 2026, 11, 20, 12)
        let hundredGroups = (1...7).map { offset in
            let count = offset == 7 ? 10 : 15
            return upcomingGroup(offset, title: "Day \(offset)", events: (0..<count).map { idx in
                makeEvent(title: "Up \(offset)-\(idx)", hour: 8 + (idx % 12), dayOffset: offset)
            })
        }
        let metrics = MenuHeightMetrics.measure()
        let elapsed = ContinuousClock().measure {
            let big = parts([], now: now, isUpcomingExpanded: true, upcomingDays: hundredGroups)!
            let built = big.scrollableUpcomingItems(maxBodyHeight: 260, metrics: metrics)
            #expect((built?.first?.view as? UpcomingScrollMenuItemView)?.rowViews.count == 100)
        }
        #expect(elapsed < .seconds(3))
    }

    @Test func inProgressAndParticipationBadgesAndJoinButtonBehaviors() throws {
        let joinURL = try #require(URL(string: "https://meet.example.com/room"))
        var joined: [URL] = []
        let nowRowEvent = makeEvent(title: "Standup", hour: 10, participation: .tentative, meetingURL: joinURL)
        let menu = items([nowRowEvent, makeEvent(title: "Review", hour: 15, participation: .pending)],
                         now: date(calendar, 2026, 11, 20, 10, 15), onJoinMeeting: { joined.append($0) })
        let nowRow = try #require(menu[1].view as? EventMenuItemView)
        #expect(nowRow.isShowingNowBadge && nowRow.renderedBadgeTitles == [String(localized: "Now")])
        #expect(nowRow.accessibilityLabel()?.contains(String(localized: "In progress")) == true)
        #expect(nowRow.joinButton?.accessibilityLabel() == String(localized: "Join meeting"))
        nowRow.joinClicked()
        #expect(joined == [joinURL])

        let pendingRow = try #require(menu[2].view as? EventMenuItemView)
        #expect(!pendingRow.isShowingNowBadge && pendingRow.renderedBadgeTitles == [String(localized: "Pending")] && pendingRow.joinButton == nil)

        for status in [ParticipationStatus.accepted, .tentative, .pending, .unknown] {
            let row = EventMenuItemView(event: makeEvent(participation: status), displayTitle: "Check", subtitleLines: ["12:00 – 13:00"],
                                        isInProgress: true, isPast: false, width: 294, onOpenEvent: { _ in }, onJoinMeeting: { _ in })
            #expect(row.renderedBadgeTitles == [String(localized: "Now")])
        }
        let tentativeRow = EventMenuItemView(event: makeEvent(participation: .tentative), displayTitle: "Check", subtitleLines: ["12:00 – 13:00"],
                                             isInProgress: false, isPast: false, width: 294, onOpenEvent: { _ in }, onJoinMeeting: { _ in })
        #expect(tentativeRow.renderedBadgeTitles == [String(localized: "Tentative")])
    }

    @Test func upcomingDisclosureCollapseExpandAndCalendarNameHeight() throws {
        let zoom = try #require(URL(string: "https://us02web.zoom.us/j/123456789"))
        let groups = [upcomingGroup(1, title: "Tomorrow Saturday 21 November", events: [
            makeEvent(title: "Tentative Sync", calendarTitle: "Work", hour: 9, dayOffset: 1, participation: .tentative, meetingURL: zoom),
            makeEvent(title: "Unnamed", calendarTitle: "", hour: 13, dayOffset: 1),
        ])]
        var revealed: [NSMenuItem] = []
        let collapsed = try #require(parts([], now: date(calendar, 2026, 11, 20, 12), isUpcomingExpanded: false, namesCalendar: true, upcomingDays: groups,
                                           onToggleUpcoming: { _, expanded, build in if expanded { revealed = build().allItems } }))
        let itemsCollapsed = collapsed.items(limit: 8)
        let disclosure = try #require(itemsCollapsed.last?.view as? MenuDisclosureItemView)
        #expect(!disclosure.isExpanded && disclosure.accessibilityLabel() == String(localized: "Upcoming") + DayAgendaLogic.upcomingDetail(count: 2))
        #expect(!itemsCollapsed.contains { $0.view is UpcomingEventMenuItemView })
        #expect(collapsed.items(limit: 8, includeUpcomingSection: false).allSatisfy { !$0.isSeparatorItem })

        _ = disclosure.accessibilityPerformPress()
        #expect(disclosure.isExpanded && revealed.count == 3)
        let upRows = revealed.compactMap { $0.view as? UpcomingEventMenuItemView }
        #expect(upRows[0].frame.height == 38 && upRows[0].renderedBadgeTitles == [String(localized: "Tentative")] && upRows[0].hasVideoIcon)
        #expect(upRows[1].frame.height == 28 && upRows[1].displayedCalendarTitle == nil)
        #expect(upRows[0].accessibilityLabel()?.contains("Work") == true)

        let noCalRows = items([], now: date(calendar, 2026, 11, 20, 12), namesCalendar: false, upcomingDays: groups)
            .compactMap { $0.view as? UpcomingEventMenuItemView }
        #expect(noCalRows.allSatisfy { $0.frame.height == 28 && $0.displayedCalendarTitle == nil })
    }

    @Test func menuStatesCapsOverflowSubmenusAndPartsRebuildParity() throws {
        let now = date(calendar, 2026, 11, 20, 12)
        // Empty, all-ended, and capped day states
        #expect(items([], now: now).map(\.title).dropFirst() == [String(localized: "No events")])
        #expect(items([makeEvent(hour: 9)], now: now)[2].title == String(localized: "No more events today"))
        let cappedEnded = items((0..<5).map { makeEvent("c\($0)", hour: 9) }, now: now, cap: 2)
        #expect(cappedEnded.count == 3 && cappedEnded[2].title == CalendarApp.appleCalendar.moreEventsTitle(3))

        // Overflow submenu + beyond-cap calendar link
        let total = EventLayout.maxEventsPerDay + 3
        let bigBuilt = try #require(parts((0..<total).map { makeEvent("b\($0)", title: "Sync \($0)", hour: 15, location: "Room \($0)") },
                                          now: date(calendar, 2026, 11, 20, 7), namesCalendar: true))
        let bigMenu = bigBuilt.items(limit: DayEventMenuItems.maxShownEvents)
        let more = try #require(bigMenu.last)
        let expectedOverflow = EventLayout.maxEventsPerDay - DayEventMenuItems.maxShownEvents
        #expect(more.title == DayAgendaLogic.moreLabel(count: expectedOverflow + 3))
        let sub = try #require(more.submenu)
        sub.delegate?.menuNeedsUpdate?(sub)
        #expect(sub.items.count == expectedOverflow + 2 && sub.items[expectedOverflow].isSeparatorItem)
        #expect(sub.items.last?.title == CalendarApp.appleCalendar.moreEventsTitle(3))
        #expect(sub.items.first?.image?.accessibilityDescription == "Work" && sub.items.first?.subtitle?.contains("Work") == true)

        // Rebuild parity across limits
        func shape(_ rows: [NSMenuItem]) -> [String] {
            rows.map { "\($0.title)|\($0.hasSubmenu)|\(($0.representedObject as? CalendarEvent)?.title ?? "")" }
        }
        let mixed = [makeEvent(hour: 9)] + (11..<22).map { makeEvent(title: "E\($0)", hour: $0) }
        let parityParts = try #require(parts(mixed, now: date(calendar, 2026, 11, 20, 10)))
        for limit in 0...DayEventMenuItems.maxShownEvents {
            #expect(shape(parityParts.items(limit: limit)) == shape(items(mixed, now: date(calendar, 2026, 11, 20, 10), limit: limit)))
        }
    }

    @Test func hostileTitlesLocationsVoiceOverAndOverflowSanitizeAndTruncateCleanly() throws {
        let now = date(calendar, 2026, 11, 20, 7)
        let twelve = (0..<12).compactMap { index -> CalendarEvent? in
            let start = date(calendar, 2026, 11, 20, 8 + index)
            let record = EventRecord(
                calendarItemIdentifier: "ev-\(index)",
                title: index == 0 ? nil : "Event\u{202E} \(index)\nLine\u{0007}",
                location: index == 1 ? "Hall\u{2066}\nRoom" : nil,
                start: start, end: start.addingTimeInterval(1800),
                isAllDay: false, isCanceled: false, isDeclinedByCurrentUser: false
            )
            return CalendarEvent(record, calendarID: "cal", calendarTitle: DisplayText.line("Work\u{202D}\nCal"), color: blue)
        }
        let built = items(twelve, now: now, namesCalendar: true)
        let sub = try #require(built.last?.submenu)
        sub.delegate?.menuNeedsUpdate?(sub)
        let reordering = Set((0x202A...0x202E).map { Unicode.Scalar($0)! } + (0x2066...0x2069).map { Unicode.Scalar($0)! })
        for item in built + sub.items {
            let texts = [item.title, item.subtitle ?? "", item.view?.accessibilityLabel() ?? ""]
                + ((item.view as? EventMenuItemView).map { [$0.displayTitle] + $0.subtitleLines } ?? [])
            #expect(!texts.contains { $0.unicodeScalars.contains { reordering.contains($0) || ($0 != "\n" && $0.properties.generalCategory == .control) } })
            #expect(!item.title.contains("\n") && item.toolTip == nil && item.view?.toolTip == nil)
        }

        // Location gets its own subtitle line; long title truncates in submenu; 100 hostile titles stay fast.
        let locMenu = items([makeEvent(title: "Swim", hour: 15, location: "Pool"), makeEvent(hour: 17)], now: now)
        let firstView = try #require(locMenu[1].view as? EventMenuItemView)
        #expect(firstView.subtitleLines.last == "Pool" && firstView.frame.height > (locMenu[2].view as? EventMenuItemView)?.frame.height ?? 999)

        let long = String(repeating: "Quarterly planning ", count: 10)
        let clipped = items([makeEvent(title: DisplayText.line(long), hour: 15), makeEvent(title: DisplayText.line(long), hour: 16)], now: now, limit: 1)
        let clipSub = try #require(clipped.last?.submenu)
        clipSub.delegate?.menuNeedsUpdate?(clipSub)
        #expect(clipSub.items.first?.title.hasSuffix("…") == true)

        let zalgo = DisplayText.line(String(repeating: "Z" + String(repeating: "\u{0336}", count: 40), count: 300))
        let elapsed = ContinuousClock().measure { _ = items((0..<100).map { _ in makeEvent(title: zalgo, hour: 15) }, now: now) }
        #expect(elapsed < .seconds(3))
    }

    @Test func partsClosuresDoNotStronglyRetainTargetAndScreenFittingOrdersSections() throws {
        final class WeakTargetRef { weak var value: Target?; init(_ v: Target) { value = v } }
        func buildRetainingNothing() -> (DayEventMenuItems.Parts, WeakTargetRef) {
            let target = Target()
            let day = date(calendar, 2026, 11, 20)
            var de = DayEvents()
            ([makeEvent(hour: 9)] + (12..<22).map { makeEvent(hour: $0) }).forEach { de.append($0, cap: EventLayout.maxEventsPerDay) }
            let sel = DaySelection(day: day, today: day, now: date(calendar, 2026, 11, 20, 11), calendar: calendar, events: de,
                                   width: 296, upcomingDays: [upcomingGroup(1, title: "Tomorrow", events: [makeEvent(hour: 9, dayOffset: 1)])])
            let built = DayEventMenuItems.parts(
                for: sel, isUpcomingExpanded: false, fitter: TextFitter(menuWidth: 296), bars: BarImages(),
                calendarApp: .appleCalendar, target: target, openEvent: #selector(Target.open(_:)), openCalendar: #selector(Target.open(_:)),
                onToggleEarlier: { _, _, b in _ = b().allItems }, onToggleUpcoming: { _, _, b in _ = b().allItems }
            )!
            return (built, WeakTargetRef(target))
        }
        let (retained, ref) = buildRetainingNothing()
        #expect(ref.value == nil)
        _ = (retained.earlierDisclosure.first?.view as? MenuDisclosureItemView)?.accessibilityPerformPress()
        _ = (retained.upcomingDisclosure?.view as? MenuDisclosureItemView)?.accessibilityPerformPress()
        retained.trailing(2).first?.submenu?.delegate?.menuNeedsUpdate?(retained.trailing(2).first!.submenu!)
        _ = retained.scrollableUpcomingItems(maxBodyHeight: 120, metrics: .measure())
        #expect(ref.value == nil)

        // Order & screen fitting
        let now = date(calendar, 2026, 11, 20, 12)
        let built = try #require(parts([makeEvent(hour: 9), makeEvent(title: "E1", hour: 13), makeEvent(title: "E2", hour: 14), makeEvent(title: "E3", hour: 15)],
                                       now: now, upcomingDays: [upcomingGroup(1, title: "Tomorrow", events: [makeEvent(title: "M", hour: 10, dayOffset: 1)])]))
        let trimmed = built.items(limit: 2, maxUpcomingRows: 0, includeUpcomingSection: false)
        #expect(trimmed.count == 5 && trimmed[1] === built.earlierDisclosure[0] && trimmed[4].title == DayAgendaLogic.moreLabel(count: 1))
        #expect(built.items(limit: 0, maxUpcomingRows: 0, includeUpcomingSection: false)[2].title == DayAgendaLogic.moreLabel(count: 3))
    }

    @Test func upcomingNarrowWidthBadgeOmissionUntrustedLinksAndAttributes() throws {
        let zoom = try #require(URL(string: "https://us02web.zoom.us/j/81234567890"))
        let accepted = makeEvent(title: "Sprint", hour: 9, dayOffset: 1, location: "Room 4.02", meetingURL: zoom)
        let narrow = UpcomingEventMenuItemView(event: accepted, dayLabel: "Sat", timeText: "09:30", venueText: "Room 4.02", namesCalendar: false, width: 210) { _ in }
        narrow.layoutSubtreeIfNeeded()
        #expect(narrow.hasVideoIcon && !narrow.hasSeparatorTick && narrow.venueLabelFrameInSelf == nil)

        // At 210 pt with long time text, status pill omits visually while staying in VoiceOver.
        let tentEvent = makeEvent(title: "Meeting", hour: 12, dayOffset: 1, location: "Atrium", participation: .tentative, meetingURL: zoom)
        let narrowNormal = UpcomingEventMenuItemView(event: tentEvent, dayLabel: "Sat", timeText: "09:30", venueText: "Atrium", namesCalendar: false, width: 210) { _ in }
        #expect(narrowNormal.renderedBadgeTitles == [String(localized: "Tentative")])
        let narrowLong = UpcomingEventMenuItemView(event: tentEvent, dayLabel: "Sat", timeText: "Until 11:45 PM", venueText: "Atrium", namesCalendar: false, width: 210) { _ in }
        narrowLong.layoutSubtreeIfNeeded()
        #expect(narrowLong.renderedBadgeTitles.isEmpty && narrowLong.hasVideoIcon && narrowLong.statusBadgeTitle == String(localized: "Tentative"))
        #expect(narrowLong.accessibilityLabel()?.contains(String(localized: "Tentative")) == true && narrowLong.titleLabelFrameInSelf.width >= 40)

        // Untrusted http:// suppressed; duplicate "Zoom" venue suppressed while keeping video.fill.
        let untrusted = try #require(CalendarEvent(
            EventRecord(calendarItemIdentifier: "u", title: "Phish", location: "http://zoom.us/j/123",
                        start: date(calendar, 2026, 11, 21, 14), end: date(calendar, 2026, 11, 21, 15),
                        isAllDay: false, isCanceled: false, isDeclinedByCurrentUser: false),
            calendarID: "c", calendarTitle: "Work", color: blue
        ))
        let untrustedRow = UpcomingEventMenuItemView(event: untrusted, dayLabel: "Sat", timeText: "14:00", venueText: DayAgendaLogic.upcomingVenueText(for: untrusted), namesCalendar: false, width: 294) { _ in }
        #expect(!untrustedRow.hasVideoIcon && untrustedRow.venueText == nil)
        let zoomTitle = makeEvent(title: "Zoom", hour: 16, dayOffset: 1, meetingURL: zoom)
        let zoomRow = UpcomingEventMenuItemView(event: zoomTitle, dayLabel: "Sat", timeText: "16:00", venueText: DayAgendaLogic.upcomingVenueText(for: zoomTitle), namesCalendar: false, width: 294) { _ in }
        #expect(zoomRow.hasVideoIcon && !zoomRow.hasSeparatorTick && zoomRow.venueText == nil)

        // Two-tone UpcomingDayHeaderView attributes & kern
        let header = UpcomingDayHeaderView(full: "Tomorrow 21 Nov", emphasizedRange: "Tomorrow 21 Nov".range(of: "Tomorrow"), width: 294, isFirst: true)
        let attr = header.displayedAttributedString
        #expect(attr.attribute(.kern, at: "Tomorrow".count, effectiveRange: nil) as? CGFloat == 0.75)
        let comma = UpcomingDayHeaderView(full: "Sunday, Nov 22", emphasizedRange: "Sunday, Nov 22".range(of: "Sunday"), width: 294, isFirst: false)
        #expect(header.frame.height == 20 && comma.frame.height == 24)
        #expect(comma.displayedAttributedString.attribute(.kern, at: "Sunday".count, effectiveRange: nil) == nil)
    }

    @Test func widthClampingWith200CharTextAndRTLLayoutAndVoiceOverActions() throws {
        let longTitle = String(repeating: "QuarterlyArchitectureAlignmentSyncWithoutSpaces_", count: 5)
        let longLoc = String(repeating: "BuildingFortyTwoNorthWingConferenceRoomAlpha_", count: 5)
        let longCal = String(repeating: "EnterpriseEngineeringProductRoadmapCalendar_", count: 5)
        let joinURL = try #require(URL(string: "https://meet.google.com/abc-defg-hij"))
        let longEvent = makeEvent(title: longTitle, calendarTitle: longCal, hour: 9, dayOffset: 1, location: longLoc, participation: .tentative, meetingURL: joinURL)

        for width in [CGFloat(210), CGFloat(294), CGFloat(316)] {
            let views: [NSView] = [
                MenuDayHeaderView(full: longTitle, emphasizedRange: nil, width: width),
                UpcomingDayHeaderView(full: longTitle, emphasizedRange: nil, width: width, isFirst: true),
                MenuDisclosureItemView(title: longTitle, detailWhenCollapsed: " · 99", style: .section, width: width) { _ in },
                EventMenuItemView(event: longEvent, displayTitle: longTitle, subtitleLines: ["09:30 · \(longCal)", longLoc],
                                  isInProgress: true, isPast: false, namesCalendar: true, width: width, onOpenEvent: { _ in }, onJoinMeeting: { _ in }),
                UpcomingEventMenuItemView(event: longEvent, dayLabel: "Sat", timeText: "09:30", venueText: longLoc, namesCalendar: true, width: width) { _ in },
            ]
            for view in views {
                view.layoutSubtreeIfNeeded()
                #expect(view.fittingSize.width <= width + 0.5)
                #expect(abs(view.frame.width - width) <= 0.5)
            }
        }

        // RTL header & upcoming row ordering
        let rtlHeader = UpcomingDayHeaderView(full: "الخميس ٢٦ نوفمبر ٢٠٢٦", emphasizedRange: "الخميس ٢٦ نوفمبر ٢٠٢٦".range(of: "الخميس"), width: 294, isFirst: true)
        rtlHeader.userInterfaceLayoutDirection = .rightToLeft
        rtlHeader.layoutSubtreeIfNeeded()
        #expect(rtlHeader.labelFrameInSelf.minX > rtlHeader.ruleFrameInSelf.maxX && rtlHeader.fittingSize.width <= 294.5)

        let rtlEvent = makeEvent(title: "Meeting", hour: 14, dayOffset: 1, location: "Atrium")
        let rtlRow = UpcomingEventMenuItemView(event: rtlEvent, dayLabel: "السبت", timeText: "14:00", venueText: "Atrium", namesCalendar: false, width: 294) { _ in }
        rtlRow.userInterfaceLayoutDirection = .rightToLeft
        rtlRow.layoutSubtreeIfNeeded()
        let rtlTick = try #require(rtlRow.separatorTickFrameInSelf)
        let rtlVenue = try #require(rtlRow.venueLabelFrameInSelf)
        #expect(rtlRow.colorBarFrame.maxX > 274 && rtlRow.timeLabelFrameInSelf.maxX < rtlTick.minX && rtlTick.maxX < rtlVenue.minX && rtlVenue.maxX < rtlRow.titleLabelFrameInSelf.minX)

        // VoiceOver custom actions + menu highlight reset
        var joined: [URL] = []
        let rowItems = items([makeEvent(title: "Standup", hour: 10, meetingURL: joinURL)], now: date(calendar, 2026, 11, 20, 10, 15),
                             namesCalendar: true, onJoinMeeting: { joined.append($0) })
        let joinRow = try #require(rowItems[1].view as? EventMenuItemView)
        let actions = try #require(joinRow.accessibilityCustomActions())
        #expect(actions.count == 1 && actions[0].handler?() == true && joined == [joinURL])
        #expect(joinRow.accessibilityLabel()?.components(separatedBy: "Work").count == 2)
        joinRow.setMenuHighlighted(true)
        #expect(joinRow.showsHighlight)
        joinRow.viewDidHide()
        #expect(!joinRow.showsHighlight)
    }

    @Test func mouseDragCancelAndClickRoutingAcrossDisclosureTodayAndUpcomingRows() throws {
        func send(_ type: NSEvent.EventType, at point: CGPoint, in view: NSView, window: NSWindow) throws {
            let ev = try #require(NSEvent.mouseEvent(
                with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
            ))
            switch type {
            case .leftMouseDown: view.mouseDown(with: ev)
            case .leftMouseDragged: view.mouseDragged(with: ev)
            case .leftMouseUp: view.mouseUp(with: ev)
            default: break
            }
        }
        func makeWindow(_ view: NSView) -> NSWindow {
            _ = NSApplication.shared
            let w = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 294, height: max(view.frame.height, 40)),
                             styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = view
            view.layoutSubtreeIfNeeded()
            return w
        }

        // Disclosure drag-cancel + chevron flip
        var toggles: [Bool] = []
        let disclosure = MenuDisclosureItemView(title: "2 earlier events", style: .subordinate, width: 294) { toggles.append($0) }
        disclosure.frame = NSRect(origin: .zero, size: disclosure.intrinsicContentSize)
        let dw = makeWindow(disclosure); defer { dw.close() }
        let initialChevron = try #require(disclosure.chevronImage?.tiffRepresentation)
        let dIn = CGPoint(x: disclosure.bounds.midX, y: disclosure.bounds.midY)
        let out = CGPoint(x: -20, y: -20)
        try send(.leftMouseDown, at: dIn, in: disclosure, window: dw)
        try send(.leftMouseDragged, at: out, in: disclosure, window: dw)
        try send(.leftMouseUp, at: out, in: disclosure, window: dw)
        #expect(toggles.isEmpty && !disclosure.isExpanded)
        try send(.leftMouseDown, at: dIn, in: disclosure, window: dw)
        try send(.leftMouseUp, at: dIn, in: disclosure, window: dw)
        #expect(disclosure.isExpanded && disclosure.chevronImage?.tiffRepresentation != initialChevron)

        // Today EventMenuItemView: Join button excluded from row press; drag into Join cancels row open.
        let joinURL = try #require(URL(string: "https://zoom.us/j/81234567890"))
        var opened: [CalendarEvent] = [], joined: [URL] = []
        let row = EventMenuItemView(event: makeEvent(hour: 12, meetingURL: joinURL), displayTitle: "Sync", subtitleLines: ["12:00 – 13:00"],
                                    isInProgress: true, width: 294, onOpenEvent: { opened.append($0) }, onJoinMeeting: { joined.append($0) })
        row.frame = NSRect(origin: .zero, size: row.intrinsicContentSize)
        let rw = makeWindow(row); defer { rw.close() }
        let joinBtn = try #require(row.joinButton)
        let joinCenter = CGPoint(x: joinBtn.frame.midX, y: joinBtn.frame.midY)
        let bodyPoint = CGPoint(x: 36, y: row.bounds.midY)
        try send(.leftMouseDown, at: bodyPoint, in: row, window: rw)
        try send(.leftMouseDragged, at: joinCenter, in: row, window: rw)
        try send(.leftMouseUp, at: joinCenter, in: row, window: rw)
        #expect(!row.isPressed && opened.isEmpty)
        joinBtn.performClick(nil)
        try send(.leftMouseDown, at: bodyPoint, in: row, window: rw)
        try send(.leftMouseUp, at: bodyPoint, in: row, window: rw)
        #expect(joined == [joinURL] && opened.count == 1)

        // UpcomingEventMenuItemView: drag outside cancels, click & press activate, opener enforces allowlist.
        var upOpened: [CalendarEvent] = []
        let upRow = UpcomingEventMenuItemView(event: makeEvent(dayOffset: 1, location: "Atrium", participation: .tentative, meetingURL: joinURL),
                                              dayLabel: "Tomorrow", timeText: "14:00", spokenTimeText: "14:00 – 15:00",
                                              venueText: "Atrium", namesCalendar: false, width: 294) { upOpened.append($0) }
        upRow.frame = NSRect(origin: .zero, size: upRow.intrinsicContentSize)
        let uw = makeWindow(upRow); defer { uw.close() }
        let uIn = CGPoint(x: upRow.bounds.midX, y: upRow.bounds.midY)
        try send(.leftMouseDown, at: uIn, in: upRow, window: uw)
        try send(.leftMouseDragged, at: out, in: upRow, window: uw)
        try send(.leftMouseUp, at: out, in: upRow, window: uw)
        #expect(upOpened.isEmpty)
        try send(.leftMouseDown, at: uIn, in: upRow, window: uw)
        try send(.leftMouseUp, at: uIn, in: upRow, window: uw)
        #expect(upOpened.count == 1 && upRow.accessibilityPerformPress() && upOpened.count == 2)
        let spoofed = try #require(URL(string: "https://zoom.us.evil.com/j/123"))
        #expect(!MeetingLinkOpener.open(spoofed) { _, done in Issue.record("Unexpected open"); done(nil) })
    }

    @Test func barImagesAndLazySubmenuCacheAndPopulateOnce() throws {
        let bars = BarImages()
        let first = bars.image(blue, subtitleLines: 2, description: "Work")
        #expect(first.size == NSSize(width: 3, height: 40))
        #expect(bars.image(blue, subtitleLines: 1, description: "Work").size == NSSize(width: 3, height: 26))
        #expect(first.accessibilityDescription == "Work")
        #expect(first === bars.image(blue, subtitleLines: 2, description: "Work"))

        var buildCount = 0
        let item = LazySubmenu.item(title: "2 more events") {
            buildCount += 1
            return [NSMenuItem(title: "Design Sync", action: nil, keyEquivalent: ""), NSMenuItem(title: "Retrospective", action: nil, keyEquivalent: "")]
        }
        let submenu = try #require(item.submenu)
        let delegate = try #require(submenu.delegate)
        #expect(buildCount == 0 && !submenu.autoenablesItems)
        delegate.menuNeedsUpdate?(submenu)
        delegate.menuNeedsUpdate?(submenu)
        #expect(buildCount == 1 && submenu.items.map(\.title) == ["Design Sync", "Retrospective"])
    }
}
