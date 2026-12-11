import AppKit
import SwiftUI

/// The settings window: an `NSTabViewController` with toolbar tabs (the
/// standard Mac layout), each tab hosting a SwiftUI form. The window title
/// follows the selected tab.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let ticker: DateTicker
    private let store: CalendarStore
    private let hotKey: GlobalHotKey
    private let defaults: UserDefaults
    /// Passed to Settings › General; nil uses its own check (installed in Applications).
    private let canOfferOpenAtLogin: Bool?
    private var window: NSWindow?
    /// The app that was in front when Settings opened; it gets activation back on close.
    private var previousApp: NSRunningApplication?

    /// Builds the window; `nil` builds the real one.
    private let buildWindow: (() -> NSWindow)?
    /// Activates Mencal and brings the window forward. Mencal stays an accessory app, with no Dock
    /// icon, while Settings is open.
    private let bringForward: (NSWindow) -> Void

    private static let frameName = "Settings"
    private static let selectedTabKey = "settings.selectedTab"
    private static let calendarTabID = "calendar"

    /// The window and the steps that bring it forward are parameters so tests can show and close
    /// Settings without opening a window; `canOfferOpenAtLogin: false` keeps tests from ever
    /// switching on a real login item.
    init(
        ticker: DateTicker,
        store: CalendarStore,
        hotKey: GlobalHotKey = GlobalHotKey(),
        defaults: UserDefaults = .standard,
        canOfferOpenAtLogin: Bool? = nil,
        buildWindow: (() -> NSWindow)? = nil,
        bringForward: @escaping (NSWindow) -> Void = { window in
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
    ) {
        self.ticker = ticker
        self.store = store
        self.hotKey = hotKey
        self.defaults = defaults
        self.canOfferOpenAtLogin = canOfferOpenAtLogin
        self.buildWindow = buildWindow
        self.bringForward = bringForward
    }

    /// Opens Settings, or brings it forward if it's already open, on the current desktop.
    func show() {
        let window = self.window ?? {
            let window = buildWindow?() ?? makeWindow()
            window.delegate = self
            self.window = window
            return window
        }()
        if !NSApp.isActive {
            previousApp = NSWorkspace.shared.frontmostApplication
        }
        bringForward(window)
    }

    /// Built on demand and released on close, so nothing in it stays alive
    /// (or keeps updating) in the background.
    func windowWillClose(_ notification: Notification) {
        window = nil
        // A menu bar app stays active with no windows; hand activation back instead (only if
        // Mencal is still the active app: the user may already have switched to another).
        if !NSApp.isActive {
            previousApp = nil
            return
        }
        if let previousApp, !previousApp.isTerminated {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate()
        } else {
            NSApp.hide(nil)
        }
        previousApp = nil
    }

    private func makeWindow() -> NSWindow {
        let tabs = SettingsTabViewController()
        tabs.tabStyle = .toolbar
        let general = GeneralSettings(
            defaults: defaults,
            canOfferOpenAtLogin: canOfferOpenAtLogin ?? GeneralSettings.isInApplicationsFolder
        )
        tabs.addTabViewItem(tab(id: "general", String(localized: "General"), symbol: "gearshape", general))
        tabs.addTabViewItem(tab(id: "menuBar", String(localized: "Menu Bar"), symbol: "menubar.rectangle", MenuBarSettings()))
        tabs.addTabViewItem(tab(id: Self.calendarTabID, String(localized: "Calendar"), symbol: "calendar", CalendarSettings(defaults: defaults)))

        if let savedID = defaults.string(forKey: Self.selectedTabKey),
           let index = tabs.tabViewItems.firstIndex(where: { ($0.identifier as? String) == savedID }) {
            tabs.selectedTabViewItemIndex = index
        }

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        // Opens on the current desktop, a full-screen one included, rather than switching to
        // where it was last.
        window.collectionBehavior = [.moveToActiveSpace]

        Self.applyResizability(for: tabs.tabView.selectedTabViewItem, on: window)
        tabs.onWillSelectTab = { [weak window] item in
            guard let window else { return }
            Self.applyResizability(for: item, on: window)
        }
        tabs.onDidSelectTab = { [defaults] item in
            if let id = item?.identifier as? String {
                defaults.set(id, forKey: Self.selectedTabKey)
            }
        }

        // NSTabViewController resizes the window to the selected tab's
        // `preferredContentSize` on tab switches and content changes, but not
        // when the window is first built, so fit the first tab here.
        window.contentView?.layoutSubtreeIfNeeded()
        if let size = tabs.tabView.selectedTabViewItem?.viewController?.preferredContentSize,
           size.width > 0, size.height > 0 {
            window.setContentSize(size)
        }
        // Restore only the top-left origin so shorter tabs never inherit Calendar's height.
        restorePosition(of: window)
        if defaults === UserDefaults.standard {
            window.setFrameAutosaveName(Self.frameName)
        }
        return window
    }

    private func restorePosition(of window: NSWindow) {
        if let frameString = defaults.string(forKey: "NSWindow Frame \(Self.frameName)"),
           let topLeft = Self.savedTopLeft(from: frameString) {
            window.setFrameTopLeftPoint(topLeft)
            if NSScreen.screens.isEmpty || NSScreen.screens.contains(where: { $0.visibleFrame.intersects(window.frame) }) {
                return
            }
        }
        window.center()
    }

    /// Top-left point (`minX`, `maxY`) parsed from AppKit's `NSWindow Frame` autosave string.
    static func savedTopLeft(from frameString: String) -> NSPoint? {
        let parts = frameString.split(separator: " ").prefix(4).compactMap { Double($0) }
        guard parts.count == 4, parts[2] > 0, parts[3] > 0 else { return nil }
        return NSPoint(x: parts[0], y: parts[1] + parts[3])
    }

    private static func applyResizability(for item: NSTabViewItem?, on window: NSWindow) {
        if (item?.identifier as? String) == Self.calendarTabID {
            window.styleMask.insert(.resizable)
            window.contentMinSize = NSSize(width: SettingsPane.width, height: CalendarSettings.minHeight)
            window.contentMaxSize = NSSize(width: SettingsPane.width, height: CalendarSettings.maxHeight)
        } else {
            window.styleMask.remove(.resizable)
            window.contentMinSize = .zero
            window.contentMaxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    private func tab(id: String, _ title: String, symbol: String, _ content: some View) -> NSTabViewItem {
        let host = NSHostingController(
            rootView: content
                .environment(ticker)
                .environment(store)
                .environment(hotKey)
                .defaultAppStorage(defaults)
        )
        // Report the SwiftUI content's size, which NSTabViewController uses
        // to size the window.
        host.sizingOptions = .preferredContentSize
        host.title = title

        let item = NSTabViewItem(viewController: host)
        item.identifier = id
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }
}

private final class SettingsTabViewController: NSTabViewController {
    var onWillSelectTab: ((NSTabViewItem?) -> Void)?
    var onDidSelectTab: ((NSTabViewItem?) -> Void)?

    override func tabView(_ tabView: NSTabView, willSelect tabViewItem: NSTabViewItem?) {
        onWillSelectTab?(tabViewItem)
        super.tabView(tabView, willSelect: tabViewItem)
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        onDidSelectTab?(tabViewItem)
    }
}

/// The Settings tabs' shared width.
enum SettingsPane {
    static let width: CGFloat = 480
}

extension View {
    /// A grouped form that fits its content, for the shorter tabs.
    func settingsPane() -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: SettingsPane.width)
            .fixedSize(horizontal: false, vertical: true)
    }
}
