import AppKit

/// AppKit entry point for a menu-bar-only (LSUIElement) app. The menu bar
/// item lives in StatusItemController; the settings window in
/// SettingsWindowController.
@main
enum MencalMain {
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }
}
