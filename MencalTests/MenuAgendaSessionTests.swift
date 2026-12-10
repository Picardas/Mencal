import AppKit
import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct MenuAgendaSessionTests {
    private func makeMenu() -> (menu: NSMenu, separator: NSMenuItem, footer: NSMenuItem) {
        let menu = NSMenu()
        let calendar = NSMenuItem(title: "Calendar", action: nil, keyEquivalent: "")
        let topSeparator = NSMenuItem.separator()
        let eventsEndSeparator = NSMenuItem.separator()
        let footer = NSMenuItem(title: "Open Calendar", action: nil, keyEquivalent: "")
        menu.addItem(calendar)
        menu.addItem(topSeparator)
        menu.addItem(footer)
        return (menu, eventsEndSeparator, footer)
    }

    /// Plain rows for a disclosure; a limit keeps the last rows, as the earlier section does.
    private func rows(_ items: [NSMenuItem]) -> DayEventMenuItems.DisclosureRows {
        DayEventMenuItems.DisclosureRows(count: items.count) { Array(items.suffix($0)) }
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
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        #expect(separator.menu == nil)
        #expect(menu.items.allSatisfy { !$0.isHidden })

        let first = NSMenuItem(title: "First", action: nil, keyEquivalent: "")
        let second = NSMenuItem(title: "Second", action: nil, keyEquivalent: "")
        session.replace(with: [first, second], in: menu, before: footer, separator: separator)

        #expect(session.eventItems == [first, second])
        #expect(separator.menu === menu)
        #expect(menu.items.allSatisfy { !$0.isHidden })
        #expect(menu.index(of: first) == 2)
        #expect(menu.index(of: second) == 3)
        #expect(menu.index(of: separator) == 4)
        #expect(menu.index(of: footer) == 5)

        let third = NSMenuItem(title: "Third", action: nil, keyEquivalent: "")
        session.replace(with: [third], in: menu, before: footer, separator: separator)
        #expect(session.eventItems == [third])
        #expect(separator.menu === menu)
        #expect(menu.items.allSatisfy { !$0.isHidden })
        #expect(menu.index(of: first) == -1)
        #expect(menu.index(of: third) == 2)
        #expect(menu.index(of: separator) == 3)

        session.clear(in: menu, separator: separator)
        #expect(session.eventItems.isEmpty)
        #expect(session.expandedDisclosureItems.isEmpty)
        #expect(separator.menu == nil)
        #expect(menu.items.allSatisfy { !$0.isHidden })
        #expect(menu.index(of: third) == -1)
        #expect(menu.index(of: footer) == 2)
    }

    @Test func toggleDisclosureLazilyInsertsRemovesReusesAndTracksPerDisclosure() {
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let earlier = NSMenuItem(title: "Earlier", action: nil, keyEquivalent: "")
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        session.replace(with: [earlier, upcoming], in: menu, before: footer, separator: separator)

        var earlierBuildCount = 0
        let pastRow = NSMenuItem(title: "Past", action: nil, keyEquivalent: "")
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true) {
            earlierBuildCount += 1
            return rows([pastRow])
        }
        #expect(earlierBuildCount == 1)
        #expect(menu.index(of: pastRow) == menu.index(of: earlier) + 1)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(earlier)] == [pastRow])
        #expect(session.eventItems.contains { $0 === pastRow })

        let prebuiltUpcoming = NSMenuItem(title: "Tomorrow", action: nil, keyEquivalent: "")
        session.registerExpanded([prebuiltUpcoming], for: upcoming)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcoming)] == [prebuiltUpcoming])

        // Collapsing one disclosure removes only its items without setting isHidden, and preserves the other.
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: false) { rows([]) }
        #expect(pastRow.menu == nil)
        #expect(!pastRow.isHidden)
        #expect(menu.items.allSatisfy { !$0.isHidden })
        #expect(!prebuiltUpcoming.isHidden)

        // Re-expanding reuses cached rows without calling buildItems again.
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true) {
            earlierBuildCount += 1
            return rows([NSMenuItem(title: "ShouldNotBeBuilt", action: nil, keyEquivalent: "")])
        }
        #expect(earlierBuildCount == 1)
        #expect(pastRow.menu === menu)
        #expect(menu.index(of: pastRow) == menu.index(of: earlier) + 1)
        #expect(menu.items.allSatisfy { !$0.isHidden })

        // Replace cleans up expanded disclosure items and clears tracking.
        session.replace(with: [], in: menu, before: footer, separator: separator)
        #expect(menu.index(of: pastRow) == -1)
        #expect(separator.menu == nil)
        #expect(session.expandedDisclosureItems.isEmpty)
    }

    @Test func registerExpandedIgnoresEmptyAndToggleIgnoresDetachedDisclosure() {
        let (menu, _, _) = makeMenu()
        let session = MenuAgendaSession()
        let detached = NSMenuItem(title: "Detached", action: nil, keyEquivalent: "")

        session.registerExpanded([], for: detached)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(detached)] == nil)

        var built = false
        session.toggleDisclosure(after: detached, in: menu, isExpanded: true) {
            built = true
            return rows([NSMenuItem(title: "Child", action: nil, keyEquivalent: "")])
        }
        #expect(built)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(detached)] == nil)
        #expect(session.eventItems.isEmpty)
    }

    @Test func updateHighlightSwitchesPillAndClearsHoverState() throws {
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let first = pillItem(title: "First")
        let second = pillItem(title: "Second")
        session.replace(with: [first.item, second.item], in: menu, before: footer, separator: separator)

        let enterEvent = try #require(NSEvent.enterExitEvent(
            with: .mouseEntered,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            trackingNumber: 0,
            userData: nil
        ))
        first.view.mouseEntered(with: enterEvent)
        #expect(first.view.isHovered)

        session.updateHighlight(to: first.item)
        #expect(session.highlightedPillView === first.view)
        #expect(first.view.isMenuHighlighted)
        #expect(first.view.showsHighlight)

        // Moving highlight to another row clears both menu highlight and stale hover on the previous row.
        session.updateHighlight(to: second.item)
        #expect(session.highlightedPillView === second.view)
        #expect(!first.view.isMenuHighlighted)
        #expect(!first.view.isHovered)
        #expect(!first.view.showsHighlight)
        #expect(second.view.isMenuHighlighted)
        #expect(second.view.showsHighlight)

        // Highlighting a native item clears the custom pill highlight.
        session.updateHighlight(to: footer)
        #expect(session.highlightedPillView == nil)
        #expect(!second.view.isMenuHighlighted)

        session.updateHighlight(to: first.item)
        session.clearHighlight()
        #expect(session.highlightedPillView == nil)
        #expect(!first.view.isMenuHighlighted)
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

    @Test func earlierAboveLiveInsertsBetweenEarlierAndLiveAndShiftsUpcomingSafely() {
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let header = NSMenuItem(title: "Today", action: nil, keyEquivalent: "")
        let earlier = NSMenuItem(title: "2 earlier events", action: nil, keyEquivalent: "")
        let liveRow = NSMenuItem(title: "Design review", action: nil, keyEquivalent: "")
        let moreItem = NSMenuItem(title: "1 more events", action: nil, keyEquivalent: "")
        let upcomingSeparator = NSMenuItem.separator()
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        let prebuiltUpcoming = NSMenuItem(title: "Farmers market", action: nil, keyEquivalent: "")

        session.replace(
            with: [header, earlier, liveRow, moreItem, upcomingSeparator, upcoming, prebuiltUpcoming],
            in: menu,
            before: footer,
            separator: separator
        )
        session.registerExpanded([prebuiltUpcoming], for: upcoming)

        let past1 = NSMenuItem(title: "Morning run", action: nil, keyEquivalent: "")
        let past2 = NSMenuItem(title: "Stand-up", action: nil, keyEquivalent: "")
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true) { rows([past1, past2]) }

        #expect(menu.index(of: header) == 2)
        #expect(menu.index(of: earlier) == 3)
        #expect(menu.index(of: past1) == 4)
        #expect(menu.index(of: past2) == 5)
        #expect(menu.index(of: liveRow) == 6)
        #expect(menu.index(of: moreItem) == 7)
        #expect(menu.index(of: upcomingSeparator) == 8)
        #expect(menu.index(of: upcoming) == 9)
        #expect(menu.index(of: prebuiltUpcoming) == 10)

        // Collapsing & re-expanding Upcoming still targets prebuiltUpcoming despite earlier's shift.
        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: false) { rows([]) }
        #expect(prebuiltUpcoming.menu == nil)
        #expect(past1.menu === menu)
        #expect(menu.items.allSatisfy { !$0.isHidden })

        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true) { rows([]) }
        #expect(prebuiltUpcoming.menu === menu)
        #expect(menu.index(of: prebuiltUpcoming) == 10)
        #expect(menu.items.allSatisfy { !$0.isHidden })

        // Replace cleans up both expanded earlier items and shifted upcoming items.
        session.replace(with: [], in: menu, before: footer, separator: separator)
        #expect(menu.index(of: past1) == -1)
        #expect(menu.index(of: prebuiltUpcoming) == -1)
        #expect(session.expandedDisclosureItems.isEmpty)
    }

    @Test func expandingEarlierShiftsLazyCollapsedUpcomingInsertionIndexSafely() {
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let header = NSMenuItem(title: "Today", action: nil, keyEquivalent: "")
        let earlier = NSMenuItem(title: "1 earlier events", action: nil, keyEquivalent: "")
        let liveRow = NSMenuItem(title: "Design review", action: nil, keyEquivalent: "")
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")

        session.replace(with: [header, earlier, liveRow, upcoming], in: menu, before: footer, separator: separator)

        let pastRow = NSMenuItem(title: "Morning run", action: nil, keyEquivalent: "")
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true) { rows([pastRow]) }

        let upcomingRow = NSMenuItem(title: "Sprint kickoff", action: nil, keyEquivalent: "")
        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true) { rows([upcomingRow]) }

        #expect(menu.index(of: earlier) == 3)
        #expect(menu.index(of: pastRow) == 4)
        #expect(menu.index(of: liveRow) == 5)
        #expect(menu.index(of: upcoming) == 6)
        #expect(menu.index(of: upcomingRow) == 7)
    }

    @Test func expandingADisclosureInsertsOnlyTheRowsThatFit() {
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let header = NSMenuItem(title: "Today", action: nil, keyEquivalent: "")
        let earlier = NSMenuItem(title: "10 earlier events", action: nil, keyEquivalent: "")
        session.replace(with: [header, earlier], in: menu, before: footer, separator: separator)
        #expect(visibleCount(menu) == 6)

        var built: DayEventMenuItems.DisclosureRows?
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, fits: { self.visibleCount(menu) <= 10 }) {
            let rows = overflowingRows(10, prefix: "Past")
            built = rows
            return rows
        }

        let shown = menu.items[(menu.index(of: earlier) + 1)..<menu.index(of: separator)].map(\.title)
        #expect(shown == ["Past more", "Past 7", "Past 8", "Past 9"])
        #expect(visibleCount(menu) == 10)
        #expect(menu.items.last === footer)
        #expect(session.eventItems.map(\.title) == ["Today", "10 earlier events"] + shown)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(earlier)]?.map(\.title) == shown)
        // Rows left out by the search aren't left in the menu.
        let leftOut = (built?.allItems ?? []).prefix(7)
        #expect(leftOut.allSatisfy { $0.menu == nil })
        #expect(menu.items.filter { $0.title == "Past more" }.count == 1)
    }

    @Test func expandingWithoutAScreenLimitInsertsEveryRow() {
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let earlier = NSMenuItem(title: "10 earlier events", action: nil, keyEquivalent: "")
        session.replace(with: [earlier], in: menu, before: footer, separator: separator)

        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true) { overflowingRows(10, prefix: "Past") }

        #expect(session.expandedDisclosureItems[ObjectIdentifier(earlier)]?.count == 10)
        #expect(!menu.items.contains { $0.title == "Past more" })
        #expect(menu.index(of: separator) == menu.index(of: earlier) + 11)
    }

    @Test func collapsingRemovesTheOverflowItemWithItsRowsWithoutHiding() {
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let earlier = NSMenuItem(title: "10 earlier events", action: nil, keyEquivalent: "")
        session.replace(with: [earlier], in: menu, before: footer, separator: separator)
        let fits = { self.visibleCount(menu) <= 8 }
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, fits: fits) { overflowingRows(10, prefix: "Past") }
        let expanded = session.expandedDisclosureItems[ObjectIdentifier(earlier)] ?? []
        #expect(expanded.first?.title == "Past more")
        #expect(expanded.count == 3)

        session.toggleDisclosure(after: earlier, in: menu, isExpanded: false, fits: fits) { overflowingRows(10, prefix: "Past") }
        #expect(expanded.allSatisfy { $0.menu == nil && !$0.isHidden })
        #expect(menu.items.allSatisfy { !$0.isHidden })
        #expect(visibleCount(menu) == 5)
    }

    @Test func reexpandingRefitsWhenTheCachedRowsNoLongerFit() {
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let header = NSMenuItem(title: "Today", action: nil, keyEquivalent: "")
        let earlier = NSMenuItem(title: "10 earlier events", action: nil, keyEquivalent: "")
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        session.replace(with: [header, earlier, upcoming], in: menu, before: footer, separator: separator)
        let fits = { self.visibleCount(menu) <= 11 }
        let earlierKey = ObjectIdentifier(earlier)

        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, fits: fits) { overflowingRows(10, prefix: "Past") }
        let firstFit = session.expandedDisclosureItems[earlierKey] ?? []
        #expect(firstFit.map(\.title) == ["Past more", "Past 7", "Past 8", "Past 9"])
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: false, fits: fits) { overflowingRows(10, prefix: "Past") }

        // Upcoming takes the room the collapsed earlier section gave back.
        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, fits: fits) { rows((0..<3).map {
            NSMenuItem(title: "Next \($0)", action: nil, keyEquivalent: "")
        }) }
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcoming)]?.count == 3)
        #expect(visibleCount(menu) == 10)

        // Re-expanding earlier no longer fits its cached rows, so it fits again in what's left.
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, fits: fits) { overflowingRows(10, prefix: "Past") }
        #expect(firstFit.allSatisfy { $0.menu == nil })
        #expect(!session.eventItems.contains { item in firstFit.contains { $0 === item } })
        #expect(session.expandedDisclosureItems[earlierKey]?.map(\.title) == ["Past more"])
        #expect(visibleCount(menu) == 11)
        #expect(menu.items.last === footer)
    }

    @Test func aSectionWithNoRoomInsertsNothingAndRefitsOnTheNextExpand() {
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        session.replace(with: [upcoming], in: menu, before: footer, separator: separator)
        var room = 5
        let fits = { self.visibleCount(menu) <= room }
        let makeRows = { self.rows((0..<4).map { NSMenuItem(title: "Next \($0)", action: nil, keyEquivalent: "") }) }

        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, fits: fits, rows: makeRows)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcoming)] == nil)
        #expect(session.eventItems == [upcoming])
        #expect(visibleCount(menu) == 5)

        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: false, fits: fits, rows: makeRows)
        room = 7
        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, fits: fits, rows: makeRows)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcoming)]?.map(\.title) == ["Next 2", "Next 3"])
        #expect(visibleCount(menu) == 7)
    }

    @Test func earlierExpansionIsRememberedForItsDayUntilTheMenuCloses() {
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let calendar = gregorian("Europe/London")
        let today = date(calendar, 2026, 11, 20)
        let tomorrow = date(calendar, 2026, 11, 21)
        #expect(!session.isEarlierExpanded(for: today))

        session.setEarlierExpanded(true, for: today)
        #expect(session.isEarlierExpanded(for: today))
        #expect(!session.isEarlierExpanded(for: tomorrow))

        // Rebuilding the agenda keeps it.
        session.replace(with: [NSMenuItem(title: "Today", action: nil, keyEquivalent: "")], in: menu, before: footer, separator: separator)
        #expect(session.isEarlierExpanded(for: today))

        session.setEarlierExpanded(false, for: today)
        #expect(!session.isEarlierExpanded(for: today))

        session.setEarlierExpanded(true, for: today)
        session.clear(in: menu, separator: separator)
        #expect(!session.isEarlierExpanded(for: today))
        #expect(session.earlierExpandedDay == nil)
    }

    @Test func overflowingDisclosureWithZeroRoomInsertsNothingInsteadOfLeakingOverflowItem() {
        for count in [10, 1] {
            let (menu, separator, footer) = makeMenu()
            let session = MenuAgendaSession()
            let earlier = NSMenuItem(title: "\(count) earlier events", action: nil, keyEquivalent: "")
            session.replace(with: [earlier], in: menu, before: footer, separator: separator)
            let baselineCount = visibleCount(menu)
            // Zero room left: even the single "Past more" overflow item exceeds the limit.
            let fits = { self.visibleCount(menu) <= baselineCount }

            session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, fits: fits) {
                overflowingRows(count, prefix: "Past")
            }

            #expect(session.expandedDisclosureItems[ObjectIdentifier(earlier)] == nil)
            #expect(session.eventItems == [earlier])
            #expect(visibleCount(menu) == baselineCount)
            #expect(!menu.items.contains { $0.title == "Past more" })
            #expect(menu.items.last === footer)
        }
    }

    @Test func maxHeightToggleDisclosureRespectsTightAndZeroRoomBudgetsAndRefitsCachedRows() {
        let metrics = MenuHeightMetrics.measure()

        for count in [10, 1] {
            let (menu, separator, footer) = makeMenu()
            let session = MenuAgendaSession()
            let earlier = NSMenuItem(title: "\(count) earlier events", action: nil, keyEquivalent: "")
            session.replace(with: [earlier], in: menu, before: footer, separator: separator)
            let baseHeight = menu.size.height

            // Less than 1 standard row spare: must insert nothing and keep menu within budget.
            let tightBudget = baseHeight + metrics.standardItemHeight - 4
            session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: tightBudget, metrics: metrics) {
                overflowingRows(count, prefix: "Past")
            }
            #expect(menu.size.height <= tightBudget)
            #expect(session.expandedDisclosureItems[ObjectIdentifier(earlier)] == nil)
            #expect(session.eventItems == [earlier])
            #expect(menu.items.last === footer)
        }

        // With room for 3 rows, expands to fit and later refits if another disclosure consumes room.
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
        let earlier = NSMenuItem(title: "10 earlier events", action: nil, keyEquivalent: "")
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        session.replace(with: [earlier, upcoming], in: menu, before: footer, separator: separator)
        let maxHeight = menu.size.height + metrics.standardItemHeight * 4

        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: maxHeight, metrics: metrics) {
            overflowingRows(10, prefix: "Past")
        }
        let firstFit = session.expandedDisclosureItems[ObjectIdentifier(earlier)] ?? []
        #expect(firstFit.map(\.title) == ["Past more", "Past 7", "Past 8", "Past 9"])
        #expect(menu.size.height <= maxHeight)

        // Collapse earlier, expand Upcoming taking 3 rows, then re-expand earlier into remaining 1 row.
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: false, maxHeight: maxHeight, metrics: metrics) {
            overflowingRows(10, prefix: "Past")
        }
        #expect(firstFit.allSatisfy { $0.menu == nil })
        #expect(menu.items.allSatisfy { !$0.isHidden })

        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true, maxHeight: maxHeight, metrics: metrics) {
            rows((0..<3).map { NSMenuItem(title: "Next \($0)", action: nil, keyEquivalent: "") })
        }
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcoming)]?.count == 3)

        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true, maxHeight: maxHeight, metrics: metrics) {
            overflowingRows(10, prefix: "Past")
        }
        #expect(menu.size.height <= maxHeight)
        #expect(firstFit.allSatisfy { $0.menu == nil })
        #expect(session.expandedDisclosureItems[ObjectIdentifier(earlier)]?.map(\.title) == ["Past more"])
        #expect(menu.items.allSatisfy { !$0.isHidden })
        #expect(menu.items.last === footer)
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
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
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
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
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
        let (tightMenu, tightSeparator, tightFooter) = makeMenu()
        let tightSession = MenuAgendaSession()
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
        let (menu, separator, footer) = makeMenu()
        let session = MenuAgendaSession()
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
}
