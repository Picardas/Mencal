import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import Mencal

/// Unit tests for the guards around status-bar PullDown corner alignment (`MenuCornerAlignment`).
@MainActor
@Suite struct MenuCornerAlignmentTests {
    @Test(arguments: [26, 28])
    func otherMacOSVersionsKeepAppKitsClamp(major: Int) {
        withTestDefaults { defaults in
            #expect(!MenuCornerAlignment.isEnabled(osMajor: major, defaults: defaults))
        }
    }

    @Test func macOS27UsesItUnlessSwitchedOff() {
        withTestDefaults { defaults in
            #expect(MenuCornerAlignment.isEnabled(osMajor: 27, defaults: defaults))
            defaults.set(true, forKey: PrefKey.disableCornerAlignment)
            #expect(!MenuCornerAlignment.isEnabled(osMajor: 27, defaults: defaults))
        }
    }

    @Test func aContextWithTheTracedSignaturesIsApplied() {
        #expect(MenuCornerAlignment.canApply(
            implClassName: "NSContextMenuImpl",
            contextClassName: "NSMenuContext",
            contextGetterMatches: true,
            rectSetterMatches: true
        ))
        #expect(!MenuCornerAlignment.canApply(
            implClassName: "NSCarbonMenuImpl",
            contextClassName: "NSMenuContext",
            contextGetterMatches: true,
            rectSetterMatches: true
        ))
        #expect(!MenuCornerAlignment.canApply(
            implClassName: "NSContextMenuImpl",
            contextClassName: "OtherContext",
            contextGetterMatches: true,
            rectSetterMatches: true
        ))
    }

    @Test func unexpectedSignaturesAreLeftAlone() {
        #expect(!MenuCornerAlignment.canApply(
            implClassName: "NSContextMenuImpl",
            contextClassName: "NSMenuContext",
            contextGetterMatches: false,
            rectSetterMatches: true
        ))
        #expect(!MenuCornerAlignment.canApply(
            implClassName: "NSContextMenuImpl",
            contextClassName: "NSMenuContext",
            contextGetterMatches: true,
            rectSetterMatches: false
        ))
        #expect(MenuCornerAlignment.rectEncoding == "{CGRect={CGPoint=dd}{CGSize=dd}}")
    }

    @Test func applyOnUnopenedMenuWithoutImplSafelyNoOps() {
        withTestDefaults { defaults in
            let menu = NSMenu(title: "Unopened")
            #expect(MenuCornerAlignment.currentPositioningRect(of: menu) == nil)

            MenuCornerAlignment.apply(
                to: menu,
                positioningRect: CGRect(x: 12, y: 0, width: 80, height: 22),
                defaults: defaults
            )
            #expect(MenuCornerAlignment.currentPositioningRect(of: menu) == nil)

            MenuCornerAlignment.apply(to: menu, positioningRect: nil, defaults: defaults)
            #expect(MenuCornerAlignment.currentPositioningRect(of: menu) == nil)

            defaults.set(true, forKey: PrefKey.disableCornerAlignment)
            MenuCornerAlignment.apply(
                to: menu,
                positioningRect: CGRect(x: 12, y: 0, width: 80, height: 22),
                defaults: defaults
            )
            #expect(MenuCornerAlignment.currentPositioningRect(of: menu) == nil)
        }
    }

    @Test func killSwitchDefaultKeysMatchDocumentedPrefKeys() {
        #expect(PrefKey.disableCornerAlignment == "menu.disableCornerAlignment")
        #expect(PrefDefault.disableCornerAlignment == false)
        #expect(PrefDefault.registration[PrefKey.disableCornerAlignment] as? Bool == false)

        withTestDefaults { defaults in
            #expect(MenuCornerAlignment.isEnabled(osMajor: 27, defaults: defaults))
            defaults.set(true, forKey: "menu.disableCornerAlignment")
            #expect(!MenuCornerAlignment.isEnabled(osMajor: 27, defaults: defaults))
        }
    }
}
