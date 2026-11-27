import AppKit

/// A submenu whose items are built when it's about to open, so a day with a
/// hundred events doesn't build items nobody looks at. The item keeps it
/// (as its `representedObject`), since a menu's delegate is weak.
final class LazySubmenu: NSObject, NSMenuDelegate {
    private let build: () -> [NSMenuItem]

    private init(build: @escaping () -> [NSMenuItem]) {
        self.build = build
    }

    static func item(title: String, build: @escaping () -> [NSMenuItem]) -> NSMenuItem {
        let lazy = LazySubmenu(build: build)
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        submenu.delegate = lazy
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        item.representedObject = lazy
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu.items.isEmpty else { return }
        menu.items = build()
    }

    /// Submenus get their own glass, with the same corner as the menu.
    func menuWillOpen(_ menu: NSMenu) {
        MenuGlassCorner.apply()
        MenuGrayHighlight.apply(to: menu)
    }
}
