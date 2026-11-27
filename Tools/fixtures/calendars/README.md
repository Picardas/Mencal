# Fixtures: test calendars

Five committed `.ics` files plus three generated `--busy-year` load files, with events placed around **today**, for testing Mencal in Calendar.app.

| File | Calendar | What it tests |
|---|---|---|
| `01-mencal-work.ics` | Work (blue) | Normal weekday: recurring stand-up, overlapping meetings, locations, evening event, past/future days |
| `02-mencal-personal.ics` | Personal (pink) | All-day & multi-day events, yearly birthday, midnight-crossing event, finished morning event (*earlier events*) |
| `03-mencal-busy-day.ics` | Busy Day (green) | 12 events tomorrow (*more events* submenu), long title, emoji, Greek text, zero-length & untitled events |
| `04-mencal-edge-cases.ics` | Edge Cases (purple) | 3-day timed event, midnight/23:30 events, UTC events (NY/Tokyo), grid leading/trailing days, month-boundary all-day, Jan 1 |
| `05-mencal-hostile.ics` | Hostile (gray) | Hostile calendar name, 20k-char & Zalgo titles, RTL override, huge location, blank/Markdown/format titles, end-before-start, canceled/declined (`you@example.com`), 1,500 overlapping events (import alone, delete after) |
| `06–08-mencal-busy-*.ics` | Busy Work / Team / Home | `--busy-year` load set (~4,500 occurrences over 13 months: recurring series, multi-day, long titles); import all three, delete after measuring |

## Importing

Choose **File › Import…** in Calendar.app for each file, pick **New Calendar** under **On My Mac** (not iCloud), and delete the *Mencal Test – …* calendars when finished.

## Regenerating

Refresh the 5 committed files (optionally centered on a given date), or generate the git-ignored `--busy-year` files into `.build/fixtures/` (override with `MENCAL_FIXTURES_DIR`):

```bash
python3 Tools/fixtures/calendars/generate_test_calendars.py                # refresh 01–05 around today
python3 Tools/fixtures/calendars/generate_test_calendars.py 2027-01-15     # refresh 01–05 around a date
python3 Tools/fixtures/calendars/generate_test_calendars.py --busy-year    # generate 06–08
```

Everything here is synthetic; scrub any recorded fixture before committing and take documentation screenshots from these calendars only.
