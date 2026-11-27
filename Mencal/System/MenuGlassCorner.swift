import AppKit
import os

/// Guarded macOS 27 hook (`supportedMajors = 27...27`, kill switch `menu.disableGlassCorner`,
/// see `docs/architecture.md`) giving opening menus a 16 pt corner radius instead of 12 pt.
/// Targets `NSGlassEffectView` inside `AppKit._NSGlassEffectWindow` only while `!isVisible && hasParent`
/// and still at `appKitRadius` (12 pt), falling back to AppKit defaults on any mismatch.
enum MenuGlassCorner {
    static let radius: CGFloat = 16
    static let appKitRadius: CGFloat = 12
    static let supportedMajors = 27...27
    static let windowClassName = "AppKit._NSGlassEffectWindow"

    private static let log = Logger(category: "MenuGlassCorner")

    static func isEnabled(
        osMajor: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        defaults: UserDefaults = .standard
    ) -> Bool {
        supportedMajors.contains(osMajor) && !defaults.bool(forKey: PrefKey.disableGlassCorner)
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
