import AppKit
import CoreGraphics
import EventKit
import Foundation
import Testing
@testable import Mencal

/// `StatusItemController` helpers and `NSMenu` layout.
@MainActor
@Suite(.serialized) struct StatusItemControllerTests {
    private final class Target: NSObject {}

    private struct MenuHarness {
        let menu: NSMenu
        let calendarItem: NSMenuItem
        let settingsItem: NSMenuItem
        let eventsEndSeparator: NSMenuItem
        let openItem: NSMenuItem
        let newEventItem: NSMenuItem
        let target: Target
        let session = MenuAgendaSession()
        let dummySelector = NSSelectorFromString("description")
    }

    private func makeMenuHarness(width: CGFloat = 294) -> MenuHarness {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let calendarItem = NSMenuItem()
        let calendarView = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 240))
        calendarView.autoresizingMask = [.width]
        calendarItem.view = calendarView
        let settingsItem = NSMenuItem()
        let eventsEndSeparator = NSMenuItem.separator()
        let openItem = NSMenuItem()
        let newEventItem = NSMenuItem()
        let target = Target()
        StatusItemController.addFixedItems(
            to: menu, calendarItem: calendarItem, settingsItem: settingsItem, openItem: openItem, newEventItem: newEventItem, target: target
        )
        return MenuHarness(
            menu: menu, calendarItem: calendarItem, settingsItem: settingsItem,
            eventsEndSeparator: eventsEndSeparator, openItem: openItem, newEventItem: newEventItem, target: target
        )
    }

    private func expectFooter(in menu: NSMenu, sourceLocation: SourceLocation = #_sourceLocation) {
        let footer = Array(menu.items.suffix(5))
        #expect(footer.count == 5, sourceLocation: sourceLocation)
        #expect(footer[0].title == String(localized: "Settings…") && footer[0].keyEquivalent == ",", sourceLocation: sourceLocation)
        #expect(footer[1].title == String(localized: "Open Calendar") && footer[1].keyEquivalent == "" && footer[1].keyEquivalentModifierMask == [] && !footer[1].isAlternate, sourceLocation: sourceLocation)
        #expect(
            footer[2].title == String(localized: "New Event…")
                && footer[2].keyEquivalent == ""
                && footer[2].isAlternate
                && footer[2].keyEquivalentModifierMask == [.option]
                && footer[2].action.map(NSStringFromSelector) == "newEventOnSelectedDay",
            sourceLocation: sourceLocation
        )
        #expect(footer[3].isSeparatorItem, sourceLocation: sourceLocation)
        #expect(footer[4].title == String(localized: "Quit") && footer[4].keyEquivalent == "q", sourceLocation: sourceLocation)
        #expect(menu.items.allSatisfy { !$0.isHidden }, sourceLocation: sourceLocation)
    }

    private func makePastAndLaterEvents(_ calendar: Calendar, pastCount: Int, laterTitles: [String]) -> DayEvents {
        var dayEvents = DayEvents()
        for slot in 0..<pastCount {
            let start = date(calendar, 2026, 11, 20, 6, 0).addingTimeInterval(TimeInterval(slot * 15 * 60))
            dayEvents.append(event(start, start.addingTimeInterval(15 * 60), title: "Past \(slot)"), cap: EventLayout.maxEventsPerDay)
        }
        for (offset, title) in laterTitles.enumerated() {
            dayEvents.append(
                event(date(calendar, 2026, 11, 20, 15 + offset), date(calendar, 2026, 11, 20, 16 + offset), title: title),
                cap: EventLayout.maxEventsPerDay
            )
        }
        return dayEvents
    }

    private func keyEvent(
        _ characters: String,
        ignoring: String? = nil,
        modifiers: NSEvent.ModifierFlags = [],
        isARepeat: Bool = false,
        keyCode: UInt16
    ) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: ignoring ?? characters, isARepeat: isARepeat, keyCode: keyCode
        ))
    }

    @Test func accessibilityLabelAndDayBadgeImageFormatCleanly() throws {
        let calendar = gregorian("Europe/London")
        let sample = date(calendar, 2026, 11, 20, 10, 0)
        let formatted = sample.formatted(date: .complete, time: .omitted)
        #expect(StatusItemController.accessibilityLabel(for: sample) == String(localized: "Mencal, \(formatted)"))

        let upcoming = event(date(calendar, 2026, 11, 20, 10, 10), date(calendar, 2026, 11, 20, 10, 40), title: "Standup")
        let summary = try #require(NextEventSummary.summarize(events: [upcoming], now: sample, calendar: calendar))
        #expect(StatusItemController.accessibilityLabel(for: sample, nextEvent: summary) == String(localized: "Mencal, \(summary.label), \(formatted)"))

        let fifth = StatusItemController.dayBadgeImage(for: date(calendar, 2026, 11, 5, 12), calendar: calendar)
        let twentyFourth = StatusItemController.dayBadgeImage(for: date(calendar, 2026, 11, 24, 12), calendar: calendar)
        #expect(fifth.size == NSSize(width: 18, height: 18) && fifth.isTemplate)
        #expect(try #require(fifth.tiffRepresentation) != (try #require(twentyFourth.tiffRepresentation)))
    }

    @Test func labelContentUsesNextEventAndFallsBackWhenLockedOrMissing() throws {
        let calendar = gregorian("Europe/London")
        let london = TimeZone(identifier: "Europe/London")!
        let locale = Locale(identifier: "en_GB")
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let upcoming = event(date(calendar, 2026, 11, 20, 10, 10), date(calendar, 2026, 11, 20, 10, 40), title: "Standup")
        let summary = try #require(NextEventSummary.summarize(events: [upcoming], now: now, calendar: calendar))

        var format = MenuBarFormat()
        format.displayMode = .nextEvent
        let withEvent = StatusItemController.labelContent(format: format, now: now, nextEvent: summary, locale: locale, calendar: calendar, timeZone: london)
        #expect(withEvent.text == summary.label && withEvent.accessibilityLabel == StatusItemController.accessibilityLabel(for: now, nextEvent: summary))

        for (next, locked, mode) in [(nil as NextEventSummary?, false, MenuBarDisplayMode.nextEvent), (summary, false, .date), (summary, true, .nextEvent)] {
            format.displayMode = mode
            let content = StatusItemController.labelContent(format: format, now: now, nextEvent: next, isScreenLocked: locked, locale: locale, calendar: calendar, timeZone: london)
            #expect(content.text == "Fri 20 Nov" && content.accessibilityLabel == StatusItemController.accessibilityLabel(for: now))
        }

        let interval = StatusItemController.todayInterval(for: date(calendar, 2026, 11, 20, 14, 35), calendar: calendar)
        #expect(interval.start == date(calendar, 2026, 11, 20, 0, 0) && interval.end == date(calendar, 2026, 11, 21, 0, 0))
    }

    @Test func fixedItemsAndPopUpGeometryAndVisibilityGuards() throws {
        let visible = CGRect(x: 100, y: 50, width: 1200, height: 800)
        #expect(StatusItemController.fallbackPopUpOrigin(in: visible) == CGPoint(x: visible.maxX - 8 - MenuPopUpGeometry.fallbackMenuWidth, y: visible.maxY))
        #expect(StatusItemController.fallbackPopUpOrigin(in: visible, calendarViewWidth: 340) == CGPoint(x: visible.maxX - 8 - 340, y: visible.maxY))
        let narrow = CGRect(x: 20, y: 0, width: 200, height: 600)
        #expect(StatusItemController.fallbackPopUpOrigin(in: narrow, calendarViewWidth: 340) == CGPoint(x: narrow.minX + 8, y: narrow.maxY))

        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let rightAnchor = CGRect(x: 1260, y: 875, width: 82, height: 24)
        #expect(StatusItemController.confinementRect(forAnchor: CGRect(x: 800, y: 875, width: 82, height: 24), menuWidth: 294, screenFrame: screen) == .zero)
        #expect(StatusItemController.confinementRect(forAnchor: rightAnchor, menuWidth: 294, screenFrame: screen).maxX == rightAnchor.maxX)
        #expect(StatusItemController.confinementRect(forAnchor: rightAnchor, menuWidth: 294, screenFrame: screen, isOpeningFallbackPopUp: true) == .zero)

        let notch = CGRect(x: 900, y: 862, width: 540, height: 38)
        let clear = CGRect(x: 1100, y: 876, width: 82, height: 24)
        #expect(!StatusItemController.isStatusButtonVisible(nil))
        #expect(StatusItemController.isStatusButtonVisible(isWindowVisible: true, isOccluded: false, isHidden: false, windowHeight: 24, buttonWidth: 82, anchorRect: clear, screenFrame: screen, auxiliaryTopRightArea: notch))
        #expect(StatusItemController.isStatusButtonVisible(isWindowVisible: true, isOccluded: false, isHidden: false, windowHeight: 24, buttonWidth: 82, anchorRect: clear, screenFrame: screen, auxiliaryTopRightArea: nil))
        for (vis, occ, hid, h, w, rect) in [
            (false, false, false, CGFloat(24), CGFloat(82), clear),
            (true, true, false, 24, 82, clear),
            (true, false, true, 24, 82, clear),
            (true, false, false, 0, 82, clear),
            (true, false, false, 24, 0, clear),
            (true, false, false, 24, 82, CGRect(x: 2000, y: 876, width: 82, height: 24)),
            (true, false, false, 24, 82, CGRect(x: 840, y: 876, width: 82, height: 24)),
        ] {
            #expect(!StatusItemController.isStatusButtonVisible(isWindowVisible: vis, isOccluded: occ, isHidden: hid, windowHeight: h, buttonWidth: w, anchorRect: rect, screenFrame: screen, auxiliaryTopRightArea: notch))
        }

        let harness = makeMenuHarness()
        #expect(harness.menu.items.count == 7 && harness.menu.items[0] === harness.calendarItem && harness.menu.items[2] === harness.settingsItem)
        #expect(harness.settingsItem.action == #selector(AppDelegate.showSettings(_:)) && harness.settingsItem.keyEquivalentModifierMask == .command)
        #expect(harness.menu.items[6].action == #selector(NSApplication.terminate(_:)))
        expectFooter(in: harness.menu)
    }

    @Test func matchingKeyEquivalentItemMatchesCommandCommaAndCommandQOnly() throws {
        let h = makeMenuHarness()
        let quitItem = h.menu.items[6]
        #expect(StatusItemController.matchingKeyEquivalentItem(in: h.menu, for: try keyEvent(",", modifiers: .command, keyCode: 43)) === h.settingsItem)
        #expect(StatusItemController.matchingKeyEquivalentItem(in: h.menu, for: try keyEvent("q", modifiers: .command, keyCode: 12)) === quitItem)
        #expect(StatusItemController.matchingKeyEquivalentItem(in: h.menu, for: try keyEvent("Q", modifiers: [.command, .capsLock], keyCode: 12)) === quitItem)

        for (chars, mods, code) in [(",", [.command, .shift] as NSEvent.ModifierFlags, UInt16(43)), ("q", [.command, .shift], 12), ("q", [.command, .option], 12), (",", [], 43), ("q", [], 12)] {
            #expect(StatusItemController.matchingKeyEquivalentItem(in: h.menu, for: try keyEvent(chars, modifiers: mods, keyCode: code)) == nil)
        }
        h.settingsItem.isEnabled = false
        #expect(StatusItemController.matchingKeyEquivalentItem(in: h.menu, for: try keyEvent(",", modifiers: .command, keyCode: 43)) == nil)
        h.settingsItem.isEnabled = true
        h.settingsItem.isHidden = true
        #expect(StatusItemController.matchingKeyEquivalentItem(in: h.menu, for: try keyEvent(",", modifiers: .command, keyCode: 43)) == nil)
    }

    @Test func fitEventItemsScrollsUpcomingWhenConstrainedAndPreservesTodayAndFooter() throws {
        let h = makeMenuHarness()
        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2026, 11, 20)
        var dayEvents = DayEvents()
        for hour in 10...12 {
            dayEvents.append(event(date(calendar, 2026, 11, 20, hour), date(calendar, 2026, 11, 20, hour, 45), title: "Today \(hour)"), cap: EventLayout.maxEventsPerDay)
        }
        let fourteenDays = (1...5).map { offset in
            let count = offset == 5 ? 2 : 3
            let events = (0..<count).map { idx in
                event(date(calendar, 2026, 11, 20 + offset, 9 + idx), date(calendar, 2026, 11, 20 + offset, 10 + idx), title: "Week \(offset)-\(idx)")
            }
            return AgendaRange.UpcomingDayGroup(day: date(calendar, 2026, 11, 20 + offset), title: "Day \(offset)", events: events)
        }
        let allFourteenTitles = fourteenDays.flatMap(\.events).map(\.title)
        func buildParts(
            expanded: Bool,
            onToggleUpcoming: ((NSMenuItem, Bool, @escaping () -> DayEventMenuItems.DisclosureRows) -> Void)? = nil
        ) throws -> DayEventMenuItems.Parts {
            let sel = DaySelection(day: today, today: today, now: date(calendar, 2026, 11, 20, 9), calendar: calendar, events: dayEvents, width: 294, upcomingDays: fourteenDays)
            return try #require(DayEventMenuItems.parts(for: sel, isUpcomingExpanded: expanded, fitter: TextFitter(menuWidth: 294), bars: BarImages(), calendarApp: .appleCalendar, target: h.target, openEvent: h.dummySelector, openCalendar: h.dummySelector, onToggleUpcoming: onToggleUpcoming))
        }

        // Unconstrained budget renders all 14 upcoming events as native individual NSMenuItems (no scroll view).
        let nativeParts = try buildParts(expanded: true)
        StatusItemController.fitEventItems(parts: nativeParts, in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator, session: h.session, availableHeight: nil)
        #expect(h.menu.items.compactMap { ($0.view as? UpcomingEventMenuItemView)?.event.title } == allFourteenTitles)
        #expect(!h.menu.items.contains { $0.view is UpcomingScrollMenuItemView })
        #expect(h.menu.size.width == 294)
        expectFooter(in: h.menu)

        // Tighter budget switches Upcoming into a single UpcomingScrollMenuItemView containing ALL 14 events.
        var scrollMaxHeight: CGFloat = 0
        let toggleable = try buildParts(expanded: true) { item, exp, rows in
            h.session.toggleDisclosure(after: item, in: h.menu, isExpanded: exp, maxHeight: scrollMaxHeight, rows: rows)
        }
        h.session.replace(with: toggleable.items(limit: 3, includeUpcomingSection: false), in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator)
        let todayOnlyHeight = h.menu.size.height
        let availableScroll = todayOnlyHeight + StatusItemController.screenMargin + 190
        scrollMaxHeight = availableScroll - StatusItemController.screenMargin
        StatusItemController.fitEventItems(parts: toggleable, in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator, session: h.session, availableHeight: availableScroll)
        #expect(h.menu.size.height <= scrollMaxHeight && h.menu.size.width == 294)
        expectFooter(in: h.menu)
        let scrollItem = try #require(h.menu.items.first { $0.view is UpcomingScrollMenuItemView })
        let scroller = try #require(scrollItem.view as? UpcomingScrollMenuItemView)
        #expect(scroller.rowViews.map(\.event.title) == allFourteenTitles)
        #expect(scroller.canScrollDown && !scroller.canScrollUp)
        #expect(h.menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today 12" })

        // Collapsing and re-expanding removes the scroll item cleanly and refits within budget.
        let disclosure = try #require(toggleable.upcomingDisclosure)
        (disclosure.view as? MenuDisclosureItemView)?.toggle()
        #expect(scrollItem.menu == nil && !h.menu.items.contains { $0.view is UpcomingScrollMenuItemView })
        (disclosure.view as? MenuDisclosureItemView)?.toggle()
        #expect(h.menu.items.contains { $0.view is UpcomingScrollMenuItemView } && h.menu.size.height <= scrollMaxHeight)

        // Very tight budget (< minViewportHeight below Today + disclosure) omits Upcoming while keeping Today + footer visible.
        let veryTight = todayOnlyHeight + StatusItemController.screenMargin + 50
        StatusItemController.fitEventItems(parts: nativeParts, in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator, session: h.session, availableHeight: veryTight)
        #expect(h.menu.size.height <= veryTight - StatusItemController.screenMargin)
        #expect(!h.menu.items.contains { $0.view is UpcomingScrollMenuItemView })
        #expect(nativeParts.upcomingDisclosure.map { dis in !h.menu.items.contains { $0 === dis } } ?? true)
        #expect(h.menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today 12" })
        expectFooter(in: h.menu)

        // Tighter still trims Today rows into "N more events" submenu.
        let collapsed = try buildParts(expanded: false)
        h.session.replace(with: collapsed.items(limit: 1, includeUpcomingSection: false), in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator)
        let trimToday = h.menu.size.height + StatusItemController.screenMargin + 2
        StatusItemController.fitEventItems(parts: collapsed, in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator, session: h.session, availableHeight: trimToday)
        #expect(h.menu.size.height <= trimToday - StatusItemController.screenMargin)
        #expect(h.menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today 10" } && h.menu.items.contains { $0.submenu != nil })
        expectFooter(in: h.menu)
    }

    @Test func earlierExpansionTightBudgetAndRememberedReservationNeverOverflowFooter() throws {
        let h = makeMenuHarness()
        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2026, 11, 20)
        let dayEvents = makePastAndLaterEvents(calendar, pastCount: 20, laterTitles: ["Later 1", "Later 2"])
        func buildParts(now: Date, remembered: Bool = true, onToggle: ((NSMenuItem, Bool, @escaping () -> DayEventMenuItems.DisclosureRows) -> Void)? = nil) throws -> DayEventMenuItems.Parts {
            try #require(DayEventMenuItems.parts(
                for: DaySelection(day: today, today: today, now: now, calendar: calendar, events: dayEvents, width: 294),
                isEarlierExpanded: remembered, fitter: TextFitter(menuWidth: 294), bars: BarImages(),
                calendarApp: .appleCalendar, target: h.target, openEvent: h.dummySelector, openCalendar: h.dummySelector, onToggleEarlier: onToggle
            ))
        }

        // Remembered expand re-expands and reserves space by trimming Today rows; when all ended, refuses expansion past budget.
        let upcomingParts = try buildParts(now: date(calendar, 2026, 11, 20, 14))
        h.session.replace(with: upcomingParts.items(limit: DayEventMenuItems.maxShownEvents), in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator)
        let collapsedHeight = h.menu.size.height

        for spare in [CGFloat(170), CGFloat(10)] {
            let budget = collapsedHeight + StatusItemController.screenMargin + spare
            StatusItemController.fitEventItems(parts: upcomingParts, in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator, session: h.session, availableHeight: budget)
            #expect(h.menu.size.height <= budget - StatusItemController.screenMargin && h.menu.size.width == 294)
            expectFooter(in: h.menu)
            #expect(h.session.expandedDisclosureItems[ObjectIdentifier(try #require(upcomingParts.earlierDisclosure.first))]?.first?.submenu != nil)
        }

        let pastOnly = try buildParts(now: date(calendar, 2026, 11, 20, 18))
        h.session.replace(with: pastOnly.items(limit: DayEventMenuItems.maxShownEvents), in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator)
        let tightPast = h.menu.size.height + StatusItemController.screenMargin + 10
        StatusItemController.fitEventItems(parts: pastOnly, in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator, session: h.session, availableHeight: tightPast)
        #expect(h.menu.size.height <= tightPast - StatusItemController.screenMargin)
        #expect(h.session.expandedDisclosureItems[ObjectIdentifier(try #require(pastOnly.earlierDisclosure.first))] == nil)

        // Interactive earlier expand with <1 row spare refuses cleanly; with 4 rows spare opens submenu + recent inline rows.
        for spare in [CGFloat(10), CGFloat(170)] {
            var budget: CGFloat = 0
            let interactive = try buildParts(now: date(calendar, 2026, 11, 20, 14), remembered: false) { item, exp, rows in
                h.session.toggleDisclosure(after: item, in: h.menu, isExpanded: exp, maxHeight: budget - StatusItemController.screenMargin, rows: rows)
            }
            StatusItemController.fitEventItems(parts: interactive, in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator, session: h.session, availableHeight: nil)
            budget = h.menu.size.height + StatusItemController.screenMargin + spare
            _ = (interactive.earlierDisclosure.first?.view as? MenuDisclosureItemView)?.accessibilityPerformPress()
            #expect(h.menu.size.height <= budget - StatusItemController.screenMargin)
            expectFooter(in: h.menu)
            let count = h.session.expandedDisclosureItems[ObjectIdentifier(try #require(interactive.earlierDisclosure.first))]?.count ?? 0
            #expect(spare < 20 ? count == 0 : count > 1)
        }
    }

    @Test(arguments: [false, true])
    func menuWidthMatchesCalendarWidthWithWorstCaseAgenda(showWeekNumbers: Bool) throws {
        let calendarWidth = MonthGrid.width(showWeekNumbers: showWeekNumbers) + CalendarMenuView.horizontalPadding * 2
        let h = makeMenuHarness(width: calendarWidth)
        h.openItem.title = TextFitter(menuWidth: calendarWidth).topLevelTitle("Open Some Very Long Third-Party Calendar Application")

        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2027, 9, 29), selectedDay = date(calendar, 2027, 9, 30), now = date(calendar, 2027, 9, 29, 15)
        let longTitle = "⚽ Newcastle United - Sunderland (Premier League Matchday)"
        let longLocation = "St. James' Park, NE1 4ST — " + String(repeating: "Entrance A ", count: 10)
        let color = CGColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1)
        let outlook = CalendarApp(bundleID: "com.microsoft.Outlook", url: URL(fileURLWithPath: "/Applications/Microsoft Outlook.app"), name: "Microsoft Outlook")
        let past = CalendarEvent(calendarItemIdentifier: "p", calendarID: "c", calendarTitle: "Work Calendar", title: "Standup", start: date(calendar, 2027, 9, 29, 9), end: date(calendar, 2027, 9, 29, 10), isAllDay: false, location: longLocation, color: color)
        let live = CalendarEvent(calendarItemIdentifier: "l", calendarID: "c", calendarTitle: "Work Calendar", title: longTitle, start: date(calendar, 2027, 9, 29, 14), end: date(calendar, 2027, 9, 29, 16), isAllDay: false, location: longLocation, color: color)
        let upcoming = CalendarEvent(calendarItemIdentifier: "u", calendarID: "c", calendarTitle: "Work Calendar", title: longTitle, start: date(calendar, 2027, 9, 30, 11), end: date(calendar, 2027, 9, 30, 12), isAllDay: false, location: longLocation, color: color)
        let group = AgendaRange.UpcomingDayGroup(day: selectedDay, title: "Tomorrow Thursday 30 September 2027", events: [upcoming])

        var todayEvents = DayEvents(); [past, live].forEach { todayEvents.append($0, cap: EventLayout.maxEventsPerDay) }
        var capped = DayEvents(); for _ in 0..<100 { capped.append(past, cap: 1) }

        for (day, events, groups, expanded) in [(selectedDay, DayEvents(), [group], true), (today, todayEvents, [group], false), (today, todayEvents, [group], true), (today, capped, [], false)] {
            let parts = try #require(DayEventMenuItems.parts(
                for: DaySelection(day: day, today: today, now: now, calendar: calendar, events: events, width: calendarWidth, upcomingDays: groups),
                isUpcomingExpanded: expanded, isEarlierExpanded: expanded,
                fitter: TextFitter(menuWidth: calendarWidth), bars: BarImages(),
                calendarApp: outlook, target: h.target, openEvent: h.dummySelector, openCalendar: h.dummySelector
            ))
            StatusItemController.fitEventItems(parts: parts, in: h.menu, before: h.settingsItem, separator: h.eventsEndSeparator, session: h.session, availableHeight: nil)
            #expect(h.menu.size.width == calendarWidth)
        }
    }

    @Test func trackingKeyRoutingAndHighlightedItemActivation() throws {
        let h = makeMenuHarness()
        let calendar = gregorian("Europe/London")
        let future = event(date(calendar, 2026, 11, 21, 10), date(calendar, 2026, 11, 21, 11), title: "Roadmap")
        var opened: [CalendarEvent] = []
        let upcomingItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        upcomingItem.view = UpcomingEventMenuItemView(event: future, dayLabel: "Tomorrow", timeText: "10:00", namesCalendar: false, width: 294) { opened.append($0) }
        let headerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        headerItem.view = UpcomingDayHeaderView(full: "Tomorrow 21 Nov", emphasizedRange: nil, width: 294, isFirst: true)

        #expect(StatusItemController.highlightedItemKind(for: nil) == .none && StatusItemController.highlightedItemKind(for: upcomingItem) == .eventRow)
        #expect(StatusItemController.highlightedItemKind(for: headerItem) == .nativeItem(hasSubmenu: false))

        for (chars, code) in [("\r", UInt16(36)), ("\u{03}", UInt16(76))] {
            let ev = try keyEvent(chars, keyCode: code)
            let dec = MenuKeyRouting.decide(keyCode: code, characters: chars, hasCommand: false, hasControl: false, hasOption: false, highlighted: .eventRow, calendarKeyboardEnabled: true, zoom: .month, isRightToLeft: false)
            #expect(dec == .openEvent)
            #expect(StatusItemController.dispatchTrackingDecision(dec, event: ev, highlightedItem: upcomingItem, sendToCalendar: { _ in Issue.record("Unexpected") }) == nil)
        }
        #expect(opened == [future, future])

        // Scroll container key routing: Down/Up step inside, boundaries pass through, Return/Enter open selected event.
        var scrollOpened: [CalendarEvent] = []
        let secondFuture = event(date(calendar, 2026, 11, 21, 13), date(calendar, 2026, 11, 21, 14), title: "Retro")
        let sHeader = UpcomingDayHeaderView(full: "Tomorrow 21 Nov", emphasizedRange: nil, width: 294, isFirst: true)
        let sRow1 = UpcomingEventMenuItemView(event: future, dayLabel: "Tomorrow", timeText: "10:00", namesCalendar: false, width: 294) { scrollOpened.append($0) }
        let sRow2 = UpcomingEventMenuItemView(event: secondFuture, dayLabel: "Tomorrow", timeText: "13:00", namesCalendar: false, width: 294) { scrollOpened.append($0) }
        let scroller = UpcomingScrollMenuItemView(groups: [(header: sHeader, rows: [sRow1, sRow2])], width: 294, viewportHeight: 48, minViewportHeight: 48)
        let scrollItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        scrollItem.view = scroller
        #expect(StatusItemController.highlightedItemKind(for: scrollItem) == .scrollContainer)

        let downEv = try keyEvent("\u{F701}", keyCode: 125)
        let upEv = try keyEvent("\u{F700}", keyCode: 126)
        let retEv = try keyEvent("\r", keyCode: 36)
        let enterEv = try keyEvent("\u{03}", keyCode: 76)
        #expect(StatusItemController.dispatchTrackingDecision(.stepScroll(1), event: downEv, highlightedItem: scrollItem, sendToCalendar: { _ in }) == nil)
        #expect(scroller.selectedIndex == 0)
        #expect(StatusItemController.dispatchTrackingDecision(.stepScroll(1), event: downEv, highlightedItem: scrollItem, sendToCalendar: { _ in }) == nil)
        #expect(scroller.selectedIndex == 1)
        #expect(StatusItemController.dispatchTrackingDecision(.openEvent, event: retEv, highlightedItem: scrollItem, sendToCalendar: { _ in }) == nil)
        #expect(StatusItemController.dispatchTrackingDecision(.openEvent, event: enterEv, highlightedItem: scrollItem, sendToCalendar: { _ in }) == nil)
        #expect(scrollOpened == [secondFuture, secondFuture])
        // Bottom and top boundaries pass back to NSMenu.
        #expect(StatusItemController.dispatchTrackingDecision(.stepScroll(1), event: downEv, highlightedItem: scrollItem, sendToCalendar: { _ in }) === downEv)
        scroller.selectBoundary(fromBottom: false)
        #expect(StatusItemController.dispatchTrackingDecision(.stepScroll(-1), event: upEv, highlightedItem: scrollItem, sendToCalendar: { _ in }) === upEv)
        let space = try keyEvent(" ", keyCode: 49)
        #expect(StatusItemController.dispatchTrackingDecision(.passToMenu, event: space, highlightedItem: headerItem, sendToCalendar: { _ in }) === space)

        try withTestDefaults { defaults in
            defaults.set(true, forKey: PrefKey.calendarKeyboardNavigation)
            let bridge = CalendarKeyBridge()
            var pending: [NSMenuItem] = []

            // Highlighted calendarItem normalizes to nil so Return routes to calendar bridge instead of menu.
            #expect(StatusItemController.handleTrackingKeyDown(
                try keyEvent("\r", keyCode: 36), in: h.menu, calendarItem: h.calendarItem, highlightedItem: h.calendarItem,
                keyBridge: bridge, defaults: defaults, isRightToLeft: false, onPendingKeyEquivalent: { pending.append($0) }
            ) == nil)
            #expect(bridge.takeKeys() == [.returnKey])

            // Repeated Cmd+, is swallowed without duplicate pending triggers; Option uses event.characters; nil bridge passes through.
            for rep in [false, true] {
                #expect(StatusItemController.handleTrackingKeyDown(
                    try keyEvent(",", modifiers: .command, isARepeat: rep, keyCode: 43), in: h.menu, calendarItem: h.calendarItem,
                    keyBridge: bridge, defaults: defaults, isRightToLeft: false, onPendingKeyEquivalent: { pending.append($0) }
                ) == nil)
            }
            #expect(pending == [h.settingsItem])
            _ = StatusItemController.handleTrackingKeyDown(
                try keyEvent("[", ignoring: "\u{F700}", modifiers: .option, keyCode: 126), in: h.menu, calendarItem: h.calendarItem,
                keyBridge: bridge, defaults: defaults, isRightToLeft: false, onPendingKeyEquivalent: { _ in }
            )
            #expect(bridge.takeKeys() == [.character("[")])
            let left = try keyEvent("\u{F702}", keyCode: 123)
            #expect(StatusItemController.handleTrackingKeyDown(left, in: h.menu, calendarItem: h.calendarItem, keyBridge: nil, defaults: defaults, isRightToLeft: false, onPendingKeyEquivalent: { _ in }) === left)
        }
    }

    @Test func resolveNextEventUpdateDisablesMinuteTicksWithoutNextEventAndWhenLockedOrAsleep() throws {
        let calendar = gregorian("Europe/London")
        let zone = TimeZone(identifier: "Europe/London")!
        let locale = Locale(identifier: "en_GB")
        let now = date(calendar, 2026, 11, 20, 10, 0)
        var format = MenuBarFormat()
        format.displayMode = .nextEvent
        let upcoming = event(date(calendar, 2026, 11, 20, 10, 10), date(calendar, 2026, 11, 20, 10, 40), title: "Standup")

        let cold = StatusItemController.resolveNextEventUpdate(format: format, now: now, calendar: calendar, isScreenLocked: false, isMenuTracking: false, isAsleep: false, access: .granted, cachedEvents: nil, locale: locale, timeZone: zone)
        #expect(cold.shouldLoadNextEvent && !cold.shouldTickMinutes && cold.nextEvent == nil)

        let empty = StatusItemController.resolveNextEventUpdate(format: format, now: now, calendar: calendar, isScreenLocked: false, isMenuTracking: false, isAsleep: false, access: .granted, cachedEvents: [], locale: locale, timeZone: zone)
        #expect(!empty.shouldLoadNextEvent && !empty.shouldTickMinutes)

        let trackingEmpty = StatusItemController.resolveNextEventUpdate(format: format, now: now, calendar: calendar, isScreenLocked: false, isMenuTracking: true, isAsleep: false, access: .granted, cachedEvents: [], locale: locale, timeZone: zone)
        #expect(trackingEmpty.shouldTickMinutes)

        let active = StatusItemController.resolveNextEventUpdate(format: format, now: now, calendar: calendar, isScreenLocked: false, isMenuTracking: false, isAsleep: false, access: .granted, cachedEvents: [upcoming], locale: locale, timeZone: zone)
        #expect(active.nextEvent != nil && active.shouldTickMinutes)

        let locked = StatusItemController.resolveNextEventUpdate(format: format, now: now, calendar: calendar, isScreenLocked: true, isMenuTracking: true, isAsleep: false, access: .granted, cachedEvents: [upcoming], locale: locale, timeZone: zone)
        #expect(!locked.shouldLoadNextEvent && !locked.shouldTickMinutes && locked.nextEvent == nil && locked.content.text == "Fri 20 Nov")

        let asleep = StatusItemController.resolveNextEventUpdate(format: format, now: now, calendar: calendar, isScreenLocked: false, isMenuTracking: true, isAsleep: true, access: .granted, cachedEvents: [upcoming], locale: locale, timeZone: zone)
        #expect(!asleep.shouldTickMinutes)
    }
}
