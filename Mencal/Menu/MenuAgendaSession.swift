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
    /// Disclosures whose cached expanded slice was truncated to fit the screen and must be
    /// re-measured on the next re-expand in case collapsing another section freed space.
    private var truncatedDisclosures: Set<ObjectIdentifier> = []
    /// Currently highlighted pill-row view, if any.
    private(set) var highlightedPillView: MenuPillHighlightView?
    /// Currently highlighted scrollable Upcoming container view, if any.
    private(set) var highlightedScrollView: UpcomingScrollMenuItemView?
    /// The day whose *earlier events* section is expanded in this opening, so rebuilding the
    /// agenda (an event finishing, a sync) keeps it expanded. Cleared when the opening ends.
    private(set) var earlierExpandedDay: Date?

    /// Remembers whether `day`'s earlier section is expanded for the rest of this opening.
    func setEarlierExpanded(_ isExpanded: Bool, for day: Date) {
        earlierExpandedDay = isExpanded ? day : nil
    }

    /// Clears any remembered earlier expansion (for example, when re-expanding doesn't fit).
    func clearEarlierExpanded() {
        earlierExpandedDay = nil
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
        if (highlightedPillView != nil && !items.contains(where: { $0.view === highlightedPillView }))
            || (highlightedScrollView != nil && !items.contains(where: { $0.view === highlightedScrollView })) {
            clearHighlight()
        }
        expandedDisclosureItems.removeAll()
        truncatedDisclosures.removeAll()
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
    func registerExpanded(_ items: [NSMenuItem], for disclosureItem: NSMenuItem, isTruncated: Bool = false) {
        guard !items.isEmpty else { return }
        let key = ObjectIdentifier(disclosureItem)
        expandedDisclosureItems[key] = items
        if isTruncated {
            truncatedDisclosures.insert(key)
        } else {
            truncatedDisclosures.remove(key)
        }
    }

    /// Off-menu height-budgeted variant of `toggleDisclosure`: computes the fitting row count from
    /// `metrics` against `maxHeight` before touching `menu`, so the live menu receives at most one
    /// insertion, with a post-condition check against real `menu.size.height`.
    /// Returns `true` when collapsing or when at least one row remains expanded; `false` when 0 rows fit.
    @discardableResult
    func toggleDisclosure(
        after disclosureItem: NSMenuItem,
        in menu: NSMenu,
        isExpanded: Bool,
        maxHeight: CGFloat?,
        metrics: MenuHeightMetrics = .measure(),
        rows: () -> DayEventMenuItems.DisclosureRows
    ) -> Bool {
        let key = ObjectIdentifier(disclosureItem)
        guard isExpanded else {
            if let existing = expandedDisclosureItems[key] {
                remove(existing, from: menu)
                eventItems.removeAll { item in existing.contains { $0 === item } }
            }
            return true
        }
        if let existing = expandedDisclosureItems[key] {
            guard menu.index(of: disclosureItem) >= 0 else { return false }
            if !truncatedDisclosures.contains(key) {
                let detached = existing.filter { $0.menu !== menu }
                if let maxHeight {
                    let addedHeight = metrics.height(of: detached)
                    if menu.size.height + addedHeight <= maxHeight {
                        if !detached.isEmpty {
                            reattach(existing, after: disclosureItem, in: menu)
                        }
                        if menu.size.height <= maxHeight { return true }
                    }
                } else {
                    if !detached.isEmpty {
                        reattach(existing, after: disclosureItem, in: menu)
                    }
                    return true
                }
            }
            removeExpanded(key, from: menu)
        }
        let content = rows()
        guard menu.index(of: disclosureItem) >= 0 else { return false }

        var chosen: [NSMenuItem]
        var finalLimit: Int
        var isScrollableFallback = false
        if let maxHeight {
            let remaining = maxHeight - menu.size.height
            guard content.count > 0 else { return false }
            let chosenLimit: Int
            if content.height(content.count, metrics) <= remaining {
                chosen = content.allItems
                chosenLimit = content.count
            } else if let scrollable = content.scrollableItems?(remaining, metrics), !scrollable.isEmpty {
                chosen = scrollable
                chosenLimit = 0
                isScrollableFallback = true
            } else {
                let limit = DayAgendaLogic.largestFittingCount(upTo: max(content.count - 1, 0)) { candidate in
                    content.height(candidate, metrics) <= remaining
                }
                if content.height(limit, metrics) <= remaining {
                    chosen = content.items(limit)
                    chosenLimit = limit
                } else {
                    return false
                }
            }
            guard !chosen.isEmpty else { return false }
            finalLimit = chosenLimit
            insert(chosen, after: disclosureItem, in: menu)
            if menu.size.height > maxHeight {
                if isScrollableFallback, let scrollView = chosen.first?.view as? UpcomingScrollMenuItemView {
                    let excess = ceil(menu.size.height - maxHeight)
                    let adjusted = scrollView.viewportHeight - excess
                    if adjusted >= scrollView.minViewportHeight {
                        scrollView.setViewportHeight(adjusted)
                    }
                    if menu.size.height > maxHeight {
                        remove(chosen, from: menu)
                        chosen = []
                    }
                } else {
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
                                finalLimit = candidate
                                break
                            }
                            remove(items, from: menu)
                        }
                    }
                }
            }
        } else {
            chosen = content.allItems
            finalLimit = content.count
            guard !chosen.isEmpty else { return false }
            insert(chosen, after: disclosureItem, in: menu)
        }

        guard !chosen.isEmpty else { return false }
        expandedDisclosureItems[key] = chosen
        if finalLimit < content.count {
            truncatedDisclosures.insert(key)
        } else {
            truncatedDisclosures.remove(key)
        }
        eventItems.append(contentsOf: chosen)
        return true
    }

    /// Removes `item` in-place from `menu` and `eventItems`.
    func removeItemInPlace(_ item: NSMenuItem, from menu: NSMenu) {
        removeTrackedItem(item, from: menu)
    }

    /// Inserts `item` in-place into `menu` before `anchor` and appends it to `eventItems`.
    func insertItemInPlace(_ item: NSMenuItem, in menu: NSMenu, before anchor: NSMenuItem) {
        let index = menu.index(of: anchor)
        guard index >= 0 else { return }
        menu.insertItem(item, at: index)
        eventItems.append(item)
    }

    /// Removes all tracked items from `startItem` through the item before `separator` in `menu`.
    func removeTrackedItems(startingAt startItem: NSMenuItem, before separator: NSMenuItem, in menu: NSMenu) {
        let startIndex = menu.index(of: startItem)
        let sepIndex = menu.index(of: separator)
        guard startIndex >= 0, sepIndex > startIndex else { return }
        let trackedIDs = Set(eventItems.map(ObjectIdentifier.init))
        for item in Array(menu.items[startIndex..<sepIndex]).reversed() where trackedIDs.contains(ObjectIdentifier(item)) {
            removeTrackedItem(item, from: menu)
        }
    }

    /// Pops trailing visible tracked items (and any orphaned `UpcomingDayHeaderView`) before `separator`.
    func popLastVisibleItem(in menu: NSMenu, before separator: NSMenuItem) -> NSMenuItem? {
        guard let victim = lastVisibleTrackedItem(in: menu, before: separator) else { return nil }
        removeTrackedItem(victim, from: menu)
        while let trailing = lastVisibleTrackedItem(in: menu, before: separator),
              trailing.view is UpcomingDayHeaderView {
            removeTrackedItem(trailing, from: menu)
        }
        return victim
    }

    /// Emergency post-condition trim dropping trailing visible agenda items before `separator`
    /// while `menu.size.height > maxHeight`; never removes `separator` or footer items.
    func trimTrailingItems(in menu: NSMenu, separator: NSMenuItem, whileExceeding maxHeight: CGFloat) {
        while menu.size.height > maxHeight {
            guard let victim = lastVisibleTrackedItem(in: menu, before: separator) else { break }
            removeTrackedItem(victim, from: menu)
        }
        // Dropping an event row can expose a trailing UpcomingDayHeaderView (or upcomingSeparator
        // if a direct caller trims past upcomingDisclosure) right before `separator` even if
        // `menu.size.height <= maxHeight` was just reached.
        while let trailing = lastVisibleTrackedItem(in: menu, before: separator),
              trailing.view is UpcomingDayHeaderView || trailing.isSeparatorItem {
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
        if (highlightedPillView != nil && victim.view === highlightedPillView)
            || (highlightedScrollView != nil && victim.view === highlightedScrollView) {
            clearHighlight()
        }
        menu.removeItem(victim)
        eventItems.removeAll { $0 === victim }
        for key in Array(expandedDisclosureItems.keys) {
            guard var items = expandedDisclosureItems[key] else { continue }
            items.removeAll { $0 === victim }
            if items.isEmpty {
                expandedDisclosureItems.removeValue(forKey: key)
                truncatedDisclosures.remove(key)
            } else {
                expandedDisclosureItems[key] = items
                truncatedDisclosures.insert(key)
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
        if (highlightedPillView != nil && items.contains(where: { $0.view === highlightedPillView }))
            || (highlightedScrollView != nil && items.contains(where: { $0.view === highlightedScrollView })) {
            clearHighlight()
        }
        for item in items where item.menu === menu {
            menu.removeItem(item)
        }
    }

    /// Removes the rows expanded under the disclosure keyed `key` from `menu` and from tracking.
    private func removeExpanded(_ key: ObjectIdentifier, from menu: NSMenu) {
        truncatedDisclosures.remove(key)
        guard let items = expandedDisclosureItems.removeValue(forKey: key) else { return }
        remove(items, from: menu)
        eventItems.removeAll { item in items.contains { $0 === item } }
    }

    /// Updates the active pill or scroll-container highlight to match the menu's currently
    /// highlighted `item`, clearing any stale menu highlight or hover state from other rows.
    func updateHighlight(to item: NSMenuItem?, triggerKeyCode: UInt16? = nil) {
        let next = item?.view as? MenuPillHighlightView
        if let previous = highlightedPillView, previous !== next {
            previous.setMenuHighlighted(false)
            previous.clearHover()
        }
        let nextScroll = item?.view as? UpcomingScrollMenuItemView
        if let previousScroll = highlightedScrollView, previousScroll !== nextScroll {
            previousScroll.clearSelectionAndHover()
        }
        for eventItem in eventItems {
            if let pill = eventItem.view as? MenuPillHighlightView, pill !== next {
                pill.clearHover()
            } else if let scroller = eventItem.view as? UpcomingScrollMenuItemView, scroller !== nextScroll {
                scroller.clearSelectionAndHover()
            }
        }
        highlightedPillView = next
        next?.setMenuHighlighted(true)
        if let nextScroll, nextScroll !== highlightedScrollView {
            if triggerKeyCode == 125 {
                nextScroll.selectBoundary(fromBottom: false)
            } else if triggerKeyCode == 126 {
                nextScroll.selectBoundary(fromBottom: true)
            }
        }
        highlightedScrollView = nextScroll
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
        truncatedDisclosures.removeAll()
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
