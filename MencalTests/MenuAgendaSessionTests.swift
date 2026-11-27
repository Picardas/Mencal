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
        menu.addItem(eventsEndSeparator)
        menu.addItem(footer)
        return (menu, eventsEndSeparator, footer)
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

        let first = NSMenuItem(title: "First", action: nil, keyEquivalent: "")
        let second = NSMenuItem(title: "Second", action: nil, keyEquivalent: "")
        session.replace(with: [first, second], in: menu, before: separator)

        #expect(session.eventItems == [first, second])
        #expect(!separator.isHidden)
        #expect(menu.index(of: first) == 2)
        #expect(menu.index(of: second) == 3)
        #expect(menu.index(of: separator) == 4)
        #expect(menu.index(of: footer) == 5)

        let third = NSMenuItem(title: "Third", action: nil, keyEquivalent: "")
        session.replace(with: [third], in: menu, before: separator)
        #expect(session.eventItems == [third])
        #expect(menu.index(of: first) == -1)
        #expect(menu.index(of: third) == 2)
        #expect(menu.index(of: separator) == 3)

        session.clear(in: menu, before: separator)
        #expect(session.eventItems.isEmpty)
        #expect(session.expandedDisclosureItems.isEmpty)
        #expect(separator.isHidden)
        #expect(menu.index(of: third) == -1)
        #expect(menu.index(of: separator) == 2)
    }

    @Test func toggleDisclosureLazilyInsertsHidesReusesAndTracksPerDisclosure() {
        let (menu, separator, _) = makeMenu()
        let session = MenuAgendaSession()
        let earlier = NSMenuItem(title: "Earlier", action: nil, keyEquivalent: "")
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")
        session.replace(with: [earlier, upcoming], in: menu, before: separator)

        var earlierBuildCount = 0
        let pastRow = NSMenuItem(title: "Past", action: nil, keyEquivalent: "")
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true) {
            earlierBuildCount += 1
            return [pastRow]
        }
        #expect(earlierBuildCount == 1)
        #expect(menu.index(of: pastRow) == menu.index(of: earlier) + 1)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(earlier)] == [pastRow])
        #expect(session.eventItems.contains { $0 === pastRow })

        let prebuiltUpcoming = NSMenuItem(title: "Tomorrow", action: nil, keyEquivalent: "")
        session.registerExpanded([prebuiltUpcoming], for: upcoming)
        #expect(session.expandedDisclosureItems[ObjectIdentifier(upcoming)] == [prebuiltUpcoming])

        // Collapsing one disclosure hides only its items and preserves the other.
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: false) { [] }
        #expect(pastRow.isHidden)
        #expect(!prebuiltUpcoming.isHidden)

        // Re-expanding reuses cached rows without calling buildItems again.
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true) {
            earlierBuildCount += 1
            return [NSMenuItem(title: "ShouldNotBeBuilt", action: nil, keyEquivalent: "")]
        }
        #expect(earlierBuildCount == 1)
        #expect(!pastRow.isHidden)

        // Replace cleans up expanded disclosure items and clears tracking.
        session.replace(with: [], in: menu, before: separator)
        #expect(menu.index(of: pastRow) == -1)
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
            return [NSMenuItem(title: "Child", action: nil, keyEquivalent: "")]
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
        session.replace(with: [first.item, second.item], in: menu, before: separator)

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
        let (menu, separator, _) = makeMenu()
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
            before: separator
        )
        session.registerExpanded([prebuiltUpcoming], for: upcoming)

        let past1 = NSMenuItem(title: "Morning run", action: nil, keyEquivalent: "")
        let past2 = NSMenuItem(title: "Stand-up", action: nil, keyEquivalent: "")
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true) { [past1, past2] }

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
        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: false) { [] }
        #expect(prebuiltUpcoming.isHidden)
        #expect(!past1.isHidden)

        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true) { [] }
        #expect(!prebuiltUpcoming.isHidden)

        // Replace cleans up both expanded earlier items and shifted upcoming items.
        session.replace(with: [], in: menu, before: separator)
        #expect(menu.index(of: past1) == -1)
        #expect(menu.index(of: prebuiltUpcoming) == -1)
        #expect(session.expandedDisclosureItems.isEmpty)
    }

    @Test func expandingEarlierShiftsLazyCollapsedUpcomingInsertionIndexSafely() {
        let (menu, separator, _) = makeMenu()
        let session = MenuAgendaSession()
        let header = NSMenuItem(title: "Today", action: nil, keyEquivalent: "")
        let earlier = NSMenuItem(title: "1 earlier events", action: nil, keyEquivalent: "")
        let liveRow = NSMenuItem(title: "Design review", action: nil, keyEquivalent: "")
        let upcoming = NSMenuItem(title: "Upcoming", action: nil, keyEquivalent: "")

        session.replace(with: [header, earlier, liveRow, upcoming], in: menu, before: separator)

        let pastRow = NSMenuItem(title: "Morning run", action: nil, keyEquivalent: "")
        session.toggleDisclosure(after: earlier, in: menu, isExpanded: true) { [pastRow] }

        let upcomingRow = NSMenuItem(title: "Sprint kickoff", action: nil, keyEquivalent: "")
        session.toggleDisclosure(after: upcoming, in: menu, isExpanded: true) { [upcomingRow] }

        #expect(menu.index(of: earlier) == 3)
        #expect(menu.index(of: pastRow) == 4)
        #expect(menu.index(of: liveRow) == 5)
        #expect(menu.index(of: upcoming) == 6)
        #expect(menu.index(of: upcomingRow) == 7)
    }
}
