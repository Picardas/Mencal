import AppKit
import ObjectiveC
import os

/// Guarded macOS 27 hook (`supportedMajors = 27...27`, kill switch `menu.disableCornerAlignment`,
/// see `docs/architecture.md`) writing `NSContextMenuImpl.presentationContext.positioningRect` so
/// AppKit's status-bar PullDown positioning aligns the menu's trailing edge to the status button's
/// trailing corner when overflowing rightward instead of clamping to the screen edge.
/// Verifies `_cocoaImplIfExists`, the `NSContextMenuImpl` class before reading its
/// `presentationContext`, and `presentationContext` / `setPositioningRect:` type encodings via
/// `ObjCSignature` before calling, falling back to AppKit defaults on any mismatch.
enum MenuCornerAlignment {
    static let supportedMajors = 27...27
    static let implClassName = "NSContextMenuImpl"
    static let contextClassName = "NSMenuContext"
    static let rectEncoding = "{CGRect={CGPoint=dd}{CGSize=dd}}"

    private static let log = Logger(category: "MenuCornerAlignment")
    private static let implSelector = NSSelectorFromString("_cocoaImplIfExists")
    private static let contextSelector = NSSelectorFromString("presentationContext")
    private static let getRectSelector = NSSelectorFromString("positioningRect")
    private static let setRectSelector = NSSelectorFromString("setPositioningRect:")
    private static var hasReported = false

    private enum ContextLookup {
        case resolved(implName: String, context: NSObject, contextName: String)
        case failed(String)
    }

    static func isEnabled(
        osMajor: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        defaults: UserDefaults = .standard
    ) -> Bool {
        supportedMajors.contains(osMajor) && !defaults.bool(forKey: PrefKey.disableCornerAlignment)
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

    /// Safely reads `NSContextMenuImpl.presentationContext.positioningRect` when the private
    /// accessors match the expected Objective-C type encodings, or returns `nil` otherwise.
    static func currentPositioningRect(of menu: NSMenu) -> CGRect? {
        guard case .resolved(let implName, let context, let contextName) = resolveContext(of: menu),
              implName == implClassName,
              contextName == contextClassName
        else { return nil }
        let contextClass: AnyClass = type(of: context)
        guard ObjCSignature.matches(
            contextClass,
            getRectSelector,
            returns: rectEncoding,
            arguments: []
        ),
        let method = class_getInstanceMethod(contextClass, getRectSelector) else {
            return nil
        }

        let imp = method_getImplementation(method)
        typealias GetRectIMP = @convention(c) (AnyObject, Selector) -> NSRect
        let getPositioningRect = unsafeBitCast(imp, to: GetRectIMP.self)
        return getPositioningRect(context, getRectSelector)
    }

    private static func resolveContext(of menu: NSMenu) -> ContextLookup {
        guard ObjCSignature.matches(type(of: menu), implSelector, returns: "@", arguments: []) else {
            return .failed("skipped: unexpected signature of _cocoaImplIfExists")
        }
        guard let impl = menu.perform(implSelector)?.takeUnretainedValue() as? NSObject else {
            return .failed("skipped: the menu has no impl yet")
        }
        let implClass: AnyClass = type(of: impl)
        let actualImplName = NSStringFromClass(implClass)
        guard actualImplName == implClassName else {
            return .failed("skipped: unexpected impl \(actualImplName)")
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
