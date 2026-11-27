import AppKit
import EventKit
import SwiftUI
@testable import Mencal

/// Builds a Settings pane off-screen as SettingsWindowController does, with everything it reads
/// injected: a fresh defaults suite, a ticker on private centers, and a store that never reads a
/// real calendar (without access, or over a FakeEventReader).
@MainActor
enum SettingsPaneHost {
    static func host(
        _ pane: some View,
        defaults: UserDefaults,
        store: CalendarStore? = nil,
        ticker: DateTicker? = nil,
        hotKey: GlobalHotKey? = nil
    ) -> NSView {
        let ticker = ticker ?? DateTicker(center: NotificationCenter(), workspaceCenter: NotificationCenter())
        let store = store ?? CalendarStore(defaults: defaults, center: NotificationCenter()) { .denied }
        let hotKey = hotKey ?? GlobalHotKey()
        let view = NSHostingView(
            rootView: pane
                .environment(ticker)
                .environment(store)
                .environment(hotKey)
                .defaultAppStorage(defaults)
        )
        view.layoutSubtreeIfNeeded()
        return view
    }
}
