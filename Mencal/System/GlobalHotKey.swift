import Carbon.HIToolbox
import Foundation
import Observation
import os

/// Registers an optional system-wide keyboard shortcut using public Carbon `RegisterEventHotKey`
/// APIs (no Accessibility permission required).
@Observable
final class GlobalHotKey {
    typealias RegisterBackend = (_ keyCode: UInt32, _ carbonModifiers: UInt32) -> Bool
    typealias UnregisterBackend = () -> Void

    private static let log = Logger(category: "GlobalHotKey")
    /// Four-character signature `'MNCL'` identifying Mencal's Carbon hot keys.
    private static let signature: OSType = 0x4D4E434C
    private static var nextID: UInt32 = 1

    @ObservationIgnored private let id: UInt32
    @ObservationIgnored private var eventHandlerRef: EventHandlerRef?
    @ObservationIgnored private var hotKeyRef: EventHotKeyRef?
    @ObservationIgnored private var desiredPreference: HotKeyPreference?
    @ObservationIgnored private var storedHandler: (() -> Void)?
    @ObservationIgnored private let registerBackend: RegisterBackend?
    @ObservationIgnored private let unregisterBackend: UnregisterBackend?
    @ObservationIgnored private var isBackendRegistered = false

    private(set) var registrationFailed = false
    private(set) var isSuspended = false

    /// Whether a global hot key is currently registered with macOS.
    var isRegistered: Bool { hotKeyRef != nil || isBackendRegistered }

    init(
        register: RegisterBackend? = nil,
        unregister: UnregisterBackend? = nil
    ) {
        id = Self.nextID
        Self.nextID &+= 1
        registerBackend = register
        unregisterBackend = unregister
    }

    isolated deinit {
        unregister()
    }

    /// Replaces any active registration with `preference`. Returns `true` if suspended, already
    /// matching the active/disabled state, or registered; `false` if disabled, invalid, already
    /// failed for the same preference, or rejected by Carbon.
    @discardableResult
    func apply(_ preference: HotKeyPreference, handler: (() -> Void)? = nil) -> Bool {
        if let handler {
            storedHandler = handler
        }
        if isSuspended {
            desiredPreference = preference
            registrationFailed = false
            return true
        }
        if preference == desiredPreference {
            if isRegistered || !preference.isEnabled {
                return true
            }
            if registrationFailed {
                return false
            }
        }

        unregisterCarbon()
        desiredPreference = preference
        guard preference.isEnabled, preference.isValid else {
            registrationFailed = false
            return false
        }

        let ok = registerCarbon(for: preference)
        registrationFailed = !ok
        return ok
    }

    /// Synchronously fires the stored handler for unit/live tests when active and unsuspended.
    func triggerForTesting() {
        guard !isSuspended, isRegistered else { return }
        storedHandler?()
    }

    /// Temporarily suspends active registration without clearing the desired preference or handler.
    func setSuspended(_ suspended: Bool) {
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        if suspended {
            unregisterCarbon()
            return
        }
        guard let pref = desiredPreference, pref.isEnabled, pref.isValid else {
            registrationFailed = false
            return
        }
        let ok = registerCarbon(for: pref)
        registrationFailed = !ok
    }

    /// Unregisters the hot key and clears the desired preference, handler, and failure state.
    func unregister() {
        unregisterCarbon()
        desiredPreference = nil
        storedHandler = nil
        registrationFailed = false
    }

    private func registerCarbon(for preference: HotKeyPreference) -> Bool {
        let keyCode = UInt32(preference.keyCode)
        let modifiers = Self.carbonModifiers(from: preference.modifiers)
        if let registerBackend {
            let ok = registerBackend(keyCode, modifiers)
            isBackendRegistered = ok
            return ok
        }

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var installedHandler: EventHandlerRef?
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.eventCallback,
            1,
            &eventSpec,
            Unmanaged.passUnretained(self).toOpaque(),
            &installedHandler
        )
        guard installStatus == OSStatus(noErr), let installedHandler else {
            Self.log.error("InstallEventHandler failed: \(installStatus, privacy: .public)")
            return false
        }

        var registeredHotKey: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let registerStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &registeredHotKey
        )
        guard registerStatus == OSStatus(noErr), let registeredHotKey else {
            RemoveEventHandler(installedHandler)
            Self.log.error("RegisterEventHotKey failed: \(registerStatus, privacy: .public)")
            return false
        }

        eventHandlerRef = installedHandler
        hotKeyRef = registeredHotKey
        return true
    }

    private func unregisterCarbon() {
        if isBackendRegistered {
            unregisterBackend?()
            isBackendRegistered = false
        }
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func handleEvent(signature: OSType, id: UInt32) -> OSStatus {
        guard signature == Self.signature, id == self.id else {
            return OSStatus(eventNotHandledErr)
        }
        storedHandler?()
        return OSStatus(noErr)
    }

    nonisolated static func carbonModifiers(from modifiers: HotKeyModifiers) -> UInt32 {
        var flags: UInt32 = 0
        if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
        if modifiers.contains(.option) { flags |= UInt32(optionKey) }
        if modifiers.contains(.control) { flags |= UInt32(controlKey) }
        if modifiers.contains(.shift) { flags |= UInt32(shiftKey) }
        return flags
    }

    /// Non-capturing C callback invoked on the main Carbon event loop.
    private nonisolated static let eventCallback: EventHandlerUPP = { _, event, userData in
        guard let event, let userData else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == OSStatus(noErr) else { return status }

        let signature = hotKeyID.signature
        let id = hotKeyID.id
        let rawAddress = UInt(bitPattern: userData)
        return MainActor.assumeIsolated {
            guard let pointer = UnsafeMutableRawPointer(bitPattern: rawAddress) else {
                return OSStatus(eventNotHandledErr)
            }
            let instance = Unmanaged<GlobalHotKey>.fromOpaque(pointer).takeUnretainedValue()
            return instance.handleEvent(signature: signature, id: id)
        }
    }
}
