import AppKit
import Foundation

/// Builds the selected day's (and optional upcoming week's) agenda items below the calendar inside
/// `NSMenu`: a promoted `MenuDayHeaderView`, a quiet inline disclosure for earlier events,
/// interactive `EventMenuItemView` rows for Today, and a collapsible muted `Upcoming · N this week`
/// disclosure with sentence-case day sub-headers and single-line `CompactUpcomingEventView` rows.
@MainActor
enum DayEventMenuItems {
    /// Upcoming events listed inline before collapsing the rest under "N more events".
    static let maxShownEvents = DayAgendaLogic.maxInlineEvents

    /// One upcoming-day lookahead section (sentence-case sub-header + compact single-line rows).
    struct UpcomingGroup {
        let header: NSMenuItem
        let rows: [NSMenuItem]
    }

    /// Convenience helper building all items up to `limit` (ignoring overflow screen trimming).
    static func items(
        for selection: DaySelection,
        limit: Int = maxShownEvents,
        isUpcomingExpanded: Bool = true,
        namesCalendar: Bool = NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor,
        fitter: TextFitter,
        bars: BarImages,
        calendarApp: CalendarApp,
        target: AnyObject,
        openEvent: Selector,
        openCalendar: Selector,
        onOpenEvent: ((CalendarEvent) -> Void)? = nil,
        onJoinMeeting: ((URL) -> Void)? = nil,
        onToggleEarlier: ((NSMenuItem, Bool, @escaping () -> [NSMenuItem]) -> Void)? = nil,
        onToggleUpcoming: ((NSMenuItem, Bool, @escaping () -> [NSMenuItem]) -> Void)? = nil
    ) -> [NSMenuItem] {
        parts(
            for: selection,
            maxLimit: limit,
            isUpcomingExpanded: isUpcomingExpanded,
            namesCalendar: namesCalendar,
            fitter: fitter,
            bars: bars,
            calendarApp: calendarApp,
            target: target,
            openEvent: openEvent,
            openCalendar: openCalendar,
            onOpenEvent: onOpenEvent,
            onJoinMeeting: onJoinMeeting,
            onToggleEarlier: onToggleEarlier,
            onToggleUpcoming: onToggleUpcoming
        )?.items(limit: limit) ?? []
    }

    /// The selected day's items split into parts so `StatusItemController` can trim upcoming rows
    /// to fit the screen without rebuilding the rest.
    struct Parts {
        let header: NSMenuItem
        /// One row per upcoming event up to `maxLimit`, or the empty-day message row alone.
        let rows: [NSMenuItem]
        /// Whether `rows` are event rows (droppable when fitting) rather than an empty-day row.
        let rowsAreEvents: Bool
        /// Overflow row after `rows` for a shown-row `limit`: "N more events" or the calendar link.
        let trailing: (_ limit: Int) -> [NSMenuItem]
        /// Subordinate inline disclosure toggle item for today's finished events (`[]` if none).
        let earlierDisclosure: [NSMenuItem]
        /// Divider before lookahead upcoming-week section (`nil` when there are no upcoming events).
        let upcomingSeparator: NSMenuItem?
        /// Wi-Fi-style muted `"Upcoming · 5 this week"` disclosure item.
        let upcomingDisclosure: NSMenuItem?
        /// Initial expansion state for `upcomingDisclosure`.
        let isUpcomingExpanded: Bool
        /// Lookahead upcoming-week day groups.
        let upcomingGroups: [UpcomingGroup]

        var leading: [NSMenuItem] { [header] + earlierDisclosure }

        var totalUpcomingGroupRows: Int {
            upcomingGroups.reduce(0) { $0 + $1.rows.count }
        }

        func visibleUpcomingItems(maxRows: Int? = nil) -> [NSMenuItem] {
            guard !upcomingGroups.isEmpty else { return [] }
            var remaining = maxRows ?? totalUpcomingGroupRows
            guard remaining > 0 else { return [] }
            var items: [NSMenuItem] = []
            for group in upcomingGroups {
                let taken = Array(group.rows.prefix(remaining))
                guard !taken.isEmpty else { break }
                items.append(group.header)
                items.append(contentsOf: taken)
                remaining -= taken.count
                if remaining == 0 { break }
            }
            return items
        }

        func items(
            limit: Int,
            maxUpcomingRows: Int? = nil,
            includeUpcomingSection: Bool = true
        ) -> [NSMenuItem] {
            let shownRows = rowsAreEvents ? Array(rows.prefix(max(limit, 0))) : rows
            var result = leading + shownRows + trailing(limit)
            guard includeUpcomingSection, let upcomingDisclosure, let upcomingSeparator else {
                return result
            }
            if isUpcomingExpanded {
                let rowLimit = maxUpcomingRows ?? totalUpcomingGroupRows
                if rowLimit > 0 {
                    result.append(upcomingSeparator)
                    result.append(upcomingDisclosure)
                    result.append(contentsOf: visibleUpcomingItems(maxRows: rowLimit))
                }
            } else {
                result.append(upcomingSeparator)
                result.append(upcomingDisclosure)
            }
            return result
        }
    }

    /// Nil without calendar access (no items at all).
    static func parts(
        for selection: DaySelection,
        maxLimit: Int = maxShownEvents,
        isUpcomingExpanded: Bool = true,
        namesCalendar: Bool = NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor,
        fitter: TextFitter,
        bars: BarImages,
        calendarApp: CalendarApp,
        target: AnyObject,
        openEvent: Selector,
        openCalendar: Selector,
        onOpenEvent: ((CalendarEvent) -> Void)? = nil,
        onJoinMeeting: ((URL) -> Void)? = nil,
        onToggleEarlier: ((NSMenuItem, Bool, @escaping () -> [NSMenuItem]) -> Void)? = nil,
        onToggleUpcoming: ((NSMenuItem, Bool, @escaping () -> [NSMenuItem]) -> Void)? = nil
    ) -> Parts? {
        guard let state = DayAgendaLogic.state(for: selection, limit: maxLimit) else { return nil }
        let split = selection.split
        let openHandler: (CalendarEvent) -> Void = onOpenEvent ?? { event in
            calendarApp.show(event)
        }
        let joinHandler: (URL) -> Void = onJoinMeeting ?? { url in
            MeetingLinkOpener.open(url)
        }

        func inlineEventItem(
            _ event: CalendarEvent,
            on day: Date,
            isUpcoming: Bool,
            target: AnyObject?
        ) -> NSMenuItem {
            let fittedTitle = fitter.title(event.title)
            let lines = DayAgendaLogic.subtitleLines(
                for: event,
                on: day,
                calendar: selection.calendar,
                namesCalendar: namesCalendar
            )
            let isInProgress = isUpcoming
                && selection.calendar.isDate(day, inSameDayAs: selection.now)
                && event.isInProgress(at: selection.now)

            let item = NSMenuItem(title: fittedTitle, action: openEvent, keyEquivalent: "")
            item.target = target
            item.representedObject = event
            item.subtitle = lines.joined(separator: "\n")
            // Let Auto Layout NSTextField truncate to the actual row width instead of TextFitter's
            // narrower submenu estimate.
            item.view = EventMenuItemView(
                event: event,
                displayTitle: event.title,
                subtitleLines: lines,
                isInProgress: isInProgress,
                isPast: !isUpcoming,
                namesCalendar: namesCalendar,
                width: selection.width,
                onOpenEvent: openHandler,
                onJoinMeeting: joinHandler
            )
            return item
        }

        func compactUpcomingItem(
            _ event: CalendarEvent,
            group: AgendaRange.UpcomingDayGroup,
            target: AnyObject?
        ) -> NSMenuItem {
            let fittedTitle = fitter.title(event.title)
            let timeText = DayAgendaLogic.compactStartTimeText(
                for: event,
                on: group.day,
                calendar: selection.calendar
            )
            let locationText = DayAgendaLogic.compactLocationText(for: event)
            let item = NSMenuItem(title: fittedTitle, action: openEvent, keyEquivalent: "")
            item.target = target
            item.representedObject = event
            item.subtitle = timeText
            item.view = CompactUpcomingEventView(
                event: event,
                dayLabel: group.title,
                timeText: timeText,
                locationText: locationText,
                namesCalendar: namesCalendar,
                width: selection.width,
                onOpenEvent: openHandler
            )
            return item
        }

        func buildUpcomingGroups(target: AnyObject?) -> [UpcomingGroup] {
            selection.upcomingDays.enumerated().map { index, group in
                let compactTitle = DayAgendaLogic.compactUpcomingDayTitle(
                    for: group.day,
                    today: selection.today,
                    calendar: selection.calendar
                )
                let subheaderItem = NSMenuItem(title: compactTitle, action: nil, keyEquivalent: "")
                subheaderItem.isEnabled = false
                subheaderItem.view = MenuSubheaderView(
                    title: compactTitle,
                    width: selection.width,
                    isFirst: index == 0
                )
                return UpcomingGroup(
                    header: subheaderItem,
                    rows: group.events.map { compactUpcomingItem($0, group: group, target: target) }
                )
            }
        }

        func submenuEventItem(_ event: CalendarEvent, on day: Date, target: AnyObject?) -> NSMenuItem {
            let title = fitter.title(event.title)
            let lines = DayAgendaLogic.subtitleLines(
                for: event,
                on: day,
                calendar: selection.calendar,
                namesCalendar: namesCalendar
            ).map(fitter.subtitle)
            let item = NSMenuItem(title: title, action: openEvent, keyEquivalent: "")
            item.target = target
            item.representedObject = event
            item.subtitle = lines.joined(separator: "\n")
            item.image = bars.image(event.color, subtitleLines: lines.count, description: event.calendarTitle)
            item.preferredImageVisibility = .visible
            return item
        }

        func calendarLinkItem(target: AnyObject?) -> NSMenuItem {
            let item = NSMenuItem(title: calendarApp.moreEventsTitle(state.beyondCap), action: openCalendar, keyEquivalent: "")
            item.target = target
            return item
        }

        let headerParts = DayAgendaLogic.dayHeaderParts(
            for: selection.day,
            today: selection.today,
            calendar: selection.calendar
        )
        let header = NSMenuItem(title: headerParts.full, action: nil, keyEquivalent: "")
        header.isEnabled = false
        header.view = MenuDayHeaderView(
            full: headerParts.full,
            emphasizedRange: headerParts.emphasizedRange,
            width: selection.width
        )

        var rows: [NSMenuItem] = []
        if let emptyMessage = state.emptyMessage {
            let empty = NSMenuItem(
                title: DayAgendaLogic.emptyMessageText(emptyMessage),
                action: nil,
                keyEquivalent: ""
            )
            empty.isEnabled = false
            rows.append(empty)
        } else {
            rows = state.inlineUpcoming.map { inlineEventItem($0, on: selection.day, isUpcoming: true, target: target) }
        }

        var earlierDisclosure: [NSMenuItem] = []
        if !state.past.isEmpty {
            let pastEvents = state.past
            let disclosureTitle = DayAgendaLogic.earlierLabel(count: pastEvents.count)
            let disclosureItem = NSMenuItem(title: disclosureTitle, action: nil, keyEquivalent: "")
            disclosureItem.view = MenuDisclosureItemView(
                title: disclosureTitle,
                style: .subordinate,
                width: selection.width
            ) { [weak disclosureItem, weak target] isExpanded in
                guard let disclosureItem else { return }
                onToggleEarlier?(disclosureItem, isExpanded) {
                    pastEvents.map { inlineEventItem($0, on: selection.day, isUpcoming: false, target: target) }
                }
            }
            earlierDisclosure.append(disclosureItem)
        }

        let upcomingTotalCount = selection.upcomingDays.reduce(0) { $0 + $1.events.count }
        let upcomingGroups = isUpcomingExpanded ? buildUpcomingGroups(target: target) : []
        let upcomingSeparator = selection.upcomingDays.isEmpty ? nil : NSMenuItem.separator()
        var upcomingDisclosure: NSMenuItem?
        if upcomingTotalCount > 0 {
            let upcomingTitle = String(localized: "Upcoming")
            let detail = DayAgendaLogic.upcomingDetail(count: upcomingTotalCount)
            let item = NSMenuItem(title: upcomingTitle, action: nil, keyEquivalent: "")
            item.view = MenuDisclosureItemView(
                title: upcomingTitle,
                detailWhenCollapsed: detail,
                detailWhenExpanded: detail,
                initiallyExpanded: isUpcomingExpanded,
                style: .section,
                width: selection.width
            ) { [weak item, weak target] isExpanded in
                guard let item else { return }
                onToggleUpcoming?(item, isExpanded) {
                    buildUpcomingGroups(target: target).flatMap { [$0.header] + $0.rows }
                }
            }
            upcomingDisclosure = item
        }

        return Parts(
            header: header,
            rows: rows,
            rowsAreEvents: !split.upcoming.isEmpty,
            trailing: { [weak target] limit in
                let overflow = Array(split.upcoming.dropFirst(min(max(limit, 0), split.upcoming.count)))
                if !overflow.isEmpty {
                    let title = DayAgendaLogic.moreLabel(count: overflow.count + state.beyondCap)
                    return [LazySubmenu.item(title: title) { [weak target] in
                        var more = overflow.map { submenuEventItem($0, on: selection.day, target: target) }
                        if state.beyondCap > 0 { more += [.separator(), calendarLinkItem(target: target)] }
                        return more
                    }]
                }
                return state.beyondCap > 0 ? [calendarLinkItem(target: target)] : []
            },
            earlierDisclosure: earlierDisclosure,
            upcomingSeparator: upcomingSeparator,
            upcomingDisclosure: upcomingDisclosure,
            isUpcomingExpanded: isUpcomingExpanded,
            upcomingGroups: upcomingGroups
        )
    }

    /// The most event rows that fit, from `start` down: `fits(limit)` measures the menu with that many
    /// rows (and the overflow item already in it). At least zero.
    static func fittingLimit(start: Int, fits: (Int) -> Bool) -> Int {
        var limit = max(start, 0)
        while limit > 0, !fits(limit) { limit -= 1 }
        return limit
    }

    /// "Today Friday 20 November", or just the date beyond tomorrow, with
    /// the year when it isn't this year. `locale` is for tests; nil uses the
    /// shared formatter.
    static func headerTitle(for selection: DaySelection, locale: Locale? = nil) -> String {
        DayAgendaLogic.headerTitle(for: selection, locale: locale)
    }
}
