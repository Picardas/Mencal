# Security Policy

## Read-Only Calendar Guarantee

macOS has no read-only Calendar permission; EventKit requires Full Access to read events. By construction, Mencal never creates, modifies, or deletes calendar data:

- All EventKit reads live in `EventReader` (`Mencal/System/EventReader.swift`), which uses read APIs only and returns immutable value copies (`CalendarInfo`, `CalendarEvent`).
- `EventReader` never calls `save`, `remove`, or `commit` on `EKEventStore`; edits happen in the user's chosen calendar app.

## Sandboxing & Entitlements

- **App Sandbox** (`com.apple.security.app-sandbox = true`), **Hardened Runtime** (`ENABLE_HARDENED_RUNTIME = YES`), and **Calendars-only entitlement** (`com.apple.security.personal-information.calendars = true` in `Mencal/Mencal.entitlements`).
- No network, location, contacts, Accessibility, Input Monitoring, or screen-recording entitlements. The optional global shortcut (off by default) uses public Carbon `InstallEventHandler` and `RegisterEventHotKey` APIs (`GlobalHotKey`) inside the sandbox without reading other apps' keystrokes.
- Release builds set `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO` so debug entitlements like `get-task-allow` never ship.

## Screen-Lock Cache Clearing

Mencal clears its in-memory event cache on screen lock (`com.apple.screenIsLocked`) and under memory pressure (`DispatchSourceMemoryPressure`), so private event titles, times, and locations are not retained while locked.

## Untrusted `.ics` & Calendar Feed Handling

- **Plain-text single-line sanitization:** Calendar/account names, titles, and locations are flattened to one line, stripped of bidirectional embeddings, overrides, and isolates and of invisible formatting characters (keeping only a zero-width joiner or non-joiner directly after a visible character, for emoji sequences and Persian or Indic text, and single direction marks), and capped at `200` Unicode scalars (`DisplayText`) before storage, then rendered as plain text.
- **Volume caps:** Per-day kept occurrences are capped at 100 all-day and 100 timed events (`EventLayout`).
- **Meeting links:** `MeetingLink` (`Mencal/Model/MeetingLink.swift`) validates scheme (`https`, `zoommtg`, `facetime`, `facetime-audio`) and host allowlists for `https` and `zoommtg` (matched on the IDNA ASCII host, which must be letters, digits, and hyphens only, so percent-escaped delimiters are rejected)—rejecting userinfo spoofing, non-standard ports, and unsafe scalars, bounded to `16,384` scanned scalars—before showing a **Join** button. `facetime` and `facetime-audio` links must name a single phone number (7–15 digits) or email address, with no path, query, or fragment. `zoommtg` query parameters are passed to the Zoom app as-is.
- **Deep links:** `ical://ekevent/` and `calshow:` links are sent only to `/System/Applications/Calendar.app` (only when `com.apple.iCal` resolves to exactly `/System/Applications/Calendar.app` on the Signed System Volume, with event IDs percent-encoded to RFC 3986 unreserved characters); third-party calendar apps are opened without passing event data.

## Private AppKit Hooks (Guarded, macOS 27 Only)

Three guarded, non-swizzled macOS 27 (`27...27`) hooks style and position `NSMenu` like Apple's menu bar panels (with fallback to standard AppKit behavior on any mismatch; distributed directly rather than via the Mac App Store):

- **`MenuGlassCorner`:** Sets `cornerRadius` from `12` to `16` pt on `AppKit._NSGlassEffectWindow`'s `NSGlassEffectView` only when `!isVisible && hasParent`.
- **`MenuGrayHighlight`:** Checks `NSMenu._cocoaImplIfExists` and `NSContextMenuImpl.presentationOptions` / `setPresentationOptions:` type encodings via `ObjCSignature` before setting bit `2` (`unemphasizedHighlight`).
- **`MenuCornerAlignment`:** Checks `NSMenu._cocoaImplIfExists`, that the impl is `NSContextMenuImpl` before reading its `presentationContext` (type encoding checked via `ObjCSignature`), and that the context is `NSMenuContext` with the traced `setPositioningRect:` type encoding, before calling the `setPositioningRect:` implementation directly to write a button-local `positioningRect` (or `.zero` when the menu fits natively).
- See [Kill switches](docs/architecture.md#kill-switches) to disable any hook via launch argument or sandbox container defaults.

## Reporting a Vulnerability

Do not report security vulnerabilities in public issues or pull requests. Report privately via GitHub Security Advisories with a description and impact, minimal reproduction steps (using synthetic `.ics` data where applicable), and your macOS version and build configuration.
