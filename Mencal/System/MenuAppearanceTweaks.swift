import AppKit
import Foundation
import ObjectiveC
import os

/// Checks an Objective-C method's type signature before a private method is
/// called, so a changed signature means a fallback, not a crash.
nonisolated enum ObjCSignature {
    /// Whether `selector` on `cls` returns and takes exactly these type encodings
    /// (after self and _cmd), e.g. "@" for an object, "q" for NSInteger, "Q" for
    /// NSUInteger. Type qualifiers such as `r` (const) are ignored.
    static func matches(_ cls: AnyClass, _ selector: Selector, returns: String, arguments: [String]) -> Bool {
        guard let method = class_getInstanceMethod(cls, selector),
              method_getNumberOfArguments(method) == UInt32(arguments.count + 2)
        else { return false }
        guard type(method_copyReturnType(method)) == returns else { return false }
        for (index, expected) in arguments.enumerated() {
            guard let argument = method_copyArgumentType(method, UInt32(index + 2)), type(argument) == expected
            else { return false }
        }
        return true
    }

    private static func type(_ pointer: UnsafeMutablePointer<CChar>) -> String {
        defer { free(pointer) }
        return String(cString: pointer).trimmingCharacters(in: CharacterSet(charactersIn: "rnNoORV"))
    }
}

private enum MenuHookGuard {
    static let supportedMajors = 27...27
    static let implClassName = "NSContextMenuImpl"
    static let implSelector = NSSelectorFromString("_cocoaImplIfExists")

    enum ImplLookup {
        case resolved(impl: NSObject, implClass: AnyClass, implName: String)
        case failed(String)
    }

    static func isEnabled(osMajor: Int, defaults: UserDefaults, disabledKey: String) -> Bool {
        supportedMajors.contains(osMajor) && !defaults.bool(forKey: disabledKey)
    }

    static func resolveContextMenuImpl(of menu: NSMenu) -> ImplLookup {
        guard ObjCSignature.matches(type(of: menu), implSelector, returns: "@", arguments: []) else {
            return .failed("skipped: unexpected signature of _cocoaImplIfExists")
        }
        guard let impl = menu.perform(implSelector)?.takeUnretainedValue() as? NSObject else {
            return .failed("skipped: the menu has no impl yet")
        }
        let implClass: AnyClass = type(of: impl)
        let implName = NSStringFromClass(implClass)
        guard implName == implClassName else {
            return .failed("skipped: unexpected impl \(implName)")
        }
        return .resolved(impl: impl, implClass: implClass, implName: implName)
    }
}

/// Guarded macOS 27 hook (`supportedMajors = 27...27`, kill switch `menu.disableGlassCorner`,
/// see `docs/architecture.md`) giving opening menus a 16 pt corner radius instead of 12 pt.
/// Targets `NSGlassEffectView` inside `AppKit._NSGlassEffectWindow` only while `!isVisible && hasParent`
/// and still at `appKitRadius` (12 pt), falling back to AppKit defaults on any mismatch.
enum MenuGlassCorner {
    static let radius: CGFloat = 16
    static let appKitRadius: CGFloat = 12
    static let supportedMajors = MenuHookGuard.supportedMajors
    static let windowClassName = "AppKit._NSGlassEffectWindow"

    private static let log = Logger(category: "MenuGlassCorner")

    static func isEnabled(
        osMajor: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        defaults: UserDefaults = .standard
    ) -> Bool {
        MenuHookGuard.isEnabled(osMajor: osMajor, defaults: defaults, disabledKey: PrefKey.disableGlassCorner)
    }

    /// Call from a menu delegate's `menuWillOpen`. AppKit has normally made the glass by then; if
    /// not, it's tried once more on the next turn of the run loop (in the menu's tracking mode).
    static func apply(defaults: UserDefaults = .standard) {
        guard isEnabled(defaults: defaults) else { return }
        if adjust(glassViews()) > 0 { return }
        // The main run loop runs its blocks on the main thread.
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated {
                if adjust(glassViews()) == 0 {
                    log.notice("Menu glass not found at AppKit's corner; the menu keeps AppKit's own")
                }
            }
        }
    }

    /// The glass views of the menus that are opening.
    static func glassViews() -> [NSGlassEffectView] {
        NSApp.windows
            .filter { isOpeningMenuGlass(className: NSStringFromClass(type(of: $0)), isVisible: $0.isVisible, hasParent: $0.parent != nil) }
            .compactMap { window in (window.contentView?.superview ?? window.contentView).flatMap(firstGlass) }
    }

    /// A menu's glass window that isn't on screen yet: the menu that's opening.
    static func isOpeningMenuGlass(className: String, isVisible: Bool, hasParent: Bool) -> Bool {
        className == windowClassName && !isVisible && hasParent
    }

    /// Sets the corner on each view still at AppKit's radius, and says how many it changed. A view
    /// at any other radius (already done, or AppKit changed) is left alone.
    @discardableResult
    static func adjust(_ views: [NSGlassEffectView]) -> Int {
        var changed = 0
        for view in views where view.cornerRadius == appKitRadius {
            view.cornerRadius = radius
            changed += 1
        }
        return changed
    }

    private static func firstGlass(in view: NSView) -> NSGlassEffectView? {
        if let glass = view as? NSGlassEffectView { return glass }
        return view.subviews.lazy.compactMap(firstGlass).first
    }
}

/// Guarded macOS 27 hook (`supportedMajors = 27...27`, kill switch `menu.disableGrayHighlight`,
/// see `docs/architecture.md`) setting bit 2 (`unemphasizedHighlight`) on `NSContextMenuImpl`'s
/// `presentationOptions` so menu row highlights stay neutral gray and calendar bars keep color.
/// Verifies `NSMenu._cocoaImplIfExists` and `presentationOptions` / `setPresentationOptions:` type
/// encodings via `ObjCSignature` before calling, falling back to AppKit defaults on any mismatch.
enum MenuGrayHighlight {
    static let supportedMajors = MenuHookGuard.supportedMajors
    static let implClassName = MenuHookGuard.implClassName
    static let unemphasizedHighlight = 2

    private static let log = Logger(category: "MenuGrayHighlight")
    private static let getter = NSSelectorFromString("presentationOptions")
    private static let setter = NSSelectorFromString("setPresentationOptions:")
    private static var hasReported = false

    static func isEnabled(
        osMajor: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        defaults: UserDefaults = .standard
    ) -> Bool {
        MenuHookGuard.isEnabled(osMajor: osMajor, defaults: defaults, disabledKey: PrefKey.disableGrayHighlight)
    }

    /// Whether an impl found as described can take the option: the exact class, and both accessors
    /// with the traced signatures.
    static func canApply(className: String, getterMatches: Bool, setterMatches: Bool) -> Bool {
        className == implClassName && getterMatches && setterMatches
    }

    /// The integer encodings the options may have: NSInteger as traced, or NSUInteger, which a
    /// bitmask could plausibly become, so that change alone doesn't turn the highlight off.
    static let optionEncodings = ["q", "Q"]

    /// The options with the unemphasized highlight added, or nil when it's already set.
    static func options(adding current: Int) -> Int? {
        current & unemphasizedHighlight == 0 ? current | unemphasizedHighlight : nil
    }

    /// Call from a menu delegate's `menuWillOpen`, for the menu and each submenu.
    static func apply(to menu: NSMenu, defaults: UserDefaults = .standard) {
        guard isEnabled(defaults: defaults) else { return report("off (kill switch or macOS version)") }
        let implLookup = MenuHookGuard.resolveContextMenuImpl(of: menu)
        guard case .resolved(let impl, let implClass, let className) = implLookup else {
            if case .failed(let reason) = implLookup { report(reason) }
            return
        }
        let getterMatches = optionEncodings.contains {
            ObjCSignature.matches(implClass, getter, returns: $0, arguments: [])
        }
        let setterMatches = optionEncodings.contains {
            ObjCSignature.matches(implClass, setter, returns: "v", arguments: [$0])
        }
        guard canApply(className: className, getterMatches: getterMatches, setterMatches: setterMatches),
              let current = impl.value(forKey: "presentationOptions") as? Int else {
            return report("skipped: unexpected signature")
        }
        guard let options = options(adding: current) else {
            log.debug("\(className, privacy: .public) already unemphasized (\(current, privacy: .public))")
            return
        }
        impl.setValue(options, forKey: "presentationOptions")
        log.debug("\(className, privacy: .public) presentationOptions \(current, privacy: .public) → \(options, privacy: .public)")
        report("applied")
    }

    private static func report(_ outcome: String) {
        guard !hasReported else { return }
        hasReported = true
        log.notice("Gray menu highlight: \(outcome, privacy: .public)")
    }
}

/// Guarded macOS 27 hook (`supportedMajors = 27...27`, kill switch `menu.disableCornerAlignment`,
/// see `docs/architecture.md`) writing `NSContextMenuImpl.presentationContext.positioningRect` so
/// AppKit's status-bar PullDown positioning aligns the menu's trailing edge to the status button's
/// trailing corner when overflowing rightward instead of clamping to the screen edge.
/// Verifies `_cocoaImplIfExists`, the `NSContextMenuImpl` class before reading its
/// `presentationContext`, and `presentationContext` / `setPositioningRect:` type encodings via
/// `ObjCSignature` before calling, falling back to AppKit defaults on any mismatch.
enum MenuCornerAlignment {
    static let supportedMajors = MenuHookGuard.supportedMajors
    static let implClassName = MenuHookGuard.implClassName
    static let contextClassName = "NSMenuContext"
    static let rectEncoding = "{CGRect={CGPoint=dd}{CGSize=dd}}"

    private static let log = Logger(category: "MenuCornerAlignment")
    private static let contextSelector = NSSelectorFromString("presentationContext")
    private static let setRectSelector = NSSelectorFromString("setPositioningRect:")
    private static var hasReported = false

    enum ContextLookup {
        case resolved(implName: String, context: NSObject, contextName: String)
        case failed(String)
    }

    static func isEnabled(
        osMajor: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        defaults: UserDefaults = .standard
    ) -> Bool {
        MenuHookGuard.isEnabled(osMajor: osMajor, defaults: defaults, disabledKey: PrefKey.disableCornerAlignment)
    }

    static func canApply(
        implClassName: String,
        contextClassName: String,
        contextGetterMatches: Bool,
        rectSetterMatches: Bool
    ) -> Bool {
        implClassName == Self.implClassName
            && contextClassName == Self.contextClassName
            && contextGetterMatches
            && rectSetterMatches
    }

    /// Call from `NSMenuDelegate.menuWillOpen(_:)` when presenting an attached `NSStatusItem` menu.
    /// Pass `nil` when the menu fits natively so reused menu contexts reset to `.zero`.
    static func apply(to menu: NSMenu, positioningRect: CGRect?, defaults: UserDefaults = .standard) {
        guard isEnabled(defaults: defaults) else { return report("off (kill switch or macOS version)") }
        let contextLookup = resolveContext(of: menu)
        guard case .resolved(let actualImplName, let context, let actualContextName) = contextLookup else {
            if case .failed(let reason) = contextLookup {
                report(reason)
            }
            return
        }
        let contextClass: AnyClass = type(of: context)
        let rectSetterMatches = ObjCSignature.matches(
            contextClass,
            setRectSelector,
            returns: "v",
            arguments: [rectEncoding]
        )
        guard canApply(
            implClassName: actualImplName,
            contextClassName: actualContextName,
            contextGetterMatches: true,
            rectSetterMatches: rectSetterMatches
        ),
        let method = class_getInstanceMethod(contextClass, setRectSelector) else {
            return report("skipped: unexpected \(actualImplName) / \(actualContextName) signature")
        }

        let imp = method_getImplementation(method)
        typealias SetRectIMP = @convention(c) (AnyObject, Selector, NSRect) -> Void
        let setPositioningRect = unsafeBitCast(imp, to: SetRectIMP.self)
        let rect = positioningRect ?? .zero
        setPositioningRect(context, setRectSelector, rect)
        log.debug("Applied corner positioningRect \(String(describing: rect), privacy: .public)")
        report("applied")
    }

    static func resolveContext(of menu: NSMenu) -> ContextLookup {
        let implLookup = MenuHookGuard.resolveContextMenuImpl(of: menu)
        guard case .resolved(let impl, let implClass, let actualImplName) = implLookup else {
            if case .failed(let reason) = implLookup { return .failed(reason) }
            return .failed("skipped")
        }
        let contextGetterMatches = ObjCSignature.matches(implClass, contextSelector, returns: "@", arguments: [])
        guard contextGetterMatches,
              let context = impl.perform(contextSelector)?.takeUnretainedValue() as? NSObject else {
            return .failed("skipped: unexpected presentationContext on \(actualImplName)")
        }
        let contextClass: AnyClass = type(of: context)
        return .resolved(implName: actualImplName, context: context, contextName: NSStringFromClass(contextClass))
    }

    private static func report(_ outcome: String) {
        guard !hasReported else { return }
        hasReported = true
        log.notice("Status bar corner alignment: \(outcome, privacy: .public)")
    }
}
