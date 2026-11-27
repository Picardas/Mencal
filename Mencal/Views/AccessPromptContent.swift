import Foundation

/// What the menu says in place of events when it can't read them, and what its button does, for
/// each kind of calendar access.
struct AccessPromptContent {
    enum Action: Equatable {
        case requestAccess
        case openPrivacySettings
    }

    let message: LocalizedStringResource
    /// Nil when there's nothing the user can do here (access managed by an administrator).
    let action: Action?

    /// Nil when access is granted.
    init?(_ access: CalendarStore.Access) {
        switch access {
        case .granted:
            return nil
        case .notDetermined:
            message = "Mencal only reads your calendars. Changes are always made in your calendar app."
            action = .requestAccess
        case .denied:
            message = "Mencal needs access to your calendars. Turn it on in Privacy & Security, then reopen this menu."
            action = .openPrivacySettings
        case .writeOnly:
            message = "Mencal can only add events with this access, so it can't show them. Choose Full Access in Privacy & Security, then reopen this menu."
            action = .openPrivacySettings
        case .restricted:
            message = "Calendar access is managed by your administrator."
            action = nil
        }
    }
}
