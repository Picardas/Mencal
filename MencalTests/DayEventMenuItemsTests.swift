import AppKit
import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct DayEventMenuItemsTests {
    let calendar = gregorian("Europe/London")

    private final class Target: NSObject {
        @objc func open(_ sender: Any?) {}
    }

    private func items(
        _ events: [CalendarEvent],
        now: Date,
        limit: Int = DayEventMenuItems.maxShownEvents,
        isUpcomingExpanded: Bool = true,
        namesCalendar: Bool = false,
        upcomingDays: [AgendaRange.UpcomingDayGroup] = [],
        onOpenEvent: ((CalendarEvent) -> Void)? = nil,
        onJoinMeeting: ((URL) -> Void)? = nil,
        onToggleEarlier: ((NSMenuItem, Bool, @escaping () -> DayEventMenuItems.DisclosureRows) -> Void)? = nil,
        onToggleUpcoming: ((NSMenuItem, Bool, @escaping () -> DayEventMenuItems.DisclosureRows) -> Void)? = nil
    ) -> [NSMenuItem] {
        let day = calendar.startOfDay(for: now)
        var dayEvents = DayEvents()
        for event in events { dayEvents.append(event, cap: EventLayout.maxEventsPerDay) }
        let selection = DaySelection(
            day: day,
            today: day,
            now: now,
            calendar: calendar,
            events: dayEvents,
            width: 296,
            upcomingDays: upcomingDays
        )
        return DayEventMenuItems.items(
            for: selection,
            limit: limit,
            isUpcomingExpanded: isUpcomingExpanded,
            namesCalendar: namesCalendar,
            fitter: TextFitter(menuWidth: 296),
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

    private func meeting(_ hour: Int, title: String = "Meeting") -> CalendarEvent {
        event(date(calendar, 2026, 11, 20, hour), date(calendar, 2026, 11, 20, hour + 1), title: title)
    }

    @Test func finishedEventsUseWiFiStyleInlineDisclosure() throws {
        var toggledStates: [Bool] = []
        var revealedPast: [NSMenuItem] = []
        let menu = items(
            [meeting(9, title: "Morning Sync"), meeting(14, title: "Afternoon")],
            now: date(calendar, 2026, 11, 20, 12),
            onToggleEarlier: { _, expanded, build in
                toggledStates.append(expanded)
                if expanded, revealedPast.isEmpty {
                    revealedPast = build().allItems
                }
            }
        )
        // Order: header, inline "1 earlier events" disclosure, upcoming 14:00 row
        #expect(menu.count == 3)
        #expect(MenuDisclosureItemView.Style.subordinate.leadingInset == 14)
        let disclosureItem = menu[1]
        #expect(!disclosureItem.hasSubmenu)
        let disclosureView = try #require(disclosureItem.view as? MenuDisclosureItemView)
        #expect(disclosureView.accessibilityRole() == .button)
        #expect(disclosureView.accessibilityLabel() == String(localized: "\(1) earlier events"))
        #expect(!disclosureView.isExpanded)
        #expect(disclosureView.accessibilityValue() as? String == String(localized: "Collapsed"))

        let upcomingView = try #require(menu[2].view as? EventMenuItemView)
        #expect(!upcomingView.isPast)
        #expect((menu[2].representedObject as? CalendarEvent)?.start == date(calendar, 2026, 11, 20, 14))

        #expect(disclosureView.accessibilityPerformPress())
        #expect(disclosureView.isExpanded)
        #expect(disclosureView.accessibilityValue() as? String == String(localized: "Expanded"))
        #expect(toggledStates == [true])
        #expect((revealedPast.first?.representedObject as? CalendarEvent)?.title == "Morning Sync")
        let pastView = try #require(revealedPast.first?.view as? EventMenuItemView)
        #expect(pastView.isPast)
    }

    @Test func expandingEarlierWithLittleRoomShowsTheMostRecentRowsBelowAMoreEarlierSubmenu() throws {
        var earlierRows: DayEventMenuItems.DisclosureRows?
        let menu = items(
            (8..<14).map { meeting($0, title: "Past \($0)") } + [meeting(16, title: "Later")],
            now: date(calendar, 2026, 11, 20, 15),
            onToggleEarlier: { _, expanded, build in
                if expanded { earlierRows = build() }
            }
        )
        let disclosure = try #require(menu[1].view as? MenuDisclosureItemView)
        _ = disclosure.accessibilityPerformPress()
        let rows = try #require(earlierRows)
        #expect(rows.count == 6)

        let fitted = rows.items(2)
        #expect(fitted.count == 3)
        let overflow = try #require(fitted.first?.submenu)
        #expect(fitted[0].title == DayAgendaLogic.moreEarlierLabel(count: 4))
        #expect(fitted.dropFirst().map { ($0.representedObject as? CalendarEvent)?.title } == ["Past 12", "Past 13"])
        #expect(fitted.dropFirst().allSatisfy { ($0.view as? EventMenuItemView)?.isPast == true })

        overflow.delegate?.menuNeedsUpdate?(overflow)
        #expect(overflow.items.map(\.title) == ["Past 8", "Past 9", "Past 10", "Past 11"])

        let all = rows.allItems
        #expect(all.count == 6)
        #expect(!all.contains { $0.hasSubmenu })
        #expect((all.first?.representedObject as? CalendarEvent)?.title == "Past 8")
        #expect(rows.items(0).count == 1)
        #expect(rows.items(0).first?.title == DayAgendaLogic.moreEarlierLabel(count: 6))
    }

    @Test func upcomingRowsForALimitInsertHeadersOnlyForVisibleGroups() throws {
        let saturday = date(calendar, 2026, 11, 21)
        let sunday = date(calendar, 2026, 11, 22)
        let monday = date(calendar, 2026, 11, 23)
        let groups = [
            AgendaRange.UpcomingDayGroup(day: saturday, title: "Tomorrow", events: [
                event(date(calendar, 2026, 11, 21, 9), date(calendar, 2026, 11, 21, 10), title: "Sat 1"),
                event(date(calendar, 2026, 11, 21, 11), date(calendar, 2026, 11, 21, 12), title: "Sat 2"),
            ]),
            AgendaRange.UpcomingDayGroup(day: sunday, title: "Sunday", events: [
                event(date(calendar, 2026, 11, 22, 9), date(calendar, 2026, 11, 22, 10), title: "Sun 1"),
                event(date(calendar, 2026, 11, 22, 11), date(calendar, 2026, 11, 22, 12), title: "Sun 2"),
            ]),
            AgendaRange.UpcomingDayGroup(day: monday, title: "Monday", events: [
                event(date(calendar, 2026, 11, 23, 9), date(calendar, 2026, 11, 23, 10), title: "Mon 1"),
            ]),
        ]
        var upcomingRows: DayEventMenuItems.DisclosureRows?
        let menu = items(
            [],
            now: date(calendar, 2026, 11, 20, 12),
            isUpcomingExpanded: false,
            upcomingDays: groups,
            onToggleUpcoming: { _, expanded, build in
                if expanded { upcomingRows = build() }
            }
        )
        let disclosure = try #require(menu.last?.view as? MenuDisclosureItemView)
        _ = disclosure.accessibilityPerformPress()
        let rows = try #require(upcomingRows)
        #expect(rows.count == 5)
        // 5 event rows + 3 day headers across 3 groups.
        #expect(rows.allItems.count == 8)
        let allHeaders = rows.allItems.compactMap { $0.view as? UpcomingDayHeaderView }
        #expect(allHeaders.count == 3)
        #expect(allHeaders[0].frame.height == 20)
        #expect(allHeaders[1].frame.height == 24)
        #expect(allHeaders[2].frame.height == 24)

        #expect(rows.items(0).isEmpty)
        let one = rows.items(1)
        #expect(one.count == 2)
        #expect(one[0].view is UpcomingDayHeaderView)
        #expect(one.compactMap { ($0.representedObject as? CalendarEvent)?.title } == ["Sat 1"])

        let two = rows.items(2)
        #expect(two.count == 3)
        #expect(two.filter { $0.view is UpcomingDayHeaderView }.count == 1)
        #expect(two.compactMap { ($0.representedObject as? CalendarEvent)?.title } == ["Sat 1", "Sat 2"])

        let three = rows.items(3)
        #expect(three.map { $0.view is UpcomingDayHeaderView } == [true, false, false, true, false])
        #expect(three.compactMap { ($0.representedObject as? CalendarEvent)?.title } == ["Sat 1", "Sat 2", "Sun 1"])

        // Leading empty group must never emit an orphan header in visibleUpcomingItems.
        let leadingEmpty = [
            DayEventMenuItems.UpcomingGroup(
                header: {
                    let h = NSMenuItem(title: "", action: nil, keyEquivalent: "")
                    h.isEnabled = false
                    h.view = UpcomingDayHeaderView(full: "Empty", emphasizedRange: nil, width: 296, isFirst: true)
                    return h
                }(),
                rows: []
            ),
            DayEventMenuItems.UpcomingGroup(
                header: {
                    let h = NSMenuItem(title: "", action: nil, keyEquivalent: "")
                    h.isEnabled = false
                    h.view = UpcomingDayHeaderView(full: "Sunday 22 Nov", emphasizedRange: nil, width: 296, isFirst: false)
                    return h
                }(),
                rows: [NSMenuItem(title: "Row", action: nil, keyEquivalent: "")]
            ),
        ]
        let visibleAfterEmpty = DayEventMenuItems.visibleUpcomingItems(leadingEmpty)
        #expect(visibleAfterEmpty.count == 2)
        #expect((visibleAfterEmpty[0].view as? UpcomingDayHeaderView)?.displayedText == "Sunday 22 Nov")
        #expect(visibleAfterEmpty[1].title == "Row")

        // When [emptyGroup, nonEmptyGroup] is built through parts(for:), the first non-empty group's header gets isFirst == true (20 pt).
        let emptyGroup = AgendaRange.UpcomingDayGroup(day: saturday, title: "Tomorrow", events: [])
        let nonEmptyGroup = AgendaRange.UpcomingDayGroup(
            day: sunday,
            title: "Sunday 22 November",
            events: [event(date(calendar, 2026, 11, 22, 10), date(calendar, 2026, 11, 22, 11), title: "Sun Event")]
        )
        let mixedSelection = DaySelection(
            day: date(calendar, 2026, 11, 20),
            today: date(calendar, 2026, 11, 20),
            now: date(calendar, 2026, 11, 20, 12),
            calendar: calendar,
            events: DayEvents(),
            width: 296,
            upcomingDays: [emptyGroup, nonEmptyGroup]
        )
        let mixedParts = try #require(DayEventMenuItems.parts(
            for: mixedSelection,
            fitter: TextFitter(menuWidth: 296),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: Target(),
            openEvent: #selector(Target.open(_:)),
            openCalendar: #selector(Target.open(_:))
        ))
        #expect(mixedParts.upcomingGroups.count == 1)
        let firstNonEmptyHeader = try #require(mixedParts.upcomingGroups[0].header.view as? UpcomingDayHeaderView)
        #expect(firstNonEmptyHeader.frame.height == 20)

        // All-empty UpcomingDayGroup list allocates neither upcomingSeparator nor upcomingDisclosure.
        let emptySelection = DaySelection(
            day: date(calendar, 2026, 11, 20),
            today: date(calendar, 2026, 11, 20),
            now: date(calendar, 2026, 11, 20, 12),
            calendar: calendar,
            events: DayEvents(),
            width: 296,
            upcomingDays: [emptyGroup]
        )
        let emptyParts = try #require(DayEventMenuItems.parts(
            for: emptySelection,
            fitter: TextFitter(menuWidth: 296),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: Target(),
            openEvent: #selector(Target.open(_:)),
            openCalendar: #selector(Target.open(_:))
        ))
        #expect(emptyParts.upcomingSeparator == nil)
        #expect(emptyParts.upcomingDisclosure == nil)
    }

    @Test func anEventEndingNowIsEarlier() {
        let menu = items([meeting(9)], now: date(calendar, 2026, 11, 20, 10))
        #expect(menu[1].view is MenuDisclosureItemView)
        #expect(menu[2].title == String(localized: "No more events today"))
    }

    @Test func inProgressEventShowsNowBadgeTentativeShowsBadgeAndJoinOpensMeetingURL() throws {
        let joinURL = try #require(URL(string: "https://meet.example.com/room"))
        let base = meeting(10, title: "Standup")
        let inProgressWithLink = CalendarEvent(
            calendarItemIdentifier: "now",
            calendarID: "cal",
            calendarTitle: "Work",
            title: "Standup",
            start: base.start,
            end: base.end,
            isAllDay: false,
            location: nil,
            color: base.color,
            participation: .tentative,
            meetingURL: joinURL
        )
        let pendingLater = CalendarEvent(
            calendarItemIdentifier: "later",
            calendarID: "cal",
            calendarTitle: "Work",
            title: "Review",
            start: date(calendar, 2026, 11, 20, 15),
            end: date(calendar, 2026, 11, 20, 16),
            isAllDay: false,
            location: nil,
            color: base.color,
            participation: .pending,
            meetingURL: nil
        )
        var joinedURLs: [URL] = []
        let menu = items(
            [inProgressWithLink, pendingLater],
            now: date(calendar, 2026, 11, 20, 10, 15),
            onJoinMeeting: { joinedURLs.append($0) }
        )

        let nowRow = try #require(menu[1].view as? EventMenuItemView)
        #expect(nowRow.isShowingNowBadge)
        #expect(nowRow.accessibilityLabel()?.contains(String(localized: "In progress")) == true)
        let joinButton = try #require(nowRow.joinButton)
        #expect(joinButton.title == String(localized: "Join"))
        #expect(joinButton.accessibilityLabel() == String(localized: "Join meeting"))
        nowRow.joinClicked()
        #expect(joinedURLs == [joinURL])

        let pendingRow = try #require(menu[2].view as? EventMenuItemView)
        #expect(!pendingRow.isShowingNowBadge)
        #expect(pendingRow.statusBadgeTitle == String(localized: "Pending"))
        #expect(pendingRow.joinButton == nil)
    }

    @Test func upcomingDaysUseConcept3HeadersAndThisWeekDetail() throws {
        let tomorrow = date(calendar, 2026, 11, 21)
        let joinURL = try #require(URL(string: "https://meet.google.com/abc-defg-hij"))
        let base = event(date(calendar, 2026, 11, 21, 9), date(calendar, 2026, 11, 21, 10), title: "Tomorrow Sync")
        let tomorrowMeeting = CalendarEvent(
            calendarItemIdentifier: base.calendarItemIdentifier,
            calendarID: base.calendarID,
            calendarTitle: base.calendarTitle,
            title: "Tomorrow Sync",
            start: base.start,
            end: base.end,
            isAllDay: false,
            location: nil,
            color: base.color,
            participation: .unknown,
            meetingURL: joinURL
        )
        let group = AgendaRange.UpcomingDayGroup(
            day: tomorrow,
            title: "Tomorrow Saturday 21 November",
            events: [tomorrowMeeting]
        )
        let selection = DaySelection(
            day: date(calendar, 2026, 11, 20),
            today: date(calendar, 2026, 11, 20),
            now: date(calendar, 2026, 11, 20, 12),
            calendar: calendar,
            events: DayEvents(),
            width: 296,
            upcomingDays: [group]
        )

        var toggledStates: [Bool] = []
        var revealedUpcoming: [NSMenuItem] = []
        let collapsedParts = try #require(DayEventMenuItems.parts(
            for: selection,
            isUpcomingExpanded: false,
            namesCalendar: false,
            fitter: TextFitter(menuWidth: 296),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: Target(),
            openEvent: #selector(Target.open(_:)),
            openCalendar: #selector(Target.open(_:)),
            onToggleUpcoming: { _, expanded, build in
                toggledStates.append(expanded)
                if expanded { revealedUpcoming = build().allItems }
            }
        ))
        let collapsedItems = collapsedParts.items(limit: 8)
        #expect(collapsedItems[0].view is MenuDayHeaderView)
        #expect(collapsedItems.contains { $0.isSeparatorItem })
        let disclosure = try #require(collapsedItems.last?.view as? MenuDisclosureItemView)
        #expect(disclosure.frame.height == 26)
        #expect(disclosure.pillCornerRadius == 8)
        #expect(!disclosure.isExpanded)
        #expect(disclosure.accessibilityLabel() == String(localized: "Upcoming") + DayAgendaLogic.upcomingDetail(count: 1))
        // Collapsed state holds no expanded upcoming headers or event rows yet.
        #expect(!collapsedItems.contains { $0.view is UpcomingDayHeaderView })
        #expect(!collapsedItems.contains { ($0.representedObject as? CalendarEvent)?.title == "Tomorrow Sync" })

        // `StatusItemController.fitEventItems()` passes `maxUpcomingRows: parts.totalUpcomingGroupRows`
        // (which is 0 when collapsed); the separator and collapsed disclosure must still stay visible,
        // and only disappear when `includeUpcomingSection: false`.
        #expect(collapsedParts.totalUpcomingGroupRows == 0)
        let fittedCollapsed = collapsedParts.items(
            limit: DayEventMenuItems.maxShownEvents,
            maxUpcomingRows: collapsedParts.totalUpcomingGroupRows
        )
        #expect(fittedCollapsed.contains { $0.isSeparatorItem })
        #expect(fittedCollapsed.last?.view === disclosure)

        let hiddenCollapsed = collapsedParts.items(
            limit: DayEventMenuItems.maxShownEvents,
            includeUpcomingSection: false
        )
        #expect(!hiddenCollapsed.contains { $0.isSeparatorItem })
        #expect(!hiddenCollapsed.contains { $0.view is MenuDisclosureItemView })

        _ = disclosure.accessibilityPerformPress()
        #expect(disclosure.isExpanded)
        #expect(disclosure.accessibilityLabel() == String(localized: "Upcoming") + DayAgendaLogic.upcomingDetail(count: 1))
        #expect(toggledStates == [true])
        #expect(revealedUpcoming.count == 2)
        let revealedHeader = try #require(revealedUpcoming[0].view as? UpcomingDayHeaderView)
        #expect(revealedHeader.frame.height == 20)
        let upcomingRow = try #require(revealedUpcoming[1].view as? UpcomingEventMenuItemView)
        #expect(upcomingRow.frame.height == 28)
        #expect(upcomingRow.pillCornerRadius == 8)
        #expect(upcomingRow.hasVideoIcon)
        #expect(upcomingRow.venueText == "Google Meet")
        #expect((revealedUpcoming[1].representedObject as? CalendarEvent)?.title == "Tomorrow Sync")
        // Future rows do not duplicate Today's Join button affordance or Now badge.
        #expect(upcomingRow.subviews.allSatisfy { !($0 is NSButton) })
        #expect(upcomingRow.renderedBadgeTitles.isEmpty)

        let expandedParts = try #require(DayEventMenuItems.parts(
            for: selection,
            isUpcomingExpanded: true,
            namesCalendar: false,
            fitter: TextFitter(menuWidth: 296),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: Target(),
            openEvent: #selector(Target.open(_:)),
            openCalendar: #selector(Target.open(_:))
        ))
        let trimmed = expandedParts.items(limit: 8, maxUpcomingRows: 0)
        #expect(!trimmed.contains { $0.isSeparatorItem })
        #expect(!trimmed.contains { $0.view is UpcomingEventMenuItemView })
        #expect(!trimmed.contains { $0.view is UpcomingDayHeaderView })
    }

    @Test func eventsBeyondTheLimitGoInTheMoreSubmenu() {
        let menu = items((8..<20).map { meeting($0) }, now: date(calendar, 2026, 11, 20, 7), limit: 3)
        let eventRows = menu.filter { $0.representedObject is CalendarEvent }
        #expect(eventRows.count == 3)
        #expect(menu.last?.hasSubmenu == true)
    }

    @Test func eventsBeyondTheCapLinkToCalendar() {
        var dayEvents = DayEvents()
        for _ in 0..<(EventLayout.maxEventsPerDay + 5) { dayEvents.append(meeting(15), cap: EventLayout.maxEventsPerDay) }
        let now = date(calendar, 2026, 11, 20, 7)
        let day = calendar.startOfDay(for: now)
        let selection = DaySelection(day: day, today: day, now: now, calendar: calendar, events: dayEvents, width: 296)
        let menu = DayEventMenuItems.items(
            for: selection, fitter: TextFitter(menuWidth: 296), bars: BarImages(),
            calendarApp: .appleCalendar, target: Target(), openEvent: #selector(Target.open(_:)), openCalendar: #selector(Target.open(_:))
        )
        // The overflow submenu counts the uncapped events too.
        #expect(menu.last?.title == String(localized: "\(EventLayout.maxEventsPerDay - DayEventMenuItems.maxShownEvents + 5) more events"))
    }

    private func cappedItems(kept: Int, hour: Int, count: Int, now: Date) -> [NSMenuItem] {
        var dayEvents = DayEvents()
        for _ in 0..<count { dayEvents.append(meeting(hour), cap: kept) }
        let day = calendar.startOfDay(for: now)
        let selection = DaySelection(day: day, today: day, now: now, calendar: calendar, events: dayEvents, width: 296)
        return DayEventMenuItems.items(
            for: selection, fitter: TextFitter(menuWidth: 296), bars: BarImages(),
            calendarApp: .appleCalendar, target: Target(), openEvent: #selector(Target.open(_:)), openCalendar: #selector(Target.open(_:))
        )
    }

    @Test func aDayPastItsCapWhoseKeptEventsHaveAllEndedShowsOnlyTheLinkToCalendar() throws {
        let menu = cappedItems(kept: 2, hour: 9, count: 5, now: date(calendar, 2026, 11, 20, 12))
        #expect(menu.count == 3)
        #expect(!menu.contains { $0.title == String(localized: "No more events today") })
        #expect(!menu.contains { $0.title == String(localized: "No events") })
        #expect(menu[0].view is MenuDayHeaderView)
        #expect(menu[0].title.isEmpty)
        let earlier = try #require(menu[1].view as? MenuDisclosureItemView)
        #expect(menu[1].title.isEmpty)
        #expect(earlier.displayedTitleString == String(localized: "\(2) earlier events"))
        #expect(menu[2].title == CalendarApp.appleCalendar.moreEventsTitle(3))
    }

    @Test func aDayWithNoEventsStillShowsNoEvents() {
        let menu = items([], now: date(calendar, 2026, 11, 20, 12))
        #expect(menu.map(\.title).dropFirst() == [String(localized: "No events")])
    }

    @Test func aDayWhoseEventsHaveAllEndedStillShowsNoMoreEventsToday() {
        let menu = items([meeting(9), meeting(10)], now: date(calendar, 2026, 11, 20, 12))
        #expect(menu[1].view is MenuDisclosureItemView)
        #expect(menu[2].title == String(localized: "No more events today"))
    }

    // MARK: - Fitting without rebuilding

    private func parts(
        _ events: [CalendarEvent],
        now: Date,
        cap: Int = EventLayout.maxEventsPerDay,
        namesCalendar: Bool = false,
        isEarlierExpanded: Bool = false
    ) -> DayEventMenuItems.Parts? {
        let day = calendar.startOfDay(for: now)
        var dayEvents = DayEvents()
        for event in events { dayEvents.append(event, cap: cap) }
        let selection = DaySelection(day: day, today: day, now: now, calendar: calendar, events: dayEvents, width: 296)
        return DayEventMenuItems.parts(
            for: selection,
            isEarlierExpanded: isEarlierExpanded,
            namesCalendar: namesCalendar,
            fitter: TextFitter(menuWidth: 296),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: Target(),
            openEvent: #selector(Target.open(_:)),
            openCalendar: #selector(Target.open(_:))
        )
    }

    @Test func aRememberedEarlierSectionRebuildsExpanded() throws {
        let events = [meeting(8, title: "Past 8"), meeting(9, title: "Past 9"), meeting(14, title: "Later")]
        let now = date(calendar, 2026, 11, 20, 12)
        let expanded = try #require(parts(events, now: now, isEarlierExpanded: true))
        let view = try #require(expanded.earlierDisclosure.first?.view as? MenuDisclosureItemView)
        #expect(view.isExpanded)
        #expect(view.accessibilityValue() as? String == String(localized: "Expanded"))
        #expect(expanded.isEarlierExpanded)
        let rows = try #require(expanded.earlierRows?())
        #expect(rows.count == 2)
        #expect(rows.allItems.compactMap { ($0.representedObject as? CalendarEvent)?.title } == ["Past 8", "Past 9"])
        // The rows come from expanding the section once the rest of the menu is fitted.
        #expect(!expanded.items(limit: 8).contains { ($0.view as? EventMenuItemView)?.isPast == true })

        let collapsed = try #require(parts(events, now: now))
        #expect(!collapsed.isEarlierExpanded)
        let collapsedView = try #require(collapsed.earlierDisclosure.first?.view as? MenuDisclosureItemView)
        #expect(!collapsedView.isExpanded)

        // With nothing finished there is no section to remember.
        let nothingFinished = try #require(parts([meeting(14)], now: now, isEarlierExpanded: true))
        #expect(!nothingFinished.isEarlierExpanded)
        #expect(nothingFinished.earlierRows == nil)
    }

    private func shape(_ items: [NSMenuItem]) -> [String] {
        items.map {
            "\($0.title)|\($0.view?.accessibilityLabel() ?? "")|\($0.hasSubmenu)|\(($0.representedObject as? CalendarEvent)?.title ?? "")|\($0.view is MenuDisclosureItemView)"
        }
    }

    @Test func theRowsEqualWhatAFullRebuildAtThatLimitProduced() throws {
        let now = date(calendar, 2026, 11, 20, 10)
        let events = [meeting(9)] + (11..<22).map { meeting($0, title: "Event \($0)") }
        let built = try #require(parts(events, now: now))
        for limit in 0...DayEventMenuItems.maxShownEvents {
            #expect(shape(built.items(limit: limit)) == shape(items(events, now: now, limit: limit)), "limit \(limit)")
        }
    }

    @Test func theOverflowItemCountsEveryRowLeftOut() throws {
        let now = date(calendar, 2026, 11, 20, 7)
        let built = try #require(parts((8..<14).map { meeting($0) }, now: now))
        #expect(built.trailing(6).isEmpty)
        #expect(built.trailing(4).map(\.title) == [String(localized: "\(2) more events")])
        #expect(built.trailing(0).map(\.title) == [String(localized: "\(6) more events")])

        let capped = try #require(parts((8..<14).map { meeting($0) }, now: now, cap: 4))
        #expect(capped.trailing(4).map(\.title) == [CalendarApp.appleCalendar.moreEventsTitle(2)])
        #expect(capped.trailing(3).map(\.title) == [String(localized: "\(3) more events")])
    }

    @Test func onAShortScreenTheRowsStopWhereTheMenuFits() {
        let height = { (limit: Int, overflow: Bool) in 200 + 40 * CGFloat(limit) + (overflow ? 22 : 0) }
        let todays = (0...8).reversed().first { height($0, $0 < 8) <= 500 } ?? 0
        let fitted = DayEventMenuItems.fittingLimit(start: 8) { height($0, true) <= 500 }
        #expect(fitted == todays)
        #expect(fitted == 6)
        #expect(DayEventMenuItems.fittingLimit(start: 8) { _ in false } == 0)
    }

    @Test func hoveringAnEventShowsNoCalendarNameButVoiceOverStillHasIt() throws {
        let base = meeting(15)
        let event = CalendarEvent(
            calendarItemIdentifier: "id", calendarID: "c", calendarTitle: "Home",
            title: "Swim training", start: base.start, end: base.end, isAllDay: false,
            location: nil, color: base.color
        )
        var builtEarlier: [NSMenuItem] = []
        let menu = items(
            [event, meeting(9)],
            now: date(calendar, 2026, 11, 20, 12),
            onToggleEarlier: { _, expanded, build in
                if expanded { builtEarlier = build().allItems }
            }
        )
        let disclosure = try #require(menu[1].view as? MenuDisclosureItemView)
        _ = disclosure.accessibilityPerformPress()

        let rows = menu.filter { $0.representedObject is CalendarEvent }
        for row in rows + builtEarlier where row.representedObject is CalendarEvent {
            #expect(row.toolTip == nil)
            #expect(row.view?.toolTip == nil)
        }
        let eventView = try #require(rows.first?.view as? EventMenuItemView)
        #expect(eventView.accessibilityLabel()?.contains("Home") == true)
    }

    @Test func theLocationHasItsOwnSubtitleLine() throws {
        let base = meeting(15)
        let withLocation = CalendarEvent(
            calendarItemIdentifier: "id", calendarID: "c", calendarTitle: "Calendar",
            title: "Swim training", start: base.start, end: base.end, isAllDay: false,
            location: "Slowbrooke Pool", color: base.color
        )
        let menu = items([withLocation, meeting(17)], now: date(calendar, 2026, 11, 20, 7))
        #expect(menu[1].subtitle == nil)
        #expect(menu[2].subtitle == nil)
        let firstView = try #require(menu[1].view as? EventMenuItemView)
        let secondView = try #require(menu[2].view as? EventMenuItemView)
        #expect(firstView.subtitleLines.count == 2)
        #expect(firstView.subtitleLines.last == "Slowbrooke Pool")
        #expect(secondView.subtitleLines.count == 1)
        #expect(firstView.frame.height > secondView.frame.height)
    }

    @Test func longTitlesAreShortenedToTheCalendarsWidth() throws {
        let long = String(repeating: "Quarterly planning ", count: 10)
        let built = items(
            [meeting(15, title: DisplayText.line(long)), meeting(16, title: DisplayText.line(long))],
            now: date(calendar, 2026, 11, 20, 7),
            limit: 1
        )
        #expect(built[1].title.isEmpty)
        #expect(built[1].subtitle == nil)
        let inlineView = try #require(built[1].view as? EventMenuItemView)
        #expect(inlineView.displayTitle == DisplayText.line(long))

        let submenu = try #require(built.last?.submenu)
        submenu.delegate?.menuNeedsUpdate?(submenu)
        let title = try #require(submenu.items.first?.title)
        #expect(title.hasSuffix("…"))
        #expect(title.count < long.count)
    }

    @Test func aHundredHostileTitlesBuildQuickly() {
        let zalgo = DisplayText.line(String(repeating: "Z" + String(repeating: "\u{0336}", count: 40), count: 300))
        let events = (0..<100).map { _ in meeting(15, title: zalgo) }
        let clock = ContinuousClock()
        let elapsed = clock.measure { _ = items(events, now: date(calendar, 2026, 11, 20, 7)) }
        #expect(elapsed < .seconds(3))
    }

    @Test func atMostEightEventsAreListedTheRestAreInASubmenu() throws {
        let menu = items((8..<20).map { meeting($0) }, now: date(calendar, 2026, 11, 20, 7))
        #expect(menu.filter { $0.representedObject is CalendarEvent }.count == DayEventMenuItems.maxShownEvents)
        let more = try #require(menu.last)
        #expect(more.title == String(localized: "\(4) more events"))
        let submenu = try #require(more.submenu)
        #expect(submenu.items.isEmpty)
        #expect(!submenu.autoenablesItems)
        submenu.delegate?.menuNeedsUpdate?(submenu)
        #expect(submenu.items.filter { $0.representedObject is CalendarEvent }.count == 4)
    }

    @Test func theHeaderSaysTodayOrTomorrowBeforeTheDate() {
        let today = date(calendar, 2026, 11, 20)
        func header(_ day: Date) -> String {
            DayEventMenuItems.headerTitle(
                for: DaySelection(day: day, today: today, now: today, calendar: calendar, events: DayEvents(), width: 294),
                locale: Locale(identifier: "en_GB")
            )
        }
        #expect(header(today).hasPrefix("Today Friday 20 November"))
        #expect(header(date(calendar, 2026, 11, 21)).hasPrefix("Tomorrow Saturday 21 November"))
        #expect(header(date(calendar, 2026, 11, 25)) == "Wednesday 25 November")
        #expect(header(date(calendar, 2027, 1, 4)) == "Monday, 4 January 2027")
    }

    // MARK: - The test calendars, through the app's own pipeline

    private func menu(for events: [CalendarEvent], on day: Date) -> (items: [NSMenuItem], dayEvents: DayEvents, all: [NSMenuItem]) {
        let calendar = ICSFixture.calendar
        let today = calendar.date(byAdding: .day, value: -1, to: day)!
        let dayEvents = ICSFixture.dayEvents(events, on: day)
        let selection = DaySelection(day: day, today: today, now: today.addingTimeInterval(12 * 3600), calendar: calendar,
                                     events: dayEvents, width: 294)
        let menu = DayEventMenuItems.items(
            for: selection, fitter: TextFitter(menuWidth: 294), bars: BarImages(),
            calendarApp: .appleCalendar, target: Target(), openEvent: #selector(Target.open(_:)), openCalendar: #selector(Target.open(_:))
        )
        var all = menu
        for item in menu {
            guard let submenu = item.submenu else { continue }
            submenu.delegate?.menuNeedsUpdate?(submenu)
            all += submenu.items
        }
        return (menu, dayEvents, all)
    }

    private func busiestDay(_ events: [CalendarEvent]) throws -> Date {
        let days = Set(events.map { ICSFixture.calendar.startOfDay(for: $0.start) })
        return try #require(days.max { ICSFixture.dayEvents(events, on: $0).count < ICSFixture.dayEvents(events, on: $1).count })
    }

    private func expectBusyDay(_ events: [CalendarEvent]) throws {
        let day = try busiestDay(events)
        let (menu, dayEvents, all) = menu(for: events, on: day)
        let overflow = dayEvents.count - DayEventMenuItems.maxShownEvents
        try #require(overflow > 0)
        #expect(menu.filter { $0.representedObject is CalendarEvent }.count == DayEventMenuItems.maxShownEvents)
        let more = try #require(menu.last)
        #expect(more.title == String(localized: "\(overflow) more events"))
        let submenu = try #require(more.submenu)
        #expect(submenu.items.filter { $0.representedObject is CalendarEvent }.count == overflow)
        let listed = all.compactMap { $0.representedObject as? CalendarEvent }
        #expect(listed.count == dayEvents.count)
        #expect(listed == dayEvents.events)
    }

    @Test(.needsCommittedFixtures)
    func aBusyDayListsEightEventsAndPutsTheRestUnderNMoreEventsInTheTestCalendars() throws {
        let busy = try ICSFixture.committed("03")
        let day = try busiestDay(busy.events)
        #expect(ICSFixture.dayEvents(busy.events, on: day).count == 12)
        try expectBusyDay(busy.events)
        #expect(menu(for: busy.events, on: day).all.contains { ($0.representedObject as? CalendarEvent)?.title == String(localized: "Untitled") })
    }

    @Test(.notInSandbox("the busy year (06–08) is read from $BUILD_ROOT/fixtures"), .needsBusyYear)
    func theBusyYearsBusiestDayListsEightEventsAndPutsTheRestUnderNMoreEvents() throws {
        try expectBusyDay(ICSFixture.busyYearEvents())
    }

    @Test(.needsCommittedFixtures)
    func canceledEventsAndDeclinedInvitationsAreHiddenInTheTestCalendars() throws {
        let hostile = try ICSFixture.committed("05")
        let hidden = hostile.records.filter { $0.isCanceled || $0.isDeclinedByCurrentUser }
        try #require(hidden.count == 2)
        let hiddenTitles = Set(hidden.compactMap { $0.title.map { DisplayText.line($0) } })
        for day in Set(hidden.map { ICSFixture.calendar.startOfDay(for: $0.start) }) {
            let (_, dayEvents, all) = menu(for: hostile.events, on: day)
            #expect(dayEvents.count > 0)
            #expect(!all.contains { hiddenTitles.contains($0.title) })
            #expect(!all.compactMap { ($0.view as? EventMenuItemView)?.displayTitle }.contains { hiddenTitles.contains($0) })
            #expect(!all.compactMap { $0.representedObject as? CalendarEvent }.contains { hiddenTitles.contains($0.title) })
        }
    }

    @Test(.needsCommittedFixtures)
    func menuTextHoldsNoReorderingOrControlCharactersInTheTestCalendars() throws {
        let hostile = try ICSFixture.committed("05")
        let reordering = Set((0x202A...0x202E).map { Unicode.Scalar($0)! } + (0x2066...0x2069).map { Unicode.Scalar($0)! })
        func isBad(_ scalar: Unicode.Scalar) -> Bool {
            reordering.contains(scalar) || (scalar != "\n" && scalar.properties.generalCategory == .control)
        }
        let days = Set(hostile.events.filter { !$0.isAllDay }.map { ICSFixture.calendar.startOfDay(for: $0.start) })
        try #require(!days.isEmpty)
        for day in days {
            let all = menu(for: hostile.events, on: day).all
            let texts = all.flatMap { item -> [String] in
                var collected = [item.title, item.subtitle ?? ""]
                if let label = item.view?.accessibilityLabel() { collected.append(label) }
                if let eventView = item.view as? EventMenuItemView {
                    collected.append(eventView.displayTitle)
                    collected.append(contentsOf: eventView.subtitleLines)
                }
                if let upcomingView = item.view as? UpcomingEventMenuItemView {
                    collected.append(upcomingView.event.title)
                    collected.append(upcomingView.timeText)
                    if let venue = upcomingView.venueText {
                        collected.append(venue)
                    }
                }
                return collected
            }
            #expect(!texts.contains { $0.unicodeScalars.contains(where: isBad) })
            #expect(!all.contains { $0.title.contains("\n") })
            #expect(!all.compactMap { ($0.view as? EventMenuItemView)?.displayTitle }.contains { $0.contains("\n") })
        }
    }

    @Test func multiDayUpcomingHeadersAndMidGroupVisibleUpcomingItems() throws {
        let today = date(calendar, 2026, 11, 20)
        let tomorrow = date(calendar, 2026, 11, 21)
        let dayAfter = date(calendar, 2026, 11, 22)
        let group1 = AgendaRange.UpcomingDayGroup(
            day: tomorrow,
            title: "Tomorrow Saturday 21 November",
            events: [
                event(date(calendar, 2026, 11, 21, 9), date(calendar, 2026, 11, 21, 10), title: "T1"),
                event(date(calendar, 2026, 11, 21, 11), date(calendar, 2026, 11, 21, 12), title: "T2"),
            ]
        )
        let group2 = AgendaRange.UpcomingDayGroup(
            day: dayAfter,
            title: "Sunday 22 November",
            events: [
                event(date(calendar, 2026, 11, 22, 10), date(calendar, 2026, 11, 22, 11), title: "S1"),
                event(date(calendar, 2026, 11, 22, 15), date(calendar, 2026, 11, 22, 16), title: "S2"),
            ]
        )
        let selection = DaySelection(
            day: today,
            today: today,
            now: date(calendar, 2026, 11, 20, 12),
            calendar: calendar,
            events: DayEvents(),
            width: 296,
            upcomingDays: [group1, group2]
        )
        let built = try #require(DayEventMenuItems.parts(
            for: selection,
            isUpcomingExpanded: true,
            namesCalendar: false,
            fitter: TextFitter(menuWidth: 296),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: Target(),
            openEvent: #selector(Target.open(_:)),
            openCalendar: #selector(Target.open(_:))
        ))

        #expect(built.upcomingGroups.count == 2)
        let header1Item = built.upcomingGroups[0].header
        #expect(!header1Item.isEnabled)
        #expect(header1Item.representedObject == nil)
        let header1View = try #require(header1Item.view as? UpcomingDayHeaderView)
        #expect(header1View.frame.height == 20)
        #expect(header1View.isAccessibilityElement())

        let header2Item = built.upcomingGroups[1].header
        #expect(!header2Item.isEnabled)
        #expect(header2Item.representedObject == nil)
        let header2View = try #require(header2Item.view as? UpcomingDayHeaderView)
        #expect(header2View.frame.height == 24)

        #expect(built.visibleUpcomingItems(maxRows: 0).isEmpty)
        let exactGroupBoundary = built.visibleUpcomingItems(maxRows: 2)
        #expect(exactGroupBoundary.count == 3)
        #expect(exactGroupBoundary[0] === header1Item)
        #expect(!exactGroupBoundary.contains { $0 === header2Item })

        let midGroup = built.visibleUpcomingItems(maxRows: 3)
        // Header 1 + Day 1 (2 rows) + Header 2 + Day 2 (1 row, stopping mid-group before S2).
        #expect(midGroup.count == 5)
        #expect(midGroup[0] === header1Item)
        #expect((midGroup[1].representedObject as? CalendarEvent)?.title == "T1")
        #expect((midGroup[2].representedObject as? CalendarEvent)?.title == "T2")
        #expect(midGroup[3] === header2Item)
        #expect((midGroup[4].representedObject as? CalendarEvent)?.title == "S1")
    }

    @Test func upcomingRowShows38ptWithCalendarNameAnd28ptWithout() throws {
        let tomorrow = date(calendar, 2026, 11, 21)
        let zoomURL = try #require(URL(string: "https://us02web.zoom.us/j/123456789"))
        let base = event(date(calendar, 2026, 11, 21, 9), date(calendar, 2026, 11, 21, 10), title: "Planning")
        let tentative = CalendarEvent(
            calendarItemIdentifier: "t",
            calendarID: "cal",
            calendarTitle: "Work",
            title: "Tentative Sync",
            start: base.start,
            end: base.end,
            isAllDay: false,
            location: nil,
            color: base.color,
            participation: .tentative,
            meetingURL: zoomURL
        )
        let pending = CalendarEvent(
            calendarItemIdentifier: "p",
            calendarID: "cal",
            calendarTitle: "Personal",
            title: "Pending Call",
            start: date(calendar, 2026, 11, 21, 11),
            end: date(calendar, 2026, 11, 21, 12),
            isAllDay: false,
            location: nil,
            color: base.color,
            participation: .pending
        )
        let unnamed = CalendarEvent(
            calendarItemIdentifier: "u",
            calendarID: "cal-unnamed",
            calendarTitle: "",
            title: "Unnamed Calendar",
            start: date(calendar, 2026, 11, 21, 13),
            end: date(calendar, 2026, 11, 21, 14),
            isAllDay: false,
            location: nil,
            color: base.color,
            participation: .accepted
        )
        let group = AgendaRange.UpcomingDayGroup(
            day: tomorrow,
            title: "Tomorrow Saturday 21 November",
            events: [tentative, pending, unnamed]
        )
        let built = items(
            [],
            now: date(calendar, 2026, 11, 20, 12),
            isUpcomingExpanded: true,
            namesCalendar: true,
            upcomingDays: [group]
        )
        let upcomingRows = built.compactMap { $0.view as? UpcomingEventMenuItemView }
        try #require(upcomingRows.count == 3)
        #expect(upcomingRows[0].frame.height == 38)
        #expect(upcomingRows[0].renderedBadgeTitles == [String(localized: "Tentative")])
        #expect(upcomingRows[1].frame.height == 38)
        #expect(upcomingRows[1].renderedBadgeTitles == [String(localized: "Pending")])
        #expect(upcomingRows[2].frame.height == 28)
        #expect(upcomingRows[2].displayedCalendarTitle == nil)

        let tentativeLabel = try #require(upcomingRows[0].accessibilityLabel())
        #expect(tentativeLabel.contains(String(localized: "Tentative")))
        #expect(tentativeLabel.contains("Tomorrow Saturday 21 November"))
        #expect(tentativeLabel.contains(String(localized: "Video call")))
        #expect(tentativeLabel.contains("Work"))
        #expect(tentativeLabel.components(separatedBy: "Work").count == 2)

        let pendingLabel = try #require(upcomingRows[1].accessibilityLabel())
        #expect(pendingLabel.contains(String(localized: "Pending")))
        #expect(pendingLabel.contains("Tomorrow Saturday 21 November"))
        #expect(!pendingLabel.contains(String(localized: "Video call")))
        #expect(pendingLabel.contains("Personal"))

        let off = items(
            [],
            now: date(calendar, 2026, 11, 20, 12),
            isUpcomingExpanded: true,
            namesCalendar: false,
            upcomingDays: [group]
        ).compactMap { $0.view as? UpcomingEventMenuItemView }
        #expect(off.allSatisfy { $0.frame.height == 28 && $0.displayedCalendarTitle == nil })
    }

    @Test func partsClosuresDoNotStronglyRetainTarget() throws {
        final class WeakTargetRef {
            weak var value: Target?
            init(_ value: Target) { self.value = value }
        }

        var earlierRevealed: [NSMenuItem] = []
        var upcomingRevealed: [NSMenuItem] = []

        func buildPartsRetainingNothing() -> (parts: DayEventMenuItems.Parts, targetRef: WeakTargetRef) {
            let target = Target()
            let targetRef = WeakTargetRef(target)
            var dayEvents = DayEvents()
            dayEvents.append(meeting(9, title: "Past"), cap: EventLayout.maxEventsPerDay)
            for hour in 12..<22 {
                dayEvents.append(meeting(hour, title: "Future \(hour)"), cap: EventLayout.maxEventsPerDay)
            }
            let now = date(calendar, 2026, 11, 20, 11)
            let day = calendar.startOfDay(for: now)
            let tomorrow = date(calendar, 2026, 11, 21)
            let group = AgendaRange.UpcomingDayGroup(
                day: tomorrow,
                title: "Tomorrow Saturday 21 November",
                events: [event(date(calendar, 2026, 11, 21, 9), date(calendar, 2026, 11, 21, 10), title: "Next")]
            )
            let selection = DaySelection(
                day: day,
                today: day,
                now: now,
                calendar: calendar,
                events: dayEvents,
                width: 296,
                upcomingDays: [group]
            )
            let built = DayEventMenuItems.parts(
                for: selection,
                isUpcomingExpanded: false,
                namesCalendar: false,
                fitter: TextFitter(menuWidth: 296),
                bars: BarImages(),
                calendarApp: .appleCalendar,
                target: target,
                openEvent: #selector(Target.open(_:)),
                openCalendar: #selector(Target.open(_:)),
                onToggleEarlier: { _, expanded, build in
                    if expanded { earlierRevealed = build().allItems }
                },
                onToggleUpcoming: { _, expanded, build in
                    if expanded { upcomingRevealed = build().allItems }
                }
            )!
            return (built, targetRef)
        }

        let (built, targetRef) = buildPartsRetainingNothing()
        #expect(targetRef.value == nil)

        // Exercise all escaping closures (earlier, upcoming, trailing + LazySubmenu) after target deallocates.
        let earlierDisclosure = try #require(built.earlierDisclosure.first?.view as? MenuDisclosureItemView)
        _ = earlierDisclosure.accessibilityPerformPress()
        let upcomingDisclosure = try #require(built.upcomingDisclosure?.view as? MenuDisclosureItemView)
        _ = upcomingDisclosure.accessibilityPerformPress()
        let trailingItems = built.trailing(2)
        let moreSubmenu = try #require(trailingItems.first?.submenu)
        moreSubmenu.delegate?.menuNeedsUpdate?(moreSubmenu)

        #expect(!earlierRevealed.isEmpty)
        #expect(!upcomingRevealed.isEmpty)
        #expect(!moreSubmenu.items.isEmpty)
        #expect(targetRef.value == nil)
    }

    @Test func eventMenuItemViewCustomActionDeduplicatedCalendarAndMenuHighlight() throws {
        let joinURL = try #require(URL(string: "https://meet.example.com/standup"))
        let base = meeting(10, title: "Standup")
        let withMeeting = CalendarEvent(
            calendarItemIdentifier: "m1",
            calendarID: "cal",
            calendarTitle: "Work",
            title: "Standup",
            start: base.start,
            end: base.end,
            isAllDay: false,
            location: nil,
            color: base.color,
            meetingURL: joinURL
        )
        let withoutMeeting = CalendarEvent(
            calendarItemIdentifier: "m2",
            calendarID: "cal",
            calendarTitle: "Work",
            title: "Focus",
            start: date(calendar, 2026, 11, 20, 14),
            end: date(calendar, 2026, 11, 20, 15),
            isAllDay: false,
            location: nil,
            color: base.color,
            meetingURL: nil
        )

        var joinedURLs: [URL] = []
        let rowItems = items(
            [withMeeting, withoutMeeting],
            now: date(calendar, 2026, 11, 20, 10, 15),
            namesCalendar: true,
            onJoinMeeting: { joinedURLs.append($0) }
        )

        let joinRow = try #require(rowItems[1].view as? EventMenuItemView)
        #expect(joinRow.accessibilityChildren()?.isEmpty == true)
        let actions = try #require(joinRow.accessibilityCustomActions())
        #expect(actions.count == 1)
        #expect(actions[0].name == String(localized: "Join meeting"))
        #expect(actions[0].handler?() == true)
        #expect(joinedURLs == [joinURL])

        // When namesCalendar is true, calendar title is already in subtitleLines and not appended twice.
        let label = try #require(joinRow.accessibilityLabel())
        #expect(label.components(separatedBy: "Work").count == 2)

        let plainRow = try #require(rowItems[2].view as? EventMenuItemView)
        #expect(plainRow.accessibilityCustomActions() == nil)

        // MenuPillHighlightView.isMenuHighlighted drives showsHighlight and resets on hide.
        #expect(!joinRow.isMenuHighlighted)
        #expect(!joinRow.showsHighlight)
        joinRow.setMenuHighlighted(true)
        #expect(joinRow.isMenuHighlighted)
        #expect(joinRow.showsHighlight)
        joinRow.viewDidHide()
        #expect(!joinRow.isMenuHighlighted)
        #expect(!joinRow.showsHighlight)
    }

    @Test func fullSectionOrderPlacesEarlierBeforeLiveOverflowAndUpcoming() throws {
        let now = date(calendar, 2026, 11, 20, 12)
        let tomorrow = date(calendar, 2026, 11, 21)
        let upcomingGroup = AgendaRange.UpcomingDayGroup(
            day: tomorrow,
            title: "Saturday 21 November",
            events: [event(date(calendar, 2026, 11, 21, 10), date(calendar, 2026, 11, 21, 11), title: "Market")]
        )
        let todayEvents = [meeting(9, title: "Standup")]
            + (12...21).map { meeting($0, title: "Block \($0)") }
        var dayEvents = DayEvents()
        for entry in todayEvents { dayEvents.append(entry, cap: EventLayout.maxEventsPerDay) }
        let selection = DaySelection(
            day: calendar.startOfDay(for: now),
            today: calendar.startOfDay(for: now),
            now: now,
            calendar: calendar,
            events: dayEvents,
            width: 296,
            upcomingDays: [upcomingGroup]
        )
        let built = try #require(DayEventMenuItems.parts(
            for: selection,
            fitter: TextFitter(menuWidth: 296),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: Target(),
            openEvent: #selector(Target.open(_:)),
            openCalendar: #selector(Target.open(_:))
        ))

        #expect(built.leading.count == 2)
        #expect(built.leading[0] === built.header)
        #expect(built.leading[1] === built.earlierDisclosure[0])

        let full = built.items(limit: DayEventMenuItems.maxShownEvents)
        // Expected order: header, earlierDisclosure, 8 upcoming rows, 2 more events, separator, Upcoming, UpcomingDayHeaderView, Market
        #expect(full.count == 15)
        #expect(full[0] === built.header)
        #expect(full[1] === built.earlierDisclosure[0])
        for index in 2..<10 {
            #expect(full[index].view is EventMenuItemView)
        }
        #expect(full[10].title == DayAgendaLogic.moreLabel(count: 2))
        #expect(full[11].isSeparatorItem)
        #expect(full[12] === built.upcomingDisclosure)
        #expect(full[13].view is UpcomingDayHeaderView)
        #expect(full[14].view is UpcomingEventMenuItemView)
        #expect((full[14].representedObject as? CalendarEvent)?.title == "Market")
    }

    @Test func earlierAndNoMoreEventsTodayPrecedesUpcomingSection() {
        let now = date(calendar, 2026, 11, 20, 12)
        let tomorrow = date(calendar, 2026, 11, 21)
        let upcomingGroup = AgendaRange.UpcomingDayGroup(
            day: tomorrow,
            title: "Saturday 21 November",
            events: [event(date(calendar, 2026, 11, 21, 10), date(calendar, 2026, 11, 21, 11), title: "Market")]
        )
        let menu = items([meeting(9, title: "Morning Sync")], now: now, upcomingDays: [upcomingGroup])

        #expect(menu.count == 7)
        #expect(menu[0].view is MenuDayHeaderView)
        #expect(menu[1].view is MenuDisclosureItemView)
        #expect(menu[2].title == String(localized: "No more events today"))
        #expect(menu[3].isSeparatorItem)
        #expect(menu[4].view is MenuDisclosureItemView)
        #expect(menu[5].view is UpcomingDayHeaderView)
        #expect(menu[6].view is UpcomingEventMenuItemView)
        #expect((menu[6].representedObject as? CalendarEvent)?.title == "Market")
    }

    @Test func screenFittingKeepsEarlierImmediatelyAfterHeaderBeforeTrimmedRows() throws {
        let now = date(calendar, 2026, 11, 20, 12)
        let built = try #require(parts(
            [meeting(9, title: "Past"), meeting(13, title: "E1"), meeting(14, title: "E2"), meeting(15, title: "E3"), meeting(16, title: "E4")],
            now: now
        ))

        let trimmedToTwo = built.items(limit: 2, maxUpcomingRows: 0, includeUpcomingSection: false)
        #expect(trimmedToTwo.count == 5)
        #expect(trimmedToTwo[0] === built.header)
        #expect(trimmedToTwo[1] === built.earlierDisclosure[0])
        #expect((trimmedToTwo[2].representedObject as? CalendarEvent)?.title == "E1")
        #expect((trimmedToTwo[3].representedObject as? CalendarEvent)?.title == "E2")
        #expect(trimmedToTwo[4].title == DayAgendaLogic.moreLabel(count: 2))

        let trimmedToZero = built.items(limit: 0, maxUpcomingRows: 0, includeUpcomingSection: false)
        #expect(trimmedToZero.count == 3)
        #expect(trimmedToZero[0] === built.header)
        #expect(trimmedToZero[1] === built.earlierDisclosure[0])
        #expect(trimmedToZero[2].title == DayAgendaLogic.moreLabel(count: 4))
    }

    @Test func upcomingDayHeaderRuleAndRowStayDynamicAcrossDarkAndLightAppearances() throws {
        let dark = try #require(NSAppearance(named: .darkAqua))
        let light = try #require(NSAppearance(named: .aqua))
        let base = event(date(calendar, 2026, 11, 21, 11), date(calendar, 2026, 11, 21, 12), title: "Market")

        var createdView: UpcomingEventMenuItemView?
        dark.performAsCurrentDrawingAppearance {
            createdView = UpcomingEventMenuItemView(
                event: base,
                dayLabel: "Tomorrow Saturday 21 November",
                timeText: "11:00",
                spokenTimeText: "11:00 – 12:00",
                venueText: "Atrium",
                namesCalendar: false,
                width: 296,
                onOpenEvent: { _ in }
            )
        }
        let view = try #require(createdView)
        let color = try #require(view.titleTextColor)

        func srgb(_ nsColor: NSColor, in appearance: NSAppearance) throws -> NSColor {
            var resolved: NSColor?
            appearance.performAsCurrentDrawingAppearance {
                resolved = nsColor.usingColorSpace(.sRGB)
            }
            return try #require(resolved)
        }

        let lightSRGB = try srgb(color, in: light)
        #expect(lightSRGB.redComponent < 0.2)
        #expect(lightSRGB.greenComponent < 0.2)
        #expect(lightSRGB.blueComponent < 0.2)

        let darkSRGB = try srgb(color, in: dark)
        #expect(darkSRGB.redComponent > 0.8)
        #expect(darkSRGB.greenComponent > 0.8)
        #expect(darkSRGB.blueComponent > 0.8)

        let tickColor = try #require(view.separatorTickColor)
        let lightTick = try srgb(tickColor, in: light)
        let darkTick = try srgb(tickColor, in: dark)
        #expect(lightTick.redComponent < 0.1 && abs(lightTick.alphaComponent - 0.15) < 0.01)
        #expect(darkTick.redComponent > 0.9 && abs(darkTick.alphaComponent - 0.16) < 0.01)

        let lightRule = try srgb(UpcomingDayHeaderView.ruleColor, in: light)
        let darkRule = try srgb(UpcomingDayHeaderView.ruleColor, in: dark)
        #expect(lightRule.redComponent < 0.1 && abs(lightRule.alphaComponent - 0.08) < 0.01)
        #expect(darkRule.redComponent > 0.9 && abs(darkRule.alphaComponent - 0.09) < 0.01)
    }

    @Test func upcomingRowGeometryColorBarAndWidthBudget() throws {
        let zoomURL = try #require(URL(string: "https://us02web.zoom.us/j/81234567890"))
        let accepted = CalendarEvent(
            calendarItemIdentifier: "acc",
            calendarID: "cal",
            calendarTitle: "Work",
            title: "Sprint kickoff",
            start: date(calendar, 2026, 11, 21, 9, 30),
            end: date(calendar, 2026, 11, 21, 10, 30),
            isAllDay: false,
            location: "Room 4.02",
            color: CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1),
            participation: .accepted,
            meetingURL: zoomURL
        )

        for width in [CGFloat(210), CGFloat(294), CGFloat(316)] {
            let row = UpcomingEventMenuItemView(
                event: accepted,
                dayLabel: "Saturday 21 November",
                timeText: "09:30",
                spokenTimeText: "09:30 – 10:30",
                venueText: "Room 4.02",
                namesCalendar: false,
                width: width,
                onOpenEvent: { _ in }
            )
            row.layoutSubtreeIfNeeded()

            #expect(row.frame.height == 28)
            #expect(row.pillCornerRadius == 8)
            #expect(abs(row.colorBarFrame.minX - 14) <= 0.5)
            #expect(abs(row.colorBarFrame.width - 2.5) <= 0.5)
            #expect(abs(row.colorBarFrame.minY - 6) <= 0.5)
            #expect(abs(row.colorBarFrame.height - 16) <= 0.5)
            #expect(abs(row.titleLabelFrameInSelf.minX - 25) <= 0.5)
            #expect(abs(row.timeLabelFrameInSelf.maxX - (width - 14)) <= 0.5)
            #expect(row.hasVideoIcon)
            let videoFrame = try #require(row.videoIconFrameInSelf)
            #expect(videoFrame.minX >= row.titleLabelFrameInSelf.maxX - 0.5)
            #expect(row.subviews.allSatisfy { !($0 is NSButton) })
            #expect(row.renderedBadgeTitles.isEmpty)

            if width >= 294 {
                #expect(row.hasSeparatorTick)
                let tickFrame = try #require(row.separatorTickFrameInSelf)
                let venueFrame = try #require(row.venueLabelFrameInSelf)
                #expect(abs(tickFrame.width - 1) <= 0.25)
                #expect(abs(tickFrame.height - 10) <= 0.25)
                #expect(venueFrame.minX > videoFrame.maxX)
                #expect(tickFrame.minX > venueFrame.maxX)
                #expect(row.timeLabelFrameInSelf.minX > tickFrame.maxX)
            } else {
                // At 210 pt with video icon, availableForTitleTextAndLoc = 102 < 120 so venue & tick omit cleanly.
                #expect(!row.hasSeparatorTick)
                #expect(row.venueLabelFrameInSelf == nil)
                #expect(row.timeLabelFrameInSelf.minX >= videoFrame.maxX + 7.5)
            }
        }

        // Untrusted http:// location via EventRecord -> CalendarEvent renders neither video.fill nor raw URL.
        let untrustedRecord = EventRecord(
            calendarItemIdentifier: "untrusted-upcoming",
            title: "Phishing Sync",
            location: "http://zoom.us/j/123456789",
            start: date(calendar, 2026, 11, 21, 14, 0),
            end: date(calendar, 2026, 11, 21, 15, 0),
            isAllDay: false,
            isCanceled: false,
            isDeclinedByCurrentUser: false,
            url: nil,
            notes: nil
        )
        let untrustedEvent = try #require(
            CalendarEvent(untrustedRecord, calendarID: "cal", calendarTitle: "Work", color: accepted.color)
        )
        #expect(untrustedEvent.meetingURL == nil)
        let untrustedRow = UpcomingEventMenuItemView(
            event: untrustedEvent,
            dayLabel: "Saturday 21 November",
            timeText: DayAgendaLogic.compactStartTimeText(for: untrustedEvent, on: date(calendar, 2026, 11, 21), calendar: calendar),
            spokenTimeText: EventLayout.timeText(for: untrustedEvent, on: date(calendar, 2026, 11, 21), calendar: calendar),
            venueText: DayAgendaLogic.upcomingVenueText(for: untrustedEvent),
            namesCalendar: false,
            width: 294,
            onOpenEvent: { _ in }
        )
        #expect(!untrustedRow.hasVideoIcon)
        #expect(!untrustedRow.hasSeparatorTick)
        #expect(untrustedRow.venueText == nil)
        #expect(untrustedRow.venueLabelFrameInSelf == nil)

        // Event titled "Zoom" with zoom.us meetingURL suppresses duplicate venue text while keeping video.fill.
        let zoomTitled = CalendarEvent(
            calendarItemIdentifier: "zoom-title",
            calendarID: "cal",
            calendarTitle: "Work",
            title: "Zoom",
            start: date(calendar, 2026, 11, 21, 16, 0),
            end: date(calendar, 2026, 11, 21, 17, 0),
            isAllDay: false,
            location: nil,
            color: accepted.color,
            meetingURL: zoomURL
        )
        let zoomRow = UpcomingEventMenuItemView(
            event: zoomTitled,
            dayLabel: "Saturday 21 November",
            timeText: "16:00",
            spokenTimeText: "16:00 – 17:00",
            venueText: DayAgendaLogic.upcomingVenueText(for: zoomTitled),
            namesCalendar: false,
            width: 294,
            onOpenEvent: { _ in }
        )
        #expect(zoomRow.hasVideoIcon)
        #expect(!zoomRow.hasSeparatorTick)
        #expect(zoomRow.venueText == nil)
        #expect(zoomRow.venueLabelFrameInSelf == nil)
        #expect(zoomRow.accessibilityLabel()?.contains(String(localized: "Video call")) == true)
        #expect(zoomRow.accessibilityLabel()?.contains("Work") == true)
    }

    @Test func upcomingRowStatusSofteningBadgeAndVideoCueGating() throws {
        let zoomURL = try #require(URL(string: "https://zoom.us/j/123456789"))
        let baseStart = date(calendar, 2026, 11, 21, 12, 30)
        func makeEvent(participation: ParticipationStatus, meetingURL: URL? = nil) -> CalendarEvent {
            CalendarEvent(
                calendarItemIdentifier: "ev-\(participation)",
                calendarID: "cal",
                calendarTitle: "Work",
                title: "Lunch with Alex",
                start: baseStart,
                end: baseStart.addingTimeInterval(3600),
                isAllDay: false,
                location: "Dishoom Soho",
                color: CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1),
                participation: participation,
                meetingURL: meetingURL
            )
        }

        let confirmed = UpcomingEventMenuItemView(
            event: makeEvent(participation: .accepted),
            dayLabel: "Saturday 21 November",
            timeText: "12:30",
            venueText: "Dishoom Soho",
            namesCalendar: false,
            width: 294,
            onOpenEvent: { _ in }
        )
        #expect(confirmed.titleFont?.pointSize == 12)
        #expect(confirmed.titleFont == NSFont.systemFont(ofSize: 12, weight: .medium))
        #expect(confirmed.renderedBadgeTitles.isEmpty)

        for status in [ParticipationStatus.tentative, .pending] {
            let rowWithoutVideo = UpcomingEventMenuItemView(
                event: makeEvent(participation: status, meetingURL: nil),
                dayLabel: "Saturday 21 November",
                timeText: "12:30",
                venueText: "Dishoom Soho",
                namesCalendar: false,
                width: 294,
                onOpenEvent: { _ in }
            )
            #expect(rowWithoutVideo.titleFont == NSFont.systemFont(ofSize: 12, weight: .regular))
            #expect(rowWithoutVideo.renderedBadgeTitles == [status == .tentative ? String(localized: "Tentative") : String(localized: "Pending")])
            #expect(!rowWithoutVideo.hasVideoIcon)
            #expect(rowWithoutVideo.hasSeparatorTick)
            #expect(rowWithoutVideo.subviews.allSatisfy { !($0 is NSButton) })
            #expect(!rowWithoutVideo.renderedBadgeTitles.contains(String(localized: "Now")))

            let wideWithVideo = UpcomingEventMenuItemView(
                event: makeEvent(participation: status, meetingURL: zoomURL),
                dayLabel: "Saturday 21 November",
                timeText: "12:30",
                venueText: "Dishoom Soho",
                namesCalendar: false,
                width: 316,
                onOpenEvent: { _ in }
            )
            #expect(wideWithVideo.renderedBadgeTitles == [status == .tentative ? String(localized: "Tentative") : String(localized: "Pending")])
            #expect(wideWithVideo.hasVideoIcon)
            #expect(wideWithVideo.hasSeparatorTick)
        }

        // At 210 pt with "09:30", badge renders; with long "Until 11:45 PM", badge omits cleanly while keeping VoiceOver & bar alpha.
        let narrowNormal = UpcomingEventMenuItemView(
            event: makeEvent(participation: .tentative, meetingURL: zoomURL),
            dayLabel: "Saturday 21 November",
            timeText: "09:30",
            venueText: "Dishoom Soho",
            namesCalendar: false,
            width: 210,
            onOpenEvent: { _ in }
        )
        #expect(narrowNormal.renderedBadgeTitles == [String(localized: "Tentative")])

        let narrowLongTime = UpcomingEventMenuItemView(
            event: makeEvent(participation: .tentative, meetingURL: zoomURL),
            dayLabel: "Saturday 21 November",
            timeText: "Until 11:45 PM",
            venueText: "Dishoom Soho",
            namesCalendar: false,
            width: 210,
            onOpenEvent: { _ in }
        )
        narrowLongTime.layoutSubtreeIfNeeded()
        #expect(narrowLongTime.renderedBadgeTitles.isEmpty)
        #expect(narrowLongTime.hasVideoIcon)
        #expect(narrowLongTime.statusBadgeTitle == String(localized: "Tentative"))
        #expect(narrowLongTime.accessibilityLabel()?.contains(String(localized: "Tentative")) == true)
        #expect(narrowLongTime.titleLabelFrameInSelf.width >= 40)
    }

    @Test func upcomingDayHeaderTwoToneAttributesKernAndHairlineRule() throws {
        let tomorrowTitle = "Tomorrow 21 Nov"
        let first = UpcomingDayHeaderView(
            full: tomorrowTitle,
            emphasizedRange: tomorrowTitle.range(of: "Tomorrow"),
            width: 294,
            isFirst: true
        )
        first.layoutSubtreeIfNeeded()
        #expect(first.frame.height == 20)
        #expect(first.labelFrameInSelf.minX == 14)
        #expect(first.labelFrameInSelf.minY >= 2.5)
        #expect(first.labelFrameInSelf.maxY <= 17.5)
        #expect(abs((first.ruleFrameInSelf.minX - first.labelFrameInSelf.maxX) - 7) <= 0.5)
        #expect(abs(first.ruleFrameInSelf.maxX - (294 - 14)) <= 0.5)
        #expect(abs(first.ruleFrameInSelf.height - 1) <= 0.25)

        let attr = first.displayedAttributedString
        let prefixFont = try #require(attr.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let prefixColor = try #require(attr.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
        let dateFont = try #require(attr.attribute(.font, at: attr.length - 1, effectiveRange: nil) as? NSFont)
        let dateColor = try #require(attr.attribute(.foregroundColor, at: attr.length - 1, effectiveRange: nil) as? NSColor)
        let spaceKern = try #require(attr.attribute(.kern, at: "Tomorrow".count, effectiveRange: nil) as? CGFloat)
        #expect(prefixFont == NSFont.systemFont(ofSize: 11, weight: .semibold))
        #expect(prefixColor == .secondaryLabelColor)
        #expect(dateFont == NSFont.systemFont(ofSize: 11, weight: .regular))
        #expect(dateColor == .tertiaryLabelColor)
        #expect(spaceKern == 0.75)

        let usDate = "Sunday, Nov 22"
        let subsequent = UpcomingDayHeaderView(
            full: usDate,
            emphasizedRange: usDate.range(of: "Sunday"),
            width: 294,
            isFirst: false
        )
        subsequent.layoutSubtreeIfNeeded()
        #expect(subsequent.frame.height == 24)
        #expect(subsequent.labelFrameInSelf.minY >= 6.5)
        #expect(subsequent.labelFrameInSelf.maxY <= 21.5)
        let commaKern = subsequent.displayedAttributedString.attribute(.kern, at: "Sunday".count, effectiveRange: nil)
        #expect(commaKern == nil)
    }

    @Test func upcomingDayHeaderAccessibilityAndRTLLayoutAndTallArabicFraming() throws {
        let width: CGFloat = 294
        let arabicTitle = "الخميس ٢٦ نوفمبر ٢٠٢٦"
        let header = UpcomingDayHeaderView(
            full: arabicTitle,
            emphasizedRange: arabicTitle.range(of: "الخميس"),
            width: width,
            isFirst: true
        )
        #expect(header.isAccessibilityElement())
        #expect(header.accessibilityRole() == .staticText)
        #expect(header.accessibilityLabel() == arabicTitle)
        #expect(header.accessibilityChildren()?.isEmpty == true)

        header.userInterfaceLayoutDirection = .rightToLeft
        header.layoutSubtreeIfNeeded()
        #expect(abs(header.labelFrameInSelf.maxX - (width - 14)) <= 0.5)
        #expect(abs(header.ruleFrameInSelf.minX - 14) <= 0.5)
        #expect(abs((header.labelFrameInSelf.minX - header.ruleFrameInSelf.maxX) - 7) <= 0.5)
        #expect(header.labelFrameInSelf.minY >= -0.5)
        #expect(header.labelFrameInSelf.maxY <= header.frame.height + 0.5)

        let subsequentArabic = UpcomingDayHeaderView(
            full: arabicTitle,
            emphasizedRange: arabicTitle.range(of: "الخميس"),
            width: width,
            isFirst: false
        )
        subsequentArabic.userInterfaceLayoutDirection = .rightToLeft
        subsequentArabic.layoutSubtreeIfNeeded()
        #expect(subsequentArabic.labelFrameInSelf.minY >= -0.5)
        #expect(subsequentArabic.labelFrameInSelf.maxY <= subsequentArabic.frame.height + 0.5)
        #expect(subsequentArabic.fittingSize.width <= width + 0.5)

        let arabicEvent = event(
            date(calendar, 2026, 11, 26, 10, 0),
            date(calendar, 2026, 11, 26, 11, 0),
            title: "مراجعة المشروع الأسبوعية"
        )
        let arabicRow = UpcomingEventMenuItemView(
            event: arabicEvent,
            dayLabel: arabicTitle,
            timeText: "10:00",
            venueText: "القاعة الرئيسية",
            namesCalendar: true,
            width: width,
            onOpenEvent: { _ in }
        )
        arabicRow.userInterfaceLayoutDirection = .rightToLeft
        arabicRow.layoutSubtreeIfNeeded()
        #expect(arabicRow.fittingSize.width <= width + 0.5)
        for descendant in allDescendants(of: arabicRow) {
            let frameInRow = arabicRow.convert(descendant.bounds, from: descendant)
            #expect(frameInRow.minX >= -0.5)
            #expect(frameInRow.maxX <= width + 0.5)
            #expect(frameInRow.minY >= -0.5)
            #expect(frameInRow.maxY <= arabicRow.frame.height + 0.5)
        }
    }

    @MainActor
    @Test func customAgendaRowsNeverExpandFittingWidthBeyondMenuWidth() {
        let longTitle = String(repeating: "Quarterly Planning Alignment Architecture Sync ", count: 5)
        let longLocation = String(repeating: "Building 4 Floor 12 Conference Room Alpha ", count: 5)
        let base = event(
            date(calendar, 2026, 11, 21, 9, 30),
            date(calendar, 2026, 11, 21, 10, 30),
            title: longTitle
        )

        for width in [CGFloat(210), CGFloat(294), CGFloat(316)] {
            let header = MenuDayHeaderView(full: longTitle, emphasizedRange: nil, width: width)
            let upcomingHeaderFirst = UpcomingDayHeaderView(full: longTitle, emphasizedRange: nil, width: width, isFirst: true)
            let upcomingHeaderNext = UpcomingDayHeaderView(full: longTitle, emphasizedRange: nil, width: width, isFirst: false)
            let disclosure = MenuDisclosureItemView(
                title: longTitle,
                detailWhenCollapsed: longLocation,
                style: .section,
                width: width,
                onToggle: { _ in }
            )
            let eventRow = EventMenuItemView(
                event: base,
                displayTitle: longTitle,
                subtitleLines: ["09:30 – 10:30", longLocation],
                isInProgress: true,
                isPast: false,
                width: width,
                onOpenEvent: { _ in },
                onJoinMeeting: { _ in }
            )
            let upcomingRow = UpcomingEventMenuItemView(
                event: base,
                dayLabel: "Saturday 21 November",
                timeText: "09:30",
                spokenTimeText: "09:30 – 10:30",
                venueText: longLocation,
                namesCalendar: true,
                width: width,
                onOpenEvent: { _ in }
            )

            let views: [NSView] = [header, upcomingHeaderFirst, upcomingHeaderNext, disclosure, eventRow, upcomingRow]
            for view in views {
                view.layoutSubtreeIfNeeded()
                #expect(view.fittingSize.width <= width + 0.5)
            }
        }
    }

    // MARK: - Helpers for visual, mouse, and layout verification

    private final class BackdropView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            NSColor.windowBackgroundColor.setFill()
            dirtyRect.fill()
        }
    }

    private func makeOffscreenWindow(width: CGFloat, height: CGFloat, contentView: NSView) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: width, height: height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = contentView
        window.backgroundColor = .windowBackgroundColor
        return window
    }

    private func renderBitmap(of view: NSView) throws -> NSBitmapImageRep {
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    private func srgbColor(at point: CGPoint, in view: NSView, bitmap: NSBitmapImageRep) throws -> NSColor {
        let scaleX = CGFloat(bitmap.pixelsWide) / max(view.bounds.width, 1)
        let scaleY = CGFloat(bitmap.pixelsHigh) / max(view.bounds.height, 1)
        let pixelX = min(max(Int((point.x * scaleX).rounded()), 0), bitmap.pixelsWide - 1)
        let rawY = view.isFlipped
            ? Int((point.y * scaleY).rounded())
            : bitmap.pixelsHigh - 1 - Int((point.y * scaleY).rounded())
        let pixelY = min(max(rawY, 0), bitmap.pixelsHigh - 1)
        let sampled = try #require(bitmap.colorAt(x: pixelX, y: pixelY))
        return try #require(sampled.usingColorSpace(.sRGB))
    }

    private func windowPoint(for viewPoint: CGPoint, in view: NSView) -> CGPoint {
        view.convert(viewPoint, to: nil)
    }

    private func sendMouse(
        _ type: NSEvent.EventType,
        at viewPoint: CGPoint,
        in view: NSView,
        window: NSWindow
    ) throws {
        let event = try #require(NSEvent.mouseEvent(
            with: type,
            location: windowPoint(for: viewPoint, in: view),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        case .leftMouseUp: view.mouseUp(with: event)
        default: break
        }
    }

    private func relativeLuminance(_ color: NSColor) -> CGFloat {
        func linearize(_ channel: CGFloat) -> CGFloat {
            let clamped = min(max(channel, 0), 1)
            return clamped <= 0.04045 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(color.redComponent)
            + 0.7152 * linearize(color.greenComponent)
            + 0.0722 * linearize(color.blueComponent)
    }

    private func compositedSRGB(_ foreground: NSColor, over background: NSColor, appearance: NSAppearance) throws -> NSColor {
        var resolvedFG: NSColor?
        var resolvedBG: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolvedFG = foreground.usingColorSpace(.sRGB)
            resolvedBG = background.usingColorSpace(.sRGB)
        }
        let fg = try #require(resolvedFG)
        let bg = try #require(resolvedBG)
        let alpha = fg.alphaComponent
        let inv = 1 - alpha
        return NSColor(
            srgbRed: fg.redComponent * alpha + bg.redComponent * inv,
            green: fg.greenComponent * alpha + bg.greenComponent * inv,
            blue: fg.blueComponent * alpha + bg.blueComponent * inv,
            alpha: 1
        )
    }

    private func contrastRatio(_ foreground: NSColor, over background: NSColor, appearance: NSAppearance) throws -> CGFloat {
        let composited = try compositedSRGB(foreground, over: background, appearance: appearance)
        let resolvedBG = try compositedSRGB(background, over: .black, appearance: appearance)
        let l1 = relativeLuminance(composited)
        let l2 = relativeLuminance(resolvedBG)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    private func allDescendants(of view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(allDescendants(of:))
    }

    private func allTextFields(in view: NSView) -> [NSTextField] {
        allDescendants(of: view).compactMap { $0 as? NSTextField }
    }

    @Test func goldenAgendaOrderAndConcept3Contract() throws {
        let now = date(calendar, 2026, 11, 20, 12, 15)
        let today = calendar.startOfDay(for: now)
        let tomorrow = date(calendar, 2026, 11, 21)
        let monday = date(calendar, 2026, 11, 23)

        let earlier1 = meeting(9, title: "Earlier Standup")
        let earlier2 = meeting(10, title: "Earlier Planning")
        let liveNow = meeting(12, title: "Live Sync")
        let laterToday = meeting(15, title: "Afternoon Review")

        let tomorrowEvent = CalendarEvent(
            calendarItemIdentifier: "tom-1",
            calendarID: "work",
            calendarTitle: "Work",
            title: "Tomorrow Briefing",
            start: date(calendar, 2026, 11, 21, 9, 30),
            end: date(calendar, 2026, 11, 21, 10, 30),
            isAllDay: false,
            location: "Building 7 East Wing Executive Conference Room Alpha",
            color: CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
        )
        let weekEvent1 = CalendarEvent(
            calendarItemIdentifier: "wk-1",
            calendarID: "work",
            calendarTitle: "Work",
            title: "Design Sync",
            start: date(calendar, 2026, 11, 23, 10, 0),
            end: date(calendar, 2026, 11, 23, 11, 0),
            isAllDay: false,
            location: "Level 4 North Atrium Innovation Lab",
            color: CGColor(red: 0.2, green: 0.7, blue: 0.4, alpha: 1)
        )
        let weekEvent2 = CalendarEvent(
            calendarItemIdentifier: "wk-2",
            calendarID: "personal",
            calendarTitle: "Personal",
            title: "Roadmap Review",
            start: date(calendar, 2026, 11, 23, 14, 0),
            end: date(calendar, 2026, 11, 23, 15, 0),
            isAllDay: false,
            location: "123 Long Street Auditorium West",
            color: CGColor(red: 0.9, green: 0.4, blue: 0.2, alpha: 1)
        )

        let tomorrowGroup = AgendaRange.UpcomingDayGroup(
            day: tomorrow,
            title: DayAgendaLogic.dayHeaderTitle(for: tomorrow, today: today, calendar: calendar, locale: Locale(identifier: "en_GB")),
            events: [tomorrowEvent]
        )
        let mondayGroup = AgendaRange.UpcomingDayGroup(
            day: monday,
            title: DayAgendaLogic.dayHeaderTitle(for: monday, today: today, calendar: calendar, locale: Locale(identifier: "en_GB")),
            events: [weekEvent1, weekEvent2]
        )

        let expectedUpcomingLabel = String(localized: "Upcoming") + " · 3 this week"

        // Collapsed state
        let collapsed = items(
            [earlier1, earlier2, liveNow, laterToday],
            now: now,
            isUpcomingExpanded: false,
            upcomingDays: [tomorrowGroup, mondayGroup]
        )
        #expect(collapsed.count == 6)
        #expect(collapsed[0].view is MenuDayHeaderView)
        let collapsedEarlier = try #require(collapsed[1].view as? MenuDisclosureItemView)
        #expect(collapsedEarlier.displayedTitleString == DayAgendaLogic.earlierLabel(count: 2))
        let collapsedNowRow = try #require(collapsed[2].view as? EventMenuItemView)
        #expect(collapsedNowRow.event.title == "Live Sync")
        #expect(collapsedNowRow.isShowingNowBadge)
        #expect(collapsedNowRow.renderedBadgeTitles == [String(localized: "Now")])
        let collapsedLaterRow = try #require(collapsed[3].view as? EventMenuItemView)
        #expect(collapsedLaterRow.event.title == "Afternoon Review")
        #expect(!collapsedLaterRow.isShowingNowBadge)
        #expect(collapsedLaterRow.renderedBadgeTitles.isEmpty)
        #expect(collapsed[4].isSeparatorItem)
        let collapsedUpcoming = try #require(collapsed[5].view as? MenuDisclosureItemView)
        #expect(!collapsedUpcoming.isExpanded)
        #expect(collapsedUpcoming.displayedTitleString == expectedUpcomingLabel)
        #expect(collapsedUpcoming.displayedTitleString.contains(" · "))

        // Expanded state (Concept 3 two-tone hairline-ruled day headers + single-row 28 pt upcoming rows)
        let expanded = items(
            [earlier1, earlier2, liveNow, laterToday],
            now: now,
            isUpcomingExpanded: true,
            upcomingDays: [tomorrowGroup, mondayGroup]
        )
        #expect(expanded.count == 11)
        #expect(expanded[0].view is MenuDayHeaderView)
        #expect(expanded[1].view is MenuDisclosureItemView)
        #expect((expanded[2].view as? EventMenuItemView)?.event.title == "Live Sync")
        #expect((expanded[3].view as? EventMenuItemView)?.event.title == "Afternoon Review")
        #expect(expanded[4].isSeparatorItem)
        let expandedUpcoming = try #require(expanded[5].view as? MenuDisclosureItemView)
        #expect(expandedUpcoming.isExpanded)
        #expect(expandedUpcoming.displayedTitleString == expectedUpcomingLabel)
        #expect(expandedUpcoming.displayedTitleString.contains(" · "))

        let firstHeader = try #require(expanded[6].view as? UpcomingDayHeaderView)
        #expect(firstHeader.frame.height == 20)
        #expect(!expanded[6].isEnabled)
        #expect((expanded[7].view as? UpcomingEventMenuItemView)?.event.title == "Tomorrow Briefing")

        let secondHeader = try #require(expanded[8].view as? UpcomingDayHeaderView)
        #expect(secondHeader.frame.height == 24)
        #expect(!expanded[8].isEnabled)
        #expect((expanded[9].view as? UpcomingEventMenuItemView)?.event.title == "Design Sync")
        #expect((expanded[10].view as? UpcomingEventMenuItemView)?.event.title == "Roadmap Review")

        for rowIndex in [7, 9, 10] {
            let upcomingRow = try #require(expanded[rowIndex].view as? UpcomingEventMenuItemView)
            upcomingRow.layoutSubtreeIfNeeded()
            #expect(upcomingRow.frame.height == 28)
            #expect(upcomingRow.subviews.allSatisfy { !($0 is NSButton) })
            let venueFrame = try #require(upcomingRow.venueLabelFrameInSelf)
            let tickFrame = try #require(upcomingRow.separatorTickFrameInSelf)
            let titleFrame = upcomingRow.titleLabelFrameInSelf
            let timeFrame = upcomingRow.timeLabelFrameInSelf
            #expect(titleFrame.maxX < venueFrame.minX)
            #expect(venueFrame.maxX < tickFrame.minX)
            #expect(tickFrame.maxX < timeFrame.minX)
            #expect(abs(timeFrame.maxX - (296 - 14)) <= 0.5)
        }
    }

    @Test func allAgendaRowLuminanceContrastAcrossLightDarkAndHighContrastModes() throws {
        let width: CGFloat = 294
        let joinURL = try #require(URL(string: "https://zoom.us/j/81234567890"))
        let baseStart = date(calendar, 2026, 11, 20, 12, 0)
        let liveEvent = CalendarEvent(
            calendarItemIdentifier: "live",
            calendarID: "work",
            calendarTitle: "Work",
            title: "Live Standup",
            start: baseStart,
            end: baseStart.addingTimeInterval(3600),
            isAllDay: false,
            location: "Room 4B",
            color: CGColor(srgbRed: 0.1, green: 0.5, blue: 0.95, alpha: 1),
            participation: .accepted,
            meetingURL: joinURL
        )
        let tentativeEvent = CalendarEvent(
            calendarItemIdentifier: "tentative",
            calendarID: "personal",
            calendarTitle: "Personal",
            title: "Dentist",
            start: date(calendar, 2026, 11, 20, 15, 0),
            end: date(calendar, 2026, 11, 20, 16, 0),
            isAllDay: false,
            location: nil,
            color: CGColor(srgbRed: 0.9, green: 0.5, blue: 0.1, alpha: 1),
            participation: .tentative
        )
        let pastEvent = event(
            date(calendar, 2026, 11, 20, 9, 0),
            date(calendar, 2026, 11, 20, 10, 0),
            title: "Morning Sync"
        )
        let upcomingEvent = CalendarEvent(
            calendarItemIdentifier: "up",
            calendarID: "work",
            calendarTitle: "Work",
            title: "Planning",
            start: date(calendar, 2026, 11, 21, 10, 0),
            end: date(calendar, 2026, 11, 21, 11, 0),
            isAllDay: false,
            location: "Atrium",
            color: CGColor(srgbRed: 0.2, green: 0.7, blue: 0.4, alpha: 1),
            meetingURL: joinURL
        )
        let tentativeUpcomingEvent = CalendarEvent(
            calendarItemIdentifier: "up-tent",
            calendarID: "work",
            calendarTitle: "Work",
            title: "Tentative Planning",
            start: date(calendar, 2026, 11, 21, 14, 0),
            end: date(calendar, 2026, 11, 21, 15, 0),
            isAllDay: false,
            location: nil,
            color: CGColor(srgbRed: 0.9, green: 0.5, blue: 0.1, alpha: 1),
            participation: .tentative
        )

        let header = MenuDayHeaderView(full: "Today Friday 20 November", emphasizedRange: "Today Friday 20 November".range(of: "Today"), width: width)
        let sectionDisclosure = MenuDisclosureItemView(title: "Upcoming", detailWhenCollapsed: " · 3 this week", style: .section, width: width) { _ in }
        let earlierDisclosure = MenuDisclosureItemView(title: "2 earlier events", style: .subordinate, width: width) { _ in }
        let upcomingHeader = UpcomingDayHeaderView(
            full: "Tomorrow 21 Nov",
            emphasizedRange: "Tomorrow 21 Nov".range(of: "Tomorrow"),
            width: width,
            isFirst: true
        )
        let liveRow = EventMenuItemView(
            event: liveEvent,
            displayTitle: liveEvent.title,
            subtitleLines: ["12:00 – 13:00", "Room 4B"],
            isInProgress: true,
            isPast: false,
            width: width,
            onOpenEvent: { _ in },
            onJoinMeeting: { _ in }
        )
        let tentativeRow = EventMenuItemView(
            event: tentativeEvent,
            displayTitle: tentativeEvent.title,
            subtitleLines: ["15:00 – 16:00"],
            isInProgress: false,
            isPast: false,
            width: width,
            onOpenEvent: { _ in },
            onJoinMeeting: { _ in }
        )
        let pastRow = EventMenuItemView(
            event: pastEvent,
            displayTitle: pastEvent.title,
            subtitleLines: ["09:00 – 10:00"],
            isInProgress: false,
            isPast: true,
            width: width,
            onOpenEvent: { _ in },
            onJoinMeeting: { _ in }
        )
        let upcomingRow = UpcomingEventMenuItemView(
            event: upcomingEvent,
            dayLabel: "Tomorrow Saturday 21 November",
            timeText: "10:00",
            spokenTimeText: "10:00 – 11:00",
            venueText: "Atrium",
            namesCalendar: true,
            width: width,
            onOpenEvent: { _ in }
        )
        let tentativeUpcomingRow = UpcomingEventMenuItemView(
            event: tentativeUpcomingEvent,
            dayLabel: "Tomorrow Saturday 21 November",
            timeText: "14:00",
            spokenTimeText: "14:00 – 15:00",
            venueText: nil,
            namesCalendar: false,
            width: width,
            onOpenEvent: { _ in }
        )

        let rows: [NSView] = [
            header, sectionDisclosure, earlierDisclosure, upcomingHeader, liveRow, tentativeRow, pastRow, upcomingRow, tentativeUpcomingRow,
        ]
        var totalHeight: CGFloat = 12
        for row in rows {
            row.layoutSubtreeIfNeeded()
            totalHeight += row.intrinsicContentSize.height
        }
        let container = BackdropView(frame: NSRect(x: 0, y: 0, width: width, height: totalHeight))
        var yOffset: CGFloat = 12
        for row in rows.reversed() {
            let h = row.intrinsicContentSize.height
            row.frame = NSRect(x: 0, y: yOffset, width: width, height: h)
            container.addSubview(row)
            yOffset += h
        }

        let window = makeOffscreenWindow(width: width, height: totalHeight, contentView: container)
        defer { window.close() }

        let modes: [(name: NSAppearance.Name, isDark: Bool)] = [
            (.aqua, false),
            (.darkAqua, true),
            (.vibrantLight, false),
            (.vibrantDark, true),
            (.accessibilityHighContrastAqua, false),
            (.accessibilityHighContrastDarkAqua, true),
        ]

        var primaryContrastByAppearance: [NSAppearance.Name: CGFloat] = [:]
        var upcomingTitleContrastByAppearance: [NSAppearance.Name: CGFloat] = [:]
        var tentativeTitleContrastByAppearance: [NSAppearance.Name: CGFloat] = [:]
        var tertiaryContrastByAppearance: [NSAppearance.Name: CGFloat] = [:]
        var tickContrastByAppearance: [NSAppearance.Name: CGFloat] = [:]
        var ruleContrastByAppearance: [NSAppearance.Name: CGFloat] = [:]

        for mode in modes {
            let appearance = try #require(NSAppearance(named: mode.name))
            window.appearance = appearance
            container.layoutSubtreeIfNeeded()
            container.displayIfNeeded()

            let bitmap = try renderBitmap(of: container)
            // Sample unobstructed background strip in bottom margin of container.
            let bgSample = try srgbColor(at: CGPoint(x: 4, y: 4), in: container, bitmap: bitmap)
            let bgLuminance = relativeLuminance(bgSample)
            if mode.isDark {
                #expect(bgLuminance < 0.25, "Expected dark background for \(mode.name.rawValue), got L=\(bgLuminance)")
            } else {
                #expect(bgLuminance > 0.5, "Expected light background for \(mode.name.rawValue), got L=\(bgLuminance)")
            }

            // Header primary & secondary attributed colors
            let headerField = try #require(allTextFields(in: header).first)
            let headerAttr = headerField.attributedStringValue
            let todayColor = try #require(headerAttr.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
            let dateColor = try #require(headerAttr.attribute(.foregroundColor, at: headerAttr.length - 1, effectiveRange: nil) as? NSColor)
            let todayContrast = try contrastRatio(todayColor, over: bgSample, appearance: appearance)
            let dateContrast = try contrastRatio(dateColor, over: bgSample, appearance: appearance)
            #expect(todayContrast >= 4.5, "\(mode.name.rawValue) header primary contrast \(todayContrast)")
            #expect(dateContrast >= 3.0, "\(mode.name.rawValue) header date contrast \(dateContrast)")

            // Disclosure rows
            let sectionField = try #require(allTextFields(in: sectionDisclosure).first)
            let sectionTitleColor = try #require(
                sectionField.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
            )
            let sectionDetailColor = try #require(
                sectionField.attributedStringValue.attribute(.foregroundColor, at: sectionField.attributedStringValue.length - 1, effectiveRange: nil) as? NSColor
            )
            #expect(try contrastRatio(sectionTitleColor, over: bgSample, appearance: appearance) >= 3.0)
            let detailContrast = try contrastRatio(sectionDetailColor, over: bgSample, appearance: appearance)
            #expect(detailContrast >= 1.4, "\(mode.name.rawValue) section detail contrast \(detailContrast)")

            let earlierField = try #require(allTextFields(in: earlierDisclosure).first)
            let earlierColor = try #require(
                earlierField.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
            )
            #expect(try contrastRatio(earlierColor, over: bgSample, appearance: appearance) >= 1.4)

            // Concept 3 UpcomingDayHeaderView: weekday >= 3.0, date >= 1.4, hairline rule
            let upHeaderField = try #require(allTextFields(in: upcomingHeader).first)
            let upHeaderAttr = upHeaderField.attributedStringValue
            let upWeekdayColor = try #require(upHeaderAttr.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
            let upDateColor = try #require(upHeaderAttr.attribute(.foregroundColor, at: upHeaderAttr.length - 1, effectiveRange: nil) as? NSColor)
            #expect(try contrastRatio(upWeekdayColor, over: bgSample, appearance: appearance) >= 3.0)
            #expect(try contrastRatio(upDateColor, over: bgSample, appearance: appearance) >= 1.4)

            // Live event row + Now badge
            let liveFields = allTextFields(in: liveRow)
            let liveTitleField = try #require(liveFields.first { $0.stringValue == "Live Standup" })
            let liveSubtitleField = try #require(liveFields.first { $0.stringValue == "12:00 – 13:00" })
            let nowBadgeField = try #require(liveFields.first { $0.stringValue == String(localized: "Now") })
            let liveTitleContrast = try contrastRatio(try #require(liveTitleField.textColor), over: bgSample, appearance: appearance)
            #expect(liveTitleContrast >= 4.5, "\(mode.name.rawValue) live title contrast \(liveTitleContrast)")
            primaryContrastByAppearance[mode.name] = liveTitleContrast
            #expect(try contrastRatio(try #require(liveSubtitleField.textColor), over: bgSample, appearance: appearance) >= 3.0)
            let nowBadgeBg = try compositedSRGB(NSColor.controlAccentColor.withAlphaComponent(0.15), over: bgSample, appearance: appearance)
            let nowBadgeContrast = try contrastRatio(try #require(nowBadgeField.textColor), over: nowBadgeBg, appearance: appearance)
            #expect(nowBadgeContrast >= 2.2, "\(mode.name.rawValue) Now badge contrast \(nowBadgeContrast)")

            // Tentative badge
            let tentativeFields = allTextFields(in: tentativeRow)
            let tentativeBadgeField = try #require(tentativeFields.first { $0.stringValue == String(localized: "Tentative") })
            let tentativeBg = try compositedSRGB(.quaternaryLabelColor, over: bgSample, appearance: appearance)
            let tentativeContrast = try contrastRatio(try #require(tentativeBadgeField.textColor), over: tentativeBg, appearance: appearance)
            #expect(tentativeContrast >= 2.8, "\(mode.name.rawValue) Tentative badge contrast \(tentativeContrast)")

            // Past event row
            let pastFields = allTextFields(in: pastRow)
            let pastTitleField = try #require(pastFields.first { $0.stringValue == "Morning Sync" })
            let pastSubtitleField = try #require(pastFields.first { $0.stringValue == "09:00 – 10:00" })
            #expect(try contrastRatio(try #require(pastTitleField.textColor), over: bgSample, appearance: appearance) >= 3.0)
            #expect(try contrastRatio(try #require(pastSubtitleField.textColor), over: bgSample, appearance: appearance) >= 1.4)

            // Upcoming row (confirmed): title, time, venue, calendar, tick
            let upcomingFields = allTextFields(in: upcomingRow)
            let upcomingTitleField = try #require(upcomingFields.first { $0.stringValue == "Planning" })
            let upcomingTimeField = try #require(upcomingFields.first { $0.stringValue == "10:00" })
            let upcomingVenueField = try #require(upcomingFields.first { $0.stringValue == "Atrium" })
            let upcomingCalField = try #require(upcomingFields.first { $0.stringValue == "Work" })

            let upcomingTitleContrast = try contrastRatio(try #require(upcomingTitleField.textColor), over: bgSample, appearance: appearance)
            #expect(upcomingTitleContrast >= 4.5, "\(mode.name.rawValue) upcoming title contrast \(upcomingTitleContrast)")
            upcomingTitleContrastByAppearance[mode.name] = upcomingTitleContrast
            #expect(try contrastRatio(try #require(upcomingTimeField.textColor), over: bgSample, appearance: appearance) >= 3.0)
            #expect(try contrastRatio(try #require(upcomingVenueField.textColor), over: bgSample, appearance: appearance) >= 1.4)

            let calContrast = try contrastRatio(try #require(upcomingCalField.textColor), over: bgSample, appearance: appearance)
            #expect(calContrast >= 1.4)
            tertiaryContrastByAppearance[mode.name] = calContrast

            // Tentative upcoming row: softened title >= 4.5, time >= 3.0
            let tentativeUpcomingFields = allTextFields(in: tentativeUpcomingRow)
            let tentativeUpTitleField = try #require(tentativeUpcomingFields.first { $0.stringValue == "Tentative Planning" })
            let tentativeUpTimeField = try #require(tentativeUpcomingFields.first { $0.stringValue == "14:00" })
            let tentativeUpTitleContrast = try contrastRatio(try #require(tentativeUpTitleField.textColor), over: bgSample, appearance: appearance)
            #expect(tentativeUpTitleContrast >= 4.5, "\(mode.name.rawValue) tentative upcoming title contrast \(tentativeUpTitleContrast)")
            tentativeTitleContrastByAppearance[mode.name] = tentativeUpTitleContrast
            #expect(try contrastRatio(try #require(tentativeUpTimeField.textColor), over: bgSample, appearance: appearance) >= 3.0)

            tickContrastByAppearance[mode.name] = try contrastRatio(
                UpcomingEventMenuItemView.tickColor, over: bgSample, appearance: appearance
            )
            ruleContrastByAppearance[mode.name] = try contrastRatio(
                UpcomingDayHeaderView.ruleColor, over: bgSample, appearance: appearance
            )
        }

        // High-contrast appearances must equal or exceed standard appearances.
        #expect((primaryContrastByAppearance[.accessibilityHighContrastAqua] ?? 0) >= (primaryContrastByAppearance[.aqua] ?? 0))
        #expect((primaryContrastByAppearance[.accessibilityHighContrastDarkAqua] ?? 0) >= (primaryContrastByAppearance[.darkAqua] ?? 0))
        #expect((upcomingTitleContrastByAppearance[.accessibilityHighContrastAqua] ?? 0) >= (upcomingTitleContrastByAppearance[.aqua] ?? 0))
        #expect((upcomingTitleContrastByAppearance[.accessibilityHighContrastDarkAqua] ?? 0) >= (upcomingTitleContrastByAppearance[.darkAqua] ?? 0))
        #expect((tentativeTitleContrastByAppearance[.accessibilityHighContrastAqua] ?? 0) >= (tentativeTitleContrastByAppearance[.aqua] ?? 0))
        #expect((tentativeTitleContrastByAppearance[.accessibilityHighContrastDarkAqua] ?? 0) >= (tentativeTitleContrastByAppearance[.darkAqua] ?? 0))
        #expect((tertiaryContrastByAppearance[.accessibilityHighContrastAqua] ?? 0) >= (tertiaryContrastByAppearance[.aqua] ?? 0))
        #expect((tertiaryContrastByAppearance[.accessibilityHighContrastDarkAqua] ?? 0) >= (tertiaryContrastByAppearance[.darkAqua] ?? 0))
        #expect((tickContrastByAppearance[.accessibilityHighContrastAqua] ?? 0) >= (tickContrastByAppearance[.aqua] ?? 0))
        #expect((tickContrastByAppearance[.accessibilityHighContrastDarkAqua] ?? 0) >= (tickContrastByAppearance[.darkAqua] ?? 0))
        #expect((ruleContrastByAppearance[.accessibilityHighContrastAqua] ?? 0) >= (ruleContrastByAppearance[.aqua] ?? 0))
        #expect((ruleContrastByAppearance[.accessibilityHighContrastDarkAqua] ?? 0) >= (ruleContrastByAppearance[.darkAqua] ?? 0))
    }

    @Test func pillHighlightDrawsNeutralGrayAndPreservesVividCalendarBarColor() throws {
        let width: CGFloat = 294
        let vividEvent = CalendarEvent(
            calendarItemIdentifier: "vivid",
            calendarID: "work",
            calendarTitle: "Work",
            title: "Sprint Demo",
            start: date(calendar, 2026, 11, 20, 14, 0),
            end: date(calendar, 2026, 11, 20, 15, 0),
            isAllDay: false,
            location: nil,
            color: CGColor(srgbRed: 0.05, green: 0.45, blue: 1.0, alpha: 1.0)
        )
        let row = EventMenuItemView(
            event: vividEvent,
            displayTitle: vividEvent.title,
            subtitleLines: ["14:00 – 15:00"],
            isInProgress: false,
            isPast: false,
            width: width,
            onOpenEvent: { _ in },
            onJoinMeeting: { _ in }
        )
        row.frame = NSRect(origin: .zero, size: row.intrinsicContentSize)
        let container = BackdropView(frame: row.frame)
        container.addSubview(row)

        let window = makeOffscreenWindow(width: width, height: row.frame.height, contentView: container)
        defer { window.close() }

        for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try #require(NSAppearance(named: appearanceName))
            window.appearance = appearance

            row.setMenuHighlighted(false)
            container.layoutSubtreeIfNeeded()
            container.displayIfNeeded()
            let unhighlightedBitmap = try renderBitmap(of: container)
            // Point inside pill bounds (x: 8 is inside x >= 5 and left of bar x = 14).
            let pillProbe = container.convert(CGPoint(x: 8, y: row.bounds.midY), from: row)
            let baselinePixel = try srgbColor(at: pillProbe, in: container, bitmap: unhighlightedBitmap)

            row.setMenuHighlighted(true)
            container.displayIfNeeded()
            let highlightedBitmap = try renderBitmap(of: container)
            let pillPixel = try srgbColor(at: pillProbe, in: container, bitmap: highlightedBitmap)
            let barCenter = container.convert(CGPoint(x: row.colorBarFrame.midX, y: row.colorBarFrame.midY), from: row)
            let barPixel = try srgbColor(at: barCenter, in: container, bitmap: highlightedBitmap)

            #expect(pillPixel != baselinePixel, "Pill highlight should visibly alter pixel in \(appearanceName.rawValue)")
            #expect(
                pillPixel.saturationComponent < 0.05,
                "Expected neutral gray pill saturation < 0.05 in \(appearanceName.rawValue), got \(pillPixel.saturationComponent)"
            )
            #expect(
                barPixel.saturationComponent > 0.6,
                "Expected vivid calendar bar saturation > 0.6 in \(appearanceName.rawValue), got \(barPixel.saturationComponent)"
            )
        }
    }

    @Test func nonInProgressTentativePendingAndNowBadgesRenderExactCapsuleLabelsAndExclusivity() {
        let nowLabel = String(localized: "Now")
        let tentativeLabel = String(localized: "Tentative")
        let pendingLabel = String(localized: "Pending")

        func badges(participation: ParticipationStatus, isInProgress: Bool, isPast: Bool = false) -> [String] {
            let itemEvent = CalendarEvent(
                calendarItemIdentifier: UUID().uuidString,
                calendarID: "cal",
                calendarTitle: "Work",
                title: "Check-in",
                start: date(calendar, 2026, 11, 20, 12),
                end: date(calendar, 2026, 11, 20, 13),
                isAllDay: false,
                location: nil,
                color: CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1),
                participation: participation
            )
            let row = EventMenuItemView(
                event: itemEvent,
                displayTitle: itemEvent.title,
                subtitleLines: ["12:00 – 13:00"],
                isInProgress: isInProgress,
                isPast: isPast,
                width: 294,
                onOpenEvent: { _ in },
                onJoinMeeting: { _ in }
            )
            return row.renderedBadgeTitles
        }

        #expect(badges(participation: .tentative, isInProgress: false) == [tentativeLabel])
        #expect(badges(participation: .pending, isInProgress: false) == [pendingLabel])
        #expect(badges(participation: .accepted, isInProgress: false).isEmpty)
        #expect(badges(participation: .unknown, isInProgress: false).isEmpty)

        for status in [ParticipationStatus.accepted, .tentative, .pending, .unknown] {
            #expect(badges(participation: status, isInProgress: true) == [nowLabel])
        }
    }

    @Test func earlierDisclosureMouseDragCancelAndChevronFlip() throws {
        var toggleHistory: [Bool] = []
        let disclosure = MenuDisclosureItemView(
            title: DayAgendaLogic.earlierLabel(count: 2),
            style: .subordinate,
            width: 294
        ) { expanded in
            toggleHistory.append(expanded)
        }
        disclosure.frame = NSRect(origin: .zero, size: disclosure.intrinsicContentSize)

        let window = makeOffscreenWindow(width: 294, height: disclosure.frame.height, contentView: disclosure)
        defer { window.close() }
        disclosure.layoutSubtreeIfNeeded()

        let initialChevronData = try #require(disclosure.chevronImage?.tiffRepresentation)
        let inside = CGPoint(x: disclosure.bounds.midX, y: disclosure.bounds.midY)
        let outside = CGPoint(x: -20, y: -20)

        // Mouse down inside, drag outside, release outside -> cancels without toggling.
        try sendMouse(.leftMouseDown, at: inside, in: disclosure, window: window)
        #expect(disclosure.isPressed)
        #expect(disclosure.showsHighlight)
        #expect(!disclosure.isExpanded)

        try sendMouse(.leftMouseDragged, at: outside, in: disclosure, window: window)
        #expect(!disclosure.isPressed)
        #expect(!disclosure.showsHighlight)

        try sendMouse(.leftMouseUp, at: outside, in: disclosure, window: window)
        #expect(!disclosure.isPressed)
        #expect(!disclosure.isExpanded)
        #expect(toggleHistory.isEmpty)
        #expect(disclosure.chevronImage?.tiffRepresentation == initialChevronData)

        // Mouse down, drag inside, release inside -> toggles expanded and flips chevron.
        try sendMouse(.leftMouseDown, at: inside, in: disclosure, window: window)
        #expect(disclosure.isPressed)
        try sendMouse(.leftMouseDragged, at: CGPoint(x: 30, y: disclosure.bounds.midY), in: disclosure, window: window)
        #expect(disclosure.isPressed)
        try sendMouse(.leftMouseUp, at: inside, in: disclosure, window: window)
        #expect(!disclosure.isPressed)
        #expect(disclosure.isExpanded)
        #expect(toggleHistory == [true])
        let expandedChevronData = try #require(disclosure.chevronImage?.tiffRepresentation)
        #expect(expandedChevronData != initialChevronData)

        // Clicking again collapses and flips chevron back.
        try sendMouse(.leftMouseDown, at: inside, in: disclosure, window: window)
        try sendMouse(.leftMouseUp, at: inside, in: disclosure, window: window)
        #expect(!disclosure.isExpanded)
        #expect(toggleHistory == [true, false])
        #expect(disclosure.chevronImage?.tiffRepresentation == initialChevronData)
    }

    @Test func eventMenuItemViewMouseClickDistinguishesRowOpenFromJoinButton() throws {
        let joinURL = try #require(URL(string: "https://zoom.us/j/81234567890"))
        let base = meeting(12, title: "Sync")
        let itemEvent = CalendarEvent(
            calendarItemIdentifier: "sync",
            calendarID: "work",
            calendarTitle: "Work",
            title: "Sync",
            start: base.start,
            end: base.end,
            isAllDay: false,
            location: nil,
            color: base.color,
            meetingURL: joinURL
        )
        var openedEvents: [CalendarEvent] = []
        var joinedURLs: [URL] = []
        let row = EventMenuItemView(
            event: itemEvent,
            displayTitle: itemEvent.title,
            subtitleLines: ["12:00 – 13:00"],
            isInProgress: true,
            isPast: false,
            width: 294,
            onOpenEvent: { openedEvents.append($0) },
            onJoinMeeting: { joinedURLs.append($0) }
        )
        row.frame = NSRect(origin: .zero, size: row.intrinsicContentSize)

        let window = makeOffscreenWindow(width: 294, height: row.frame.height, contentView: row)
        defer { window.close() }
        row.layoutSubtreeIfNeeded()

        let joinButton = try #require(row.joinButton)
        let joinCenter = CGPoint(x: joinButton.frame.midX, y: joinButton.frame.midY)
        let rowPoint = CGPoint(x: 36, y: row.bounds.midY)
        #expect(!joinButton.frame.contains(rowPoint))

        // Mouse events on the row inside Join button bounds do not open the event.
        try sendMouse(.leftMouseDown, at: joinCenter, in: row, window: window)
        #expect(!row.isPressed)
        try sendMouse(.leftMouseUp, at: joinCenter, in: row, window: window)
        #expect(openedEvents.isEmpty)

        // Clicking Join button itself invokes onJoinMeeting, not onOpenEvent.
        joinButton.performClick(nil)
        #expect(joinedURLs == [joinURL])
        #expect(openedEvents.isEmpty)

        // Dragging from row body into Join button cancels row press.
        try sendMouse(.leftMouseDown, at: rowPoint, in: row, window: window)
        #expect(row.isPressed)
        try sendMouse(.leftMouseDragged, at: joinCenter, in: row, window: window)
        #expect(!row.isPressed)
        try sendMouse(.leftMouseUp, at: joinCenter, in: row, window: window)
        #expect(openedEvents.isEmpty)

        // Clicking the row body opens the event without triggering Join.
        try sendMouse(.leftMouseDown, at: rowPoint, in: row, window: window)
        #expect(row.isPressed)
        try sendMouse(.leftMouseUp, at: rowPoint, in: row, window: window)
        #expect(!row.isPressed)
        #expect(openedEvents == [itemEvent])
        #expect(joinedURLs == [joinURL])
    }

    @Test func eventRecordToMenuItemJoinFlowEnforcesMeetingLinkAllowlistAndOpener() throws {
        let now = date(calendar, 2026, 11, 20, 12, 15)
        let untrustedRecord = EventRecord(
            calendarItemIdentifier: "untrusted",
            title: "Phishing Invite",
            location: "http://zoom.us/j/123456789",
            start: date(calendar, 2026, 11, 20, 13),
            end: date(calendar, 2026, 11, 20, 14),
            isAllDay: false,
            isCanceled: false,
            isDeclinedByCurrentUser: false,
            url: URL(string: "https://evil.com/login"),
            notes: "javascript:alert(1)"
        )
        let trustedRecord = EventRecord(
            calendarItemIdentifier: "trusted",
            title: "Engineering Sync",
            location: "Room 2A",
            start: date(calendar, 2026, 11, 20, 12),
            end: date(calendar, 2026, 11, 20, 13),
            isAllDay: false,
            isCanceled: false,
            isDeclinedByCurrentUser: false,
            url: URL(string: "https://example.com/agenda"),
            notes: "Join: https://us02web.zoom.us/j/81234567890?pwd=xyz"
        )

        let color = CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
        let untrustedEvent = try #require(CalendarEvent(untrustedRecord, calendarID: "cal", calendarTitle: "Work", color: color))
        let trustedEvent = try #require(CalendarEvent(trustedRecord, calendarID: "cal", calendarTitle: "Work", color: color))
        #expect(untrustedEvent.meetingURL == nil)
        #expect(trustedEvent.meetingURL == URL(string: "https://us02web.zoom.us/j/81234567890?pwd=xyz"))

        var openedByWorkspace: [URL] = []
        let mockOpener: MeetingLinkOpener.Opener = { url, done in
            openedByWorkspace.append(url)
            done(nil)
        }

        let menu = items(
            [trustedEvent, untrustedEvent],
            now: now,
            onJoinMeeting: { url in
                MeetingLinkOpener.open(url, opener: mockOpener)
            }
        )
        let trustedRow = try #require(menu[1].view as? EventMenuItemView)
        let untrustedRow = try #require(menu[2].view as? EventMenuItemView)
        #expect(untrustedRow.joinButton == nil)

        let joinButton = try #require(trustedRow.joinButton)
        joinButton.performClick(nil)
        #expect(openedByWorkspace == [try #require(trustedEvent.meetingURL)])

        // Even if a CalendarEvent carries a spoofed URL directly, MeetingLinkOpener rejects it.
        let spoofedRaw = "https://zoom.us.evil.com/j/123"
        let spoofedURL = try #require(URL(string: spoofedRaw))
        let spoofedEvent = CalendarEvent(
            calendarItemIdentifier: "spoofed",
            calendarID: "cal",
            calendarTitle: "Work",
            title: "Spoofed",
            start: now,
            end: now.addingTimeInterval(3600),
            isAllDay: false,
            location: nil,
            color: color,
            meetingURL: spoofedURL
        )
        let spoofedRow = EventMenuItemView(
            event: spoofedEvent,
            displayTitle: spoofedEvent.title,
            subtitleLines: ["12:00 – 13:00"],
            isInProgress: true,
            isPast: false,
            width: 294,
            onOpenEvent: { _ in },
            onJoinMeeting: { url in
                #expect(!MeetingLinkOpener.open(url, opener: mockOpener))
            }
        )
        spoofedRow.joinClicked()
        #expect(openedByWorkspace == [try #require(trustedEvent.meetingURL)])
    }

    @Test func worstCaseRowsWith200CharTextBadgesJoinButtonAndCalendarNameStayPinnedAtMenuWidth() throws {
        let longTitle = String(repeating: "QuarterlyArchitectureAlignmentSyncWithoutSpaces_", count: 5)
        let longLocation = String(repeating: "BuildingFortyTwoNorthWingConferenceRoomAlpha_", count: 5)
        let longCalendar = String(repeating: "EnterpriseEngineeringProductRoadmapCalendar_", count: 5)
        #expect(longTitle.count > 200)
        #expect(longLocation.count > 200)
        #expect(longCalendar.count > 200)

        let joinURL = try #require(URL(string: "https://meet.google.com/abc-defg-hij"))
        let baseStart = date(calendar, 2026, 11, 21, 9, 30)

        for width in [CGFloat(210), CGFloat(294), CGFloat(316)] {
            let namedEvent = CalendarEvent(
                calendarItemIdentifier: "named",
                calendarID: "cal-1",
                calendarTitle: longCalendar,
                title: longTitle,
                start: baseStart,
                end: baseStart.addingTimeInterval(3600),
                isAllDay: false,
                location: longLocation,
                color: CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1),
                participation: .tentative,
                meetingURL: joinURL
            )
            let unnamedEvent = CalendarEvent(
                calendarItemIdentifier: "unnamed",
                calendarID: "cal-2",
                calendarTitle: "",
                title: longTitle,
                start: baseStart,
                end: baseStart.addingTimeInterval(3600),
                isAllDay: false,
                location: longLocation,
                color: CGColor(red: 0.9, green: 0.4, blue: 0.2, alpha: 1)
            )

            let header = MenuDayHeaderView(full: longTitle, emphasizedRange: nil, width: width)
            let upcomingHeaderFirst = UpcomingDayHeaderView(full: longTitle, emphasizedRange: nil, width: width, isFirst: true)
            let upcomingHeaderNext = UpcomingDayHeaderView(full: longTitle, emphasizedRange: nil, width: width, isFirst: false)
            let disclosure = MenuDisclosureItemView(
                title: longTitle,
                detailWhenCollapsed: " · 99 this week",
                style: .section,
                width: width
            ) { _ in }
            let liveJoinRow = EventMenuItemView(
                event: namedEvent,
                displayTitle: longTitle,
                subtitleLines: ["09:30 – 10:30 · \(longCalendar)", longLocation],
                isInProgress: true,
                isPast: false,
                namesCalendar: true,
                width: width,
                onOpenEvent: { _ in },
                onJoinMeeting: { _ in }
            )
            let tentativeRow = EventMenuItemView(
                event: namedEvent,
                displayTitle: longTitle,
                subtitleLines: ["09:30 – 10:30"],
                isInProgress: false,
                isPast: false,
                namesCalendar: false,
                width: width,
                onOpenEvent: { _ in },
                onJoinMeeting: { _ in }
            )
            let upcomingWithCalendar = UpcomingEventMenuItemView(
                event: namedEvent,
                dayLabel: "Saturday 21 November",
                timeText: "09:30",
                spokenTimeText: "09:30 – 10:30",
                venueText: longLocation,
                namesCalendar: true,
                width: width,
                onOpenEvent: { _ in }
            )
            let upcomingLongTime = UpcomingEventMenuItemView(
                event: namedEvent,
                dayLabel: "Saturday 21 November",
                timeText: "Until 11:45 PM",
                spokenTimeText: "Until 11:45 PM",
                venueText: longLocation,
                namesCalendar: true,
                width: width,
                onOpenEvent: { _ in }
            )
            let upcomingUnnamed = UpcomingEventMenuItemView(
                event: unnamedEvent,
                dayLabel: "Saturday 21 November",
                timeText: "09:30",
                spokenTimeText: "09:30 – 10:30",
                venueText: longLocation,
                namesCalendar: true,
                width: width,
                onOpenEvent: { _ in }
            )

            #expect(upcomingWithCalendar.frame.height == 38)
            #expect(upcomingWithCalendar.displayedCalendarTitle == longCalendar)
            #expect(upcomingLongTime.frame.height == 38)
            #expect(upcomingUnnamed.frame.height == 28)
            #expect(upcomingUnnamed.displayedCalendarTitle == nil)

            let views: [NSView] = [
                header, upcomingHeaderFirst, upcomingHeaderNext, disclosure, liveJoinRow, tentativeRow,
                upcomingWithCalendar, upcomingLongTime, upcomingUnnamed,
            ]
            for view in views {
                view.layoutSubtreeIfNeeded()
                #expect(view.fittingSize.width <= width + 0.5)
                #expect(abs(view.frame.width - width) <= 0.5)
                for descendant in allDescendants(of: view) {
                    let frameInRow = view.convert(descendant.bounds, from: descendant)
                    #expect(frameInRow.minX >= -0.5, "Subview overflowed left edge at width \(width): \(frameInRow)")
                    #expect(frameInRow.maxX <= width + 0.5, "Subview overflowed right edge at width \(width): \(frameInRow)")
                    #expect(frameInRow.minY >= -0.5, "Subview overflowed top edge at width \(width): \(frameInRow)")
                    #expect(frameInRow.maxY <= view.frame.height + 0.5, "Subview overflowed bottom edge at width \(width): \(frameInRow)")
                    #expect((descendant.layer?.borderWidth ?? 0) == 0)
                }
            }

            if width >= 294 {
                // Time label must remain intact at standard widths.
                #expect(upcomingWithCalendar.timeLabelFrameInSelf.width >= 31)
                #expect(upcomingLongTime.timeLabelFrameInSelf.width >= 60)
                #expect(upcomingWithCalendar.renderedBadgeTitles == [String(localized: "Tentative")])
            }
            for upcomingView in [upcomingWithCalendar, upcomingLongTime, upcomingUnnamed] {
                if let venueFrame = upcomingView.venueLabelFrameInSelf {
                    let tickFrame = try #require(upcomingView.separatorTickFrameInSelf)
                    #expect(upcomingView.titleLabelFrameInSelf.maxX < venueFrame.minX)
                    #expect(venueFrame.maxX < tickFrame.minX)
                    #expect(tickFrame.maxX < upcomingView.timeLabelFrameInSelf.minX)
                } else {
                    #expect(upcomingView.titleLabelFrameInSelf.maxX < upcomingView.timeLabelFrameInSelf.minX)
                }
            }

            let joinButton = try #require(liveJoinRow.joinButton)
            #expect(joinButton.frame.width > 0)
            #expect(joinButton.frame.maxX <= width)
            #expect(liveJoinRow.renderedBadgeTitles == [String(localized: "Now")])
            #expect(tentativeRow.renderedBadgeTitles == [String(localized: "Tentative")])
            #expect(upcomingUnnamed.renderedBadgeTitles.isEmpty)
        }
    }

    @Test func upcomingEventRowMouseDragCancelRTLLayoutHighlightAndAccessibility() throws {
        let width: CGFloat = 294
        let vividColor = CGColor(srgbRed: 0.05, green: 0.45, blue: 1.0, alpha: 1.0)
        let zoomURL = try #require(URL(string: "https://zoom.us/j/123456789"))
        let itemEvent = CalendarEvent(
            calendarItemIdentifier: "up-mouse",
            calendarID: "work",
            calendarTitle: "Work",
            title: "Design Review",
            start: date(calendar, 2026, 11, 21, 14, 0),
            end: date(calendar, 2026, 11, 21, 15, 0),
            isAllDay: false,
            location: "Atrium",
            color: vividColor,
            participation: .tentative,
            meetingURL: zoomURL
        )
        var openedEvents: [CalendarEvent] = []
        let row = UpcomingEventMenuItemView(
            event: itemEvent,
            dayLabel: "Tomorrow Saturday 21 November",
            timeText: "14:00",
            spokenTimeText: "14:00 – 15:00",
            venueText: "Atrium",
            namesCalendar: false,
            width: width,
            onOpenEvent: { openedEvents.append($0) }
        )
        row.frame = NSRect(origin: .zero, size: row.intrinsicContentSize)
        let container = BackdropView(frame: row.frame)
        container.addSubview(row)

        let window = makeOffscreenWindow(width: width, height: row.frame.height, contentView: container)
        defer { window.close() }
        container.layoutSubtreeIfNeeded()

        // Mouse drag outside cancels without opening; click inside opens event.
        let inside = CGPoint(x: row.bounds.midX, y: row.bounds.midY)
        let outside = CGPoint(x: -20, y: -20)
        try sendMouse(.leftMouseDown, at: inside, in: row, window: window)
        #expect(row.isPressed)
        try sendMouse(.leftMouseDragged, at: outside, in: row, window: window)
        #expect(!row.isPressed)
        try sendMouse(.leftMouseUp, at: outside, in: row, window: window)
        #expect(openedEvents.isEmpty)

        try sendMouse(.leftMouseDown, at: inside, in: row, window: window)
        try sendMouse(.leftMouseUp, at: inside, in: row, window: window)
        #expect(openedEvents == [itemEvent])

        // Accessibility contract
        #expect(row.isAccessibilityElement())
        #expect(row.accessibilityRole() == .button)
        #expect(row.accessibilityChildren()?.isEmpty == true)
        let label = try #require(row.accessibilityLabel())
        #expect(label == "Design Review, \(String(localized: "Tentative")), Tomorrow Saturday 21 November, 14:00 – 15:00, \(String(localized: "Video call")), Atrium, Work")
        #expect(row.accessibilityPerformPress())
        #expect(openedEvents.count == 2)

        // Neutral gray pill highlight preserves vivid 2.5 pt bar saturation across Aqua & Dark Aqua.
        let vividEvent = CalendarEvent(
            calendarItemIdentifier: "up-vivid",
            calendarID: "work",
            calendarTitle: "Work",
            title: "Sprint Demo",
            start: date(calendar, 2026, 11, 21, 14, 0),
            end: date(calendar, 2026, 11, 21, 15, 0),
            isAllDay: false,
            location: "Atrium",
            color: vividColor,
            participation: .accepted,
            meetingURL: zoomURL
        )
        let vividRow = UpcomingEventMenuItemView(
            event: vividEvent,
            dayLabel: "Tomorrow Saturday 21 November",
            timeText: "14:00",
            spokenTimeText: "14:00 – 15:00",
            venueText: "Atrium",
            namesCalendar: false,
            width: width,
            onOpenEvent: { _ in }
        )
        vividRow.frame = NSRect(origin: .zero, size: vividRow.intrinsicContentSize)
        let vividContainer = BackdropView(frame: vividRow.frame)
        vividContainer.addSubview(vividRow)
        let vividWindow = makeOffscreenWindow(width: width, height: vividRow.frame.height, contentView: vividContainer)
        defer { vividWindow.close() }
        vividContainer.layoutSubtreeIfNeeded()

        for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try #require(NSAppearance(named: appearanceName))
            vividWindow.appearance = appearance

            vividRow.setMenuHighlighted(false)
            vividContainer.displayIfNeeded()
            let unhighlighted = try renderBitmap(of: vividContainer)
            let pillProbe = vividContainer.convert(CGPoint(x: 8, y: vividRow.bounds.midY), from: vividRow)
            let baseline = try srgbColor(at: pillProbe, in: vividContainer, bitmap: unhighlighted)

            vividRow.setMenuHighlighted(true)
            vividContainer.displayIfNeeded()
            let highlighted = try renderBitmap(of: vividContainer)
            let pillPixel = try srgbColor(at: pillProbe, in: vividContainer, bitmap: highlighted)
            let barCenter = vividContainer.convert(CGPoint(x: vividRow.colorBarFrame.midX, y: vividRow.colorBarFrame.midY), from: vividRow)
            let barPixel = try srgbColor(at: barCenter, in: vividContainer, bitmap: highlighted)

            #expect(pillPixel != baseline)
            #expect(pillPixel.saturationComponent < 0.05)
            #expect(barPixel.saturationComponent > 0.6)
            vividRow.setMenuHighlighted(false)
        }

        // RTL flips leading bar/title/video to the right and time/tick/venue to the left.
        let rtlRow = UpcomingEventMenuItemView(
            event: vividEvent,
            dayLabel: "السبت ٢١ نوفمبر",
            timeText: "14:00",
            spokenTimeText: "14:00 – 15:00",
            venueText: "Atrium",
            namesCalendar: false,
            width: width,
            onOpenEvent: { _ in }
        )
        rtlRow.userInterfaceLayoutDirection = .rightToLeft
        rtlRow.layoutSubtreeIfNeeded()
        #expect(rtlRow.colorBarFrame.maxX > width - 20)
        #expect(rtlRow.timeLabelFrameInSelf.minX <= 14.5)
        let rtlTick = try #require(rtlRow.separatorTickFrameInSelf)
        let rtlVenue = try #require(rtlRow.venueLabelFrameInSelf)
        #expect(rtlRow.timeLabelFrameInSelf.maxX < rtlTick.minX)
        #expect(rtlTick.maxX < rtlVenue.minX)
        #expect(rtlVenue.maxX < rtlRow.titleLabelFrameInSelf.minX)

        // Both compact visual timeText ("All-day", "Until ...", "14:00") and VoiceOver spokenTimeText render cleanly.
        let nov21 = date(calendar, 2026, 11, 21)
        let gbLocale = Locale(identifier: "en_GB")
        let multiDayAllDay = event(nov21, date(calendar, 2026, 11, 25), allDay: true, title: "Conference")
        let overnight = event(date(calendar, 2026, 11, 20, 22), date(calendar, 2026, 11, 21, 9, 30), title: "Overnight")
        let afternoon = event(date(calendar, 2026, 11, 21, 14, 0), date(calendar, 2026, 11, 21, 15, 0), title: "Workshop")
        let overnightExpected = EventLayout.timeText(for: overnight, on: nov21, calendar: calendar, locale: gbLocale)
        let afternoonExpected = EventLayout.timeText(for: afternoon, on: nov21, calendar: calendar, locale: gbLocale)
        let timeExpectations: [(CalendarEvent, String, String)] = [
            (multiDayAllDay, String(localized: "All-day"), EventLayout.timeText(for: multiDayAllDay, on: nov21, calendar: calendar, locale: gbLocale)),
            (overnight, overnightExpected, overnightExpected),
            (afternoon, "14:00", afternoonExpected),
        ]
        for (sampleEvent, expectedVisual, expectedSpoken) in timeExpectations {
            let visualTime = DayAgendaLogic.compactStartTimeText(for: sampleEvent, on: nov21, calendar: calendar, locale: gbLocale)
            let spokenTime = EventLayout.timeText(for: sampleEvent, on: nov21, calendar: calendar, locale: gbLocale)
            #expect(visualTime == expectedVisual)
            #expect(spokenTime == expectedSpoken)
            let timeRow = UpcomingEventMenuItemView(
                event: sampleEvent,
                dayLabel: "Tomorrow",
                timeText: visualTime,
                spokenTimeText: spokenTime,
                venueText: nil,
                namesCalendar: false,
                width: width,
                onOpenEvent: { _ in }
            )
            #expect(timeRow.timeText == expectedVisual)
            #expect(timeRow.spokenTimeText == expectedSpoken)
            #expect(timeRow.accessibilityLabel()?.contains(expectedSpoken) == true)
        }
    }

    @Test func highContrastMonochromeColorsBoostAlphasAndContrastAndBarAlphaReflectsParticipation() throws {
        let pairs: [(standard: NSAppearance.Name, highContrast: NSAppearance.Name, isDark: Bool)] = [
            (.aqua, .accessibilityHighContrastAqua, false),
            (.vibrantLight, .accessibilityHighContrastVibrantLight, false),
            (.darkAqua, .accessibilityHighContrastDarkAqua, true),
            (.vibrantDark, .accessibilityHighContrastVibrantDark, true),
        ]

        func srgb(_ color: NSColor, under appearance: NSAppearance) throws -> NSColor {
            var resolved: NSColor?
            appearance.performAsCurrentDrawingAppearance {
                resolved = color.usingColorSpace(.sRGB)
            }
            return try #require(resolved)
        }

        for pair in pairs {
            let baseAppearance = try #require(NSAppearance(named: pair.standard))
            let bg = NSColor.windowBackgroundColor

            let stdRule = try srgb(UpcomingDayHeaderView.ruleColor(for: pair.standard), under: baseAppearance)
            let hcRule = try srgb(UpcomingDayHeaderView.ruleColor(for: pair.highContrast), under: baseAppearance)
            #expect(abs(stdRule.alphaComponent - (pair.isDark ? 0.09 : 0.08)) < 0.005)
            #expect(abs(hcRule.alphaComponent - 0.22) < 0.005)
            #expect(try contrastRatio(hcRule, over: bg, appearance: baseAppearance)
                > contrastRatio(stdRule, over: bg, appearance: baseAppearance))

            let stdTick = try srgb(UpcomingEventMenuItemView.tickColor(for: pair.standard), under: baseAppearance)
            let hcTick = try srgb(UpcomingEventMenuItemView.tickColor(for: pair.highContrast), under: baseAppearance)
            #expect(abs(stdTick.alphaComponent - (pair.isDark ? 0.16 : 0.15)) < 0.005)
            #expect(abs(hcTick.alphaComponent - 0.30) < 0.005)
            #expect(try contrastRatio(hcTick, over: bg, appearance: baseAppearance)
                > contrastRatio(stdTick, over: bg, appearance: baseAppearance))

            let stdConfirmed = try srgb(UpcomingEventMenuItemView.titleColor(for: pair.standard, participation: .accepted), under: baseAppearance)
            let hcConfirmed = try srgb(UpcomingEventMenuItemView.titleColor(for: pair.highContrast, participation: .accepted), under: baseAppearance)
            #expect(abs(stdConfirmed.alphaComponent - 0.90) < 0.005)
            #expect(abs(hcConfirmed.alphaComponent - 1.00) < 0.005)

            let stdTentative = try srgb(UpcomingEventMenuItemView.titleColor(for: pair.standard, participation: .tentative), under: baseAppearance)
            let hcTentative = try srgb(UpcomingEventMenuItemView.titleColor(for: pair.highContrast, participation: .tentative), under: baseAppearance)
            #expect(abs(stdTentative.alphaComponent - 0.80) < 0.005)
            #expect(abs(hcTentative.alphaComponent - 0.95) < 0.005)

            let helperColor = try srgb(
                NSColor.monochromeColor(
                    for: pair.highContrast,
                    lightAlpha: 0.05,
                    darkAlpha: 0.06,
                    highContrastLightAlpha: 0.25,
                    highContrastDarkAlpha: 0.30
                ),
                under: baseAppearance
            )
            #expect(abs(helperColor.alphaComponent - (pair.isDark ? 0.30 : 0.25)) < 0.005)
        }

        // UpcomingEventMenuItemView colorBarColor resolves 0.90 alpha for accepted/unknown vs 0.45 for tentative/pending.
        let expectations: [(ParticipationStatus, CGFloat)] = [
            (.accepted, 0.90),
            (.unknown, 0.90),
            (.tentative, 0.45),
            (.pending, 0.45),
        ]
        for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try #require(NSAppearance(named: appearanceName))
            for (status, expectedAlpha) in expectations {
                let calEvent = CalendarEvent(
                    calendarItemIdentifier: "bar-\(status)",
                    calendarID: "work",
                    calendarTitle: "Work",
                    title: "Check",
                    start: date(calendar, 2026, 11, 21, 10, 0),
                    end: date(calendar, 2026, 11, 21, 11, 0),
                    isAllDay: false,
                    location: nil,
                    color: CGColor(srgbRed: 0.2, green: 0.5, blue: 0.9, alpha: 1.0),
                    participation: status
                )
                let row = UpcomingEventMenuItemView(
                    event: calEvent,
                    dayLabel: "Saturday 21 November",
                    timeText: "10:00",
                    namesCalendar: false,
                    width: 294,
                    onOpenEvent: { _ in }
                )
                let resolvedBar = try srgb(try #require(row.colorBarColor), under: appearance)
                #expect(abs(resolvedBar.alphaComponent - expectedAlpha) < 0.02)
            }
        }
    }

    @Test func beyondCapOverflowSubmenuAppendsSeparatorAndCalendarLinkAndSubmenuItemsHaveBarsAndCalendarNames() throws {
        let now = date(calendar, 2026, 11, 20, 7, 0)
        let extraBeyondCap = 3
        let totalCount = EventLayout.maxEventsPerDay + extraBeyondCap
        var dayEvents = DayEvents()
        for index in 0..<totalCount {
            let entry = CalendarEvent(
                calendarItemIdentifier: "ev-\(index)",
                calendarID: "work",
                calendarTitle: "Work",
                title: "Sync \(index)",
                start: date(calendar, 2026, 11, 20, 15, 0),
                end: date(calendar, 2026, 11, 20, 16, 0),
                isAllDay: false,
                location: "Room \(index)",
                color: CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
            )
            dayEvents.append(entry, cap: EventLayout.maxEventsPerDay)
        }

        let target = Target()
        let day = calendar.startOfDay(for: now)
        let selection = DaySelection(day: day, today: day, now: now, calendar: calendar, events: dayEvents, width: 296)
        let menu = DayEventMenuItems.items(
            for: selection,
            namesCalendar: true,
            fitter: TextFitter(menuWidth: 296),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: target,
            openEvent: #selector(Target.open(_:)),
            openCalendar: #selector(Target.open(_:))
        )

        let expectedOverflow = EventLayout.maxEventsPerDay - DayEventMenuItems.maxShownEvents
        let moreItem = try #require(menu.last)
        #expect(moreItem.title == DayAgendaLogic.moreLabel(count: expectedOverflow + extraBeyondCap))

        let submenu = try #require(moreItem.submenu)
        submenu.delegate?.menuNeedsUpdate?(submenu)

        // Expected submenu items: `expectedOverflow` events + separator + calendar link.
        #expect(submenu.items.count == expectedOverflow + 2)
        let eventItems = Array(submenu.items.prefix(expectedOverflow))
        for item in eventItems {
            #expect(item.representedObject is CalendarEvent)
            #expect(item.image != nil)
            #expect(item.image?.accessibilityDescription == "Work")
            #expect(item.preferredImageVisibility == .visible)
            #expect(item.subtitle?.contains("Work") == true)
        }
        #expect(submenu.items[expectedOverflow].isSeparatorItem)
        let calendarLink = submenu.items[expectedOverflow + 1]
        #expect(calendarLink.title == CalendarApp.appleCalendar.moreEventsTitle(extraBeyondCap))
        #expect(calendarLink.action == #selector(Target.open(_:)))
        #expect(calendarLink.target === target)
    }

    @Test func theUpcomingCountCountsAMultiDayEventOnce() throws {
        let today = date(calendar, 2026, 11, 20)
        let vacation = event(date(calendar, 2026, 11, 21), date(calendar, 2026, 11, 28), allDay: true, title: "Vacation")
        let dentist = event(date(calendar, 2026, 11, 23, 10), date(calendar, 2026, 11, 23, 11), title: "Dentist")
        let dayStarts = [today] + AgendaRange.windowDays(after: today, calendar: calendar)
        let eventsByDay = EventLayout.group(
            [vacation, dentist], dayStarts: dayStarts, end: EventLayout.nextDay(after: dayStarts.last!, calendar: calendar)
        )
        let upcomingDays = AgendaRange.upcomingGroups(
            mode: .upcomingWeek, selectedDay: today, today: today, selectedUpcomingCount: 0,
            eventsByDay: eventsByDay, calendar: calendar
        )
        let menu = items([], now: date(calendar, 2026, 11, 20, 10), isUpcomingExpanded: false, upcomingDays: upcomingDays)
        let disclosure = try #require(menu.last?.view as? MenuDisclosureItemView)
        #expect(disclosure.accessibilityLabel() == String(localized: "Upcoming") + DayAgendaLogic.upcomingDetail(count: 2))
    }
}
