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

    private func expectFooter(in menu: NSMenu, sourceLocation: SourceLocation = #_sourceLocation) {
        let footer = Array(menu.items.suffix(4))
        #expect(footer.count == 4, sourceLocation: sourceLocation)
        #expect(footer[0].title == String(localized: "Settings…"), sourceLocation: sourceLocation)
        #expect(footer[0].keyEquivalent == ",", sourceLocation: sourceLocation)
        #expect(footer[1].title == String(localized: "Open Calendar"), sourceLocation: sourceLocation)
        #expect(footer[1].keyEquivalent == "", sourceLocation: sourceLocation)
        #expect(footer[2].isSeparatorItem, sourceLocation: sourceLocation)
        #expect(footer[3].title == String(localized: "Quit"), sourceLocation: sourceLocation)
        #expect(footer[3].keyEquivalent == "q", sourceLocation: sourceLocation)
        #expect(menu.items.allSatisfy { !$0.isHidden }, sourceLocation: sourceLocation)
    }

    @Test func accessibilityLabelIncludesAppNameAndCompleteDate() {
        let date = Date(timeIntervalSince1970: 1_795_176_000)
        let formatted = date.formatted(date: .complete, time: .omitted)
        let label = StatusItemController.accessibilityLabel(for: date)
        #expect(label.contains("Mencal"))
        #expect(label.contains(formatted))
        #expect(label == String(localized: "Mencal, \(formatted)"))
    }

    @Test func accessibilityLabelIncludesNextEventSummaryAndDate() throws {
        let calendar = gregorian("Europe/London")
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let upcoming = event(
            date(calendar, 2026, 11, 20, 10, 10),
            date(calendar, 2026, 11, 20, 10, 40),
            title: "Standup"
        )
        let summary = try #require(NextEventSummary.summarize(events: [upcoming], now: now, calendar: calendar))
        let formatted = now.formatted(date: .complete, time: .omitted)
        let label = StatusItemController.accessibilityLabel(for: now, nextEvent: summary)
        #expect(label.contains("Mencal"))
        #expect(label.contains(summary.label))
        #expect(label.contains(formatted))
        #expect(label == String(localized: "Mencal, \(summary.label), \(formatted)"))
    }

    @Test func dayBadgeImageIs18x18TemplateWithDayDigits() throws {
        let calendar = gregorian("Europe/London")
        let fifth = StatusItemController.dayBadgeImage(for: date(calendar, 2026, 11, 5, 12, 0), calendar: calendar)
        let twentyFourth = StatusItemController.dayBadgeImage(for: date(calendar, 2026, 11, 24, 12, 0), calendar: calendar)

        #expect(fifth.size == NSSize(width: 18, height: 18))
        #expect(fifth.isTemplate)
        #expect(twentyFourth.size == NSSize(width: 18, height: 18))
        #expect(twentyFourth.isTemplate)

        let fifthData = try #require(fifth.tiffRepresentation)
        let twentyFourthData = try #require(twentyFourth.tiffRepresentation)
        #expect(!fifthData.isEmpty)
        #expect(fifthData != twentyFourthData)
    }

    @Test func labelContentUsesNextEventWhenAvailableAndFallsBackToDate() throws {
        let calendar = gregorian("Europe/London")
        let london = TimeZone(identifier: "Europe/London")!
        let locale = Locale(identifier: "en_GB")
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let upcoming = event(
            date(calendar, 2026, 11, 20, 10, 10),
            date(calendar, 2026, 11, 20, 10, 40),
            title: "Standup"
        )
        let summary = try #require(NextEventSummary.summarize(events: [upcoming], now: now, calendar: calendar))

        var format = MenuBarFormat()
        format.displayMode = .nextEvent

        let withEvent = StatusItemController.labelContent(
            format: format, now: now, nextEvent: summary, locale: locale, calendar: calendar, timeZone: london
        )
        #expect(withEvent.text == summary.label)
        #expect(withEvent.accessibilityLabel == StatusItemController.accessibilityLabel(for: now, nextEvent: summary))

        let fallback = StatusItemController.labelContent(
            format: format, now: now, nextEvent: nil, locale: locale, calendar: calendar, timeZone: london
        )
        #expect(fallback.text == "Fri 20 Nov")
        #expect(fallback.accessibilityLabel == StatusItemController.accessibilityLabel(for: now))

        format.displayMode = .date
        let dateMode = StatusItemController.labelContent(
            format: format, now: now, nextEvent: summary, locale: locale, calendar: calendar, timeZone: london
        )
        #expect(dateMode.text == "Fri 20 Nov")
        #expect(dateMode.accessibilityLabel == StatusItemController.accessibilityLabel(for: now))

        format.displayMode = .nextEvent
        let lockedMode = StatusItemController.labelContent(
            format: format, now: now, nextEvent: summary, isScreenLocked: true, locale: locale, calendar: calendar, timeZone: london
        )
        #expect(lockedMode.text == "Fri 20 Nov")
        #expect(lockedMode.accessibilityLabel == StatusItemController.accessibilityLabel(for: now))
    }

    @Test func todayIntervalSpansStartOfDayToNextDay() {
        let calendar = gregorian("Europe/London")
        let now = date(calendar, 2026, 11, 20, 14, 35)
        let interval = StatusItemController.todayInterval(for: now, calendar: calendar)
        #expect(interval.start == date(calendar, 2026, 11, 20, 0, 0))
        #expect(interval.end == date(calendar, 2026, 11, 21, 0, 0))
    }

    @Test func fallbackAnchorSitsAtTopRightOfVisibleFrame() {
        let visible = CGRect(x: 100, y: 50, width: 1200, height: 800)
        let anchor = StatusItemController.fallbackAnchorRect(in: visible)
        #expect(anchor.maxX == visible.maxX)
        #expect(anchor.minY == visible.maxY)
        #expect(anchor.width > 0)
        #expect(anchor.height > 0)
    }

    @Test func fallbackPopUpOriginClampsMenuInsideVisibleFrame() {
        let visible = CGRect(x: 100, y: 50, width: 1200, height: 800)
        let defaultWidthOrigin = StatusItemController.fallbackPopUpOrigin(in: visible)
        #expect(defaultWidthOrigin == CGPoint(
            x: visible.maxX - 8 - MenuPopUpGeometry.fallbackMenuWidth,
            y: visible.maxY
        ))

        let measuredOrigin = StatusItemController.fallbackPopUpOrigin(in: visible, calendarViewWidth: 340)
        #expect(measuredOrigin == CGPoint(x: visible.maxX - 8 - 340, y: visible.maxY))

        let narrowVisible = CGRect(x: 20, y: 0, width: 200, height: 600)
        let clampedOrigin = StatusItemController.fallbackPopUpOrigin(in: narrowVisible, calendarViewWidth: 340)
        #expect(clampedOrigin == CGPoint(x: narrowVisible.minX + 8, y: narrowVisible.maxY))
    }

    @Test func addFixedItemsLaysOutCalendarSeparatorAndFooterActions() {
        let menu = NSMenu()
        let calendarItem = NSMenuItem()
        let settingsItem = NSMenuItem()
        let openItem = NSMenuItem()
        let target = Target()

        StatusItemController.addFixedItems(
            to: menu,
            calendarItem: calendarItem,
            settingsItem: settingsItem,
            openItem: openItem,
            target: target
        )

        #expect(menu.items.count == 6)
        #expect(menu.items[0] === calendarItem)
        #expect(menu.items[1].isSeparatorItem)
        #expect(menu.items[2] === settingsItem)
        #expect(settingsItem.title == String(localized: "Settings…"))
        #expect(settingsItem.action == #selector(AppDelegate.showSettings(_:)))
        #expect(settingsItem.target == nil)
        #expect(settingsItem.keyEquivalent == ",")
        #expect(settingsItem.keyEquivalentModifierMask == .command)
        #expect(menu.items[3] === openItem)
        #expect(openItem.title == String(localized: "Open Calendar"))
        #expect(openItem.target === target)
        #expect(openItem.keyEquivalent == "")
        #expect(menu.items[4].isSeparatorItem)
        #expect(menu.items[5].title == String(localized: "Quit"))
        #expect(menu.items[5].action == #selector(NSApplication.terminate(_:)))
        #expect(menu.items[5].target == nil)
        #expect(menu.items[5].keyEquivalent == "q")
        #expect(menu.items[5].keyEquivalentModifierMask == .command)
        #expect(menu.items.allSatisfy { !$0.isHidden })
    }

    @Test func matchingKeyEquivalentItemMatchesCommandCommaAndCommandQOnly() throws {
        let menu = NSMenu()
        menu.autoenablesItems = false
        StatusItemController.addFixedItems(
            to: menu,
            calendarItem: NSMenuItem(),
            settingsItem: NSMenuItem(),
            openItem: NSMenuItem(),
            target: Target()
        )
        let settingsItem = menu.items[2]
        let quitItem = menu.items[5]

        func keyEvent(
            _ characters: String,
            modifiers: NSEvent.ModifierFlags,
            keyCode: UInt16
        ) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: modifiers,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: characters,
                charactersIgnoringModifiers: characters,
                isARepeat: false,
                keyCode: keyCode
            ))
        }

        #expect(StatusItemController.matchingKeyEquivalentItem(
            in: menu,
            for: try keyEvent(",", modifiers: .command, keyCode: 43)
        ) === settingsItem)
        #expect(StatusItemController.matchingKeyEquivalentItem(
            in: menu,
            for: try keyEvent("q", modifiers: .command, keyCode: 12)
        ) === quitItem)
        #expect(StatusItemController.matchingKeyEquivalentItem(
            in: menu,
            for: try keyEvent("Q", modifiers: [.command, .capsLock], keyCode: 12)
        ) === quitItem)

        for (characters, modifiers, keyCode) in [
            (",", [.command, .shift] as NSEvent.ModifierFlags, UInt16(43)),
            ("q", [.command, .shift], 12),
            ("q", [.command, .option], 12),
            (",", [], 43),
            ("q", [], 12),
        ] {
            #expect(StatusItemController.matchingKeyEquivalentItem(
                in: menu,
                for: try keyEvent(characters, modifiers: modifiers, keyCode: keyCode)
            ) == nil)
        }

        settingsItem.isEnabled = false
        #expect(StatusItemController.matchingKeyEquivalentItem(
            in: menu,
            for: try keyEvent(",", modifiers: .command, keyCode: 43)
        ) == nil)

        settingsItem.isEnabled = true
        settingsItem.isHidden = true
        #expect(StatusItemController.matchingKeyEquivalentItem(
            in: menu,
            for: try keyEvent(",", modifiers: .command, keyCode: 43)
        ) == nil)
    }

    @Test func replaceSwapsDynamicItemsBeforeSeparatorAndDetachesSeparatorWhenEmpty() {
        let menu = NSMenu()
        let calendarItem = NSMenuItem()
        let settingsItem = NSMenuItem()
        let eventsEndSeparator = NSMenuItem.separator()
        let openItem = NSMenuItem()
        let target = Target()
        StatusItemController.addFixedItems(
            to: menu,
            calendarItem: calendarItem,
            settingsItem: settingsItem,
            openItem: openItem,
            target: target
        )
        #expect(eventsEndSeparator.menu == nil)
        #expect(menu.items.allSatisfy { !$0.isHidden })

        let first = NSMenuItem(title: "First", action: nil, keyEquivalent: "")
        let second = NSMenuItem(title: "Second", action: nil, keyEquivalent: "")
        StatusItemController.replace([], with: [first, second], in: menu, before: settingsItem, separator: eventsEndSeparator)
        #expect(eventsEndSeparator.menu === menu)
        #expect(menu.index(of: first) == 2)
        #expect(menu.index(of: second) == 3)
        #expect(menu.index(of: eventsEndSeparator) == 4)
        #expect(menu.index(of: settingsItem) == 5)
        #expect(menu.items.allSatisfy { !$0.isHidden })

        let third = NSMenuItem(title: "Third", action: nil, keyEquivalent: "")
        StatusItemController.replace([first, second], with: [third], in: menu, before: settingsItem, separator: eventsEndSeparator)
        #expect(eventsEndSeparator.menu === menu)
        #expect(menu.index(of: third) == 2)
        #expect(menu.index(of: eventsEndSeparator) == 3)
        #expect(menu.index(of: settingsItem) == 4)
        #expect(menu.items.allSatisfy { !$0.isHidden })

        StatusItemController.replace([third], with: [], in: menu, before: settingsItem, separator: eventsEndSeparator)
        #expect(eventsEndSeparator.menu == nil)
        #expect(menu.index(of: settingsItem) == 2)
        #expect(menu.items.allSatisfy { !$0.isHidden })

        // Cold empty -> populated transition re-inserts the separator rather than unhiding it.
        StatusItemController.replace([], with: [first], in: menu, before: settingsItem, separator: eventsEndSeparator)
        #expect(eventsEndSeparator.menu === menu)
        #expect(menu.index(of: first) == 2)
        #expect(menu.index(of: eventsEndSeparator) == 3)
        #expect(menu.index(of: settingsItem) == 4)
        #expect(menu.items.allSatisfy { !$0.isHidden })
    }

    @Test func confinementRectCornerFlipsWhenOverflowingAndSkipsFallbackPopUp() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

        let leftAnchor = CGRect(x: 800, y: 875, width: 82, height: 24)
        #expect(StatusItemController.confinementRect(
            forAnchor: leftAnchor,
            menuWidth: 294,
            screenFrame: screen
        ) == .zero)

        let rightAnchor = CGRect(x: 1260, y: 875, width: 82, height: 24)
        let flipped = StatusItemController.confinementRect(
            forAnchor: rightAnchor,
            menuWidth: 294,
            screenFrame: screen
        )
        #expect(flipped.maxX == rightAnchor.maxX)

        // Hotkey fallback popUp when occluded must not apply status-bar confinement.
        #expect(StatusItemController.confinementRect(
            forAnchor: rightAnchor,
            menuWidth: 294,
            screenFrame: screen,
            isOpeningFallbackPopUp: true
        ) == .zero)
    }

    @Test func popUpOriginCornerFlipsUnderAnchorAndFallsBackCleanly() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)

        let leftAnchor = CGRect(x: 800, y: 875, width: 82, height: 24)
        let leftOrigin = StatusItemController.popUpOrigin(forAnchor: leftAnchor, in: visible, menuWidth: 294)
        #expect(leftOrigin == CGPoint(x: leftAnchor.minX, y: leftAnchor.minY))

        let rightAnchor = CGRect(x: 1260, y: 875, width: 82, height: 24)
        let rightOrigin = StatusItemController.popUpOrigin(forAnchor: rightAnchor, in: visible, menuWidth: 294)
        #expect(rightOrigin == CGPoint(x: rightAnchor.maxX - 294, y: rightAnchor.minY))
        #expect(rightOrigin.x + 294 == rightAnchor.maxX)

        // Zero or nil width falls back to `MenuPopUpGeometry.fallbackMenuWidth`.
        let fallbackOrigin = StatusItemController.popUpOrigin(forAnchor: rightAnchor, in: visible, menuWidth: nil)
        #expect(fallbackOrigin.x + MenuPopUpGeometry.fallbackMenuWidth == rightAnchor.maxX)
    }

    @Test func isStatusButtonVisibleRejectsOccludedHiddenAndNotchCoveredButtons() {
        #expect(!StatusItemController.isStatusButtonVisible(nil))

        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let notchRightArea = CGRect(x: 900, y: 862, width: 540, height: 38)
        let clearAnchor = CGRect(x: 1100, y: 876, width: 82, height: 24)

        #expect(StatusItemController.isStatusButtonVisible(
            isWindowVisible: true,
            isOccluded: false,
            isHidden: false,
            windowHeight: 24,
            buttonWidth: 82,
            anchorRect: clearAnchor,
            screenFrame: screen,
            auxiliaryTopRightArea: notchRightArea
        ))
        #expect(StatusItemController.isStatusButtonVisible(
            isWindowVisible: true,
            isOccluded: false,
            isHidden: false,
            windowHeight: 24,
            buttonWidth: 82,
            anchorRect: clearAnchor,
            screenFrame: screen,
            auxiliaryTopRightArea: nil
        ))

        // Reject invisible window, occluded window, hidden button, zero dimensions, off-screen, or notch-covered.
        #expect(!StatusItemController.isStatusButtonVisible(
            isWindowVisible: false, isOccluded: false, isHidden: false,
            windowHeight: 24, buttonWidth: 82, anchorRect: clearAnchor,
            screenFrame: screen, auxiliaryTopRightArea: notchRightArea
        ))
        #expect(!StatusItemController.isStatusButtonVisible(
            isWindowVisible: true, isOccluded: true, isHidden: false,
            windowHeight: 24, buttonWidth: 82, anchorRect: clearAnchor,
            screenFrame: screen, auxiliaryTopRightArea: notchRightArea
        ))
        #expect(!StatusItemController.isStatusButtonVisible(
            isWindowVisible: true, isOccluded: false, isHidden: true,
            windowHeight: 24, buttonWidth: 82, anchorRect: clearAnchor,
            screenFrame: screen, auxiliaryTopRightArea: notchRightArea
        ))
        #expect(!StatusItemController.isStatusButtonVisible(
            isWindowVisible: true, isOccluded: false, isHidden: false,
            windowHeight: 0, buttonWidth: 82, anchorRect: clearAnchor,
            screenFrame: screen, auxiliaryTopRightArea: notchRightArea
        ))
        #expect(!StatusItemController.isStatusButtonVisible(
            isWindowVisible: true, isOccluded: false, isHidden: false,
            windowHeight: 24, buttonWidth: 0, anchorRect: clearAnchor,
            screenFrame: screen, auxiliaryTopRightArea: notchRightArea
        ))
        #expect(!StatusItemController.isStatusButtonVisible(
            isWindowVisible: true, isOccluded: false, isHidden: false,
            windowHeight: 24, buttonWidth: 82,
            anchorRect: CGRect(x: 2000, y: 876, width: 82, height: 24),
            screenFrame: screen, auxiliaryTopRightArea: notchRightArea
        ))
        #expect(!StatusItemController.isStatusButtonVisible(
            isWindowVisible: true, isOccluded: false, isHidden: false,
            windowHeight: 24, buttonWidth: 82,
            anchorRect: CGRect(x: 840, y: 876, width: 82, height: 24),
            screenFrame: screen, auxiliaryTopRightArea: notchRightArea
        ))
    }

    @Test func fitEventItemsTrimsExpandedUpcomingThenCollapsedUpcomingThenTodayRowsSoFooterAlwaysFits() throws {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let calendarItem = NSMenuItem()
        calendarItem.view = NSView(frame: NSRect(x: 0, y: 0, width: 294, height: 240))
        let settingsItem = NSMenuItem()
        let eventsEndSeparator = NSMenuItem.separator()
        let openItem = NSMenuItem()
        let target = Target()
        StatusItemController.addFixedItems(
            to: menu,
            calendarItem: calendarItem,
            settingsItem: settingsItem,
            openItem: openItem,
            target: target
        )

        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2026, 11, 20, 0, 0)
        let now = date(calendar, 2026, 11, 20, 9, 0)
        var dayEvents = DayEvents()
        let todayEvents = [
            event(date(calendar, 2026, 11, 20, 10, 0), date(calendar, 2026, 11, 20, 10, 45), title: "Today One"),
            event(date(calendar, 2026, 11, 20, 11, 0), date(calendar, 2026, 11, 20, 11, 45), title: "Today Two"),
            event(date(calendar, 2026, 11, 20, 12, 0), date(calendar, 2026, 11, 20, 12, 45), title: "Today Three"),
        ]
        todayEvents.forEach { dayEvents.append($0, cap: EventLayout.maxEventsPerDay) }

        let upcomingDays = [
            AgendaRange.UpcomingDayGroup(
                day: date(calendar, 2026, 11, 21, 0, 0),
                title: "Tomorrow",
                events: [
                    event(date(calendar, 2026, 11, 21, 9, 0), date(calendar, 2026, 11, 21, 10, 0), title: "Future One"),
                    event(date(calendar, 2026, 11, 21, 11, 0), date(calendar, 2026, 11, 21, 12, 0), title: "Future Two"),
                ]
            ),
            AgendaRange.UpcomingDayGroup(
                day: date(calendar, 2026, 11, 22, 0, 0),
                title: "Sunday",
                events: [
                    event(date(calendar, 2026, 11, 22, 9, 0), date(calendar, 2026, 11, 22, 10, 0), title: "Future Three"),
                    event(date(calendar, 2026, 11, 22, 11, 0), date(calendar, 2026, 11, 22, 12, 0), title: "Future Four"),
                ]
            ),
        ]

        let selection = DaySelection(
            day: today,
            today: today,
            now: now,
            calendar: calendar,
            events: dayEvents,
            width: 294,
            upcomingDays: upcomingDays
        )
        let fitter = TextFitter(menuWidth: 294)
        let bars = BarImages()
        let session = MenuAgendaSession()
        let dummySelector = NSSelectorFromString("description")

        func buildParts(isUpcomingExpanded: Bool) throws -> DayEventMenuItems.Parts {
            try #require(DayEventMenuItems.parts(
                for: selection,
                isUpcomingExpanded: isUpcomingExpanded,
                fitter: fitter,
                bars: bars,
                calendarApp: .appleCalendar,
                target: target,
                openEvent: dummySelector,
                openCalendar: dummySelector
            ))
        }

        // 1. Expanded upcoming trims trailing lookahead rows before Today's rows, with zero orphaned day headers.
        let expandedParts = try buildParts(isUpcomingExpanded: true)
        session.replace(with: expandedParts.items(limit: 3, maxUpcomingRows: 4), in: menu, before: settingsItem, separator: eventsEndSeparator)
        let fullExpandedHeight = menu.size.height
        let fullHeaders = menu.items.compactMap { $0.view as? UpcomingDayHeaderView }
        #expect(fullHeaders.count == 2)
        #expect(fullHeaders[0].frame.height == 20)
        #expect(fullHeaders[1].frame.height == 24)

        // Mid-group trim (3 rows): keeps both headers (Tomorrow + Sunday), Future Three, and drops Future Four.
        session.replace(with: expandedParts.items(limit: 3, maxUpcomingRows: 3), in: menu, before: settingsItem, separator: eventsEndSeparator)
        let threeUpcomingHeight = menu.size.height
        let threeTightAvailable = threeUpcomingHeight + StatusItemController.screenMargin + 2
        StatusItemController.fitEventItems(
            parts: expandedParts,
            in: menu,
            before: settingsItem,
            separator: eventsEndSeparator,
            session: session,
            availableHeight: threeTightAvailable
        )
        #expect(menu.size.height <= threeTightAvailable - StatusItemController.screenMargin)
        #expect(menu.items.filter { $0.view is UpcomingDayHeaderView }.count == 2)
        #expect(menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Future Three" })
        #expect(!menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Future Four" })
        #expect(!(menu.items[menu.index(of: eventsEndSeparator) - 1].view is UpcomingDayHeaderView))
        expectFooter(in: menu)

        // Exact group boundary trim (2 rows): drops Sunday header cleanly so only Tomorrow header remains.
        session.replace(with: expandedParts.items(limit: 3, maxUpcomingRows: 2), in: menu, before: settingsItem, separator: eventsEndSeparator)
        let twoUpcomingHeight = menu.size.height
        let twoTightAvailable = twoUpcomingHeight + StatusItemController.screenMargin + 2
        StatusItemController.fitEventItems(
            parts: expandedParts,
            in: menu,
            before: settingsItem,
            separator: eventsEndSeparator,
            session: session,
            availableHeight: twoTightAvailable
        )
        #expect(menu.size.height <= twoTightAvailable - StatusItemController.screenMargin)
        #expect(menu.items.filter { $0.view is UpcomingDayHeaderView }.count == 1)
        #expect(menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Future Two" })
        #expect(!menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Future Three" })
        #expect(!(menu.items[menu.index(of: eventsEndSeparator) - 1].view is UpcomingDayHeaderView))
        expectFooter(in: menu)

        // Single-row trim (1 row): keeps Today rows, Tomorrow header, and Future One.
        session.replace(with: expandedParts.items(limit: 3, maxUpcomingRows: 1), in: menu, before: settingsItem, separator: eventsEndSeparator)
        let oneUpcomingHeight = menu.size.height
        #expect(oneUpcomingHeight < fullExpandedHeight)

        let expandedTightAvailable = oneUpcomingHeight + StatusItemController.screenMargin + 2
        StatusItemController.fitEventItems(
            parts: expandedParts,
            in: menu,
            before: settingsItem,
            separator: eventsEndSeparator,
            session: session,
            availableHeight: expandedTightAvailable
        )
        #expect(menu.size.height <= expandedTightAvailable - StatusItemController.screenMargin)
        #expect(menu.items.filter { $0.view is UpcomingDayHeaderView }.count == 1)
        #expect(menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today One" })
        #expect(menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today Two" })
        #expect(menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today Three" })
        #expect(menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Future One" })
        #expect(!menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Future Two" })
        #expect(!menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Future Four" })
        expectFooter(in: menu)

        // 2. Collapsed upcoming drops the "Upcoming" disclosure before dropping Today's rows.
        let collapsedParts = try buildParts(isUpcomingExpanded: false)
        session.replace(with: collapsedParts.items(limit: 3, includeUpcomingSection: true), in: menu, before: settingsItem, separator: eventsEndSeparator)
        let withCollapsedHeight = menu.size.height
        session.replace(with: collapsedParts.items(limit: 3, includeUpcomingSection: false), in: menu, before: settingsItem, separator: eventsEndSeparator)
        let withoutUpcomingHeight = menu.size.height
        #expect(withoutUpcomingHeight < withCollapsedHeight)

        let collapsedTightAvailable = withoutUpcomingHeight + StatusItemController.screenMargin + 2
        StatusItemController.fitEventItems(
            parts: collapsedParts,
            in: menu,
            before: settingsItem,
            separator: eventsEndSeparator,
            session: session,
            availableHeight: collapsedTightAvailable
        )
        #expect(menu.size.height <= collapsedTightAvailable - StatusItemController.screenMargin)
        if let upcomingDisclosure = collapsedParts.upcomingDisclosure {
            #expect(!menu.items.contains { $0 === upcomingDisclosure })
        }
        #expect(menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today One" })
        #expect(menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today Two" })
        #expect(menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today Three" })

        // 3. Tighter height trims Today rows into "N more events" so the footer still fits.
        session.replace(with: collapsedParts.items(limit: 1, maxUpcomingRows: 0, includeUpcomingSection: false), in: menu, before: settingsItem, separator: eventsEndSeparator)
        let oneTodayWithOverflowHeight = menu.size.height
        #expect(oneTodayWithOverflowHeight < withoutUpcomingHeight)

        let todayTrimAvailable = oneTodayWithOverflowHeight + StatusItemController.screenMargin + 2
        StatusItemController.fitEventItems(
            parts: collapsedParts,
            in: menu,
            before: settingsItem,
            separator: eventsEndSeparator,
            session: session,
            availableHeight: todayTrimAvailable
        )
        #expect(menu.size.height <= todayTrimAvailable - StatusItemController.screenMargin)
        #expect(menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today One" })
        #expect(!menu.items.contains { ($0.representedObject as? CalendarEvent)?.title == "Today Three" })
        #expect(menu.items.contains { $0.submenu != nil })
        expectFooter(in: menu)
    }

    @Test func expandingEarlierOnAShortScreenKeepsTheFooterVisible() throws {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let calendarItem = NSMenuItem()
        calendarItem.view = NSView(frame: NSRect(x: 0, y: 0, width: 294, height: 240))
        let settingsItem = NSMenuItem()
        let eventsEndSeparator = NSMenuItem.separator()
        let target = Target()
        StatusItemController.addFixedItems(
            to: menu,
            calendarItem: calendarItem,
            settingsItem: settingsItem,
            openItem: NSMenuItem(),
            target: target
        )

        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2026, 11, 20)
        var dayEvents = DayEvents()
        for slot in 0..<30 {
            let start = date(calendar, 2026, 11, 20, 6, 0).addingTimeInterval(TimeInterval(slot * 15 * 60))
            dayEvents.append(event(start, start.addingTimeInterval(15 * 60), title: "Past \(slot)"), cap: EventLayout.maxEventsPerDay)
        }
        dayEvents.append(
            event(date(calendar, 2026, 11, 20, 15), date(calendar, 2026, 11, 20, 16), title: "Later"),
            cap: EventLayout.maxEventsPerDay
        )
        let selection = DaySelection(
            day: today, today: today, now: date(calendar, 2026, 11, 20, 14), calendar: calendar,
            events: dayEvents, width: 294
        )
        let session = MenuAgendaSession()
        var availableHeight: CGFloat = 0
        let fits = { menu.size.height <= availableHeight - StatusItemController.screenMargin }
        let dummySelector = NSSelectorFromString("description")
        let parts = try #require(DayEventMenuItems.parts(
            for: selection,
            fitter: TextFitter(menuWidth: 294),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: target,
            openEvent: dummySelector,
            openCalendar: dummySelector,
            onToggleEarlier: { disclosureItem, isExpanded, rows in
                session.toggleDisclosure(after: disclosureItem, in: menu, isExpanded: isExpanded, fits: fits, rows: rows)
            }
        ))
        StatusItemController.fitEventItems(
            parts: parts, in: menu, before: settingsItem, separator: eventsEndSeparator, session: session, availableHeight: nil
        )
        // Room for about four event rows below what the collapsed menu needs.
        availableHeight = menu.size.height + StatusItemController.screenMargin + 170

        let disclosure = try #require(parts.earlierDisclosure.first?.view as? MenuDisclosureItemView)
        _ = disclosure.accessibilityPerformPress()

        #expect(menu.size.height <= availableHeight - StatusItemController.screenMargin)
        expectFooter(in: menu)
        let disclosureIndex = menu.index(of: try #require(parts.earlierDisclosure.first))
        let overflow = menu.items[disclosureIndex + 1]
        #expect(overflow.submenu != nil)
        let inline = menu.items.compactMap { $0.view as? EventMenuItemView }.filter(\.isPast)
        #expect(!inline.isEmpty)
        #expect(inline.count < 30)
        #expect(inline.last?.event.title == "Past 29")
        #expect(overflow.title == DayAgendaLogic.moreEarlierLabel(count: 30 - inline.count))
    }

    @Test func fitEventItemsReexpandsARememberedEarlierSectionWithinTheScreen() throws {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let calendarItem = NSMenuItem()
        calendarItem.view = NSView(frame: NSRect(x: 0, y: 0, width: 294, height: 240))
        let settingsItem = NSMenuItem()
        let eventsEndSeparator = NSMenuItem.separator()
        let target = Target()
        StatusItemController.addFixedItems(
            to: menu,
            calendarItem: calendarItem,
            settingsItem: settingsItem,
            openItem: NSMenuItem(),
            target: target
        )

        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2026, 11, 20)
        var dayEvents = DayEvents()
        for slot in 0..<20 {
            let start = date(calendar, 2026, 11, 20, 8, 0).addingTimeInterval(TimeInterval(slot * 15 * 60))
            dayEvents.append(event(start, start.addingTimeInterval(15 * 60), title: "Past \(slot)"), cap: EventLayout.maxEventsPerDay)
        }
        dayEvents.append(
            event(date(calendar, 2026, 11, 20, 15), date(calendar, 2026, 11, 20, 16), title: "Later"),
            cap: EventLayout.maxEventsPerDay
        )
        let session = MenuAgendaSession()
        let dummySelector = NSSelectorFromString("description")
        func buildParts(now: Date) throws -> DayEventMenuItems.Parts {
            let selection = DaySelection(day: today, today: today, now: now, calendar: calendar, events: dayEvents, width: 294)
            return try #require(DayEventMenuItems.parts(
                for: selection,
                isEarlierExpanded: true,
                fitter: TextFitter(menuWidth: 294),
                bars: BarImages(),
                calendarApp: .appleCalendar,
                target: target,
                openEvent: dummySelector,
                openCalendar: dummySelector
            ))
        }

        let collapsedHeight = try {
            let parts = try buildParts(now: date(calendar, 2026, 11, 20, 14))
            session.replace(with: parts.items(limit: DayEventMenuItems.maxShownEvents), in: menu, before: settingsItem, separator: eventsEndSeparator)
            return menu.size.height
        }()
        // Room for about four event rows below what the collapsed menu needs.
        let availableHeight = collapsedHeight + StatusItemController.screenMargin + 170

        // Rebuilt twice, as when the minute tick moves an event into the earlier section.
        for now in [date(calendar, 2026, 11, 20, 14), date(calendar, 2026, 11, 20, 16, 30)] {
            let parts = try buildParts(now: now)
            StatusItemController.fitEventItems(
                parts: parts, in: menu, before: settingsItem, separator: eventsEndSeparator, session: session, availableHeight: availableHeight
            )
            let disclosureItem = try #require(parts.earlierDisclosure.first)
            let disclosure = try #require(disclosureItem.view as? MenuDisclosureItemView)
            #expect(disclosure.isExpanded)
            #expect(menu.size.height <= availableHeight - StatusItemController.screenMargin)
            expectFooter(in: menu)
            let expanded = try #require(session.expandedDisclosureItems[ObjectIdentifier(disclosureItem)])
            let disclosureIndex = menu.index(of: disclosureItem)
            #expect(Array(menu.items[(disclosureIndex + 1)...].prefix(expanded.count)) == expanded)
            #expect(expanded.first?.submenu != nil)
            #expect(expanded.contains { ($0.view as? EventMenuItemView)?.isPast == true })
        }
    }

    @Test(arguments: [false, true])
    func menuWidthMatchesCalendarWidthWithKeyEquivalentsAndWorstCaseAgenda(showWeekNumbers: Bool) throws {
        let calendarWidth = MonthGrid.width(showWeekNumbers: showWeekNumbers) + CalendarMenuView.horizontalPadding * 2
        let menu = NSMenu()
        menu.autoenablesItems = false
        let calendarItem = NSMenuItem()
        let calendarView = NSView(frame: NSRect(x: 0, y: 0, width: calendarWidth, height: 240))
        calendarView.autoresizingMask = [.width]
        calendarItem.view = calendarView
        let settingsItem = NSMenuItem()
        let eventsEndSeparator = NSMenuItem.separator()
        let openItem = NSMenuItem()
        let target = Target()

        StatusItemController.addFixedItems(
            to: menu,
            calendarItem: calendarItem,
            settingsItem: settingsItem,
            openItem: openItem,
            target: target
        )
        openItem.title = TextFitter(menuWidth: calendarWidth)
            .topLevelTitle("Open Some Very Long Third-Party Calendar Application")

        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2027, 9, 29)
        let selectedDay = date(calendar, 2027, 9, 30)
        let now = date(calendar, 2027, 9, 29, 15, 0)
        let longTitle = "⚽ Newcastle United - Sunderland (Premier League Matchday)"
        let longLocation = "St. James' Park, St. James' Street, Newcastle upon Tyne, NE1 4ST, United Kingdom — "
            + String(repeating: "Entrance A ", count: 10)
        let color = CGColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1)

        var dayEvents = DayEvents()
        let pastEvent = CalendarEvent(
            calendarItemIdentifier: "past",
            calendarID: "cal",
            calendarTitle: "Work Calendar",
            title: "Morning Standup with Extended Engineering Team",
            start: date(calendar, 2027, 9, 29, 9, 0),
            end: date(calendar, 2027, 9, 29, 10, 0),
            isAllDay: false,
            location: longLocation,
            color: color
        )
        let liveEvent = CalendarEvent(
            calendarItemIdentifier: "live",
            calendarID: "cal",
            calendarTitle: "Work Calendar",
            title: longTitle,
            start: date(calendar, 2027, 9, 29, 14, 0),
            end: date(calendar, 2027, 9, 29, 16, 0),
            isAllDay: false,
            location: longLocation,
            color: color
        )
        dayEvents.append(pastEvent, cap: EventLayout.maxEventsPerDay)
        dayEvents.append(liveEvent, cap: EventLayout.maxEventsPerDay)

        let upcomingEvent = CalendarEvent(
            calendarItemIdentifier: "upcoming",
            calendarID: "cal",
            calendarTitle: "Work Calendar",
            title: longTitle,
            start: date(calendar, 2027, 9, 30, 11, 0),
            end: date(calendar, 2027, 9, 30, 12, 0),
            isAllDay: false,
            location: longLocation,
            color: color
        )
        let upcomingGroup = AgendaRange.UpcomingDayGroup(
            day: selectedDay,
            title: "Tomorrow Thursday 30 September 2027",
            events: [upcomingEvent]
        )

        let session = MenuAgendaSession()
        let dummySelector = NSSelectorFromString("description")
        let outlook = CalendarApp(
            bundleID: "com.microsoft.Outlook",
            url: URL(fileURLWithPath: "/Applications/Microsoft Outlook.app"),
            name: "Microsoft Outlook"
        )

        // 1. Long date header ("Tomorrow Thursday 30 September 2027"), 200-char location, and expanded upcoming.
        var futureEvents = DayEvents()
        futureEvents.append(upcomingEvent, cap: EventLayout.maxEventsPerDay)
        let futureSelection = DaySelection(
            day: selectedDay,
            today: today,
            now: now,
            calendar: calendar,
            events: futureEvents,
            width: calendarWidth,
            upcomingDays: [upcomingGroup]
        )
        let futureParts = try #require(DayEventMenuItems.parts(
            for: futureSelection,
            isUpcomingExpanded: true,
            fitter: TextFitter(menuWidth: calendarWidth),
            bars: BarImages(),
            calendarApp: outlook,
            target: target,
            openEvent: dummySelector,
            openCalendar: dummySelector
        ))
        StatusItemController.fitEventItems(
            parts: futureParts,
            in: menu,
            before: settingsItem,
            separator: eventsEndSeparator,
            session: session,
            availableHeight: nil
        )
        #expect(menu.size.width == calendarWidth)

        // 2. Today with collapsed upcoming, then expanded upcoming, then expanded earlier.
        for isUpcomingExpanded in [false, true] {
            let todaySelection = DaySelection(
                day: today,
                today: today,
                now: now,
                calendar: calendar,
                events: dayEvents,
                width: calendarWidth,
                upcomingDays: [upcomingGroup]
            )
            let todayParts = try #require(DayEventMenuItems.parts(
                for: todaySelection,
                isUpcomingExpanded: isUpcomingExpanded,
                isEarlierExpanded: isUpcomingExpanded,
                fitter: TextFitter(menuWidth: calendarWidth),
                bars: BarImages(),
                calendarApp: outlook,
                target: target,
                openEvent: dummySelector,
                openCalendar: dummySelector
            ))
            StatusItemController.fitEventItems(
                parts: todayParts,
                in: menu,
                before: settingsItem,
                separator: eventsEndSeparator,
                session: session,
                availableHeight: nil
            )
            #expect(menu.size.width == calendarWidth)
        }

        // 3. Capped day with a third-party CalendarApp placing `calendarLinkItem` directly at top level.
        var cappedEvents = DayEvents()
        for _ in 0..<100 {
            cappedEvents.append(pastEvent, cap: 1)
        }
        let cappedSelection = DaySelection(
            day: today,
            today: today,
            now: now,
            calendar: calendar,
            events: cappedEvents,
            width: calendarWidth
        )
        let cappedParts = try #require(DayEventMenuItems.parts(
            for: cappedSelection,
            fitter: TextFitter(menuWidth: calendarWidth),
            bars: BarImages(),
            calendarApp: outlook,
            target: target,
            openEvent: dummySelector,
            openCalendar: dummySelector
        ))
        StatusItemController.fitEventItems(
            parts: cappedParts,
            in: menu,
            before: settingsItem,
            separator: eventsEndSeparator,
            session: session,
            availableHeight: nil
        )
        #expect(menu.size.width == calendarWidth)
    }

    @Test(arguments: [20, 1])
    func interactiveEarlierExpandWithLessThanOneRowSpareNeverExceedsBudget(pastCount: Int) throws {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let calendarItem = NSMenuItem()
        calendarItem.view = NSView(frame: NSRect(x: 0, y: 0, width: 294, height: 240))
        let settingsItem = NSMenuItem()
        let eventsEndSeparator = NSMenuItem.separator()
        let target = Target()
        StatusItemController.addFixedItems(
            to: menu,
            calendarItem: calendarItem,
            settingsItem: settingsItem,
            openItem: NSMenuItem(),
            target: target
        )

        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2026, 11, 20)
        var dayEvents = DayEvents()
        for slot in 0..<pastCount {
            let start = date(calendar, 2026, 11, 20, 6, 0).addingTimeInterval(TimeInterval(slot * 15 * 60))
            dayEvents.append(event(start, start.addingTimeInterval(15 * 60), title: "Past \(slot)"), cap: EventLayout.maxEventsPerDay)
        }
        dayEvents.append(
            event(date(calendar, 2026, 11, 20, 15), date(calendar, 2026, 11, 20, 16), title: "Later"),
            cap: EventLayout.maxEventsPerDay
        )
        let selection = DaySelection(
            day: today, today: today, now: date(calendar, 2026, 11, 20, 14), calendar: calendar,
            events: dayEvents, width: 294
        )
        let session = MenuAgendaSession()
        var availableHeight: CGFloat = 0
        let dummySelector = NSSelectorFromString("description")
        let parts = try #require(DayEventMenuItems.parts(
            for: selection,
            fitter: TextFitter(menuWidth: 294),
            bars: BarImages(),
            calendarApp: .appleCalendar,
            target: target,
            openEvent: dummySelector,
            openCalendar: dummySelector,
            onToggleEarlier: { disclosureItem, isExpanded, rows in
                session.toggleDisclosure(
                    after: disclosureItem,
                    in: menu,
                    isExpanded: isExpanded,
                    maxHeight: availableHeight - StatusItemController.screenMargin,
                    rows: rows
                )
            }
        ))
        StatusItemController.fitEventItems(
            parts: parts, in: menu, before: settingsItem, separator: eventsEndSeparator, session: session, availableHeight: nil
        )
        // Only 10 pt spare (< 1 standard row height): must not overflow with "N more earlier events".
        availableHeight = menu.size.height + StatusItemController.screenMargin + 10

        let disclosure = try #require(parts.earlierDisclosure.first?.view as? MenuDisclosureItemView)
        _ = disclosure.accessibilityPerformPress()

        #expect(menu.size.height <= availableHeight - StatusItemController.screenMargin)
        expectFooter(in: menu)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(try #require(parts.earlierDisclosure.first))] == nil)
    }

    @Test func rememberedEarlierExpandWithTightBudgetReservesSpaceWithoutOverflowingFooter() throws {
        let calendarWidth = MonthGrid.width(showWeekNumbers: false) + CalendarMenuView.horizontalPadding * 2
        let menu = NSMenu()
        menu.autoenablesItems = false
        let calendarItem = NSMenuItem()
        let calendarView = NSView(frame: NSRect(x: 0, y: 0, width: calendarWidth, height: 240))
        calendarView.autoresizingMask = [.width]
        calendarItem.view = calendarView
        let settingsItem = NSMenuItem()
        let eventsEndSeparator = NSMenuItem.separator()
        let target = Target()
        StatusItemController.addFixedItems(
            to: menu,
            calendarItem: calendarItem,
            settingsItem: settingsItem,
            openItem: NSMenuItem(),
            target: target
        )

        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2026, 11, 20)
        var dayEvents = DayEvents()
        for slot in 0..<20 {
            let start = date(calendar, 2026, 11, 20, 6, 0).addingTimeInterval(TimeInterval(slot * 15 * 60))
            dayEvents.append(event(start, start.addingTimeInterval(15 * 60), title: "Past \(slot)"), cap: EventLayout.maxEventsPerDay)
        }
        dayEvents.append(
            event(date(calendar, 2026, 11, 20, 15), date(calendar, 2026, 11, 20, 16), title: "Later 1"),
            cap: EventLayout.maxEventsPerDay
        )
        dayEvents.append(
            event(date(calendar, 2026, 11, 20, 16), date(calendar, 2026, 11, 20, 17), title: "Later 2"),
            cap: EventLayout.maxEventsPerDay
        )
        let session = MenuAgendaSession()
        let dummySelector = NSSelectorFromString("description")

        func buildParts(now: Date) throws -> DayEventMenuItems.Parts {
            let selection = DaySelection(
                day: today, today: today, now: now, calendar: calendar, events: dayEvents, width: calendarWidth
            )
            return try #require(DayEventMenuItems.parts(
                for: selection,
                isEarlierExpanded: true,
                fitter: TextFitter(menuWidth: calendarWidth),
                bars: BarImages(),
                calendarApp: .appleCalendar,
                target: target,
                openEvent: dummySelector,
                openCalendar: dummySelector
            ))
        }

        // 1. With trimmable Today rows and only 10 pt spare over collapsed height, fitSections
        //    reserves space by trimming a Today row so "N more earlier events" fits cleanly.
        let upcomingParts = try buildParts(now: date(calendar, 2026, 11, 20, 14))
        session.replace(with: upcomingParts.items(limit: DayEventMenuItems.maxShownEvents), in: menu, before: settingsItem, separator: eventsEndSeparator)
        let tightWithUpcoming = menu.size.height + StatusItemController.screenMargin + 10

        StatusItemController.fitEventItems(
            parts: upcomingParts, in: menu, before: settingsItem, separator: eventsEndSeparator, session: session, availableHeight: tightWithUpcoming
        )
        #expect(menu.size.height <= tightWithUpcoming - StatusItemController.screenMargin)
        #expect(menu.size.width == calendarWidth)
        expectFooter(in: menu)
        let upcomingEarlierItem = try #require(upcomingParts.earlierDisclosure.first)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcomingEarlierItem)]?.first?.submenu != nil)

        // 2. When no trimmable rows exist (all events finished), must not insert "N more earlier events" past budget.
        let pastOnlyParts = try buildParts(now: date(calendar, 2026, 11, 20, 18))
        session.replace(with: pastOnlyParts.items(limit: DayEventMenuItems.maxShownEvents), in: menu, before: settingsItem, separator: eventsEndSeparator)
        let tightPastOnly = menu.size.height + StatusItemController.screenMargin + 10

        StatusItemController.fitEventItems(
            parts: pastOnlyParts, in: menu, before: settingsItem, separator: eventsEndSeparator, session: session, availableHeight: tightPastOnly
        )
        #expect(menu.size.height <= tightPastOnly - StatusItemController.screenMargin)
        #expect(menu.size.width == calendarWidth)
        expectFooter(in: menu)
        let pastOnlyEarlierItem = try #require(pastOnlyParts.earlierDisclosure.first)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(pastOnlyEarlierItem)] == nil)
    }

    @Test func highlightedItemKindAndDispatchTrackingDecisionActivateUpcomingRowsAndSkipHeaders() throws {
        let calendar = gregorian("Europe/London")
        let futureEvent = event(
            date(calendar, 2026, 11, 21, 10, 0),
            date(calendar, 2026, 11, 21, 11, 0),
            title: "Roadmap"
        )
        var openedEvents: [CalendarEvent] = []
        let upcomingItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        upcomingItem.representedObject = futureEvent
        upcomingItem.view = UpcomingEventMenuItemView(
            event: futureEvent,
            dayLabel: "Tomorrow Saturday 21 November",
            timeText: "10:00",
            spokenTimeText: "10:00 – 11:00",
            namesCalendar: false,
            width: 294,
            onOpenEvent: { openedEvents.append($0) }
        )

        let todayItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        todayItem.view = EventMenuItemView(
            event: futureEvent,
            displayTitle: futureEvent.title,
            subtitleLines: ["10:00 – 11:00"],
            isInProgress: false,
            width: 294,
            onOpenEvent: { openedEvents.append($0) },
            onJoinMeeting: { _ in }
        )

        let disclosureItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        disclosureItem.view = MenuDisclosureItemView(title: "Upcoming", style: .section, width: 294) { _ in }

        let headerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        headerItem.view = UpcomingDayHeaderView(
            full: "Tomorrow 21 Nov",
            emphasizedRange: "Tomorrow 21 Nov".range(of: "Tomorrow"),
            width: 294,
            isFirst: true
        )

        #expect(StatusItemController.highlightedItemKind(for: nil) == .none)
        #expect(StatusItemController.highlightedItemKind(for: disclosureItem) == .disclosure)
        #expect(StatusItemController.highlightedItemKind(for: todayItem) == .eventRow)
        #expect(StatusItemController.highlightedItemKind(for: upcomingItem) == .eventRow)
        #expect(StatusItemController.highlightedItemKind(for: headerItem) == .nativeItem(hasSubmenu: false))

        func keyEvent(_ characters: String, keyCode: UInt16) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: characters,
                charactersIgnoringModifiers: characters,
                isARepeat: false,
                keyCode: keyCode
            ))
        }

        // Return (36) and Keypad Enter (76) on UpcomingEventMenuItemView open the event and consume the key event.
        for (chars, keyCode) in [("\r", UInt16(36)), ("\u{03}", UInt16(76))] {
            let key = try keyEvent(chars, keyCode: keyCode)
            let decision = MenuKeyRouting.decide(
                keyCode: keyCode,
                characters: chars,
                hasCommand: false,
                hasControl: false,
                hasOption: false,
                highlighted: StatusItemController.highlightedItemKind(for: upcomingItem),
                calendarKeyboardEnabled: true,
                zoom: .month,
                isRightToLeft: false
            )
            #expect(decision == .openEvent)
            let result = StatusItemController.dispatchTrackingDecision(
                decision,
                event: key,
                highlightedItem: upcomingItem,
                sendToCalendar: { _ in Issue.record("Did not expect sendToCalendar") }
            )
            #expect(result == nil)
        }
        #expect(openedEvents == [futureEvent, futureEvent])

        // Space (49) on UpcomingEventMenuItemView passes through without opening the event.
        let spaceKey = try keyEvent(" ", keyCode: 49)
        let spaceDecision = MenuKeyRouting.decide(
            keyCode: 49,
            characters: " ",
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: StatusItemController.highlightedItemKind(for: upcomingItem),
            calendarKeyboardEnabled: false,
            zoom: .month,
            isRightToLeft: false
        )
        #expect(spaceDecision == .passToMenu)
        let spaceResult = StatusItemController.dispatchTrackingDecision(
            spaceDecision,
            event: spaceKey,
            highlightedItem: upcomingItem,
            sendToCalendar: { _ in Issue.record("Did not expect sendToCalendar") }
        )
        #expect(spaceResult === spaceKey)
        #expect(openedEvents.count == 2)

        // Return on a day header item passes through and never opens an event.
        let headerReturn = try keyEvent("\r", keyCode: 36)
        let headerDecision = MenuKeyRouting.decide(
            keyCode: 36,
            characters: "\r",
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: StatusItemController.highlightedItemKind(for: headerItem),
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        )
        #expect(headerDecision == .passToMenu)
        let headerResult = StatusItemController.dispatchTrackingDecision(
            headerDecision,
            event: headerReturn,
            highlightedItem: headerItem,
            sendToCalendar: { _ in Issue.record("Did not expect sendToCalendar") }
        )
        #expect(headerResult === headerReturn)
        #expect(openedEvents.count == 2)
    }
}

