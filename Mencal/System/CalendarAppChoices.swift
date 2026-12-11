import AppKit

/// What Settings' calendar-app pop-up offers: the calendar apps macOS offers, its default, and each
/// one's 16 pt icon, looked up together in one pass, so drawing Settings never asks Launch Services
/// or loads an icon.
struct CalendarAppChoices {
    /// The apps macOS offers for calendar links, Apple's Calendar first (`CalendarApp.compatible`).
    let apps: [CalendarApp]
    /// The Mac's default calendar app (`CalendarApp.systemDefault`); `nil` until looked up.
    let defaultApp: CalendarApp?
    /// Each app's icon at 16 × 16 pt, the default's included, by the app's path.
    private let icons: [String: NSImage]

    static let iconSize = NSSize(width: 16, height: 16)

    /// Nothing yet: Settings looks the apps up when its tab appears.
    static let empty = CalendarAppChoices(apps: [], defaultApp: nil, icons: [:])

    private init(apps: [CalendarApp], defaultApp: CalendarApp?, icons: [String: NSImage]) {
        self.apps = apps
        self.defaultApp = defaultApp
        self.icons = icons
    }

    /// Discovers calendar apps and the system default via LaunchServices off the main actor.
    nonisolated static func discoverApps() -> (apps: [CalendarApp], defaultApp: CalendarApp) {
        (CalendarApp.compatible, CalendarApp.systemDefault)
    }

    /// Loads each distinct discovered app's 16 pt icon on `@MainActor`.
    static func lookUp(
        apps: [CalendarApp],
        defaultApp: CalendarApp,
        icon: (URL) -> NSImage = { NSWorkspace.shared.icon(forFile: $0.path) }
    ) -> CalendarAppChoices {
        var icons: [String: NSImage] = [:]
        for app in [defaultApp] + apps where icons[app.url.path] == nil {
            let image = icon(app.url)
            image.size = iconSize
            icons[app.url.path] = image
        }
        return CalendarAppChoices(apps: apps, defaultApp: defaultApp, icons: icons)
    }

    /// Looks the apps and the default up once each, and loads each distinct app's icon once. The
    /// lookups are parameters so tests can count them.
    static func lookUp(
        compatible: () -> [CalendarApp] = { CalendarApp.compatible },
        systemDefault: () -> CalendarApp = { CalendarApp.systemDefault },
        icon: (URL) -> NSImage = { NSWorkspace.shared.icon(forFile: $0.path) }
    ) -> CalendarAppChoices {
        lookUp(apps: compatible(), defaultApp: systemDefault(), icon: icon)
    }

    /// The app's icon, as looked up; `nil` for an app that wasn't.
    func icon(for app: CalendarApp) -> NSImage? {
        icons[app.url.path]
    }
}
