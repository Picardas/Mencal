import AppKit
import Foundation
import ServiceManagement
import Testing
@testable import Mencal

/// Settings › General: the pane builds from a fresh suite, and a calendar app chosen there is the
/// one the menu uses.
@MainActor
@Suite(.serialized) struct GeneralSettingsTests {
    @Test func thePaneBuilds() {
        withTestDefaults { defaults in
            #expect(SettingsPaneHost.host(GeneralSettings(loginItemStatus: { .notRegistered }), defaults: defaults).fittingSize.width > 0)
        }
    }

    @Test(arguments: [false, true])
    func openAtLoginCanBeSwitchedOnOnlyWhenOffered(canOffer: Bool) throws {
        try withTestDefaults { defaults in
            let pane = SettingsPaneHost.host(
                GeneralSettings(defaults: defaults, canOfferOpenAtLogin: canOffer, loginItemStatus: { .notRegistered }),
                defaults: defaults
            )
            // Nothing here clicks it: offering it is enough to tell.
            let openAtLogin = try #require(SettingsPaneHost.switches(in: pane).first)
            #expect(openAtLogin.state == .off)
            #expect(openAtLogin.isEnabled == canOffer)
        }
    }

    @Test func thePaneBuildsWithInjectedDefaultsAndHotKey() {
        withTestDefaults { defaults in
            let custom = HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.command, .option])
            custom.save(to: defaults)
            let hotKey = GlobalHotKey(register: { _, _ in true })
            let size = SettingsPaneHost.host(
                GeneralSettings(defaults: defaults, loginItemStatus: { .notRegistered }),
                defaults: defaults,
                hotKey: hotKey
            ).fittingSize
            #expect(size.width > 0)
            #expect(size.height > 0)
            #expect(HotKeyPreference.load(from: defaults) == custom)
        }
    }

    @Test func thePaneBuildsWhenHotKeyRegistrationFails() {
        withTestDefaults { defaults in
            let custom = HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.command, .option])
            custom.save(to: defaults)
            let hotKey = GlobalHotKey(register: { _, _ in false })
            #expect(!hotKey.apply(custom))
            #expect(hotKey.registrationFailed)
            let size = SettingsPaneHost.host(
                GeneralSettings(defaults: defaults, loginItemStatus: { .notRegistered }),
                defaults: defaults,
                hotKey: hotKey
            ).fittingSize
            #expect(size.width > 0)
            #expect(size.height > 0)
        }
    }

    @Test func choosingAppleCalendarIsSavedAndUsed() {
        withTestDefaults { defaults in
            // As the pane's picker writes it.
            defaults.set(CalendarApp.appleCalendar.bundleID, forKey: PrefKey.calendarApp)
            #expect(CalendarApp.current(defaults: defaults).isAppleCalendar)
        }
    }

    @Test func applicationsFolderCheckHandlesCaseAndOutsidePaths() {
        let home = URL(fileURLWithPath: "/Users/example", isDirectory: true)
        #expect(GeneralSettings.isInApplicationsFolder(
            bundleURL: URL(fileURLWithPath: "/Applications/Mencal.app"), homeDirectory: home
        ))
        #expect(GeneralSettings.isInApplicationsFolder(
            bundleURL: URL(fileURLWithPath: "/applications/Utilities/Mencal.app"), homeDirectory: home
        ))
        #expect(GeneralSettings.isInApplicationsFolder(
            bundleURL: URL(fileURLWithPath: "/Users/Example/applications/Mencal.app"), homeDirectory: home
        ))
        #expect(!GeneralSettings.isInApplicationsFolder(
            bundleURL: URL(fileURLWithPath: "/ApplicationsEvil/Mencal.app"), homeDirectory: home
        ))
        #expect(!GeneralSettings.isInApplicationsFolder(
            bundleURL: URL(fileURLWithPath: "/Users/example/Downloads/Mencal.app"), homeDirectory: home
        ))
        #expect(!GeneralSettings.isInApplicationsFolder(
            bundleURL: URL(fileURLWithPath: "/Applications"), homeDirectory: home
        ))
    }

    @Test func applicationsFolderCheckResolvesSymlinksOnBothSides() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("MencalAppCheck.\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let realHome = root.appendingPathComponent("RealHome", isDirectory: true)
        let realApps = realHome.appendingPathComponent("Applications", isDirectory: true)
        let appBundle = realApps.appendingPathComponent("Mencal.app", isDirectory: true)
        try fm.createDirectory(at: appBundle, withIntermediateDirectories: true)

        let linkedHome = root.appendingPathComponent("LinkedHome", isDirectory: true)
        try fm.createSymbolicLink(at: linkedHome, withDestinationURL: realHome)
        let linkedBundle = root.appendingPathComponent("LinkedMencal.app", isDirectory: true)
        try fm.createSymbolicLink(at: linkedBundle, withDestinationURL: appBundle)

        #expect(GeneralSettings.isInApplicationsFolder(bundleURL: linkedBundle, homeDirectory: linkedHome))
        #expect(GeneralSettings.isInApplicationsFolder(bundleURL: appBundle, homeDirectory: linkedHome))
    }

    @Test func recordedPreferenceEvaluatesCancelInvalidAndValidShortcuts() {
        #expect(GeneralSettings.recordedPreference(forKeyCode: 53, modifiers: []) == .cancel)
        #expect(GeneralSettings.recordedPreference(forKeyCode: 8, modifiers: []) == .invalid)
        #expect(GeneralSettings.recordedPreference(forKeyCode: 8, modifiers: [.shift]) == .invalid)
        #expect(GeneralSettings.recordedPreference(forKeyCode: 55, modifiers: [.command]) == .invalid)
        #expect(
            GeneralSettings.recordedPreference(forKeyCode: 8, modifiers: [.command, .option, .shift])
                == .record(HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.command, .option, .shift]))
        )
        for reservedKey: UInt16 in [4, 12, 13, 43, 46] {
            #expect(GeneralSettings.recordedPreference(forKeyCode: reservedKey, modifiers: [.command]) == .invalid)
            #expect(
                GeneralSettings.recordedPreference(forKeyCode: reservedKey, modifiers: [.command, .shift])
                    == .record(HotKeyPreference(isEnabled: true, keyCode: reservedKey, modifiers: [.command, .shift]))
            )
        }
    }
}
