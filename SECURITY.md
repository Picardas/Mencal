# Security Policy

## Read-Only Calendar Guarantee

macOS has no read-only Calendar permission; EventKit requires Full Access to read events. By construction, Mencal never creates, modifies, or deletes calendar data:

- All EventKit reads live in `EventReader` (`Mencal/System/EventReader.swift`), which uses read APIs only and returns immutable value copies (`CalendarInfo`, `CalendarEvent`).
- `EventReader` never calls `save`, `remove`, or `commit` on `EKEventStore`; edits happen in the user's chosen calendar app.
- Optional new-event handoff (`⌥`-double-click, `⌥Return`, or the `⌥` alternate menu item) writes a minimal, data-free RFC 5545 `.ics` template in Mencal's sandbox temporary folder (`NewEventTemplates`) with no `METHOD`, `ORGANIZER`, or `ATTENDEE` fields and hands it to the calendar app, which prompts and performs any write. Mencal deletes the temporary file automatically after handoff and sweeps leftovers on launch.

## Sandboxing & Entitlements

- **App Sandbox** (`com.apple.security.app-sandbox = true`), **Hardened Runtime** (`ENABLE_HARDENED_RUNTIME = YES`), and **Calendars-only entitlement** (`com.apple.security.personal-information.calendars = true` in `Mencal/Mencal.entitlements`).
- No network, location, contacts, Accessibility, Input Monitoring, or screen-recording entitlements. The optional global shortcut (off by default) uses public Carbon `InstallEventHandler` and `RegisterEventHotKey` APIs (`GlobalHotKey`) inside the sandbox without reading other apps' keystrokes.
- Release builds set `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO` so debug entitlements like `get-task-allow` never ship.

## Screen-Lock & Memory Cache Clearing

`CalendarStore` (`Mencal/System/CalendarStore.swift`) clears in-memory caches on screen lock (`com.apple.screenIsLocked`), console switch (`NSWorkspace.sessionDidResignActiveNotification`), and memory pressure (`DispatchSourceMemoryPressure`), and verifies `CGSessionCopyCurrentDictionary()` before unlocking. `StatusItemController`, `CalendarMenuView`, and `MenuBarSettings` cancel active loads, dismiss open menus, and clear cached snapshots on lock so private event text is not retained while locked.

## Untrusted Calendar Feed Handling

- **Plain-text single-line sanitization:** Calendar/account names, titles, and locations are flattened to one line, stripped of bidirectional embeddings, overrides, and isolates and of invisible formatting characters (keeping only valid ZWJ/ZWNJ, non-stacked direction marks, and flag tags), and capped at `200` Unicode scalars (`DisplayText`) before storage, then rendered as plain text.
- **Volume caps:** Per-day kept occurrences are capped at 100 all-day and 100 timed events (`EventLayout`).
- **Meeting links:** `MeetingLink` (`Mencal/Model/MeetingLink.swift`) validates scheme (`https`, `zoommtg`, `facetime`, `facetime-audio`) and host/path allowlists across 7 providers—Zoom (`zoom.us`, `zoom.com`, `zoomgov.com`, `zoommtg://`), Google Meet (`meet.google.com`), Microsoft Teams (`teams.microsoft.com`, `teams.live.com`, `teams.microsoft.us`), Webex (`webex.com`), FaceTime (`facetime.apple.com/join…`, `facetime://`, `facetime-audio://`), WhatsApp (`call.whatsapp.com`), and Discord (`discord.com` `/events/`, `/channels/`, `/invite/` and `discord.gg`)—matched on the IDNA ASCII host (letters, digits, and hyphens only, so percent-escaped delimiters are rejected). It rejects userinfo spoofing, non-standard ports, unsafe scalars, dot-segment path traversals, non-meeting paths, and non-join `zoommtg` actions, bounded to `16,384` scanned scalars, before showing a **Join** button. `facetime` and `facetime-audio` links must name a single phone number (7–15 digits) or email address, with no path, query, or fragment.
- **SSV-pinned system targets & deep links:** `ical://ekevent/` and `ical://date/` (with `&view=day` for Day view) links open only `/System/Applications/Calendar.app` on the Signed System Volume (`isProtectedResolvedSystemAppURL`), with event IDs percent-encoded to RFC 3986 unreserved characters. Optional new-event `.ics` templates open only in SSV-pinned Apple Calendar or a LaunchServices-verified `.ics`-capable default calendar app (`appSupportsICS`), and are deleted automatically after handoff, on open failure, and on launch. `facetime://` routes to SSV-pinned `/System/Applications/FaceTime.app`, `facetime-audio://` routes to the SSV-verified macOS audio-calling handler (`/System/Library/CoreServices/MacInCallService.app`, or SSV-protected `FaceTime.app` / `Phone.app`), Privacy settings deep-links route to SSV-pinned `/System/Applications/System Settings.app`, and `zoommtg://` links route to `us.zoom.xos`. Third-party calendar apps are opened without passing existing event data.

## Private AppKit Hooks (Guarded, macOS 27 Only)

Three guarded, non-swizzled macOS 27 (`27...27`) hooks live in `Mencal/System/MenuAppearanceTweaks.swift` to style and position `NSMenu` like Apple's menu bar panels (with fallback to standard AppKit behavior on any mismatch; distributed directly rather than via the Mac App Store):

- **`MenuGlassCorner`:** Sets `cornerRadius` from `12` to `16` pt on `AppKit._NSGlassEffectWindow`'s `NSGlassEffectView` only when `!isVisible && hasParent`.
- **`MenuGrayHighlight`:** Checks `NSMenu._cocoaImplIfExists` and `NSContextMenuImpl.presentationOptions` / `setPresentationOptions:` type encodings via `ObjCSignature` before setting bit `2` (`unemphasizedHighlight`).
- **`MenuCornerAlignment`:** Checks `NSMenu._cocoaImplIfExists`, that the impl is `NSContextMenuImpl` before reading its `presentationContext` (type encoding checked via `ObjCSignature`), and that the context is `NSMenuContext` with the traced `setPositioningRect:` type encoding, before calling the `setPositioningRect:` implementation directly to write a button-local `positioningRect` (or `.zero` when the menu fits natively).
- See [Kill Switches](docs/architecture.md#kill-switches) to disable any hook via launch argument or defaults.

## Reporting a Vulnerability

Do not report security vulnerabilities in public issues or pull requests. Report privately via GitHub Security Advisories with a description and impact, minimal reproduction steps (using synthetic event data where applicable), and your macOS version and build configuration.
