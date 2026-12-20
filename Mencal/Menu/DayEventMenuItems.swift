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

    /// An inline disclosure's rows, sliced to however many fit on screen or hosted in a scroll view.
    struct DisclosureRows {
        /// Rows the section can show, not counting day headers or an overflow item.
        let count: Int
        /// Predicted height in points for `limit` rows (`0...count`), without allocating submenus.
        private let measure: (_ limit: Int, _ metrics: MenuHeightMetrics) -> CGFloat
        /// Builds a height-constrained scrollable replacement (e.g. `UpcomingScrollMenuItemView`) when
        /// all rows don't fit inline within `maxHeight`, or `nil` when `maxHeight` is too small.
        let scrollableItems: ((_ maxHeight: CGFloat, _ metrics: MenuHeightMetrics) -> [NSMenuItem]?)?
        /// The items for `limit` rows (`0...count`), with any day headers or overflow item.
        let items: (_ limit: Int) -> [NSMenuItem]

        init(
            count: Int,
            measure: ((_ limit: Int, _ metrics: MenuHeightMetrics) -> CGFloat)? = nil,
            scrollableItems: ((_ maxHeight: CGFloat, _ metrics: MenuHeightMetrics) -> [NSMenuItem]?)? = nil,
            items: @escaping (_ limit: Int) -> [NSMenuItem]
        ) {
            self.count = count
            self.measure = measure ?? { limit, metrics in metrics.height(of: items(limit)) }
            self.scrollableItems = scrollableItems
            self.items = items
        }

        /// The items for every row.
        var allItems: [NSMenuItem] { items(count) }

        func height(_ limit: Int, _ metrics: MenuHeightMetrics) -> CGFloat {
            measure(limit, metrics)
        }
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

    /// Predicted height in points of `visibleUpcomingItems(groups, maxRows: maxRows)` without allocating arrays.
    static func visibleUpcomingHeight(
        _ groups: [UpcomingGroup],
        maxRows: Int? = nil,
        metrics: MenuHeightMetrics
    ) -> CGFloat {
        guard !groups.isEmpty else { return 0 }
        var remaining = maxRows ?? groups.reduce(0) { $0 + $1.rows.count }
        guard remaining > 0 else { return 0 }
        var height: CGFloat = 0
        for group in groups {
            let takenCount = min(group.rows.count, remaining)
            guard takenCount > 0 else { continue }
            height += metrics.height(of: group.header)
            height += group.rows.prefix(takenCount).reduce(0) { $0 + metrics.height(of: $1) }
            remaining -= takenCount
            if remaining == 0 { break }
        }
        return height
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
        /// Events past `EventLayout.maxEventsPerDay`.
        let beyondCap: Int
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
        /// Lookahead upcoming-week rows (native when fitting, scrollable when overflowing).
        let upcomingRows: DisclosureRows?

        var leading: [NSMenuItem] { [header] + earlierDisclosure }

        var totalUpcomingGroupRows: Int {
            upcomingRows?.count ?? 0
        }

        func visibleUpcomingItems(maxRows: Int? = nil) -> [NSMenuItem] {
            guard let upcomingRows else { return [] }
            return upcomingRows.items(maxRows ?? upcomingRows.count)
        }

        func scrollableUpcomingItems(maxBodyHeight: CGFloat, metrics: MenuHeightMetrics) -> [NSMenuItem]? {
            upcomingRows?.scrollableItems?(maxBodyHeight, metrics)
        }

        func predictedHeight(
            limit: Int,
            maxUpcomingRows: Int? = nil,
            includeUpcomingSection: Bool = true,
            metrics: MenuHeightMetrics
        ) -> CGFloat {
            let shownCount = rowsAreEvents ? min(max(limit, 0), rows.count) : rows.count
            var height = metrics.height(of: leading)
            height += rows.prefix(shownCount).reduce(0) { $0 + metrics.height(of: $1) }
            let hasTrailing = (rowsAreEvents && shownCount < rows.count) || beyondCap > 0
            if hasTrailing {
                height += metrics.standardItemHeight
            }
            guard includeUpcomingSection, let upcomingDisclosure, upcomingSeparator != nil else {
                return height
            }
            if isUpcomingExpanded {
                if let upcomingRows {
                    let rowLimit = maxUpcomingRows ?? upcomingRows.count
                    let bodyHeight = upcomingRows.height(rowLimit, metrics)
                    if bodyHeight > 0 {
                        height += metrics.separatorHeight
                        height += metrics.height(of: upcomingDisclosure)
                        height += bodyHeight
                    }
                }
            } else {
                height += metrics.separatorHeight
                height += metrics.height(of: upcomingDisclosure)
            }
            return height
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
                if let upcomingRows {
                    let rowLimit = maxUpcomingRows ?? upcomingRows.count
                    let bodyItems = upcomingRows.items(rowLimit)
                    if !bodyItems.isEmpty {
                        result.append(upcomingSeparator)
                        result.append(upcomingDisclosure)
                        result.append(contentsOf: bodyItems)
                    }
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

        func upcomingHeaderView(for group: AgendaRange.UpcomingDayGroup, isFirst: Bool) -> UpcomingDayHeaderView {
            let headerParts = DayAgendaLogic.compactUpcomingDayParts(
                for: group.day,
                today: selection.today,
                calendar: selection.calendar
            )
            return UpcomingDayHeaderView(
                full: headerParts.full,
                emphasizedRange: headerParts.emphasizedRange,
                width: selection.width,
                isFirst: isFirst
            )
        }

        func upcomingHeaderItem(for group: AgendaRange.UpcomingDayGroup, isFirst: Bool) -> NSMenuItem {
            let headerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            headerItem.isEnabled = false
            headerItem.view = upcomingHeaderView(for: group, isFirst: isFirst)
            return headerItem
        }

        func upcomingEventRowView(
            _ event: CalendarEvent,
            group: AgendaRange.UpcomingDayGroup
        ) -> UpcomingEventMenuItemView {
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
            return UpcomingEventMenuItemView(
                event: event,
                dayLabel: group.title,
                timeText: timeText,
                spokenTimeText: spokenTimeText,
                venueText: venueText,
                namesCalendar: namesCalendar,
                width: selection.width,
                onOpenEvent: openHandler
            )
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

        func calendarLinkItem(beyondCap: Int, target: AnyObject?, topLevel: Bool) -> NSMenuItem {
            let raw = calendarApp.moreEventsTitle(beyondCap)
            let title = topLevel ? fitter.topLevelTitle(raw) : fitter.title(raw)
            let item = NSMenuItem(title: title, action: openCalendar, keyEquivalent: "")
            item.target = target
            return item
        }

        let nonEmptyUpcomingDays = selection.upcomingDays.filter { !$0.events.isEmpty }
        let upcomingBeyondCap = selection.upcomingDays.reduce(0) { $0 + $1.beyondCap }
        let upcomingRowCount = nonEmptyUpcomingDays.reduce(0) { $0 + $1.events.count }
        let upcomingTotalCount = upcomingRowCount + upcomingBeyondCap

        /// Uses lightweight metadata for height probing and builds either native individual
        /// `NSMenuItem`s (when everything fits) or one height-constrained `UpcomingScrollMenuItemView`
        /// containing every event across the 7-day window.
        func makeUpcomingRows(target: AnyObject?) -> DisclosureRows {
            if upcomingRowCount == 0 && upcomingBeyondCap > 0 {
                return DisclosureRows(
                    count: 1,
                    measure: { limit, metrics in limit >= 1 ? metrics.standardItemHeight : 0 },
                    scrollableItems: nil,
                    items: { [weak target] limit in
                        limit >= 1 ? [calendarLinkItem(beyondCap: upcomingBeyondCap, target: target, topLevel: true)] : []
                    }
                )
            }

            let dayMeta = nonEmptyUpcomingDays.enumerated().map { index, group in
                (
                    headerHeight: index == 0 ? UpcomingDayHeaderView.firstHeight : UpcomingDayHeaderView.subsequentHeight,
                    rowHeights: group.events.map {
                        UpcomingEventMenuItemView.rowHeight(hasCalendarLine: namesCalendar && !$0.calendarTitle.isEmpty)
                    }
                )
            }
            let minViewportHeight = dayMeta[0].headerHeight + dayMeta[0].rowHeights[0]
            var cachedHeaders: [Int: NSMenuItem] = [:]
            var cachedRows: [Int: NSMenuItem] = [:]

            return DisclosureRows(
                count: upcomingRowCount,
                measure: { limit, metrics in
                    let clamped = min(max(limit, 0), upcomingRowCount)
                    var remaining = clamped
                    var height: CGFloat = 0
                    for meta in dayMeta {
                        let takenCount = min(meta.rowHeights.count, remaining)
                        guard takenCount > 0 else { break }
                        height += meta.headerHeight
                        height += meta.rowHeights.prefix(takenCount).reduce(0, +)
                        remaining -= takenCount
                        if remaining == 0 { break }
                    }
                    if clamped > 0 && upcomingBeyondCap > 0 {
                        height += metrics.standardItemHeight
                    }
                    return height
                },
                scrollableItems: { [weak target] maxBodyHeight, metrics in
                    let trailingHeight: CGFloat = upcomingBeyondCap > 0 ? metrics.standardItemHeight : 0
                    let viewportHeight = floor(maxBodyHeight - trailingHeight)
                    guard viewportHeight >= minViewportHeight else { return nil }
                    let builtGroups = nonEmptyUpcomingDays.enumerated().map { index, group in
                        (
                            header: upcomingHeaderView(for: group, isFirst: index == 0),
                            rows: group.events.map { upcomingEventRowView($0, group: group) }
                        )
                    }
                    let scrollView = UpcomingScrollMenuItemView(
                        groups: builtGroups,
                        width: selection.width,
                        viewportHeight: viewportHeight,
                        minViewportHeight: minViewportHeight
                    )
                    let scrollItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
                    scrollItem.view = scrollView
                    if upcomingBeyondCap > 0 {
                        return [scrollItem, calendarLinkItem(beyondCap: upcomingBeyondCap, target: target, topLevel: true)]
                    }
                    return [scrollItem]
                },
                items: { [weak target] limit in
                    let clamped = min(max(limit, 0), upcomingRowCount)
                    guard clamped > 0 else { return [] }
                    var remaining = clamped
                    var flatIndex = 0
                    var result: [NSMenuItem] = []

                    for (dayIndex, group) in nonEmptyUpcomingDays.enumerated() {
                        let takenCount = min(group.events.count, remaining)
                        guard takenCount > 0 else { break }
                        let headerItem: NSMenuItem
                        if let existing = cachedHeaders[dayIndex] {
                            headerItem = existing
                        } else {
                            let built = upcomingHeaderItem(for: group, isFirst: dayIndex == 0)
                            cachedHeaders[dayIndex] = built
                            headerItem = built
                        }
                        result.append(headerItem)
                        for offset in 0..<takenCount {
                            let key = flatIndex + offset
                            let rowItem: NSMenuItem
                            if let existing = cachedRows[key] {
                                rowItem = existing
                            } else {
                                let built = upcomingEventItem(group.events[offset], group: group, target: target)
                                cachedRows[key] = built
                                rowItem = built
                            }
                            result.append(rowItem)
                        }
                        remaining -= takenCount
                        flatIndex += group.events.count
                        if remaining == 0 { break }
                    }
                    if upcomingBeyondCap > 0 {
                        result.append(calendarLinkItem(beyondCap: upcomingBeyondCap, target: target, topLevel: true))
                    }
                    return result
                }
            )
        }

        /// Only visible inline rows instantiate `EventMenuItemView`; height probing uses deterministic
        /// 40/54 pt row heights and never allocates throwaway `LazySubmenu` / `NSMenu` objects.
        func earlierRows(_ pastEvents: [CalendarEvent], target: AnyObject?) -> DisclosureRows {
            let rowHeights = pastEvents.map { EventMenuItemView.rowHeight(hasLocation: $0.location?.isEmpty == false) }
            var cachedRows: [Int: NSMenuItem] = [:]
            return DisclosureRows(
                count: pastEvents.count,
                measure: { limit, metrics in
                    let inlineCount = min(max(limit, 0), pastEvents.count)
                    let inlineHeight = rowHeights.suffix(inlineCount).reduce(0, +)
                    let overflowHeight = inlineCount < pastEvents.count ? metrics.standardItemHeight : 0
                    return inlineHeight + overflowHeight
                },
                items: { [weak target] limit in
                    let split = DayAgendaLogic.earlierRows(pastEvents, inlineLimit: limit)
                    let startIndex = pastEvents.count - split.inline.count
                    let inline = (startIndex..<pastEvents.count).map { index in
                        if let existing = cachedRows[index] {
                            return existing
                        }
                        let built = inlineEventItem(pastEvents[index], on: selection.day, isUpcoming: false, target: target)
                        cachedRows[index] = built
                        return built
                    }
                    guard !split.overflow.isEmpty else { return inline }
                    let title = DayAgendaLogic.moreEarlierLabel(count: split.overflow.count)
                    let overflow = LazySubmenu.item(title: title) { [weak target] in
                        split.overflow.map { submenuEventItem($0, on: selection.day, target: target) }
                    }
                    return [overflow] + inline
                }
            )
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

        let upcomingRows = upcomingTotalCount > 0 ? makeUpcomingRows(target: target) : nil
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
                    makeUpcomingRows(target: target)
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
                        if state.beyondCap > 0 { more += [.separator(), calendarLinkItem(beyondCap: state.beyondCap, target: target, topLevel: false)] }
                        return more
                    }]
                }
                return state.beyondCap > 0 ? [calendarLinkItem(beyondCap: state.beyondCap, target: target, topLevel: true)] : []
            },
            beyondCap: state.beyondCap,
            earlierDisclosure: earlierDisclosure,
            isEarlierExpanded: isEarlierExpanded && !earlierDisclosure.isEmpty,
            earlierRows: makeEarlierRows,
            upcomingSeparator: upcomingSeparator,
            upcomingDisclosure: upcomingDisclosure,
            isUpcomingExpanded: isUpcomingExpanded,
            upcomingRows: upcomingRows
        )
    }
}

/// A submenu whose items are built when it's about to open, so a day with a
/// hundred events doesn't build items nobody looks at. The item keeps it
/// (as its `representedObject`), since a menu's delegate is weak.
final class LazySubmenu: NSObject, NSMenuDelegate {
    private let build: () -> [NSMenuItem]

    private init(build: @escaping () -> [NSMenuItem]) {
        self.build = build
    }

    static func item(title: String, build: @escaping () -> [NSMenuItem]) -> NSMenuItem {
        let lazy = LazySubmenu(build: build)
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        submenu.delegate = lazy
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        item.representedObject = lazy
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu.items.isEmpty else { return }
        menu.items = build()
    }

    /// Submenus get their own glass, with the same corner as the menu.
    func menuWillOpen(_ menu: NSMenu) {
        MenuGlassCorner.apply()
        MenuGrayHighlight.apply(to: menu)
    }
}
