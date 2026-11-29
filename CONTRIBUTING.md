# Contributing to Mencal

See [Architecture, Security & Signing](docs/architecture.md) for prerequisites, project layout, and build/test commands.

## Setup & Signing

- Ad-hoc signing works out of the box for local builds and tests (`Config/Mencal.xcconfig`).
- For local team signing, create git-ignored `Config/Local.xcconfig` rather than editing `Config/Mencal.xcconfig`.

## Conventions

- **Pure Foundation `Mencal/Model/`:** Keep AppKit out of `Mencal/Model/` so model types stay free of UI dependencies.
- **Swift 6 concurrency:** Builds use Swift 6 with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and `SWIFT_APPROACHABLE_CONCURRENCY = YES` (the harness's `Package.swift` enables the same `NonisolatedNonsendingByDefault` and `InferIsolatedConformances`). Keep pure model types `nonisolated` and `Sendable`, run all EventKit work on `EventReader`'s serial `DispatchSerialQueue`, honor task cancellation on async reads, and avoid `Task.detached` with `nonisolated(unsafe)`.
- **Logging:** Use `Logger(category:)` from `Mencal/System/Log.swift` (subsystem `com.picardas.Mencal`). Annotate interpolations explicitly (`.private` for user/calendar text, `.public` for enums, counts, and error codes). Avoid silent `try?` on system calls; log errors and fall back cleanly.
- **US English:** Use US English in code, comments, docs, and `Localizable.xcstrings`. Dates and calendar systems follow the user's Language & Region via `CFBundleAllowMixedLocalizations`.

## Testing & Privacy

- Write tests with Swift Testing (`import Testing`), one `<Type>Tests.swift` file per type with sentence-style test names. Every suite runs headless with `Tools/test-unit.sh` and inside the app with `Tools/test-app.sh`, in parallel, so a test can't rely on another having run first: use `NSApplication.shared` rather than `NSApp`, which the harness leaves nil until something creates the app object, and wait for asynchronous steps up to `mainActorWaitLimit`. Never order test windows in or activate the app.
- Tests touching preferences must use `withTestDefaults` (or `TestDefaults`, from `TestSupport.swift`), which keeps each suite in its own temporary folder and deletes it afterward, so nothing is left in Library/Preferences; to inspect what a test stored, run it with `KEEP_TEST_DEFAULTS=1` (`TEST_RUNNER_KEEP_TEST_DEFAULTS=1` for `Tools/test-app.sh`), which keeps the suites and prints their paths; never read live EventKit calendars in tests.
- Never commit real calendar data, personal event text, machine-specific paths, or signing identities/team IDs; use synthetic `.ics` generators in `Tools/fixtures/calendars/` for manual testing and screenshots.

## Private APIs

Prefer public system APIs. Any private detail introduced or updated requires:

1. An OS major-version gate (`supportedMajors`).
2. Runtime class and Objective-C type-encoding checks (`ObjCSignature`) with a clean fallback to AppKit behavior.
3. A user-configurable kill switch under `menu.disable…`.
4. Unit tests covering the guards and updated documentation in [docs/architecture.md](docs/architecture.md) and [SECURITY.md](SECURITY.md).
