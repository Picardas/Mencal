import AppKit
import Testing
@testable import Mencal

/// Unit tests for the guards around the menus' 16 pt glass corner (`MenuGlassCorner`).
@MainActor
@Suite struct MenuGlassCornerTests {
    private func glass(_ radius: CGFloat) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.cornerRadius = radius
        return view
    }

    @Test func aGlassAtAppKitsCornerGetsThePanelsCorner() {
        let view = glass(12)
        #expect(MenuGlassCorner.adjust([view]) == 1)
        #expect(view.cornerRadius == 16)
    }

    @Test(arguments: [0, 10, 16, 20] as [CGFloat])
    func aGlassAtAnyOtherCornerIsLeftAlone(radius: CGFloat) {
        let view = glass(radius)
        #expect(MenuGlassCorner.adjust([view]) == 0)
        #expect(view.cornerRadius == radius)
    }

    @Test func aMenuAndItsSubmenuAreBothDoneOnce() {
        let menu = glass(12), submenu = glass(12)
        #expect(MenuGlassCorner.adjust([menu, submenu]) == 2)
        // Opening the submenu runs it again: the menu's glass, already done, isn't counted.
        #expect(MenuGlassCorner.adjust([menu, submenu]) == 0)
        #expect(menu.cornerRadius == 16 && submenu.cornerRadius == 16)
    }

    @Test func onlyTheMenuThatsOpeningIsChanged() {
        let glass = "AppKit._NSGlassEffectWindow"
        #expect(MenuGlassCorner.isOpeningMenuGlass(className: glass, isVisible: false, hasParent: true))
        // A menu already on screen (the one a submenu opens from).
        #expect(!MenuGlassCorner.isOpeningMenuGlass(className: glass, isVisible: true, hasParent: true))
        // Not attached to a menu window.
        #expect(!MenuGlassCorner.isOpeningMenuGlass(className: glass, isVisible: false, hasParent: false))
        // Another window class.
        #expect(!MenuGlassCorner.isOpeningMenuGlass(className: "NSPopupMenuWindow", isVisible: false, hasParent: true))
    }

    @Test(arguments: [26, 28])
    func otherMacOSVersionsKeepAppKitsCorner(major: Int) {
        withTestDefaults { defaults in
            #expect(!MenuGlassCorner.isEnabled(osMajor: major, defaults: defaults))
        }
    }

    @Test func macOS27UsesItUnlessSwitchedOff() {
        withTestDefaults { defaults in
            #expect(MenuGlassCorner.isEnabled(osMajor: 27, defaults: defaults))
            defaults.set(true, forKey: PrefKey.disableGlassCorner)
            #expect(!MenuGlassCorner.isEnabled(osMajor: 27, defaults: defaults))
        }
    }
}
