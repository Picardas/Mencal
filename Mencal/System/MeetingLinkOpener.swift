import AppKit
import Foundation
import os

/// Validates and opens meeting URLs asynchronously via `NSWorkspace`.
enum MeetingLinkOpener {
    typealias Opener = @MainActor (URL, @escaping @Sendable ((any Error)?) -> Void) -> Void

    private nonisolated static let log = Logger(category: "MeetingLink")

    /// `NSWorkspace`'s asynchronous URL opener used outside tests.
    static let workspaceOpener: Opener = { url, done in
        NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            done(error)
        }
    }

    /// Validates `url` with `MeetingLink.validated(_:)` and opens it via `opener`.
    /// Returns `true` when `url` is allowlisted and dispatched, or `false` when rejected.
    @discardableResult
    static func open(_ url: URL, opener: @escaping Opener = workspaceOpener) -> Bool {
        guard let valid = MeetingLink.validated(url) else {
            log.error("Refused to open untrusted meeting URL")
            return false
        }
        opener(valid) { error in
            guard let error else { return }
            let nsError = error as NSError
            log.error("Couldn't open meeting link: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)")
        }
        return true
    }
}
