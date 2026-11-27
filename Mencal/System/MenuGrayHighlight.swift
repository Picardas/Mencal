import AppKit
import os

/// Guarded macOS 27 hook (`supportedMajors = 27...27`, kill switch `menu.disableGrayHighlight`,
/// see `docs/architecture.md`) setting bit 2 (`unemphasizedHighlight`) on `NSContextMenuImpl`'s
/// `presentationOptions` so menu row highlights stay neutral gray and calendar bars keep color.
/// Verifies `NSMenu._cocoaImplIfExists` and `presentationOptions` / `setPresentationOptions:` type
/// encodings via `ObjCSignature` before calling, falling back to AppKit defaults on any mismatch.
enum MenuGrayHighlight {
    static let supportedMajors = 27...27
    static let implClassName = "NSContextMenuImpl"
    static let unemphasizedHighlight = 2

    private static let log = Logger(category: "MenuGrayHighlight")
    private static let implSelector = NSSelectorFromString("_cocoaImplIfExists")
    private static let getter = NSSelectorFromString("presentationOptions")
    private static let setter = NSSelectorFromString("setPresentationOptions:")
    private static var hasReported = false

    static func isEnabled(
        osMajor: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        defaults: UserDefaults = .standard
    ) -> Bool {
        supportedMajors.contains(osMajor) && !defaults.bool(forKey: PrefKey.disableGrayHighlight)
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
        guard ObjCSignature.matches(type(of: menu), implSelector, returns: "@", arguments: []) else {
            return report("skipped: unexpected signature of _cocoaImplIfExists")
        }
        guard let impl = menu.perform(implSelector)?.takeUnretainedValue() as? NSObject else {
            return report("skipped: the menu has no impl yet")
        }
        let className = NSStringFromClass(type(of: impl))
        let implClass: AnyClass = type(of: impl)
        let getterMatches = optionEncodings.contains {
            ObjCSignature.matches(implClass, getter, returns: $0, arguments: [])
        }
        let setterMatches = optionEncodings.contains {
            ObjCSignature.matches(implClass, setter, returns: "v", arguments: [$0])
        }
        guard className == implClassName else { return report("skipped: unexpected impl \(className)") }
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
