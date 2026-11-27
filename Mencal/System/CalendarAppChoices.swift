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

    /// Looks the apps and the default up once each, and loads each distinct app's icon once. The
    /// lookups are parameters so tests can count them.
    static func lookUp(
        compatible: () -> [CalendarApp] = { CalendarApp.compatible },
        systemDefault: () -> CalendarApp = { CalendarApp.systemDefault },
        icon: (URL) -> NSImage = { NSWorkspace.shared.icon(forFile: $0.path) }
    ) -> CalendarAppChoices {
        let apps = compatible()
        let defaultApp = systemDefault()
        var icons: [String: NSImage] = [:]
        for app in [defaultApp] + apps where icons[app.url.path] == nil {
            let image = icon(app.url)
            image.size = iconSize
            icons[app.url.path] = image
        }
        return CalendarAppChoices(apps: apps, defaultApp: defaultApp, icons: icons)
    }

    /// The app's icon, as looked up; `nil` for an app that wasn't.
    func icon(for app: CalendarApp) -> NSImage? {
        icons[app.url.path]
    }
}
