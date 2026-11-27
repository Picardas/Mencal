import Carbon.HIToolbox
import Foundation
import Testing
@testable import Mencal

@Suite struct HotKeyPreferenceTests {
    @Test func defaultsToDisabledWithValidDefaultShortcut() {
        #expect(!HotKeyPreference.disabled.isEnabled)
        #expect(HotKeyPreference.disabled.isValid)
        #expect(HotKeyPreference.defaultShortcut.isEnabled)
        #expect(HotKeyPreference.defaultShortcut.isValid)
        #expect(HotKeyPreference.disabled.keyCode == HotKeyPreference.defaultShortcut.keyCode)
        #expect(HotKeyPreference.disabled.modifiers == HotKeyPreference.defaultShortcut.modifiers)
    }

    @Test func requiresAtLeastOnePrimaryModifierAndNonModifierKey() {
        #expect(!HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: []).isValid)
        #expect(!HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.shift]).isValid)

        #expect(HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.command]).isValid)
        #expect(HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.option]).isValid)
        #expect(HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.control]).isValid)
        #expect(HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.command, .shift]).isValid)
        #expect(HotKeyPreference(isEnabled: true, keyCode: 49, modifiers: [.control, .option]).isValid)

        // Bare modifier key codes (Cmd, Shift, CapsLock, Option, Control, Fn) are never valid targets.
        for modifierKeyCode: UInt16 in 54...63 {
            #expect(!HotKeyPreference(isEnabled: true, keyCode: modifierKeyCode, modifiers: [.command]).isValid)
        }
        // Unknown key codes are invalid.
        #expect(!HotKeyPreference(isEnabled: true, keyCode: 999, modifiers: [.command]).isValid)
    }

    @Test func formatsDisplayStringInMacOSModifierOrder() {
        let allModifiers = HotKeyPreference(
            isEnabled: true, keyCode: 8, modifiers: [.command, .shift, .option, .control]
        )
        #expect(allModifiers.displayString == "⌃⌥⇧⌘C")

        let defaultPref = HotKeyPreference.defaultShortcut
        #expect(defaultPref.displayString == "⌃⌥M")

        let spacePref = HotKeyPreference(isEnabled: true, keyCode: 49, modifiers: [.command, .shift])
        #expect(spacePref.displayString == "⇧⌘Space")

        let fnPref = HotKeyPreference(isEnabled: true, keyCode: 122, modifiers: [.option])
        #expect(fnPref.displayString == "⌥F1")

        let unknownKey = HotKeyPreference(isEnabled: true, keyCode: 999, modifiers: [.command])
        #expect(unknownKey.displayString.isEmpty)
    }

    @Test func loadsDisabledFromEmptyDefaultsAndRoundTripsSavedPreferences() {
        withTestDefaults { defaults in
            #expect(HotKeyPreference.load(from: defaults) == .disabled)

            let custom = HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.command, .option, .shift])
            custom.save(to: defaults)
            #expect(HotKeyPreference.load(from: defaults) == custom)

            var turnedOff = custom
            turnedOff.isEnabled = false
            turnedOff.save(to: defaults)
            #expect(HotKeyPreference.load(from: defaults) == turnedOff)
        }
    }

    @Test func sanitizesOutOfRangeValuesWhenLoadingFromDefaults() {
        withTestDefaults { defaults in
            defaults.set(true, forKey: HotKeyPreference.enabledKey)
            defaults.set(-1, forKey: HotKeyPreference.keyCodeKey)
            defaults.set(Int(HotKeyModifiers.command.rawValue) | (1 << 20), forKey: HotKeyPreference.modifiersKey)

            let loaded = HotKeyPreference.load(from: defaults)
            #expect(loaded.isEnabled)
            #expect(loaded.keyCode == HotKeyPreference.defaultShortcut.keyCode)
            #expect(loaded.modifiers == [.command])
            #expect(loaded.isValid)

            defaults.set(-5, forKey: HotKeyPreference.modifiersKey)
            let negativeModifiers = HotKeyPreference.load(from: defaults)
            #expect(negativeModifiers.modifiers.isEmpty)
            #expect(!negativeModifiers.isValid)
        }
    }

    @MainActor
    @Test func globalHotKeyRefusesDisabledAndInvalidPreferences() {
        let hotKey = GlobalHotKey()
        #expect(!hotKey.isRegistered)

        #expect(!hotKey.apply(.disabled) {})
        #expect(!hotKey.isRegistered)

        let invalid = HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.shift])
        #expect(!hotKey.apply(invalid) {})
        #expect(!hotKey.isRegistered)

        hotKey.unregister()
        #expect(!hotKey.isRegistered)
    }

    @Test func mapsHotKeyModifiersToCarbonFlags() {
        #expect(GlobalHotKey.carbonModifiers(from: []) == 0)
        #expect(GlobalHotKey.carbonModifiers(from: [.command]) == UInt32(cmdKey))
        #expect(GlobalHotKey.carbonModifiers(from: [.option]) == UInt32(optionKey))
        #expect(GlobalHotKey.carbonModifiers(from: [.control]) == UInt32(controlKey))
        #expect(GlobalHotKey.carbonModifiers(from: [.shift]) == UInt32(shiftKey))
        #expect(
            GlobalHotKey.carbonModifiers(from: [.command, .option, .control, .shift])
                == UInt32(cmdKey | optionKey | controlKey | shiftKey)
        )
    }

    @MainActor
    @Test func globalHotKeyRegistersIdempotentlyRebindsAndReportsFailure() {
        var registerCalls: [(keyCode: UInt32, modifiers: UInt32)] = []
        var unregisterCalls = 0
        var shouldSucceed = true

        let hotKey = GlobalHotKey(
            register: { keyCode, modifiers in
                registerCalls.append((keyCode, modifiers))
                return shouldSucceed
            },
            unregister: {
                unregisterCalls += 1
            }
        )

        let first = HotKeyPreference(isEnabled: true, keyCode: 46, modifiers: [.control, .option])
        #expect(hotKey.apply(first) {})
        #expect(hotKey.isRegistered)
        #expect(!hotKey.registrationFailed)
        #expect(registerCalls.count == 1)
        #expect(registerCalls[0].keyCode == 46)
        #expect(registerCalls[0].modifiers == UInt32(controlKey | optionKey))
        #expect(unregisterCalls == 0)

        // Idempotent no-op when applying the identical active preference.
        #expect(hotKey.apply(first))
        #expect(registerCalls.count == 1)
        #expect(unregisterCalls == 0)

        // Rebinding unregisters the old shortcut before registering the new one.
        let second = HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.command, .shift])
        #expect(hotKey.apply(second))
        #expect(unregisterCalls == 1)
        #expect(registerCalls.count == 2)
        #expect(registerCalls[1].keyCode == 8)
        #expect(registerCalls[1].modifiers == UInt32(cmdKey | shiftKey))
        #expect(hotKey.isRegistered)
        #expect(!hotKey.registrationFailed)

        // Failed registration marks registrationFailed and leaves no active shortcut.
        shouldSucceed = false
        let third = HotKeyPreference(isEnabled: true, keyCode: 12, modifiers: [.command])
        #expect(!hotKey.apply(third))
        #expect(unregisterCalls == 2)
        #expect(registerCalls.count == 3)
        #expect(!hotKey.isRegistered)
        #expect(hotKey.registrationFailed)

        // Disabling clears registrationFailed.
        #expect(!hotKey.apply(.disabled))
        #expect(!hotKey.registrationFailed)
        #expect(!hotKey.isRegistered)
    }

    @MainActor
    @Test func globalHotKeySuspendsAndResumesWithoutLosingDesiredPreference() {
        var registerCalls: [UInt32] = []
        var unregisterCalls = 0
        var shouldSucceed = true

        let hotKey = GlobalHotKey(
            register: { keyCode, _ in
                registerCalls.append(keyCode)
                return shouldSucceed
            },
            unregister: {
                unregisterCalls += 1
            }
        )

        let initial = HotKeyPreference(isEnabled: true, keyCode: 46, modifiers: [.control, .option])
        #expect(hotKey.apply(initial) {})
        #expect(hotKey.isRegistered)

        hotKey.setSuspended(true)
        #expect(hotKey.isSuspended)
        #expect(!hotKey.isRegistered)
        #expect(!hotKey.registrationFailed)
        #expect(unregisterCalls == 1)

        // Redundant suspend is a no-op.
        hotKey.setSuspended(true)
        #expect(unregisterCalls == 1)

        // Applying a new preference while suspended stores it without registering.
        let rebound = HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.command])
        #expect(hotKey.apply(rebound))
        #expect(!hotKey.isRegistered)
        #expect(!hotKey.registrationFailed)
        #expect(registerCalls == [46])

        // Resuming registers the stored desired preference once.
        hotKey.setSuspended(false)
        #expect(!hotKey.isSuspended)
        #expect(hotKey.isRegistered)
        #expect(!hotKey.registrationFailed)
        #expect(registerCalls == [46, 8])

        // Resuming when registration fails surfaces registrationFailed.
        hotKey.setSuspended(true)
        shouldSucceed = false
        hotKey.setSuspended(false)
        #expect(!hotKey.isRegistered)
        #expect(hotKey.registrationFailed)
    }

    @MainActor
    @Test func failedRegistrationDoesNotRetryIdenticalPreference() {
        var registerCalls: [(keyCode: UInt32, modifiers: UInt32)] = []
        var shouldSucceed = false

        let hotKey = GlobalHotKey(
            register: { keyCode, modifiers in
                registerCalls.append((keyCode, modifiers))
                return shouldSucceed
            },
            unregister: {}
        )

        let first = HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.command])
        #expect(!hotKey.apply(first))
        #expect(hotKey.registrationFailed)
        #expect(!hotKey.isRegistered)
        #expect(registerCalls.count == 1)

        // Repeatedly applying the exact failed preference must not re-invoke backend registration.
        #expect(!hotKey.apply(first))
        #expect(!hotKey.apply(first))
        #expect(hotKey.registrationFailed)
        #expect(!hotKey.isRegistered)
        #expect(registerCalls.count == 1)

        // Applying a different preference does attempt registration.
        let second = HotKeyPreference(isEnabled: true, keyCode: 9, modifiers: [.command])
        #expect(!hotKey.apply(second))
        #expect(hotKey.registrationFailed)
        #expect(registerCalls.count == 2)

        // Disabling clears the failure; re-enabling the prior failed preference tries once more.
        #expect(!hotKey.apply(.disabled))
        #expect(!hotKey.registrationFailed)
        shouldSucceed = true
        #expect(hotKey.apply(first))
        #expect(hotKey.isRegistered)
        #expect(!hotKey.registrationFailed)
        #expect(registerCalls.count == 3)
    }

    @Test func escapeKeyAndModifierOnlyShortcutsAreInvalid() {
        let escapeKeyCode: UInt16 = 53
        #expect(HotKeyPreference.keyName(for: escapeKeyCode) == nil)
        #expect(!HotKeyPreference(isEnabled: true, keyCode: escapeKeyCode, modifiers: []).isValid)
        #expect(!HotKeyPreference(isEnabled: true, keyCode: escapeKeyCode, modifiers: [.command]).isValid)
        #expect(!HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: []).isValid)
        #expect(!HotKeyPreference(isEnabled: true, keyCode: 8, modifiers: [.shift]).isValid)
    }
}
