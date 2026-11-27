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

    /// Shows, hides, or lazily inserts the items beneath `disclosureItem` inside `menu`.
    func toggleDisclosure(
        after disclosureItem: NSMenuItem,
        in menu: NSMenu,
        isExpanded: Bool,
        buildItems: () -> [NSMenuItem]
    ) {
        let key = ObjectIdentifier(disclosureItem)
        if isExpanded {
            if let existing = expandedDisclosureItems[key] {
                existing.forEach { $0.isHidden = false }
                return
            }
            let built = buildItems()
            guard !built.isEmpty else { return }
            let disclosureIndex = menu.index(of: disclosureItem)
            guard disclosureIndex >= 0 else { return }
            var insertAt = disclosureIndex + 1
            for item in built {
                menu.insertItem(item, at: insertAt)
                insertAt += 1
            }
            expandedDisclosureItems[key] = built
            eventItems.append(contentsOf: built)
        } else {
            expandedDisclosureItems[key]?.forEach { $0.isHidden = true }
        }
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

    /// Removes all agenda items before `separator`, clears disclosure tracking, and clears highlight.
    func clear(in menu: NSMenu, before separator: NSMenuItem) {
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
