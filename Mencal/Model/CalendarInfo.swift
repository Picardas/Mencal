import CoreGraphics

/// One calendar, as listed in Settings.
nonisolated struct CalendarInfo: Identifiable, Sendable {
    let id: String
    /// Safe to display (see `DisplayText`).
    let title: String
    let account: String
    let color: CGColor
    /// How a hidden calendar is found again when its `id` changes (see `HiddenCalendars`): the
    /// identifier, the account's identifier, and the raw account and title.
    let identity: CalendarIdentity

    init(id: String, title: String, account: String, color: CGColor, identity: CalendarIdentity) {
        self.id = id
        self.title = title
        self.account = account
        self.color = color
        self.identity = identity
    }

    /// For tests: the identity from the shown values, with `sourceID` as its account's identifier.
    init(id: String, title: String, account: String, color: CGColor, sourceID: String = "") {
        self.init(id: id, title: title, account: account, color: color,
                  identity: CalendarIdentity(id: id, sourceID: sourceID, account: account, title: title))
    }
}
