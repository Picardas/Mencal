import AppKit
import Foundation
import Testing
@testable import Mencal

/// Unit tests for the guards around the menus' gray row highlight (`MenuGrayHighlight`).
@MainActor
@Suite struct MenuGrayHighlightTests {
    @Test(arguments: [26, 28])
    func otherMacOSVersionsKeepAppKitsHighlight(major: Int) {
        withTestDefaults { defaults in
            #expect(!MenuGrayHighlight.isEnabled(osMajor: major, defaults: defaults))
        }
    }

    @Test func macOS27UsesItUnlessSwitchedOff() {
        withTestDefaults { defaults in
            #expect(MenuGrayHighlight.isEnabled(osMajor: 27, defaults: defaults))
            defaults.set(true, forKey: PrefKey.disableGrayHighlight)
            #expect(!MenuGrayHighlight.isEnabled(osMajor: 27, defaults: defaults))
        }
    }

    @Test func anImplWithTheTracedSignaturesIsApplied() {
        #expect(MenuGrayHighlight.canApply(className: "NSContextMenuImpl", getterMatches: true, setterMatches: true))
        #expect(!MenuGrayHighlight.canApply(className: "NSCarbonMenuImpl", getterMatches: true, setterMatches: true))
        #expect(!MenuGrayHighlight.canApply(className: "MyApp.NSContextMenuImpl", getterMatches: true, setterMatches: true))
    }

    @Test func anImplWhoseGetterChangedTypeIsLeftAlone() {
        #expect(!MenuGrayHighlight.canApply(className: "NSContextMenuImpl", getterMatches: false, setterMatches: true))
    }

    @Test func anImplWhoseSetterChangedTypeIsLeftAlone() {
        #expect(!MenuGrayHighlight.canApply(className: "NSContextMenuImpl", getterMatches: true, setterMatches: false))
    }

    @Test func theOptionsMayBeSignedOrUnsigned() {
        #expect(MenuGrayHighlight.optionEncodings == ["q", "Q"])
    }

    @Test(arguments: [(0, 2), (1, 3), (4, 6), (5, 7)])
    func theUnemphasizedBitIsAddedAndNothingElseChanges(current: Int, expected: Int) {
        #expect(MenuGrayHighlight.options(adding: current) == expected)
    }

    @Test(arguments: [2, 3, 6, 7])
    func optionsWithTheBitAlreadySetAreLeftAlone(current: Int) {
        #expect(MenuGrayHighlight.options(adding: current) == nil)
    }

    @Test func applyOnUnopenedMenuWithoutImplSafelyNoOps() {
        withTestDefaults { defaults in
            let menu = NSMenu(title: "Unopened")
            let implSelector = NSSelectorFromString("_cocoaImplIfExists")
            if menu.responds(to: implSelector) {
                #expect(menu.perform(implSelector)?.takeUnretainedValue() == nil)
            }

            MenuGrayHighlight.apply(to: menu, defaults: defaults)
            defaults.set(true, forKey: PrefKey.disableGrayHighlight)
            MenuGrayHighlight.apply(to: menu, defaults: defaults)

            if menu.responds(to: implSelector) {
                #expect(menu.perform(implSelector)?.takeUnretainedValue() == nil)
            }
        }
    }

    @Test func killSwitchDefaultKeysMatchDocumentedPrefKeys() {
        #expect(PrefKey.disableGrayHighlight == "menu.disableGrayHighlight")
        #expect(PrefDefault.disableGrayHighlight == false)
        #expect(PrefDefault.registration[PrefKey.disableGrayHighlight] as? Bool == false)

        withTestDefaults { defaults in
            #expect(MenuGrayHighlight.isEnabled(osMajor: 27, defaults: defaults))
            defaults.set(true, forKey: "menu.disableGrayHighlight")
            #expect(!MenuGrayHighlight.isEnabled(osMajor: 27, defaults: defaults))
        }
    }
}
