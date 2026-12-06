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

    @Test func upcomingRowsForALimitDropTrailingGroupsWithoutOrphanHeaders() throws {
        let saturday = date(calendar, 2026, 11, 21)
        let sunday = date(calendar, 2026, 11, 22)
        let groups = [
            AgendaRange.UpcomingDayGroup(day: saturday, title: "Tomorrow", events: [
                event(date(calendar, 2026, 11, 21, 9), date(calendar, 2026, 11, 21, 10), title: "Sat 1"),
                event(date(calendar, 2026, 11, 21, 11), date(calendar, 2026, 11, 21, 12), title: "Sat 2"),
            ]),
            AgendaRange.UpcomingDayGroup(day: sunday, title: "Sunday", events: [
                event(date(calendar, 2026, 11, 22, 9), date(calendar, 2026, 11, 22, 10), title: "Sun 1"),
                event(date(calendar, 2026, 11, 22, 11), date(calendar, 2026, 11, 22, 12), title: "Sun 2"),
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
        #expect(rows.count == 4)
        #expect(rows.allItems.count == 6)

        let three = rows.items(3)
        #expect(three.map { $0.view is MenuSubheaderView } == [true, false, false, true, false])
        #expect(three.compactMap { ($0.representedObject as? CalendarEvent)?.title } == ["Sat 1", "Sat 2", "Sun 1"])
        let two = rows.items(2)
        #expect(two.count == 3)
        #expect(!(two.last?.view is MenuSubheaderView))
        #expect(rows.items(0).isEmpty)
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

    @Test func upcomingDaysUseOption1BDisclosureCompactRowsAndThisWeekDetail() throws {
        let tomorrow = date(calendar, 2026, 11, 21)
        let joinURL = try #require(URL(string: "https://meet.example.com/tomorrow"))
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
        #expect(!disclosure.isExpanded)
        #expect(disclosure.accessibilityLabel() == String(localized: "Upcoming") + DayAgendaLogic.upcomingDetail(count: 1))
        // Collapsed state holds no expanded upcoming event rows yet.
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
        let subheader = try #require(revealedUpcoming[0].view as? MenuSubheaderView)
        #expect(revealedUpcoming[0].title.isEmpty)
        let subheaderLabel = try #require(subheader.accessibilityLabel())
        #expect(!subheaderLabel.isEmpty)
        #expect(subheaderLabel != subheaderLabel.uppercased())
        let compactRow = try #require(revealedUpcoming[1].view as? CompactUpcomingEventView)
        #expect(compactRow.frame.height == 28)
        #expect((revealedUpcoming[1].representedObject as? CalendarEvent)?.title == "Tomorrow Sync")
        // Future rows do not duplicate Today's Join button affordance.
        #expect(compactRow.subviews.allSatisfy { !($0 is NSButton) })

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
        #expect(!trimmed.contains { $0.view is CompactUpcomingEventView })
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
                if let compactView = item.view as? CompactUpcomingEventView {
                    collected.append(compactView.event.title)
                }
                return collected
            }
            #expect(!texts.contains { $0.unicodeScalars.contains(where: isBad) })
            #expect(!all.contains { $0.title.contains("\n") })
            #expect(!all.compactMap { ($0.view as? EventMenuItemView)?.displayTitle }.contains { $0.contains("\n") })
        }
    }

    @Test func multiDayUpcomingSubheadersAndMidGroupVisibleUpcomingItems() throws {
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
        let firstSubheader = try #require(built.upcomingGroups[0].header.view as? MenuSubheaderView)
        let secondSubheader = try #require(built.upcomingGroups[1].header.view as? MenuSubheaderView)
        #expect(firstSubheader.frame.height == 20)
        #expect(secondSubheader.frame.height == 24)

        #expect(built.visibleUpcomingItems(maxRows: 0).isEmpty)
        let midGroup = built.visibleUpcomingItems(maxRows: 3)
        // Day 1 header + 2 rows + Day 2 header + 1 row (stopping mid-group before S2).
        #expect(midGroup.count == 5)
        #expect(midGroup[0] === built.upcomingGroups[0].header)
        #expect((midGroup[1].representedObject as? CalendarEvent)?.title == "T1")
        #expect((midGroup[2].representedObject as? CalendarEvent)?.title == "T2")
        #expect(midGroup[3] === built.upcomingGroups[1].header)
        #expect((midGroup[4].representedObject as? CalendarEvent)?.title == "S1")
    }

    @Test func compactUpcomingRowShows38ptWithCalendarNameAndStatusBadgesInAccessibility() throws {
        let tomorrow = date(calendar, 2026, 11, 21)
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
            participation: .tentative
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
        let group = AgendaRange.UpcomingDayGroup(
            day: tomorrow,
            title: "Tomorrow Saturday 21 November",
            events: [tentative, pending]
        )
        let built = items(
            [],
            now: date(calendar, 2026, 11, 20, 12),
            isUpcomingExpanded: true,
            namesCalendar: true,
            upcomingDays: [group]
        )
        let compactRows = built.compactMap { $0.view as? CompactUpcomingEventView }
        try #require(compactRows.count == 2)
        #expect(compactRows[0].frame.height == 38)
        #expect(compactRows[1].frame.height == 38)

        let tentativeLabel = try #require(compactRows[0].accessibilityLabel())
        #expect(tentativeLabel.contains(String(localized: "Tentative")))
        #expect(tentativeLabel.contains("Work"))

        let pendingLabel = try #require(compactRows[1].accessibilityLabel())
        #expect(pendingLabel.contains(String(localized: "Pending")))
        #expect(pendingLabel.contains("Personal"))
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
        // Expected order: header, earlierDisclosure, 8 upcoming rows, 2 more events, separator, Upcoming, subheader, Market
        #expect(full[0] === built.header)
        #expect(full[1] === built.earlierDisclosure[0])
        for index in 2..<10 {
            #expect(full[index].view is EventMenuItemView)
        }
        #expect(full[10].title == DayAgendaLogic.moreLabel(count: 2))
        #expect(full[11].isSeparatorItem)
        #expect(full[12] === built.upcomingDisclosure)
        #expect(full[13] === built.upcomingGroups[0].header)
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

        #expect(menu[0].view is MenuDayHeaderView)
        #expect(menu[1].view is MenuDisclosureItemView)
        #expect(menu[2].title == String(localized: "No more events today"))
        #expect(menu[3].isSeparatorItem)
        #expect(menu[4].view is MenuDisclosureItemView)
        #expect(menu[5].view is MenuSubheaderView)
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

    @Test func compactUpcomingTitleStaysDynamicAcrossDarkAndLightAppearances() throws {
        let dark = try #require(NSAppearance(named: .darkAqua))
        let light = try #require(NSAppearance(named: .aqua))
        let base = event(date(calendar, 2026, 11, 21, 11), date(calendar, 2026, 11, 21, 12), title: "Market")

        var createdView: CompactUpcomingEventView?
        dark.performAsCurrentDrawingAppearance {
            createdView = CompactUpcomingEventView(
                event: base,
                dayLabel: "Tomorrow",
                timeText: "11:00",
                namesCalendar: false,
                width: 296,
                onOpenEvent: { _ in }
            )
        }
        let view = try #require(createdView)
        let color = try #require(view.titleTextColor)

        var lightResolved: NSColor?
        light.performAsCurrentDrawingAppearance {
            lightResolved = color.usingColorSpace(.sRGB)
        }
        let lightSRGB = try #require(lightResolved)
        #expect(lightSRGB.redComponent < 0.2)
        #expect(lightSRGB.greenComponent < 0.2)
        #expect(lightSRGB.blueComponent < 0.2)
        #expect(abs(lightSRGB.alphaComponent - 0.88) < 0.02)

        var darkResolved: NSColor?
        dark.performAsCurrentDrawingAppearance {
            darkResolved = color.usingColorSpace(.sRGB)
        }
        let darkSRGB = try #require(darkResolved)
        #expect(darkSRGB.redComponent > 0.8)
        #expect(darkSRGB.greenComponent > 0.8)
        #expect(darkSRGB.blueComponent > 0.8)
        #expect(abs(darkSRGB.alphaComponent - 0.88) < 0.02)
    }

    @Test func compactUpcomingRowRightAlignsTimeShowsTruncatedLocationWithTickAndOmitsTightLocations() throws {
        let base = event(date(calendar, 2026, 11, 21, 9, 30), date(calendar, 2026, 11, 21, 10, 30), title: "Sprint kickoff")

        for width in [CGFloat(294), CGFloat(316)] {
            let withLocation = CompactUpcomingEventView(
                event: base,
                dayLabel: "Monday 30 Nov",
                timeText: "9:30",
                locationText: "Room 4.02",
                namesCalendar: false,
                width: width,
                onOpenEvent: { _ in }
            )
            withLocation.layoutSubtreeIfNeeded()

            #expect(abs(withLocation.titleLabelFrameInSelf.minX - 25) <= 0.5)
            #expect(abs(withLocation.timeLabelFrameInSelf.maxX - (width - 14)) <= 1.0)
            #expect(withLocation.displayedLocationText == "Room 4.02")
            #expect(withLocation.hasSeparatorTick)
            let locFrame = try #require(withLocation.locationLabelFrameInSelf)
            #expect(locFrame.minX >= withLocation.titleLabelFrameInSelf.maxX + 7.5)
            #expect(locFrame.maxX <= withLocation.timeLabelFrameInSelf.minX - 12.5)
            #expect(withLocation.accessibilityChildren()?.isEmpty == true)
            #expect(withLocation.accessibilityLabel()?.contains("Room 4.02") == true)

            let withoutLocation = CompactUpcomingEventView(
                event: base,
                dayLabel: "Sunday 29 Nov",
                timeText: "17:00",
                locationText: nil,
                namesCalendar: false,
                width: width,
                onOpenEvent: { _ in }
            )
            withoutLocation.layoutSubtreeIfNeeded()
            #expect(withoutLocation.displayedLocationText == nil)
            #expect(!withoutLocation.hasSeparatorTick)
            #expect(abs(withoutLocation.timeLabelFrameInSelf.maxX - (width - 14)) <= 1.0)
        }

        // When available Title + Location width falls below 120 pt (e.g. narrow width + long time), omit location & tick.
        let tightRow = CompactUpcomingEventView(
            event: base,
            dayLabel: "Monday 30 Nov",
            timeText: "Until 11:45 PM",
            locationText: "Conference Room",
            namesCalendar: false,
            width: 210,
            onOpenEvent: { _ in }
        )
        tightRow.layoutSubtreeIfNeeded()
        #expect(tightRow.displayedLocationText == nil)
        #expect(!tightRow.hasSeparatorTick)
        #expect(abs(tightRow.timeLabelFrameInSelf.maxX - (210 - 14)) <= 1.0)
    }

    @MainActor
    @Test func customAgendaRowsNeverExpandFittingWidthBeyondMenuWidth() {
        let width: CGFloat = 294
        let longTitle = String(repeating: "Quarterly Planning Alignment Architecture Sync ", count: 5)
        let longLocation = String(repeating: "Building 4 Floor 12 Conference Room Alpha ", count: 5)
        let base = event(
            date(calendar, 2026, 11, 21, 9, 30),
            date(calendar, 2026, 11, 21, 10, 30),
            title: longTitle
        )

        let header = MenuDayHeaderView(full: longTitle, emphasizedRange: nil, width: width)
        let subheader = MenuSubheaderView(title: longTitle, width: width, isFirst: false)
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
        let compactRow = CompactUpcomingEventView(
            event: base,
            dayLabel: "Saturday 21 Nov",
            timeText: "09:30",
            locationText: longLocation,
            namesCalendar: true,
            width: width,
            onOpenEvent: { _ in }
        )

        let views: [NSView] = [header, subheader, disclosure, eventRow, compactRow]
        for view in views {
            view.layoutSubtreeIfNeeded()
            #expect(view.fittingSize.width <= width + 0.5)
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

    @Test func goldenAgendaOrderAndOption3Contract() throws {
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

        // Expanded state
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

        let tomorrowSubheader = try #require(expanded[6].view as? MenuSubheaderView)
        #expect(expanded[6].title.isEmpty)
        let tomorrowLabel = try #require(tomorrowSubheader.accessibilityLabel())
        #expect(!tomorrowLabel.contains("·"))
        #expect((expanded[7].view as? CompactUpcomingEventView)?.event.title == "Tomorrow Briefing")

        let mondaySubheader = try #require(expanded[8].view as? MenuSubheaderView)
        #expect(expanded[8].title.isEmpty)
        let mondayLabel = try #require(mondaySubheader.accessibilityLabel())
        #expect(!mondayLabel.contains("·"))
        #expect((expanded[9].view as? CompactUpcomingEventView)?.event.title == "Design Sync")
        #expect((expanded[10].view as? CompactUpcomingEventView)?.event.title == "Roadmap Review")

        for rowIndex in [7, 9, 10] {
            let compactRow = try #require(expanded[rowIndex].view as? CompactUpcomingEventView)
            compactRow.layoutSubtreeIfNeeded()
            #expect(compactRow.hasSeparatorTick)
            let displayedLoc = try #require(compactRow.displayedLocationText)
            #expect(!displayedLoc.isEmpty)
            let titleFrame = compactRow.titleLabelFrameInSelf
            let locFrame = try #require(compactRow.locationLabelFrameInSelf)
            let tickFrame = try #require(compactRow.separatorTickFrameInSelf)
            let timeFrame = compactRow.timeLabelFrameInSelf
            #expect(titleFrame.maxX < locFrame.minX)
            #expect(locFrame.maxX < tickFrame.minX)
            #expect(tickFrame.maxX < timeFrame.minX)
            #expect(abs(timeFrame.maxX - (296 - 14)) <= 1.0)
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
            color: CGColor(srgbRed: 0.2, green: 0.7, blue: 0.4, alpha: 1)
        )

        let header = MenuDayHeaderView(full: "Today Friday 20 November", emphasizedRange: "Today Friday 20 November".range(of: "Today"), width: width)
        let sectionDisclosure = MenuDisclosureItemView(title: "Upcoming", detailWhenCollapsed: " · 3 this week", style: .section, width: width) { _ in }
        let earlierDisclosure = MenuDisclosureItemView(title: "2 earlier events", style: .subordinate, width: width) { _ in }
        let subheader = MenuSubheaderView(title: "Tomorrow 21 Nov", width: width, isFirst: true)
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
        let compactRow = CompactUpcomingEventView(
            event: upcomingEvent,
            dayLabel: "Tomorrow 21 Nov",
            timeText: "10:00",
            locationText: "Atrium",
            namesCalendar: true,
            width: width,
            onOpenEvent: { _ in }
        )

        let rows: [NSView] = [
            header, sectionDisclosure, earlierDisclosure, subheader, liveRow, tentativeRow, pastRow, compactRow,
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
        var tertiaryContrastByAppearance: [NSAppearance.Name: CGFloat] = [:]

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

            // Subheader
            let subheaderField = try #require(allTextFields(in: subheader).first)
            let subheaderColor = try #require(subheaderField.textColor)
            let subheaderContrast = try contrastRatio(subheaderColor, over: bgSample, appearance: appearance)
            #expect(subheaderContrast >= 1.4, "\(mode.name.rawValue) subheader contrast \(subheaderContrast)")
            tertiaryContrastByAppearance[mode.name] = subheaderContrast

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

            // Compact upcoming row: title, time, location, calendar, tick
            let compactFields = allTextFields(in: compactRow)
            let compactTitleField = try #require(compactFields.first { $0.stringValue == "Planning" })
            let compactTimeField = try #require(compactFields.first { $0.stringValue == "10:00" })
            let compactLocField = try #require(compactFields.first { $0.stringValue == "Atrium" })
            let compactCalField = try #require(compactFields.first { $0.stringValue == "Work" })
            #expect(try contrastRatio(try #require(compactTitleField.textColor), over: bgSample, appearance: appearance) >= 4.5)
            #expect(try contrastRatio(try #require(compactTimeField.textColor), over: bgSample, appearance: appearance) >= 3.0)
            #expect(try contrastRatio(try #require(compactLocField.textColor), over: bgSample, appearance: appearance) >= 1.4)
            #expect(try contrastRatio(try #require(compactCalField.textColor), over: bgSample, appearance: appearance) >= 1.4)
            let tickColor = try #require(compactRow.separatorTickColor)
            let tickContrast = try contrastRatio(tickColor, over: bgSample, appearance: appearance)
            #expect(tickContrast > 1.1, "\(mode.name.rawValue) tick contrast \(tickContrast)")
        }

        // High-contrast appearances must equal or exceed standard appearances.
        #expect((primaryContrastByAppearance[.accessibilityHighContrastAqua] ?? 0) >= (primaryContrastByAppearance[.aqua] ?? 0))
        #expect((primaryContrastByAppearance[.accessibilityHighContrastDarkAqua] ?? 0) >= (primaryContrastByAppearance[.darkAqua] ?? 0))
        #expect((tertiaryContrastByAppearance[.accessibilityHighContrastAqua] ?? 0) >= (tertiaryContrastByAppearance[.aqua] ?? 0))
        #expect((tertiaryContrastByAppearance[.accessibilityHighContrastDarkAqua] ?? 0) >= (tertiaryContrastByAppearance[.darkAqua] ?? 0))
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

        for width in [CGFloat(294), CGFloat(316)] {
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
            let subheader = MenuSubheaderView(title: longTitle, width: width, isFirst: false)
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
            let compactWithCalendar = CompactUpcomingEventView(
                event: namedEvent,
                dayLabel: "Saturday 21 Nov",
                timeText: "09:30",
                locationText: longLocation,
                namesCalendar: true,
                width: width,
                onOpenEvent: { _ in }
            )
            let compactUnnamed = CompactUpcomingEventView(
                event: unnamedEvent,
                dayLabel: "Saturday 21 Nov",
                timeText: "09:30",
                locationText: longLocation,
                namesCalendar: true,
                width: width,
                onOpenEvent: { _ in }
            )

            #expect(compactWithCalendar.frame.height == 38)
            #expect(compactWithCalendar.displayedCalendarTitle == longCalendar)
            #expect(compactUnnamed.frame.height == 28)
            #expect(compactUnnamed.displayedCalendarTitle == nil)

            let views: [NSView] = [
                header, subheader, disclosure, liveJoinRow, tentativeRow, compactWithCalendar, compactUnnamed,
            ]
            for view in views {
                view.layoutSubtreeIfNeeded()
                #expect(view.fittingSize.width <= width + 0.5)
                #expect(abs(view.frame.width - width) <= 0.5)
                for descendant in allDescendants(of: view) {
                    let frameInRow = view.convert(descendant.bounds, from: descendant)
                    #expect(frameInRow.minX >= -0.5, "Subview overflowed left edge at width \(width): \(frameInRow)")
                    #expect(frameInRow.maxX <= width + 0.5, "Subview overflowed right edge at width \(width): \(frameInRow)")
                    #expect((descendant.layer?.borderWidth ?? 0) == 0)
                }
            }

            let joinButton = try #require(liveJoinRow.joinButton)
            #expect(joinButton.frame.width > 0)
            #expect(joinButton.frame.maxX <= width)
            #expect(liveJoinRow.renderedBadgeTitles == [String(localized: "Now")])
            #expect(tentativeRow.renderedBadgeTitles == [String(localized: "Tentative")])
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
