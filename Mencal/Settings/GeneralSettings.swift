import AppKit
import os
import ServiceManagement
import SwiftUI

/// Outcome of evaluating a key-down event while recording a global shortcut.
nonisolated enum HotKeyRecordResult: Equatable, Sendable {
    case cancel
    case invalid
    case record(HotKeyPreference)
}

/// Settings › General: open at login, global keyboard shortcut, the calendar app, the version and Quit.
struct GeneralSettings: View {
    private static let log = Logger(category: "GeneralSettings")
    private static let escapeKeyCode: UInt16 = 53
    /// Unshifted `.command`-only app shortcuts that must never be captured globally (`H`, `Q`, `W`, `,`, `M`).
    private static let reservedCommandKeyCodes: Set<UInt16> = [4, 12, 13, 43, 46]

    private let defaults: UserDefaults
    /// Whether switching Open at login on is offered: only from Applications in the app, never in tests.
    private let canOfferOpenAtLogin: Bool
    private let loginItemStatus: () -> SMAppService.Status

    @Environment(GlobalHotKey.self) private var globalHotKey: GlobalHotKey?

    @State private var launchAtLogin = false
    @State private var loginItemNote: String?
    @State private var hotKey: HotKeyPreference
    @State private var isRecordingShortcut = false
    @State private var keyMonitor: Any?

    @AppStorage(PrefKey.calendarApp) private var calendarApp = PrefDefault.calendarApp
    @AppStorage(PrefKey.calendarKeyboardNavigation) private var calendarKeyboardNavigation = PrefDefault.calendarKeyboardNavigation
    /// The calendar apps macOS offers, its default, and their icons: looked up off the main
    /// thread when the tab appears and again when Mencal comes to the front, as apps may have been
    /// installed. Never in `body`.
    @State private var choices = CalendarAppChoices.empty
    @State private var appsTask: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        canOfferOpenAtLogin: Bool = Self.isInApplicationsFolder,
        loginItemStatus: @escaping () -> SMAppService.Status = { SMAppService.mainApp.status }
    ) {
        self.defaults = defaults
        self.canOfferOpenAtLogin = canOfferOpenAtLogin
        self.loginItemStatus = loginItemStatus
        _hotKey = State(initialValue: HotKeyPreference.load(from: defaults))
    }

    private var compatibleApps: [CalendarApp] { choices.apps }

    private var currentApp: CalendarApp? {
        compatibleApps.first { $0.bundleID == calendarApp } ?? choices.defaultApp
    }

    /// The pop-up's selection: the chosen app while it's installed, otherwise
    /// Default. A choice whose app has gone stays saved, and applies again if
    /// the app comes back.
    private var calendarAppSelection: Binding<String> {
        Binding(
            get: { compatibleApps.contains { $0.bundleID == calendarApp } ? calendarApp : PrefDefault.calendarApp },
            set: { calendarApp = $0 }
        )
    }

    private var hotKeyEnabled: Binding<Bool> {
        Binding(
            get: { hotKey.isEnabled },
            set: { enabled in
                var updated = hotKey
                updated.isEnabled = enabled
                if enabled, !updated.isValid {
                    updated = .defaultShortcut
                }
                applyHotKey(updated)
            }
        )
    }

    private var isDefaultHotKey: Bool {
        hotKey.keyCode == HotKeyPreference.defaultShortcut.keyCode
            && hotKey.modifiers == HotKeyPreference.defaultShortcut.modifiers
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $launchAtLogin) {
                    Text("Open at login")
                    if let loginItemNote {
                        Text(loginItemNote)
                    }
                }
                // Can always be switched off, but only on from Applications.
                .disabled(!launchAtLogin && !canOfferOpenAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
            }

            Section("Keyboard") {
                Toggle("Keyboard shortcut", isOn: hotKeyEnabled)
                if hotKey.isEnabled {
                    LabeledContent {
                        HStack(spacing: 8) {
                            Button {
                                if isRecordingShortcut {
                                    stopRecordingShortcut()
                                } else {
                                    startRecordingShortcut()
                                }
                            } label: {
                                if isRecordingShortcut {
                                    Text("Press shortcut…")
                                } else {
                                    Text(verbatim: hotKey.displayString)
                                }
                            }

                            Button("Reset") { resetHotKey() }
                                .disabled(!isRecordingShortcut && isDefaultHotKey)
                        }
                    } label: {
                        Text("Open Mencal")
                        if !isRecordingShortcut, globalHotKey?.registrationFailed == true {
                            Text("This shortcut couldn't be registered. It may already be in use.")
                        }
                    }
                }
                Toggle(isOn: $calendarKeyboardNavigation) {
                    Text("Navigate calendar with keyboard")
                    Text("Use arrow keys to move between days, [ and ] for months, T for today, and Return to open.")
                }
            }

            Section {
                // Only offered when there's a choice: with Apple's Calendar
                // alone, "Default" and "Calendar" would do the same thing.
                if let defaultApp = choices.defaultApp, let currentApp {
                    if compatibleApps.count > 1 {
                        calendarAppPicker(defaultApp: defaultApp, currentApp: currentApp)
                        HStack {
                            Spacer()
                            openCalendarAppButton(currentApp)
                        }
                    } else {
                        LabeledContent {
                            openCalendarAppButton(currentApp)
                        } label: {
                            Text("Calendar app")
                            Text(currentApp.editingNote)
                        }
                    }
                }
            }

            Section {
                LabeledContent {
                    Button("Quit Mencal") { NSApp.terminate(nil) }
                } label: {
                    Text("Mencal")
                    Text("Version \(version)")
                }
            }
        }
        .settingsPane()
        // The login item can also be changed in System Settings, including
        // while this window is open.
        .onAppear {
            syncLoginItem()
            refreshCalendarApps()
            hotKey = HotKeyPreference.load(from: defaults)
        }
        .onDisappear {
            stopRecordingShortcut()
            appsTask?.cancel()
            appsTask = nil
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
                syncLoginItem()
                refreshCalendarApps()
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didResignActiveNotification) {
                stopRecordingShortcut()
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: NSMenu.didBeginTrackingNotification) {
                stopRecordingShortcut()
            }
        }
    }

    private func startRecordingShortcut() {
        stopRecordingShortcut()
        globalHotKey?.setSuspended(true)
        isRecordingShortcut = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handleShortcutKeyDown(event)
        }
    }

    private func stopRecordingShortcut() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        isRecordingShortcut = false
        globalHotKey?.setSuspended(false)
    }

    private func handleShortcutKeyDown(_ event: NSEvent) -> NSEvent? {
        switch Self.recordedPreference(forKeyCode: event.keyCode, modifiers: event.modifierFlags) {
        case .cancel:
            stopRecordingShortcut()
        case .invalid:
            NSSound.beep()
        case .record(let candidate):
            applyHotKey(candidate)
        }
        return nil
    }

    /// Evaluates a captured key-down event into a shortcut recording outcome.
    static func recordedPreference(forKeyCode keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> HotKeyRecordResult {
        let flags = modifiers.intersection(.deviceIndependentFlagsMask)
        if keyCode == escapeKeyCode, flags.isEmpty {
            return .cancel
        }

        var hotKeyModifiers: HotKeyModifiers = []
        if flags.contains(.command) { hotKeyModifiers.insert(.command) }
        if flags.contains(.option) { hotKeyModifiers.insert(.option) }
        if flags.contains(.control) { hotKeyModifiers.insert(.control) }
        if flags.contains(.shift) { hotKeyModifiers.insert(.shift) }

        let candidate = HotKeyPreference(isEnabled: true, keyCode: keyCode, modifiers: hotKeyModifiers)
        guard candidate.isValid else {
            return .invalid
        }
        if hotKeyModifiers == [.command], reservedCommandKeyCodes.contains(keyCode) {
            return .invalid
        }

        return .record(candidate)
    }

    private func resetHotKey() {
        applyHotKey(.defaultShortcut)
    }

    private func applyHotKey(_ updated: HotKeyPreference) {
        hotKey = updated
        updated.save(to: defaults)
        _ = globalHotKey?.apply(updated)
        stopRecordingShortcut()
    }

    /// "Default (X)" follows the Mac's default calendar app; choosing an app
    /// keeps Mencal on it whatever the default becomes. Like Calendar's own
    /// "Default calendar app" setting, only apps macOS offers for calendar
    /// links are listed.
    private func calendarAppPicker(defaultApp: CalendarApp, currentApp: CalendarApp) -> some View {
        Picker(selection: calendarAppSelection) {
            Label {
                Text("Default (\(defaultApp.name))")
            } icon: {
                appIcon(defaultApp)
            }
            .tag(PrefDefault.calendarApp)
            Divider()
            ForEach(compatibleApps) { app in
                Label {
                    Text(verbatim: app.name)
                } icon: {
                    appIcon(app)
                }
                .tag(app.bundleID)
            }
        } label: {
            Text("Calendar app")
            Text(currentApp.editingNote)
        }
    }

    private func openCalendarAppButton(_ currentApp: CalendarApp) -> some View {
        Button(currentApp.openTitle) { currentApp.open() }
    }

    private func refreshCalendarApps() {
        appsTask?.cancel()
        appsTask = Task {
            let discovered = await Task.detached(priority: .userInitiated) {
                CalendarAppChoices.discoverApps()
            }.value
            guard !Task.isCancelled else { return }
            choices = CalendarAppChoices.lookUp(apps: discovered.apps, defaultApp: discovered.defaultApp)
        }
    }

    /// The icon looked up with the apps; never loaded here. Always an `Image`, which the pop-up's
    /// menu items need (every app shown has one, so the blank stand-in isn't seen).
    private func appIcon(_ app: CalendarApp) -> Image {
        Image(nsImage: choices.icon(for: app) ?? NSImage(size: CalendarAppChoices.iconSize))
    }

    /// Inside the sandbox NSHomeDirectory() is the container, so ask for
    /// the account's real home folder.
    static var realHomeDirectory: URL? {
        guard let account = getpwuid(getuid()) else { return nil }
        return URL(fileURLWithPath: String(cString: account.pointee.pw_dir), isDirectory: true)
    }

    /// A login item opens whichever copy registered it, so only offer it when
    /// this copy is installed in /Applications or ~/Applications (including
    /// subfolders), not in Downloads, DerivedData or a disk image.
    static var isInApplicationsFolder: Bool {
        isInApplicationsFolder(bundleURL: Bundle.main.bundleURL)
    }

    static func isInApplicationsFolder(bundleURL: URL, homeDirectory: URL? = realHomeDirectory) -> Bool {
        let bundlePath = bundleURL.standardizedFileURL.resolvingSymlinksInPath().path
        var folders = [URL(fileURLWithPath: "/Applications", isDirectory: true)]
        if let homeDirectory {
            folders.append(homeDirectory.appendingPathComponent("Applications", isDirectory: true))
        }
        return folders.contains { folder in
            let prefix = folder.standardizedFileURL.resolvingSymlinksInPath().path
            let folderPrefix = prefix.hasSuffix("/") ? prefix : prefix + "/"
            return bundlePath.range(of: folderPrefix, options: [.anchored, .caseInsensitive]) != nil
        }
    }

    /// On means registered, including while waiting for the user's approval,
    /// so switching off can still withdraw a pending registration.
    private static func isRegistered(_ status: SMAppService.Status) -> Bool {
        status == .enabled || status == .requiresApproval
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        guard enabled != Self.isRegistered(service.status) else { return }
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch {
            let nsError = error as NSError
            Self.log.error("Login item change failed: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)")
            // register() can throw while leaving the item awaiting approval
            // (e.g. if it was switched off in System Settings before).
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            } else {
                loginItemNote = error.localizedDescription
                launchAtLogin = Self.isRegistered(service.status)
                return
            }
        }
        syncLoginItem()
    }

    private func syncLoginItem() {
        let status = loginItemStatus()
        launchAtLogin = Self.isRegistered(status)
        if status == .requiresApproval {
            loginItemNote = String(localized: "Waiting for approval in System Settings › General › Login Items.")
        } else if !launchAtLogin && !canOfferOpenAtLogin {
            loginItemNote = String(localized: "Move Mencal to the Applications folder to open it at login.")
        } else {
            loginItemNote = nil
        }
    }
}
