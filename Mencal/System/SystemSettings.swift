import AppKit
import os

/// Opens panes of System Settings.
enum SystemSettings {
    nonisolated private static let log = Logger(category: "SystemSettings")

    /// Privacy & Security › Calendars, by the pane's current identifier (checked on
    /// macOS 27.2, where the legacy `com.apple.preference.security` form still works too).
    static func openCalendarPrivacy() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Calendars") else { return }
        NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            let nsError = error as NSError
            log.error("Couldn't open Privacy & Security: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)")
        }
    }
}
