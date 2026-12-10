import AppKit
import Foundation

/// Builds the selected day's (and optional upcoming week's) agenda items below the calendar inside
/// `NSMenu`: a promoted `MenuDayHeaderView`, a quiet inline disclosure for earlier events,
/// interactive `EventMenuItemView` rows for Today, and a collapsible muted `Upcoming · N this week`
/// disclosure with Concept 3 `UpcomingDayHeaderView` sections and single-row `UpcomingEventMenuItemView`s.
@MainActor
enum DayEventMenuItems {
    /// Upcoming events listed inline before collapsing the rest under "N more events".
    static let maxShownEvents = DayAgendaLogic.maxInlineEvents

    /// One upcoming-day lookahead section (two-tone hairline-ruled day header + single-row event rows).
    struct UpcomingGroup {
        let header: NSMenuItem
        let rows: [NSMenuItem]
    }

    /// An inline disclosure's rows, sliced to however many fit on screen.
    struct DisclosureRows {
        /// Rows the section can show, not counting day headers or an overflow item.
        let count: Int
        /// The items for `limit` rows (`0...count`), with any day headers or overflow item.
        let items: (_ limit: Int) -> [NSMenuItem]

        /// The items for every row.
        var allItems: [NSMenuItem] { items(count) }
    }

    /// `groups`' rows up to `maxRows` event rows (all when nil), prepending each visible
    /// group's `header` strictly when that group receives at least one row.
    static func visibleUpcomingItems(_ groups: [UpcomingGroup], maxRows: Int? = nil) -> [NSMenuItem] {
        guard !groups.isEmpty else { return [] }
        var remaining = maxRows ?? groups.reduce(0) { $0 + $1.rows.count }
        guard remaining > 0 else { return [] }
        var items: [NSMenuItem] = []
        for group in groups {
            let taken = Array(group.rows.prefix(remaining))
            guard !taken.isEmpty else { continue }
            items.append(group.header)
            items.append(contentsOf: taken)
            remaining -= taken.count
            if remaining == 0 { break }
        }
        return items
    }

    /// Convenience helper building all items up to `limit` (ignoring overflow screen trimming).
    static func items(
        for selection: DaySelection,
        limit: Int = maxShownEvents,
        isUpcomingExpanded: Bool = true,
        isEarlierExpanded: Bool = false,
        namesCalendar: Bool = NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor,
        fitter: TextFitter,
        bars: BarImages,
        calendarApp: CalendarApp,
        target: AnyObject,
        openEvent: Selector,
        openCalendar: Selector,
        onOpenEvent: ((CalendarEvent) -> Void)? = nil,
        onJoinMeeting: ((URL) -> Void)? = nil,
        onToggleEarlier: ((NSMenuItem, Bool, @escaping () -> DisclosureRows) -> Void)? = nil,
        onToggleUpcoming: ((NSMenuItem, Bool, @escaping () -> DisclosureRows) -> Void)? = nil
    ) -> [NSMenuItem] {
        parts(
            for: selection,
            maxLimit: limit,
            isUpcomingExpanded: isUpcomingExpanded,
            isEarlierExpanded: isEarlierExpanded,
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
        /// Whether `earlierDisclosure` starts expanded; its rows aren't in `items(...)` but are
        /// inserted by expanding it once the rest of the menu is fitted.
        let isEarlierExpanded: Bool
        /// Builds the rows under `earlierDisclosure` (nil when there are no finished events).
        let earlierRows: (() -> DisclosureRows)?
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
            DayEventMenuItems.visibleUpcomingItems(upcomingGroups, maxRows: maxRows)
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
        isEarlierExpanded: Bool = false,
        namesCalendar: Bool = NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor,
        fitter: TextFitter,
        bars: BarImages,
        calendarApp: CalendarApp,
        target: AnyObject,
        openEvent: Selector,
        openCalendar: Selector,
        onOpenEvent: ((CalendarEvent) -> Void)? = nil,
        onJoinMeeting: ((URL) -> Void)? = nil,
        onToggleEarlier: ((NSMenuItem, Bool, @escaping () -> DisclosureRows) -> Void)? = nil,
        onToggleUpcoming: ((NSMenuItem, Bool, @escaping () -> DisclosureRows) -> Void)? = nil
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
            let lines = DayAgendaLogic.subtitleLines(
                for: event,
                on: day,
                calendar: selection.calendar,
                namesCalendar: namesCalendar
            )
            let isInProgress = isUpcoming
                && selection.calendar.isDate(day, inSameDayAs: selection.now)
                && event.isInProgress(at: selection.now)

            // Custom-view items leave `title` and `subtitle` empty so AppKit does not measure
            // hidden strings for the menu's shared column width; accessibility comes from `view`.
            let item = NSMenuItem(title: "", action: openEvent, keyEquivalent: "")
            item.target = target
            item.representedObject = event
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

        func upcomingEventItem(
            _ event: CalendarEvent,
            group: AgendaRange.UpcomingDayGroup,
            target: AnyObject?
        ) -> NSMenuItem {
            let timeText = DayAgendaLogic.compactStartTimeText(
                for: event,
                on: group.day,
                calendar: selection.calendar
            )
            let spokenTimeText = EventLayout.timeText(
                for: event,
                on: group.day,
                calendar: selection.calendar
            )
            let venueText = DayAgendaLogic.upcomingVenueText(for: event)
            let item = NSMenuItem(title: "", action: openEvent, keyEquivalent: "")
            item.target = target
            item.representedObject = event
            item.view = UpcomingEventMenuItemView(
                event: event,
                dayLabel: group.title,
                timeText: timeText,
                spokenTimeText: spokenTimeText,
                venueText: venueText,
                namesCalendar: namesCalendar,
                width: selection.width,
                onOpenEvent: openHandler
            )
            return item
        }

        func buildUpcomingGroups(target: AnyObject?) -> [UpcomingGroup] {
            selection.upcomingDays
                .filter { !$0.events.isEmpty }
                .enumerated()
                .map { index, group in
                    let headerParts = DayAgendaLogic.compactUpcomingDayParts(
                        for: group.day,
                        today: selection.today,
                        calendar: selection.calendar
                    )
                    let headerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
                    headerItem.isEnabled = false
                    headerItem.view = UpcomingDayHeaderView(
                        full: headerParts.full,
                        emphasizedRange: headerParts.emphasizedRange,
                        width: selection.width,
                        isFirst: index == 0
                    )
                    return UpcomingGroup(
                        header: headerItem,
                        rows: group.events.map {
                            upcomingEventItem($0, group: group, target: target)
                        }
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

        func calendarLinkItem(target: AnyObject?, topLevel: Bool) -> NSMenuItem {
            let raw = calendarApp.moreEventsTitle(state.beyondCap)
            let title = topLevel ? fitter.topLevelTitle(raw) : fitter.title(raw)
            let item = NSMenuItem(title: title, action: openCalendar, keyEquivalent: "")
            item.target = target
            return item
        }

        /// Every past row is built once; the most recent `limit` stay inline, below a lazy
        /// "N more earlier events" submenu holding the rest.
        func earlierRows(_ pastEvents: [CalendarEvent], target: AnyObject?) -> DisclosureRows {
            let rows = pastEvents.map { inlineEventItem($0, on: selection.day, isUpcoming: false, target: target) }
            return DisclosureRows(count: rows.count) { [weak target] limit in
                let split = DayAgendaLogic.earlierRows(pastEvents, inlineLimit: limit)
                let inline = Array(rows.suffix(split.inline.count))
                guard !split.overflow.isEmpty else { return inline }
                let title = DayAgendaLogic.moreEarlierLabel(count: split.overflow.count)
                let overflow = LazySubmenu.item(title: title) { [weak target] in
                    split.overflow.map { submenuEventItem($0, on: selection.day, target: target) }
                }
                return [overflow] + inline
            }
        }

        let headerParts = DayAgendaLogic.dayHeaderParts(
            for: selection.day,
            today: selection.today,
            calendar: selection.calendar
        )
        let header = NSMenuItem(title: "", action: nil, keyEquivalent: "")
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
        var makeEarlierRows: (() -> DisclosureRows)?
        if !state.past.isEmpty {
            let pastEvents = state.past
            let disclosureTitle = DayAgendaLogic.earlierLabel(count: pastEvents.count)
            let disclosureItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            disclosureItem.view = MenuDisclosureItemView(
                title: disclosureTitle,
                initiallyExpanded: isEarlierExpanded,
                style: .subordinate,
                width: selection.width
            ) { [weak disclosureItem, weak target] isExpanded in
                guard let disclosureItem else { return }
                onToggleEarlier?(disclosureItem, isExpanded) {
                    earlierRows(pastEvents, target: target)
                }
            }
            earlierDisclosure.append(disclosureItem)
            makeEarlierRows = { [weak target] in earlierRows(pastEvents, target: target) }
        }

        let upcomingTotalCount = selection.upcomingDays.reduce(0) { $0 + $1.events.count }
        let upcomingGroups = isUpcomingExpanded ? buildUpcomingGroups(target: target) : []
        let upcomingSeparator = upcomingTotalCount > 0 ? NSMenuItem.separator() : nil
        var upcomingDisclosure: NSMenuItem?
        if upcomingTotalCount > 0 {
            let upcomingTitle = String(localized: "Upcoming")
            let detail = DayAgendaLogic.upcomingDetail(count: upcomingTotalCount)
            let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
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
                    let groups = buildUpcomingGroups(target: target)
                    return DisclosureRows(count: groups.reduce(0) { $0 + $1.rows.count }) { limit in
                        visibleUpcomingItems(groups, maxRows: limit)
                    }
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
                        if state.beyondCap > 0 { more += [.separator(), calendarLinkItem(target: target, topLevel: false)] }
                        return more
                    }]
                }
                return state.beyondCap > 0 ? [calendarLinkItem(target: target, topLevel: true)] : []
            },
            earlierDisclosure: earlierDisclosure,
            isEarlierExpanded: isEarlierExpanded && !earlierDisclosure.isEmpty,
            earlierRows: makeEarlierRows,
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
