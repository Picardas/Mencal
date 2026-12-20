import AppKit
import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct MenuAgendaSessionTests {
    private func makeMenu(with agendaItems: [NSMenuItem] = []) -> (menu: NSMenu, separator: NSMenuItem, footer: NSMenuItem, session: MenuAgendaSession) {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Calendar", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        let eventsEndSeparator = NSMenuItem.separator()
        let footer = NSMenuItem(title: "Open Calendar", action: nil, keyEquivalent: "")
        menu.addItem(footer)
        let session = MenuAgendaSession()
        if !agendaItems.isEmpty {
            session.replace(with: agendaItems, in: menu, before: footer, separator: eventsEndSeparator)
        }
        return (menu, eventsEndSeparator, footer, session)
    }

    /// Plain rows for a disclosure; a limit keeps the last rows, as the earlier section does.
    private func rows(_ items: [NSMenuItem]) -> DayEventMenuItems.DisclosureRows {
        DayEventMenuItems.DisclosureRows(count: items.count) { Array(items.suffix($0)) }
    }

    private func plainRows(_ count: Int, prefix: String) -> DayEventMenuItems.DisclosureRows {
        rows((0..<count).map { NSMenuItem(title: "\(prefix) \($0)", action: nil, keyEquivalent: "") })
    }

    /// Earlier-style rows: fresh items each call, and below `count` the last rows under a "More" item.
    private func overflowingRows(_ count: Int, prefix: String) -> DayEventMenuItems.DisclosureRows {
        let items = (0..<count).map { NSMenuItem(title: "\(prefix) \($0)", action: nil, keyEquivalent: "") }
        return DayEventMenuItems.DisclosureRows(count: count) { limit in
            let inline = Array(items.suffix(limit))
            guard limit < count else { return inline }
            return [NSMenuItem(title: "\(prefix) more", action: nil, keyEquivalent: "")] + inline
        }
    }

    private func visibleCount(_ menu: NSMenu) -> Int {
        menu.items.count
    }

    private func pillItem(title: String) -> (item: NSMenuItem, view: MenuPillHighlightView) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let view = MenuPillHighlightView(frame: NSRect(x: 0, y: 0, width: 280, height: 28))
        item.view = view
        return (item, view)
    }

    @Test func replaceSwapsItemsBeforeSeparatorAndClearRemovesAll() {
        let (menu, separator, footer, session) = makeMenu()
        #expect(separator.menu == nil && menu.items.allSatisfy { !$0.isHidden })

        let first = NSMenuItem(title: "First", action: nil, keyEquivalent: "")
        let second = NSMenuItem(title: "Second", action: nil, keyEquivalent: "")
        session.replace(with: [first, second], in: menu, before: footer, separator: separator)
        #expect(session.eventItems == [first, second] && separator.menu === menu)
        #expect(menu.index(of: first) == 2 && menu.index(of: second) == 3 && menu.index(of: separator) == 4 && menu.index(of: footer) == 5)

        let third = NSMenuItem(title: "Third", action: nil, keyEquivalent: "")
        session.replace(with: [third], in: menu, before: footer, separator: separator)
        #expect(session.eventItems == [third] && first.menu == nil && menu.index(of: third) == 2 && menu.index(of: separator) == 3)

        session.clear(in: menu, separator: separator)
        #expect(session.eventItems.isEmpty && session.expandedDisclosureItems.isEmpty && separator.menu == nil)
        #expect(third.menu == nil && menu.index(of: footer) == 2 && menu.items.allSatisfy { !$0.isHidden })
    }

    @Test func toggleDisclosureLazilyInsertsRemovesReusesAndTracksPerDisclosure() {
        let earlier = NSMenuItem(title: "Earlier", action: nil, keyEquivalent: "")
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        let (menu, separator, footer, session) = makeMenu(with: [earlier, upcoming])

        var earlierBuildCount = 0
        let pastRow = NSMenuItem(title: "Past", action: nil, keyEquivalent: "")
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: nil) {
            earlierBuildCount += 1
            return rows([pastRow])
        }
        #expect(earlierBuildCount == 1 && menu.index(of: pastRow) == menu.index(of: earlier) + 1)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(earlier)] == [pastRow])

        let prebuiltUpcoming = NSMenuItem(title: "Tomorrow", action: nil, keyEquivalent: "")
        session.registerExpanded([prebuiltUpcoming], for: upcoming)
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: false, maxHeight: nil) { rows([]) }
        #expect(pastRow.menu == nil && !pastRow.isHidden && !prebuiltUpcoming.isHidden)

        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: nil) {
            earlierBuildCount += 1
            return rows([NSMenuItem(title: "ShouldNotBeBuilt", action: nil, keyEquivalent: "")])
        }
        #expect(earlierBuildCount == 1 && pastRow.menu === menu && menu.index(of: pastRow) == menu.index(of: earlier) + 1)

        session.replace(with: [], in: menu, before: footer, separator: separator)
        #expect(pastRow.menu == nil && separator.menu == nil && session.expandedDisclosureItems.isEmpty)
    }

    @Test func registerExpandedIgnoresEmptyAndToggleIgnoresDetachedDisclosure() {
        let (menu, _, _, session) = makeMenu()
        let detached = NSMenuItem(title: "Detached", action: nil, keyEquivalent: "")
        session.registerExpanded([], for: detached)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(detached)] == nil)

        var built = false
        session.toggleDisclosure(after: detached, in: menu, isExpanded: true, maxHeight: nil) {
            built = true
            return rows([NSMenuItem(title: "Child", action: nil, keyEquivalent: "")])
        }
        #expect(built && session.expandedDisclosureItems.isEmpty && session.eventItems.isEmpty)
    }

    @Test func updateHighlightSwitchesPillAndClearsHoverState() throws {
        let first = pillItem(title: "First"), second = pillItem(title: "Second")
        let (_, _, footer, session) = makeMenu(with: [first.item, second.item])
        let enterEvent = try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        first.view.mouseEntered(with: enterEvent)
        #expect(first.view.isHovered)

        session.updateHighlight(to: first.item)
        #expect(session.highlightedPillView === first.view && first.view.showsHighlight)

        session.updateHighlight(to: second.item)
        #expect(session.highlightedPillView === second.view && !first.view.isHovered && !first.view.showsHighlight && second.view.showsHighlight)

        session.updateHighlight(to: footer)
        #expect(session.highlightedPillView == nil && !second.view.isMenuHighlighted)
        session.updateHighlight(to: first.item)
        session.clearHighlight()
        #expect(session.highlightedPillView == nil && !first.view.isMenuHighlighted)
    }

    @Test func upcomingExpandedPreferenceDefaultsToTrueAndPersists() {
        withTestDefaults { defaults in
            #expect(MenuAgendaSession.isUpcomingExpanded(defaults: defaults) == PrefDefault.upcomingExpanded)
            MenuAgendaSession.setUpcomingExpanded(false, defaults: defaults)
            #expect(!MenuAgendaSession.isUpcomingExpanded(defaults: defaults))
            MenuAgendaSession.setUpcomingExpanded(true, defaults: defaults)
            #expect(MenuAgendaSession.isUpcomingExpanded(defaults: defaults))
        }
    }

    @Test func earlierExpansionShiftsAndReexpandsPrebuiltAndLazyUpcomingSectionsSafely() {
        let header = NSMenuItem(title: "Today", action: nil, keyEquivalent: "")
        let earlier = NSMenuItem(title: "Earlier", action: nil, keyEquivalent: "")
        let liveRow = NSMenuItem(title: "Design review", action: nil, keyEquivalent: "")
        let upcomingSeparator = NSMenuItem.separator()
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        let prebuiltUpcoming = NSMenuItem(title: "Farmers market", action: nil, keyEquivalent: "")
        let (menu, separator, footer, session) = makeMenu(with: [header, earlier, liveRow, upcomingSeparator, upcoming, prebuiltUpcoming])
        session.registerExpanded([prebuiltUpcoming], for: upcoming)

        let past1 = NSMenuItem(title: "Morning run", action: nil, keyEquivalent: "")
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: nil) { rows([past1]) }
        #expect(menu.index(of: past1) == 4 && menu.index(of: prebuiltUpcoming) == 8)

        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: false, maxHeight: nil) { rows([]) }
        #expect(prebuiltUpcoming.menu == nil && past1.menu === menu)
        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, maxHeight: nil) { rows([]) }
        #expect(prebuiltUpcoming.menu === menu && menu.index(of: prebuiltUpcoming) == 8)

        session.replace(with: [], in: menu, before: footer, separator: separator)
        #expect(past1.menu == nil && prebuiltUpcoming.menu == nil && session.expandedDisclosureItems.isEmpty)

        // Lazy collapsed Upcoming shifts past earlier rows cleanly.
        let (lazyMenu, _, _, lazySession) = makeMenu(with: [header, earlier, liveRow, upcoming])
        let lazyUp = NSMenuItem(title: "Sprint", action: nil, keyEquivalent: "")
        lazySession.toggleDisclosure(after: earlier, in: lazyMenu, isExpanded: true, maxHeight: nil) { rows([past1]) }
        lazySession.toggleDisclosure(after: upcoming, in: lazyMenu, isExpanded: true, maxHeight: nil) { rows([lazyUp]) }
        #expect(lazyMenu.index(of: past1) == 4 && lazyMenu.index(of: upcoming) == 6 && lazyMenu.index(of: lazyUp) == 7)
    }

    @Test func expandingADisclosureInsertsOnlyTheRowsThatFit() {
        let header = NSMenuItem(title: "Today", action: nil, keyEquivalent: "")
        let earlier = NSMenuItem(title: "10 earlier events", action: nil, keyEquivalent: "")
        let (menu, separator, footer, session) = makeMenu(with: [header, earlier])

        let metrics = MenuHeightMetrics.measure()
        let maxHeight = menu.size.height + metrics.standardItemHeight * 4
        var built: DayEventMenuItems.DisclosureRows?
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: maxHeight, metrics: metrics) {
            let rows = overflowingRows(10, prefix: "Past")
            built = rows
            return rows
        }

        let shown = menu.items[(menu.index(of: earlier) + 1)..<menu.index(of: separator)].map(\.title)
        #expect(shown == ["Past more", "Past 7", "Past 8", "Past 9"] && menu.items.last === footer)
        #expect((built?.allItems ?? []).prefix(7).allSatisfy { $0.menu == nil })
        #expect(menu.items.filter { $0.title == "Past more" }.count == 1)
    }

    @Test func expandingWithoutAScreenLimitInsertsEveryRowAndCollapsingRemovesWithoutHiding() {
        let earlier = NSMenuItem(title: "10 earlier events", action: nil, keyEquivalent: "")
        let (menu, separator, _, session) = makeMenu(with: [earlier])

        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: nil) { overflowingRows(10, prefix: "Past") }
        #expect(session.expandedDisclosureItems[ObjectIdentifier(earlier)]?.count == 10 && menu.index(of: separator) == 13)

        let metrics = MenuHeightMetrics.measure()
        let cEarlier = NSMenuItem(title: "10 earlier events", action: nil, keyEquivalent: "")
        let (cMenu, _, _, cSession) = makeMenu(with: [cEarlier])
        let maxHeight = cMenu.size.height + metrics.standardItemHeight * 3
        cSession.toggleDisclosure(after: cEarlier, in: cMenu, isExpanded: true, maxHeight: maxHeight, metrics: metrics) { overflowingRows(10, prefix: "Past") }
        let expanded = cSession.expandedDisclosureItems[ObjectIdentifier(cEarlier)] ?? []
        #expect(expanded.first?.title == "Past more" && expanded.count == 3)
        cSession.toggleDisclosure(after: cEarlier, in: cMenu, isExpanded: false, maxHeight: maxHeight, metrics: metrics) { overflowingRows(10, prefix: "Past") }
        #expect(expanded.allSatisfy { $0.menu == nil && !$0.isHidden } && visibleCount(cMenu) == 5)
    }

    @Test func aSectionWithNoRoomInsertsNothingAndRefitsOnTheNextExpand() {
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        let (menu, _, _, session) = makeMenu(with: [upcoming])
        let metrics = MenuHeightMetrics.measure()
        let baseHeight = menu.size.height

        #expect(!session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, maxHeight: baseHeight, metrics: metrics) { self.plainRows(4, prefix: "Next") })
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcoming)] == nil && visibleCount(menu) == 5)
        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: false, maxHeight: baseHeight, metrics: metrics) { self.plainRows(4, prefix: "Next") }
        #expect(session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, maxHeight: baseHeight + metrics.standardItemHeight * 2, metrics: metrics) { self.plainRows(4, prefix: "Next") })
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcoming)]?.map(\.title) == ["Next 2", "Next 3"])
    }

    @Test func earlierExpansionIsRememberedForItsDayUntilTheMenuCloses() {
        let (menu, separator, footer, session) = makeMenu()
        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2026, 11, 20), tomorrow = date(calendar, 2026, 11, 21)
        #expect(!session.isEarlierExpanded(for: today))

        session.setEarlierExpanded(true, for: today)
        #expect(session.isEarlierExpanded(for: today) && !session.isEarlierExpanded(for: tomorrow))
        session.replace(with: [NSMenuItem(title: "Today", action: nil, keyEquivalent: "")], in: menu, before: footer, separator: separator)
        #expect(session.isEarlierExpanded(for: today))
        session.setEarlierExpanded(false, for: today)
        #expect(!session.isEarlierExpanded(for: today))
        session.setEarlierExpanded(true, for: today)
        session.clear(in: menu, separator: separator)
        #expect(!session.isEarlierExpanded(for: today) && session.earlierExpandedDay == nil)
    }

    @Test func zeroAndTightRoomDisclosuresDoNotExpandOrLeakAndRefitWhenRoomChanges() {
        let metrics = MenuHeightMetrics.measure()
        for count in [10, 1] {
            for spare in [CGFloat(0), metrics.standardItemHeight - 4] {
                let earlier = NSMenuItem(title: "\(count) earlier events", action: nil, keyEquivalent: "")
                let (menu, _, footer, session) = makeMenu(with: [earlier])
                let budget = menu.size.height + spare
                #expect(!session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: budget, metrics: metrics) { overflowingRows(count, prefix: "Past") })
                #expect(menu.size.height <= budget && session.expandedDisclosureItems.isEmpty && menu.items.last === footer)
            }
        }

        let earlier = NSMenuItem(title: "10 earlier events", action: nil, keyEquivalent: "")
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        let (menu, _, footer, session) = makeMenu(with: [earlier, upcoming])
        let maxHeight = menu.size.height + metrics.standardItemHeight * 4

        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: maxHeight, metrics: metrics) { overflowingRows(10, prefix: "Past") }
        let firstFit = session.expandedDisclosureItems[ObjectIdentifier(earlier)] ?? []
        #expect(firstFit.map(\.title) == ["Past more", "Past 7", "Past 8", "Past 9"] && menu.size.height <= maxHeight)

        session.toggleDisclosure(after: earlier, in: menu, isExpanded: false, maxHeight: maxHeight, metrics: metrics) { overflowingRows(10, prefix: "Past") }
        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, maxHeight: maxHeight, metrics: metrics) { plainRows(3, prefix: "Next") }
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: maxHeight, metrics: metrics) { overflowingRows(10, prefix: "Past") }
        #expect(menu.size.height <= maxHeight && firstFit.allSatisfy { $0.menu == nil })
        #expect(session.expandedDisclosureItems[ObjectIdentifier(earlier)]?.map(\.title) == ["Past more"] && menu.items.last === footer)
    }

    private func upcomingRowItem(title: String, dayOffset: Int) -> NSMenuItem {
        let calendar = gregorian("Europe/London")
        let calEvent = event(
            date(calendar, 2026, 11, 20 + dayOffset, 10),
            date(calendar, 2026, 11, 20 + dayOffset, 11),
            title: title
        )
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.representedObject = calEvent
        item.view = UpcomingEventMenuItemView(
            event: calEvent,
            dayLabel: "Day \(dayOffset)",
            timeText: "10:00",
            spokenTimeText: "10:00 – 11:00",
            namesCalendar: false,
            width: 294,
            onOpenEvent: { _ in }
        )
        return item
    }

    private func upcomingHeaderItem(title: String = "Tomorrow 21 Nov", isFirst: Bool, width: CGFloat = 294) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.view = UpcomingDayHeaderView(
            full: title,
            emphasizedRange: title.startIndex..<(title.firstIndex(of: " ") ?? title.endIndex),
            width: width,
            isFirst: isFirst
        )
        return item
    }

    @Test func trimTrailingItemsPrunesExposedUpcomingDayHeaderEvenWhenWithinBudget() {
        let (menu, separator, footer, session) = makeMenu()
        let header = NSMenuItem(title: "Today", action: nil, keyEquivalent: "")
        let upcomingDisclosure = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        let day1Header = upcomingHeaderItem(title: "Tomorrow 21 Nov", isFirst: true)
        let row1 = upcomingRowItem(title: "Day 1", dayOffset: 1)
        let day2Header = upcomingHeaderItem(title: "Sunday 22 Nov", isFirst: false)
        let row2 = upcomingRowItem(title: "Day 2", dayOffset: 2)

        session.replace(
            with: [header, upcomingDisclosure, day1Header, row1, day2Header, row2],
            in: menu,
            before: footer,
            separator: separator
        )
        session.registerExpanded([day1Header, row1, day2Header, row2], for: upcomingDisclosure)

        // Removing only `row2` (28 pt) reaches `<= budget`, exposing `day2Header` right before `separator`.
        let budgetAfterRow2Removed = menu.size.height - (row2.view?.frame.height ?? 28) + 1
        session.trimTrailingItems(in: menu, separator: separator, whileExceeding: budgetAfterRow2Removed)

        #expect(menu.size.height <= budgetAfterRow2Removed)
        #expect(row2.menu == nil)
        #expect(day2Header.menu == nil)
        #expect(day1Header.menu === menu)
        #expect(row1.menu === menu)
        #expect(upcomingDisclosure.menu === menu)
        #expect(session.eventItems == [header, upcomingDisclosure, day1Header, row1])
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcomingDisclosure)] == [day1Header, row1])
        #expect(menu.items.allSatisfy { !$0.isHidden })
    }

    @Test func trimTrailingItemsPastUpcomingDisclosurePrunesUpcomingSeparator() {
        let (menu, separator, footer, session) = makeMenu()
        let header = NSMenuItem(title: "Today", action: nil, keyEquivalent: "")
        let upcomingSeparator = NSMenuItem.separator()
        let upcomingDisclosure = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        let day1Header = upcomingHeaderItem(title: "Tomorrow 21 Nov", isFirst: true)
        let row1 = upcomingRowItem(title: "Day 1", dayOffset: 1)

        session.replace(
            with: [header, upcomingSeparator, upcomingDisclosure, day1Header, row1],
            in: menu,
            before: footer,
            separator: separator
        )
        session.registerExpanded([day1Header, row1], for: upcomingDisclosure)

        let metrics = MenuHeightMetrics.measure()
        // Budget fits `[calendar, topSeparator, header, separator, footer]` (drops row1, day1Header & disclosure).
        let headerOnlyBudget = menu.size.height
            - metrics.height(of: [upcomingSeparator, upcomingDisclosure, day1Header, row1])
            + metrics.separatorHeight
        session.trimTrailingItems(in: menu, separator: separator, whileExceeding: headerOnlyBudget)

        #expect(row1.menu == nil)
        #expect(day1Header.menu == nil)
        #expect(upcomingDisclosure.menu == nil)
        #expect(upcomingSeparator.menu == nil)
        #expect(header.menu === menu)
        #expect(separator.menu === menu)
        #expect(session.eventItems == [header])
        #expect(session.expandedDisclosureItems.isEmpty)
        #expect(menu.items.allSatisfy { !$0.isHidden })
    }

    @Test func toggleDisclosureWithMaxHeightAndMultiDayHeadersNeverLeavesOrphanHeaders() {
        let header1 = upcomingHeaderItem(title: "Tomorrow 21 Nov", isFirst: true)
        let d1r1 = upcomingRowItem(title: "D1 R1", dayOffset: 1)
        let d1r2 = upcomingRowItem(title: "D1 R2", dayOffset: 1)
        let header2 = upcomingHeaderItem(title: "Sunday 22 Nov", isFirst: false)
        let d2r1 = upcomingRowItem(title: "D2 R1", dayOffset: 2)
        let d2r2 = upcomingRowItem(title: "D2 R2", dayOffset: 2)

        let groups = [
            DayEventMenuItems.UpcomingGroup(header: header1, rows: [d1r1, d1r2]),
            DayEventMenuItems.UpcomingGroup(header: header2, rows: [d2r1, d2r2]),
        ]
        let metrics = MenuHeightMetrics.measure()

        func measuredHeight(of items: [NSMenuItem]) -> CGFloat {
            let probe = NSMenu()
            probe.autoenablesItems = false
            probe.addItem(NSMenuItem(title: "Calendar", action: nil, keyEquivalent: ""))
            probe.addItem(.separator())
            probe.addItem(NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: ""))
            for item in items {
                let copy = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
                if let view = item.view {
                    copy.view = NSView(frame: NSRect(origin: .zero, size: view.frame.size))
                }
                probe.addItem(copy)
            }
            probe.addItem(.separator())
            probe.addItem(NSMenuItem(title: "Open Calendar", action: nil, keyEquivalent: ""))
            return probe.size.height
        }

        let twoRowBudget = measuredHeight(of: [header1, d1r1, d1r2]) + 2
        let threeRowBudget = measuredHeight(of: [header1, d1r1, d1r2, header2, d2r1]) + 2

        // 1. Tight budget fitting 2 rows omits header2 cleanly.
        let (tightMenu, tightSeparator, tightFooter, tightSession) = makeMenu()
        let tightDisclosure = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        tightSession.replace(with: [tightDisclosure], in: tightMenu, before: tightFooter, separator: tightSeparator)
        tightSession.toggleDisclosure(
            after: tightDisclosure,
            in: tightMenu,
            isExpanded: true,
            maxHeight: twoRowBudget,
            metrics: metrics
        ) {
            DayEventMenuItems.DisclosureRows(count: 4) { DayEventMenuItems.visibleUpcomingItems(groups, maxRows: $0) }
        }
        #expect(tightMenu.size.height <= twoRowBudget)
        #expect(tightSession.expandedDisclosureItems[ObjectIdentifier(tightDisclosure)] == [header1, d1r1, d1r2])
        #expect(header2.menu == nil)
        #expect(tightMenu.items.allSatisfy { !$0.isHidden })
        tightSession.clear(in: tightMenu, separator: tightSeparator)

        // 2. Room for 3 rows + 2 headers inserts [header1, d1r1, d1r2, header2, d2r1], then shrinking budget refits cleanly.
        let (menu, separator, footer, session) = makeMenu()
        let upcomingDisclosure = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        session.replace(with: [upcomingDisclosure], in: menu, before: footer, separator: separator)

        session.toggleDisclosure(
            after: upcomingDisclosure,
            in: menu,
            isExpanded: true,
            maxHeight: threeRowBudget,
            metrics: metrics
        ) {
            DayEventMenuItems.DisclosureRows(count: 4) { DayEventMenuItems.visibleUpcomingItems(groups, maxRows: $0) }
        }
        #expect(menu.size.height <= threeRowBudget)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcomingDisclosure)] == [header1, d1r1, d1r2, header2, d2r1])
        #expect(d2r2.menu == nil)
        #expect(menu.items.allSatisfy { !$0.isHidden })

        // Collapse removes rows and headers without setting isHidden.
        session.toggleDisclosure(
            after: upcomingDisclosure,
            in: menu,
            isExpanded: false,
            maxHeight: threeRowBudget,
            metrics: metrics
        ) {
            DayEventMenuItems.DisclosureRows(count: 4) { DayEventMenuItems.visibleUpcomingItems(groups, maxRows: $0) }
        }
        #expect(header1.menu == nil && d1r1.menu == nil && d1r2.menu == nil && header2.menu == nil && d2r1.menu == nil)
        #expect(menu.items.allSatisfy { !$0.isHidden })

        // Re-expanding when available room shrunk to twoRowBudget refits down to 2 rows without orphan header2.
        session.toggleDisclosure(
            after: upcomingDisclosure,
            in: menu,
            isExpanded: true,
            maxHeight: twoRowBudget,
            metrics: metrics
        ) {
            DayEventMenuItems.DisclosureRows(count: 4) { DayEventMenuItems.visibleUpcomingItems(groups, maxRows: $0) }
        }
        #expect(menu.size.height <= twoRowBudget)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcomingDisclosure)] == [header1, d1r1, d1r2])
        #expect(header2.menu == nil)
        #expect(d2r1.menu == nil)
        #expect(menu.items.allSatisfy { !$0.isHidden })
    }

    @Test func failedExpandRevertsDisclosureWithoutTriggeringCallbackAndTruncatedReexpandInvalidatesCache() {
        let (menu, separator, footer, session) = makeMenu()
        let metrics = MenuHeightMetrics.measure()
        var toggleCalls: [Bool] = []
        let disclosure = NSMenuItem(title: "Earlier", action: nil, keyEquivalent: "")
        let view = MenuDisclosureItemView(title: "Earlier", style: .subordinate, width: 294) { toggleCalls.append($0) }
        disclosure.view = view
        session.replace(with: [disclosure], in: menu, before: footer, separator: separator)

        let day = gregorian("Europe/London").startOfDay(for: Date(timeIntervalSince1970: 1_795_176_000))
        view.setExpanded(true)
        session.setEarlierExpanded(true, for: day)
        let denied = session.toggleDisclosure(after: disclosure, in: menu, isExpanded: true, maxHeight: menu.size.height, metrics: metrics) {
            overflowingRows(4, prefix: "Past")
        }
        if !denied {
            session.setEarlierExpanded(false, for: day)
            view.setExpanded(false)
        }
        #expect(!denied && !view.isExpanded && !session.isEarlierExpanded(for: day))
        #expect(toggleCalls.isEmpty)

        // CORR-3: Truncated expansion invalidates cached rows so growing budget shows all rows.
        var buildCount = 0
        let tight = menu.size.height + metrics.standardItemHeight * 2
        #expect(session.toggleDisclosure(after: disclosure, in: menu, isExpanded: true, maxHeight: tight, metrics: metrics) {
            buildCount += 1
            return overflowingRows(4, prefix: "Past")
        })
        #expect(session.expandedDisclosureItems[ObjectIdentifier(disclosure)]?.count == 2)
        #expect(session.toggleDisclosure(after: disclosure, in: menu, isExpanded: false, maxHeight: tight, metrics: metrics) {
            overflowingRows(4, prefix: "Past")
        })
        #expect(session.toggleDisclosure(after: disclosure, in: menu, isExpanded: true, maxHeight: nil, metrics: metrics) {
            buildCount += 1
            return overflowingRows(4, prefix: "Past")
        })
        #expect(buildCount == 2)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(disclosure)]?.count == 4)
    }

    @Test func toggleDisclosureSwitchesBetweenNativeAndScrollableUpcomingRowsAndTracksHighlight() throws {
        let header1 = upcomingHeaderItem(title: "Tomorrow 21 Nov", isFirst: true)
        let r1 = upcomingRowItem(title: "D1 R1", dayOffset: 1)
        let r2 = upcomingRowItem(title: "D1 R2", dayOffset: 1)
        let header2 = upcomingHeaderItem(title: "Sunday 22 Nov", isFirst: false)
        let r3 = upcomingRowItem(title: "D2 R1", dayOffset: 2)
        let r4 = upcomingRowItem(title: "D2 R2", dayOffset: 2)
        let nativeItems = [header1, r1, r2, header2, r3, r4]

        func makeScrollableDisclosure() -> DayEventMenuItems.DisclosureRows {
            DayEventMenuItems.DisclosureRows(
                count: 4,
                measure: { limit, _ in
                    let map = [0: 0, 1: 48, 2: 76, 3: 128, 4: 156]
                    return CGFloat(map[min(max(limit, 0), 4)] ?? 156)
                },
                scrollableItems: { maxHeight, _ in
                    guard maxHeight >= 48 else { return nil }
                    let g1 = (
                        header: upcomingHeaderItem(title: "Tomorrow 21 Nov", isFirst: true).view as! UpcomingDayHeaderView,
                        rows: [upcomingRowItem(title: "D1 R1", dayOffset: 1).view as! UpcomingEventMenuItemView,
                               upcomingRowItem(title: "D1 R2", dayOffset: 1).view as! UpcomingEventMenuItemView]
                    )
                    let g2 = (
                        header: upcomingHeaderItem(title: "Sunday 22 Nov", isFirst: false).view as! UpcomingDayHeaderView,
                        rows: [upcomingRowItem(title: "D2 R1", dayOffset: 2).view as! UpcomingEventMenuItemView,
                               upcomingRowItem(title: "D2 R2", dayOffset: 2).view as! UpcomingEventMenuItemView]
                    )
                    let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
                    item.view = UpcomingScrollMenuItemView(groups: [g1, g2], width: 294, viewportHeight: maxHeight, minViewportHeight: 48)
                    return [item]
                },
                items: { limit in Array(nativeItems.prefix(limit == 4 ? 6 : 0)) }
            )
        }

        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        let (menu, _, footer, session) = makeMenu(with: [upcoming])
        let metrics = MenuHeightMetrics.measure()
        let baseHeight = menu.size.height

        // Tight (< 48 pt) refuses expansion.
        #expect(!session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, maxHeight: baseHeight + 30, metrics: metrics, rows: makeScrollableDisclosure))
        #expect(session.expandedDisclosureItems.isEmpty)

        // Medium (90 pt) expands as UpcomingScrollMenuItemView within maxHeight.
        #expect(session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, maxHeight: baseHeight + 90, metrics: metrics, rows: makeScrollableDisclosure))
        let scrollItem = try #require(session.expandedDisclosureItems[ObjectIdentifier(upcoming)]?.first)
        let scroller = try #require(scrollItem.view as? UpcomingScrollMenuItemView)
        #expect(menu.size.height <= baseHeight + 90 && scroller.rowViews.count == 4 && menu.items.last === footer)

        // Highlight entry by down-arrow (125) selects first row, up-arrow (126) selects last, nil leaves unselected, leaving clears.
        session.updateHighlight(to: scrollItem, triggerKeyCode: 125)
        #expect(session.highlightedScrollView === scroller && scroller.selectedIndex == 0)
        session.updateHighlight(to: nil)
        #expect(session.highlightedScrollView == nil && scroller.selectedIndex == nil)
        session.updateHighlight(to: scrollItem, triggerKeyCode: 126)
        #expect(scroller.selectedIndex == 3)
        session.updateHighlight(to: nil)
        session.updateHighlight(to: scrollItem, triggerKeyCode: nil)
        #expect(session.highlightedScrollView === scroller && scroller.selectedIndex == nil)

        // Collapse removes scroll item cleanly without setting isHidden and clears highlightedScrollView.
        #expect(session.toggleDisclosure(after: upcoming, in: menu, isExpanded: false, maxHeight: baseHeight + 90, metrics: metrics, rows: makeScrollableDisclosure))
        #expect(scrollItem.menu == nil && !scrollItem.isHidden && session.highlightedScrollView == nil)

        // Re-expanding with ample room switches back to native individual items.
        #expect(session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, maxHeight: baseHeight + 220, metrics: metrics, rows: makeScrollableDisclosure))
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcoming)]?.count == 6)
        #expect(!menu.items.contains { $0.view is UpcomingScrollMenuItemView })
    }
}
