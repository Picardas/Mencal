import AppKit
import Foundation

/// Measured AppKit chrome heights for standard menu items and separators, used to compute
/// fitted agenda layouts off-menu in a single pass before mutating the live `NSMenu`.
@MainActor
struct MenuHeightMetrics {
    let standardItemHeight: CGFloat
    let separatorHeight: CGFloat

    static func measure() -> MenuHeightMetrics {
        let scratch = NSMenu()
        scratch.autoenablesItems = false
        let empty = scratch.size.height
        scratch.addItem(NSMenuItem(title: "M", action: nil, keyEquivalent: ""))
        let withItem = scratch.size.height
        scratch.addItem(.separator())
        let withSeparator = scratch.size.height
        return MenuHeightMetrics(
            standardItemHeight: max(withItem - empty, 1),
            separatorHeight: max(withSeparator - withItem, 1)
        )
    }

    func unhiddenHeight(of item: NSMenuItem) -> CGFloat {
        if let view = item.view {
            return view.frame.height > 0 ? view.frame.height : view.fittingSize.height
        }
        return item.isSeparatorItem ? separatorHeight : standardItemHeight
    }

    func height(of item: NSMenuItem) -> CGFloat {
        item.isHidden ? 0 : unhiddenHeight(of: item)
    }

    func height(of items: [NSMenuItem]) -> CGFloat {
        items.reduce(0) { $0 + height(of: $1) }
    }
}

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

    /// Swaps the current `eventItems` in `menu` before `separator` (or `anchor` when `separator`
    /// is detached) with `items`, clearing any tracked disclosure expansions. Removes `separator`
    /// from `menu` when `items` is empty rather than hiding it, because toggling `isHidden` on an
    /// already-open `NSMenu` can mis-lay out trailing items on macOS 27.
    func replace(
        with items: [NSMenuItem],
        in menu: NSMenu,
        before anchor: NSMenuItem,
        separator: NSMenuItem
    ) {
        if let current = highlightedPillView, !items.contains(where: { $0.view === current }) {
            clearHighlight()
        }
        expandedDisclosureItems.removeAll()
        Self.swapItems(eventItems, with: items, in: menu, before: anchor, separator: separator)
        eventItems = items
    }

    static func swapItems(
        _ old: [NSMenuItem],
        with new: [NSMenuItem],
        in menu: NSMenu,
        before anchor: NSMenuItem,
        separator: NSMenuItem
    ) {
        for item in old where item.menu === menu {
            menu.removeItem(item)
        }
        if new.isEmpty {
            if separator.menu === menu {
                menu.removeItem(separator)
            }
        } else if separator.menu === menu {
            var index = menu.index(of: separator)
            if index >= 0 {
                for item in new {
                    menu.insertItem(item, at: index)
                    index += 1
                }
            }
        } else {
            var index = menu.index(of: anchor)
            if index >= 0 {
                for item in new {
                    menu.insertItem(item, at: index)
                    index += 1
                }
                menu.insertItem(separator, at: index)
            }
        }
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
            if let existing = expandedDisclosureItems[key] {
                remove(existing, from: menu)
                eventItems.removeAll { item in existing.contains { $0 === item } }
            }
            return
        }
        if let existing = expandedDisclosureItems[key] {
            guard menu.index(of: disclosureItem) >= 0 else { return }
            if existing.contains(where: { $0.menu !== menu }) {
                reattach(existing, after: disclosureItem, in: menu)
            }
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
            if !shown.isEmpty, !fits() {
                remove(shown, from: menu)
                shown = []
            }
        }
        guard !shown.isEmpty else { return }
        expandedDisclosureItems[key] = shown
        eventItems.append(contentsOf: shown)
    }

    /// Off-menu height-budgeted variant of `toggleDisclosure`: computes the fitting row count from
    /// `metrics` against `maxHeight` before touching `menu`, so the live menu receives at most one
    /// insertion, with a post-condition check against real `menu.size.height`.
    func toggleDisclosure(
        after disclosureItem: NSMenuItem,
        in menu: NSMenu,
        isExpanded: Bool,
        maxHeight: CGFloat?,
        metrics: MenuHeightMetrics = .measure(),
        rows: () -> DayEventMenuItems.DisclosureRows
    ) {
        let key = ObjectIdentifier(disclosureItem)
        guard isExpanded else {
            if let existing = expandedDisclosureItems[key] {
                remove(existing, from: menu)
                eventItems.removeAll { item in existing.contains { $0 === item } }
            }
            return
        }
        if let existing = expandedDisclosureItems[key] {
            guard menu.index(of: disclosureItem) >= 0 else { return }
            let detached = existing.filter { $0.menu !== menu }
            if let maxHeight {
                let addedHeight = metrics.height(of: detached)
                if menu.size.height + addedHeight <= maxHeight {
                    if !detached.isEmpty {
                        reattach(existing, after: disclosureItem, in: menu)
                    }
                    if menu.size.height <= maxHeight { return }
                }
                removeExpanded(key, from: menu)
            } else {
                if !detached.isEmpty {
                    reattach(existing, after: disclosureItem, in: menu)
                }
                return
            }
        }
        let content = rows()
        guard menu.index(of: disclosureItem) >= 0 else { return }

        var chosen: [NSMenuItem]
        if let maxHeight {
            let remaining = maxHeight - menu.size.height
            let all = content.allItems
            guard !all.isEmpty else { return }
            let chosenLimit: Int
            if metrics.height(of: all) <= remaining {
                chosen = all
                chosenLimit = content.count
            } else {
                let limit = DayAgendaLogic.largestFittingCount(upTo: max(content.count - 1, 0)) { candidate in
                    metrics.height(of: content.items(candidate)) <= remaining
                }
                let candidate = content.items(limit)
                if metrics.height(of: candidate) <= remaining {
                    chosen = candidate
                    chosenLimit = limit
                } else {
                    return
                }
            }
            guard !chosen.isEmpty else { return }
            insert(chosen, after: disclosureItem, in: menu)
            if menu.size.height > maxHeight {
                remove(chosen, from: menu)
                chosen = []
                if chosenLimit > 0 {
                    let fallbackStart = max(0, min(content.count - 1, chosenLimit - 1))
                    for candidate in stride(from: fallbackStart, through: 0, by: -1) {
                        let items = content.items(candidate)
                        guard !items.isEmpty else { break }
                        insert(items, after: disclosureItem, in: menu)
                        if menu.size.height <= maxHeight {
                            chosen = items
                            break
                        }
                        remove(items, from: menu)
                    }
                }
            }
        } else {
            chosen = content.allItems
            guard !chosen.isEmpty else { return }
            insert(chosen, after: disclosureItem, in: menu)
        }

        guard !chosen.isEmpty else { return }
        expandedDisclosureItems[key] = chosen
        eventItems.append(contentsOf: chosen)
    }

    /// Emergency post-condition trim dropping trailing visible agenda items before `separator`
    /// while `menu.size.height > maxHeight`; never removes `separator` or footer items.
    func trimTrailingItems(in menu: NSMenu, separator: NSMenuItem, whileExceeding maxHeight: CGFloat) {
        while menu.size.height > maxHeight {
            guard let victim = lastVisibleTrackedItem(in: menu, before: separator) else { break }
            removeTrackedItem(victim, from: menu)
        }
        // Dropping an event row can expose a trailing UpcomingDayDividerView (or upcomingSeparator
        // if a direct caller trims past upcomingDisclosure) right before `separator` even if
        // `menu.size.height <= maxHeight` was just reached.
        while let trailing = lastVisibleTrackedItem(in: menu, before: separator),
              trailing.view is UpcomingDayDividerView || trailing.isSeparatorItem {
            removeTrackedItem(trailing, from: menu)
        }
        if !eventItems.contains(where: { $0.menu === menu }), separator.menu === menu {
            menu.removeItem(separator)
        }
    }

    private func lastVisibleTrackedItem(in menu: NSMenu, before separator: NSMenuItem) -> NSMenuItem? {
        let sepIdx = menu.index(of: separator)
        guard sepIdx > 0 else { return nil }
        let trackedIDs = Set(eventItems.map(ObjectIdentifier.init))
        return menu.items[..<sepIdx].last {
            !$0.isHidden && trackedIDs.contains(ObjectIdentifier($0))
        }
    }

    private func removeTrackedItem(_ victim: NSMenuItem, from menu: NSMenu) {
        if let current = highlightedPillView, victim.view === current {
            clearHighlight()
        }
        menu.removeItem(victim)
        eventItems.removeAll { $0 === victim }
        for key in Array(expandedDisclosureItems.keys) {
            guard var items = expandedDisclosureItems[key] else { continue }
            items.removeAll { $0 === victim }
            if items.isEmpty {
                expandedDisclosureItems.removeValue(forKey: key)
            } else {
                expandedDisclosureItems[key] = items
            }
        }
    }

    private func reattach(_ existing: [NSMenuItem], after disclosureItem: NSMenuItem, in menu: NSMenu) {
        remove(existing, from: menu)
        insert(existing, after: disclosureItem, in: menu)
        for item in existing where !eventItems.contains(where: { $0 === item }) {
            eventItems.append(item)
        }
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

    /// Removes all agenda items and `separator` from `menu`, clears disclosure tracking and the
    /// remembered earlier expansion, and clears highlight.
    func clear(in menu: NSMenu, separator: NSMenuItem) {
        earlierExpandedDay = nil
        clearHighlight()
        expandedDisclosureItems.removeAll()
        for item in eventItems where item.menu === menu {
            menu.removeItem(item)
        }
        if separator.menu === menu {
            menu.removeItem(separator)
        }
        eventItems = []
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
