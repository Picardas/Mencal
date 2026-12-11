import AppKit
import CoreGraphics
import Foundation
import ObjectiveC
import Testing
@testable import Mencal

private func currentPositioningRect(of menu: NSMenu) -> CGRect? {
    guard case .resolved(let implName, let context, let contextName) = MenuCornerAlignment.resolveContext(of: menu),
          implName == MenuCornerAlignment.implClassName,
          contextName == MenuCornerAlignment.contextClassName
    else { return nil }
    let selector = NSSelectorFromString("positioningRect")
    let contextClass: AnyClass = type(of: context)
    guard ObjCSignature.matches(
        contextClass,
        selector,
        returns: MenuCornerAlignment.rectEncoding,
        arguments: []
    ),
    let method = class_getInstanceMethod(contextClass, selector) else {
        return nil
    }
    let imp = method_getImplementation(method)
    typealias GetRectIMP = @convention(c) (AnyObject, Selector) -> NSRect
    let getPositioningRect = unsafeBitCast(imp, to: GetRectIMP.self)
    return getPositioningRect(context, selector)
}

/// An impl AppKit didn't make: the traced method shape on the wrong class.
private nonisolated final class DecoyMenuImpl: NSObject {
    private(set) var contextReads = 0

    @objc func presentationContext() -> NSObject? {
        contextReads += 1
        return NSObject()
    }
}

/// A menu whose `_cocoaImplIfExists` hands back the decoy. Never shown.
private nonisolated final class DecoyImplMenu: NSMenu {
    let decoy = DecoyMenuImpl()

    @objc(_cocoaImplIfExists) func decoyImpl() -> NSObject? { decoy }
}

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
            #expect(currentPositioningRect(of: menu) == nil)

            MenuCornerAlignment.apply(
                to: menu,
                positioningRect: CGRect(x: 12, y: 0, width: 80, height: 22),
                defaults: defaults
            )
            #expect(currentPositioningRect(of: menu) == nil)

            MenuCornerAlignment.apply(to: menu, positioningRect: nil, defaults: defaults)
            #expect(currentPositioningRect(of: menu) == nil)

            defaults.set(true, forKey: PrefKey.disableCornerAlignment)
            MenuCornerAlignment.apply(
                to: menu,
                positioningRect: CGRect(x: 12, y: 0, width: 80, height: 22),
                defaults: defaults
            )
            #expect(currentPositioningRect(of: menu) == nil)
        }
    }

    @Test func anImplOfAnotherClassIsNeverAskedForItsContext() {
        withTestDefaults { defaults in
            let menu = DecoyImplMenu(title: "Decoy")
            MenuCornerAlignment.apply(
                to: menu,
                positioningRect: CGRect(x: 12, y: 0, width: 80, height: 22),
                defaults: defaults
            )
            #expect(currentPositioningRect(of: menu) == nil)
            #expect(menu.decoy.contextReads == 0)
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
