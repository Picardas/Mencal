import AppKit
import Testing
@testable import Mencal

/// Unit tests for `LazySubmenu`, verifying deferred single-shot submenu population.
@MainActor
@Suite struct LazySubmenuTests {
    @Test func menuNeedsUpdateBuildsItemsOnceAndIgnoresSubsequentCalls() throws {
        var buildCount = 0
        let item = LazySubmenu.item(title: "2 more events") {
            buildCount += 1
            return [
                NSMenuItem(title: "Design Sync", action: nil, keyEquivalent: ""),
                NSMenuItem(title: "Retrospective", action: nil, keyEquivalent: ""),
            ]
        }

        let submenu = try #require(item.submenu)
        let delegate = try #require(submenu.delegate)
        #expect(item.title == "2 more events")
        #expect(!submenu.autoenablesItems)
        #expect(buildCount == 0)
        #expect(submenu.items.isEmpty)

        delegate.menuNeedsUpdate?(submenu)
        #expect(buildCount == 1)
        #expect(submenu.items.map(\.title) == ["Design Sync", "Retrospective"])

        delegate.menuNeedsUpdate?(submenu)
        delegate.menuNeedsUpdate?(submenu)
        #expect(buildCount == 1)
        #expect(submenu.items.map(\.title) == ["Design Sync", "Retrospective"])
    }
}
