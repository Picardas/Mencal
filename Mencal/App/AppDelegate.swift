import AppKit
import Dispatch

/// Sets Mencal up at launch: the menu bar item, Settings on demand, and the memory-pressure
/// watch. Opening Mencal again shows Settings.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let ticker = DateTicker()
    private let store: CalendarStore
    private let hotKey = GlobalHotKey()
    /// What opening Mencal again does: shows Settings.
    private let reopenSettings: (AppDelegate) -> Void

    private var statusController: StatusItemController?
    private lazy var settingsController = SettingsWindowController(ticker: ticker, store: store, hotKey: hotKey)
    /// Releases kept events when macOS runs short of memory.
    private var memoryPressure: DispatchSourceMemoryPressure?

    /// `store` and `showSettings` are parameters so tests can inject a store and observe reopening without opening a window.
    init(
        store: CalendarStore = CalendarStore(),
        showSettings: @escaping (AppDelegate) -> Void = { $0.showSettings(nil) }
    ) {
        self.store = store
        reopenSettings = showSettings
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Unit tests run inside the app: give them no menu bar item, no calendar access, and no
        // registered defaults (registration reaches every defaults suite the tests make).
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        #endif
        UserDefaults.standard.register(defaults: PrefDefault.registration)
        // Nothing to save, so logout and restart needn't wait for Mencal.
        // (Xcode doesn't emit the Info.plist key for this, so it's set here.)
        ProcessInfo.processInfo.enableSuddenTermination()
        statusController = StatusItemController(ticker: ticker, store: store, hotKey: hotKey)
        watchMemoryPressure()
    }

    @objc func showSettings(_ sender: Any?) {
        // Only the Settings window ever becomes key, so the main menu is first needed now.
        if NSApp.mainMenu?.items.isEmpty ?? true { NSApp.mainMenu = MainMenu.make() }
        settingsController.show()
    }

    private func watchMemoryPressure() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            guard let event = source?.data else { return }
            MainActor.assumeIsolated {
                self?.memoryPressureChanged(critical: event.contains(.critical))
            }
        }
        source.activate()
        memoryPressure = source
    }

    /// Under memory pressure, the store drops what it keeps (CalendarStore.releaseMemory).
    func memoryPressureChanged(critical: Bool) {
        store.releaseMemory(critical: critical)
    }

    /// Opening Mencal again (Finder, Spotlight) shows Settings, so it's reachable even if the menu
    /// bar item is hidden (by the notch, or the System Settings › Menu Bar switch). It does so even
    /// when Settings is already open: with no Dock icon, a Settings window behind other apps is
    /// otherwise easy to lose, and `show()` brings it forward.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        reopenSettings(self)
        return true
    }
}
