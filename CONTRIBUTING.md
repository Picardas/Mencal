# Contributing to Mencal

See [Architecture, Security & Signing](docs/architecture.md) for prerequisites, project layout, and build/test commands.

## Setup & Signing

- Ad-hoc signing works out of the box for local builds and tests (`Config/Mencal.xcconfig`).
- For local team signing, create git-ignored `Config/Local.xcconfig` rather than editing `Config/Mencal.xcconfig`.

## Conventions

- **Pure Foundation `Mencal/Model/`:** Keep AppKit out of `Mencal/Model/` so model types stay free of UI dependencies.
- **Swift 6 concurrency:** Builds use Swift 6 with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and `SWIFT_APPROACHABLE_CONCURRENCY = YES` (`Tools/harness/Package.swift` enables `NonisolatedNonsendingByDefault` and `InferIsolatedConformances`). Keep pure model types `nonisolated` and `Sendable`, run EventKit work on `EventReader`'s serial `DispatchSerialQueue`, honor task cancellation on async reads, and avoid `Task.detached` with `nonisolated(unsafe)`.
- **Domain-grouped modules:** Add helpers to the matching domain file (`Logger(category:)` in `Mencal/System/CalendarApp.swift`, guarded AppKit hooks in `Mencal/System/MenuAppearanceTweaks.swift`, tick/next-event state in `Mencal/Model/NextEventSummary.swift`) instead of creating single-type micro-files.
- **Logging:** Use `Logger(category:)` from `Mencal/System/CalendarApp.swift` (subsystem `com.picardas.Mencal`). Annotate interpolations explicitly (`.private` for user/calendar text, `.public` for enums, counts, and error codes). Avoid silent `try?` on system calls; log errors and fall back cleanly.
- **US English:** Use US English in code, comments, docs, and `Localizable.xcstrings`. Dates and calendar systems follow the user's Language & Region via `CFBundleAllowMixedLocalizations`.

## Testing & Privacy

- Write tests with Swift Testing (`import Testing`) matching domain suites (`<Domain>Tests.swift`). Suites run headless and in parallel via `Tools/test-unit.sh` and inside the app via `Tools/test-app.sh`: use `NSApplication.shared` rather than `NSApp`, never order test windows in or activate the app, never instantiate `NSStatusBar.system.statusItem`, and never touch live EventKit calendars.
- Tests touching preferences must use `withTestDefaults` (`MencalTests/TestSupport.swift`), which isolates each suite in a temporary folder and cleans it up afterward.
- Never commit real calendar data, personal event text, machine-specific paths, or signing identities/team IDs.

## Private APIs

Prefer public system APIs. Any private detail introduced or updated requires:

1. An OS major-version gate (`supportedMajors`).
2. Runtime class and Objective-C type-encoding checks (`ObjCSignature`) with a clean fallback to AppKit behavior.
3. A user-configurable kill switch under `menu.disable…`.
4. Unit tests covering the guards and updated documentation in [docs/architecture.md](docs/architecture.md) and [SECURITY.md](SECURITY.md).
