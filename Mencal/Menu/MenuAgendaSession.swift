import AppKit
import Foundation

/// Owns the dynamic agenda menu items, lazily expanded disclosure rows, and menu-highlight state
/// for one status-menu session.
@MainActor
final class MenuAgendaSession {
    /// Dynamic agenda rows currently inserted before the agenda's end separator.
    private(set) var eventItems: [NSMenuItem] = []
    /// Lazily materialized rows inserted underneath an inline disclosure (`earlier` or `Upcoming`),
    /// keyed by the disclosure `NSMenuItem`'s object identity so toggling either preserves the other.
    private(set) var expandedDisclosureItems: [ObjectIdentifier: [NSMenuItem]] = [:]
    /// Currently highlighted pill-row view, if any.
    private(set) var highlightedPillView: MenuPillHighlightView?
    /// The day whose *earlier events* section is expanded in this opening, so rebuilding the
    /// agenda (an event finishing, a sync) keeps it expanded. Cleared when the opening ends.
    private(set) var earlierExpandedDay: Date?

    /// Remembers whether `day`'s earlier section is expanded for the rest of this opening.
    func setEarlierExpanded(_ isExpanded: Bool, for day: Date) {
        earlierExpandedDay = isExpanded ? day : nil
    }

    /// Whether `day`'s earlier section was left expanded in this opening.
    func isEarlierExpanded(for day: Date) -> Bool {
        earlierExpandedDay == day
    }

    /// Swaps the current `eventItems` in `menu` before `separator` with `items`, clearing any
    /// tracked disclosure expansions and hiding `separator` when `items` is empty.
    func replace(with items: [NSMenuItem], in menu: NSMenu, before separator: NSMenuItem) {
        if let current = highlightedPillView, !items.contains(where: { $0.view === current }) {
            clearHighlight()
        }
        expandedDisclosureItems.removeAll()
        for item in eventItems where item.menu === menu {
            menu.removeItem(item)
        }
        var index = menu.index(of: separator)
        if index >= 0 {
            for item in items {
                menu.insertItem(item, at: index)
                index += 1
            }
        }
        separator.isHidden = items.isEmpty
        eventItems = items
    }

    /// Registers already-inserted items as the expanded payload for `disclosureItem`.
    func registerExpanded(_ items: [NSMenuItem], for disclosureItem: NSMenuItem) {
        guard !items.isEmpty else { return }
        expandedDisclosureItems[ObjectIdentifier(disclosureItem)] = items
    }

    /// Shows, hides, or lazily inserts the items beneath `disclosureItem` inside `menu`. When
    /// expanding, `fits` (nil: no limit) says whether the menu still fits the screen; the section
    /// then gets only as many rows as fit in the room left, without moving anything else.
    func toggleDisclosure(
        after disclosureItem: NSMenuItem,
        in menu: NSMenu,
        isExpanded: Bool,
        fits: (() -> Bool)? = nil,
        rows: () -> DayEventMenuItems.DisclosureRows
    ) {
        let key = ObjectIdentifier(disclosureItem)
        guard isExpanded else {
            expandedDisclosureItems[key]?.forEach { $0.isHidden = true }
            return
        }
        if let existing = expandedDisclosureItems[key] {
            existing.forEach { $0.isHidden = false }
            // Another section may have taken the room since these rows were fitted.
            guard let fits, !fits() else { return }
            removeExpanded(key, from: menu)
        }
        let content = rows()
        var shown = content.allItems
        guard !shown.isEmpty, menu.index(of: disclosureItem) >= 0 else { return }
        insert(shown, after: disclosureItem, in: menu)
        if let fits, !fits() {
            var shownLimit = content.count
            let limit = DayAgendaLogic.largestFittingCount(upTo: content.count - 1) { candidate in
                remove(shown, from: menu)
                shown = content.items(candidate)
                shownLimit = candidate
                insert(shown, after: disclosureItem, in: menu)
                return fits()
            }
            if shownLimit != limit {
                remove(shown, from: menu)
                shown = content.items(limit)
                insert(shown, after: disclosureItem, in: menu)
            }
        }
        guard !shown.isEmpty else { return }
        expandedDisclosureItems[key] = shown
        eventItems.append(contentsOf: shown)
    }

    private func insert(_ items: [NSMenuItem], after disclosureItem: NSMenuItem, in menu: NSMenu) {
        var index = menu.index(of: disclosureItem) + 1
        guard index > 0 else { return }
        for item in items {
            menu.insertItem(item, at: index)
            index += 1
        }
    }

    private func remove(_ items: [NSMenuItem], from menu: NSMenu) {
        if let current = highlightedPillView, items.contains(where: { $0.view === current }) {
            clearHighlight()
        }
        for item in items where item.menu === menu {
            menu.removeItem(item)
        }
    }

    /// Removes the rows expanded under the disclosure keyed `key` from `menu` and from tracking.
    private func removeExpanded(_ key: ObjectIdentifier, from menu: NSMenu) {
        guard let items = expandedDisclosureItems.removeValue(forKey: key) else { return }
        remove(items, from: menu)
        eventItems.removeAll { item in items.contains { $0 === item } }
    }

    /// Updates the active pill highlight to match the menu's currently highlighted `item`,
    /// clearing any stale menu highlight or hover state from other pill rows.
    func updateHighlight(to item: NSMenuItem?) {
        let next = item?.view as? MenuPillHighlightView
        if let previous = highlightedPillView, previous !== next {
            previous.setMenuHighlighted(false)
            previous.clearHover()
        }
        for eventItem in eventItems {
            if let pill = eventItem.view as? MenuPillHighlightView, pill !== next {
                pill.clearHover()
            }
        }
        highlightedPillView = next
        next?.setMenuHighlighted(true)
    }

    /// Clears the active pill highlight and any stale hover state across agenda rows.
    func clearHighlight() {
        updateHighlight(to: nil)
    }

    /// Removes all agenda items before `separator`, clears disclosure tracking and the remembered
    /// earlier expansion, and clears highlight.
    func clear(in menu: NSMenu, before separator: NSMenuItem) {
        earlierExpandedDay = nil
        clearHighlight()
        replace(with: [], in: menu, before: separator)
    }

    /// Whether the inline `"Upcoming"` section starts expanded for `defaults`.
    static func isUpcomingExpanded(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: PrefKey.upcomingExpanded) as? Bool
            ?? PrefDefault.upcomingExpanded
    }

    /// Persists whether the inline `"Upcoming"` section is expanded in `defaults`.
    static func setUpcomingExpanded(_ isExpanded: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isExpanded, forKey: PrefKey.upcomingExpanded)
    }
}
