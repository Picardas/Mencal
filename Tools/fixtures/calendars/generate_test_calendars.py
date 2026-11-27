#!/usr/bin/env python3
"""Generate .ics files for testing Mencal in Calendar.app.

Every date is relative to today, so you can re-run this later and the events
still land around the current date:

    python3 Tools/fixtures/calendars/generate_test_calendars.py            # dates around today
    python3 Tools/fixtures/calendars/generate_test_calendars.py 2026-12-01 # around another day
    python3 Tools/fixtures/calendars/generate_test_calendars.py --busy-year [day]  # only the busy-year set (06–08)

Import each file into its own new calendar so each gets its own color.
"""

from __future__ import annotations

import os
import random
import sys
import uuid
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

OUT = Path(__file__).resolve().parent
# The busy year is generated, never committed: it goes to MENCAL_FIXTURES_DIR (default <repo>/.build/fixtures/).
GENERATED = Path(os.environ.get("MENCAL_FIXTURES_DIR") or OUT.parents[2] / ".build" / "fixtures")
STAMP = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def fold(line: str) -> str:
    """RFC 5545 line folding at 75 octets."""
    data = line.encode("utf-8")
    if len(data) <= 75:
        return line
    parts, current = [], b""
    for char in line:
        encoded = char.encode("utf-8")
        limit = 75 if not parts else 74
        if len(current) + len(encoded) > limit:
            parts.append(current.decode("utf-8"))
            current = b""
        current += encoded
    parts.append(current.decode("utf-8"))
    return "\r\n ".join(parts)


def escape(text: str) -> str:
    return text.replace("\\", "\\\\").replace(";", "\\;").replace(",", "\\,").replace("\n", "\\n")


def local(dt: datetime) -> str:
    """Floating local time: imports at that wall-clock time on the Mac."""
    return dt.strftime("%Y%m%dT%H%M%S")


class Calendar:
    def __init__(self, filename: str, name: str, color: str, folder: Path = OUT):
        self.filename = filename
        self.folder = folder
        self.name = name
        self.color = color
        self.events: list[list[str]] = []

    def timed(self, title, day, start, end, *, location=None, rrule=None, notes=None, end_day=None, extra=()):
        """`start`/`end` are "HH:MM"; `end_day` defaults to `day`. `extra`
        holds further raw VEVENT lines (STATUS, ATTENDEE…)."""
        sh, sm = map(int, start.split(":"))
        eh, em = map(int, end.split(":"))
        begin = datetime(day.year, day.month, day.day, sh, sm)
        finish_day = end_day or day
        finish = datetime(finish_day.year, finish_day.month, finish_day.day, eh, em)
        self._add(title, [f"DTSTART:{local(begin)}", f"DTEND:{local(finish)}"], location, rrule, notes, extra)

    def utc(self, title, start: datetime, end: datetime, *, location=None, notes=None):
        fmt = "%Y%m%dT%H%M%SZ"
        self._add(title, [f"DTSTART:{start.strftime(fmt)}", f"DTEND:{end.strftime(fmt)}"], location, None, notes)

    def all_day(self, title, first: date, last: date | None = None, *, location=None, rrule=None, notes=None):
        """Inclusive `first`..`last`; iCalendar's DTEND is exclusive."""
        last = last or first
        self._add(
            title,
            [
                f"DTSTART;VALUE=DATE:{first.strftime('%Y%m%d')}",
                f"DTEND;VALUE=DATE:{(last + timedelta(days=1)).strftime('%Y%m%d')}",
            ],
            location,
            rrule,
            notes,
        )

    def _add(self, title, times, location, rrule, notes, extra=()):
        lines = ["BEGIN:VEVENT", f"UID:{uuid.uuid4()}@mencal.test", f"DTSTAMP:{STAMP}"]
        if title is not None:
            lines.append(f"SUMMARY:{escape(title)}")
        lines += times
        if rrule:
            lines.append(f"RRULE:{rrule}")
        if location:
            lines.append(f"LOCATION:{escape(location)}")
        if notes:
            lines.append(f"DESCRIPTION:{escape(notes)}")
        lines += extra
        lines.append("END:VEVENT")
        self.events.append(lines)

    def write(self):
        lines = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//Mencal//Test Data//EN",
            "CALSCALE:GREGORIAN",
            "METHOD:PUBLISH",
            f"X-WR-CALNAME:{escape(self.name)}",
            f"X-APPLE-CALENDAR-COLOR:{self.color}",
        ]
        for event in self.events:
            lines += event
        lines.append("END:VCALENDAR")
        self.folder.mkdir(parents=True, exist_ok=True)
        path = self.folder / self.filename
        path.write_bytes(("\r\n".join(fold(l) for l in lines) + "\r\n").encode("utf-8"))
        return path, len(self.events)


def main(today: date):
    d = lambda n: today + timedelta(days=n)  # noqa: E731
    weekday = today.weekday()  # Monday = 0
    monday = d(-weekday)

    # 1. Work: a normal weekday with overlaps, plus recurring meetings.
    work = Calendar("01-mencal-work.ics", "Mencal Test – Work", "#1BADF8")
    work.timed("Daily stand-up", monday - timedelta(days=14), "09:00", "09:15",
               rrule="FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR;COUNT=60", location="Huddle room")
    work.timed("Weekly planning", monday, "11:00", "12:00", rrule="FREQ=WEEKLY;BYDAY=MO;COUNT=12",
               location="Room 4.02")
    work.timed("1:1 with manager", today, "10:00", "10:30")
    work.timed("Design review", today, "13:00", "14:30", location="Studio, 3rd floor",
               notes="Overlaps with the next event on purpose.")
    work.timed("Customer call", today, "13:30", "14:00", location="https://example.com/meet/abc")
    work.timed("Write release notes", today, "16:00", "17:15")
    work.timed("Team drinks", today, "18:00", "20:00", location="The Corner Pub")
    work.timed("Sprint demo", d(2), "15:00", "16:00")
    work.timed("Quarterly review", d(9), "09:30", "12:00", location="Board room")
    work.all_day("Company offsite", d(14), d(15), location="Lisbon")
    work.timed("Retro", d(-3), "16:00", "17:00")

    # 2. Personal: all-day, multi-day, overnight and yearly events.
    personal = Calendar("02-mencal-personal.ics", "Mencal Test – Personal", "#FF2968")
    personal.all_day("Alex’s birthday", today, rrule="FREQ=YEARLY;COUNT=3")
    personal.all_day("Weekend away", d(3), d(6), location="Lake District")
    personal.timed("Gym", monday - timedelta(days=7), "07:00", "08:00",
                   rrule="FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT=30", location="Gym")
    personal.timed("Late dinner (crosses midnight)", today, "21:30", "01:00", end_day=d(1),
                   location="Bistro Nord")
    personal.timed("Dentist", d(1), "08:30", "09:00", location="Smile Dental, 12 High St")
    personal.timed("Morning run (finished)", today, "06:30", "07:15")
    personal.all_day("Bin day", d(1), rrule="FREQ=WEEKLY;COUNT=10")

    # 3. Busy day: more than six events tomorrow, to make the list scroll.
    busy = Calendar("03-mencal-busy-day.ics", "Mencal Test – Busy Day", "#63DA38")
    slots = [
        ("08:00", "08:30", "Coffee with Sam", None),
        ("08:45", "09:30", "Interview #1", "Zoom"),
        ("09:30", "10:15", "Interview #2", "Zoom"),
        ("10:30", "11:00", "Budget sync", None),
        ("11:00", "11:45", "Vendor demo", "Room 2.10"),
        ("12:00", "12:00", "Reminder: submit expenses (zero length)", None),
        ("12:30", "13:30", "Lunch", "Canteen"),
        ("14:00", "15:00", "Architecture deep-dive on the calendar sync engine "
                           "and offline caching strategy for the next release", None),
        ("15:15", "15:45", "🎉 Launch party prep", None),
        ("16:00", "16:30", "Συνάντηση ομάδας", "Αθήνα"),
        ("17:00", "17:30", "Wrap-up", None),
    ]
    for start, end, title, location in slots:
        busy.timed(title, d(1), start, end, location=location)
    busy.timed(None, d(1), "18:00", "18:30")  # no title → shown as "Untitled"

    # 4. Edge cases: boundaries, multi-day timed events, other time zones,
    #    and days at the edges of the month grid.
    edge = Calendar("04-mencal-edge-cases.ics", "Mencal Test – Edge Cases", "#CC73E1")
    edge.timed("Hackathon (3 days, timed)", d(-1), "15:00", "11:00", end_day=d(1),
               notes="Today shows All-day; tomorrow shows Until 11:00.")
    edge.timed("Midnight release", d(2), "00:00", "00:30")
    edge.timed("Last call", d(2), "23:30", "23:59")
    edge.utc("New York sync (09:00 EST)",
             datetime(d(4).year, d(4).month, d(4).day, 14, 0, tzinfo=timezone.utc),
             datetime(d(4).year, d(4).month, d(4).day, 15, 0, tzinfo=timezone.utc),
             notes="Stored in UTC; should appear in your local time.")
    edge.utc("Tokyo call (09:00 JST)",
             datetime(d(5).year, d(5).month, d(5).day, 0, 0, tzinfo=timezone.utc),
             datetime(d(5).year, d(5).month, d(5).day, 1, 0, tzinfo=timezone.utc))

    first_of_month = today.replace(day=1)
    next_month = (first_of_month + timedelta(days=32)).replace(day=1)
    last_of_month = next_month - timedelta(days=1)
    edge.all_day("Last day of previous month", first_of_month - timedelta(days=1))
    edge.timed("First of next month", next_month, "10:00", "11:00")
    edge.all_day("Spans the month boundary", last_of_month - timedelta(days=2), next_month + timedelta(days=2))
    edge.all_day("Two-week project", d(-10), d(3))
    edge.all_day("New Year's Day", date(today.year + 1, 1, 1))

    # 5. Hostile: what a spammy invitation or a broken feed might contain.
    #    Mencal must stay responsive and show the text as plain text.
    #    The calendar's own name is hostile too (it shows in Settings).
    hostile = Calendar("05-mencal-hostile.ics",
                       "Mencal Test – Hostile \u202Edesrever\u202C " + "n" * 300, "#8E8E93")
    hostile.timed("Long title " + "x" * 20_000, d(1), "09:00", "10:00",
                  notes="20,000-character title.")
    hostile.timed("Z\u0337\u0353a\u0336\u0331l\u0334\u0359g\u0338\u0326o\u0335\u0354 text", d(1), "10:00", "10:30")
    hostile.timed("Right-to-left \u202Eoverride\u202C in title", d(1), "11:00", "11:30")
    hostile.timed("**Markdown** [link](https://example.com) %@ %n %s", d(1), "12:00", "12:30",
                  location="**bold** %@")
    hostile.timed("End before start", d(1), "15:00", "14:00")
    hostile.timed("Heavy marks " + ("a" + "\u0301" * 2000) * 10, d(1), "16:00", "16:30",
                  notes="20,000 combining accents stacked on ten letters.")
    hostile.timed("Huge location", d(1), "17:00", "17:30", location="Room " + "y" * 10_000)
    hostile.timed(" \t \u200B ", d(1), "18:00", "18:30", notes="Blank-looking title: shows as Untitled.")
    hostile.timed(" " * 300 + "Leading spaces", d(1), "19:00", "19:30")
    hostile.timed("Cancelled meeting (hidden)", d(2), "09:00", "10:00", extra=["STATUS:CANCELLED"])
    hostile.timed("Declined invitation", d(2), "11:00", "12:00", extra=[
        # As in the committed 05-mencal-hostile.ics (regenerating it would move every date).
        "ORGANIZER;CN=Organiser:mailto:organiser@example.com",
        # Hidden only if this address is one of your own (System Settings ›
        # Internet Accounts), as Calendar.app decides who "you" are.
        "ATTENDEE;CN=You;PARTSTAT=DECLINED:mailto:you@example.com",
    ])
    for n in range(1500):
        # Many overlapping multi-week events, as an invitation flood would add.
        hostile.all_day(f"Spam {n}", d(-14 + n % 7), d(14 + n % 7))

    for calendar in (work, personal, busy, edge, hostile):
        path, count = calendar.write()
        print(f"{path.name}: {count} events")


def busy_year(today: date):
    """A busy year, for measuring Mencal with realistic load: three calendars from the start of last
    month to 12 months ahead, about 8–15 timed events a weekday and 2–5 at weekends (about half with
    a location), some all-day and multi-day events, a few long recurring series and the odd very
    long title. Made up, and the same every time for a given day (a fixed seed)."""
    rng = random.Random(f"mencal-busy-year-{today.isoformat()}")
    start = (today.replace(day=1) - timedelta(days=1)).replace(day=1)
    end = date(today.year + 1, today.month, 1) + timedelta(days=31)
    end = end.replace(day=1) - timedelta(days=1)  # the last day of the 12th month ahead
    work = Calendar("06-mencal-busy-work.ics", "Mencal Test – Busy Work", "#0A84FF", GENERATED)
    team = Calendar("07-mencal-busy-team.ics", "Mencal Test – Busy Team", "#30D158", GENERATED)
    home = Calendar("08-mencal-busy-home.ics", "Mencal Test – Busy Home", "#FF9F0A", GENERATED)
    work_titles = ["Design review", "Customer call", "Budget sync", "Interview", "Planning", "Roadmap check-in",
                   "Code review", "Hiring panel", "Vendor demo", "Security review", "Support escalation",
                   "Quarterly prep", "Partner sync", "Data review", "Launch readiness", "Office hours"]
    team_titles = ["Team sync", "Pairing session", "Retro", "Demo prep", "Lunch and learn", "Mentoring",
                   "Onboarding", "Bug triage", "Brainstorm", "Release check"]
    home_titles = ["Gym", "Swimming", "Groceries", "Piano lesson", "Dinner with friends", "School run",
                   "Book club", "Doctor", "Haircut", "Bike service", "Call family", "Cinema", "Park run"]
    places = ["Room 2.10", "Room 4.02", "Huddle room", "Video call", "Main office", "Studio, 3rd floor",
              "Café", "Library", "Town hall", "Community center", "Leisure center", "High Street"]
    counts = {"timed": 0, "recurring occurrences": 0, "all-day": 0}

    def long_title(title):
        return title + " — " + " ".join(rng.choice(work_titles).lower() for _ in range(40))

    def add_timed(calendar, titles, day, begin, minutes):
        title = rng.choice(titles)
        if rng.random() < 0.005:
            title = long_title(title)
        finish = begin + minutes
        if finish >= 24 * 60:
            return begin
        calendar.timed(title, day, f"{begin // 60:02d}:{begin % 60:02d}", f"{finish // 60:02d}:{finish % 60:02d}",
                       location=rng.choice(places) if rng.random() < 0.5 else None)
        counts["timed"] += 1
        return finish

    day = start
    while day <= end:
        is_weekend = day.weekday() >= 5
        total = rng.randint(2, 5) if is_weekend else rng.randint(8, 15)
        # Spread over the day, from about 07:00, with short gaps; some overlap on busy days.
        minute = 7 * 60 + rng.choice([0, 15, 30])
        for n in range(total):
            calendar, titles = ((home, home_titles) if is_weekend or n % 5 == 4
                                else (team, team_titles) if n % 3 == 2 else (work, work_titles))
            begin = minute - (rng.choice([0, 0, 0, 15, 30]) if n else 0)
            minute = add_timed(calendar, titles, day, begin, rng.choice([15, 30, 30, 45, 60, 60, 90])) \
                + rng.choice([0, 0, 15, 30])
        day += timedelta(days=1)

    # Long recurring series, which EventKit expands into occurrences. Each starts on a day it recurs on:
    # RFC 5545 leaves a DTSTART that doesn't match its rule undefined.
    def first_on(days):
        """The first day from `start` whose weekday (Monday = 0) is in `days`."""
        return next(start + timedelta(days=n) for n in range(7) if (start + timedelta(days=n)).weekday() in days)

    weekdays = sum(1 for n in range((end - start).days + 1) if (start + timedelta(days=n)).weekday() < 5)
    weeks = (end - start).days // 7 + 1
    work.timed("Daily stand-up", first_on({0, 1, 2, 3, 4}), "09:00", "09:15", location="Huddle room",
               rrule=f"FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR;COUNT={weekdays}")
    work.timed("1:1", first_on({1}), "14:00", "14:30", rrule=f"FREQ=WEEKLY;BYDAY=TU;COUNT={weeks}")
    home.timed("Gym", first_on({0, 2, 4}), "07:00", "07:45", location="Leisure center",
               rrule=f"FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT={weeks * 3}")
    team.timed("Sprint planning", first_on({0}), "10:00", "11:00",
               rrule=f"FREQ=WEEKLY;INTERVAL=2;BYDAY=MO;COUNT={weeks // 2}")
    counts["recurring occurrences"] = weekdays + weeks + weeks * 3 + weeks // 2

    # All-day and multi-day events: deadlines, trips, conferences, holidays.
    day = start
    while day <= end:
        if rng.random() < 0.12:
            work.all_day(rng.choice(["Deadline", "Release day", "Out of office", "Company holiday"]), day)
            counts["all-day"] += 1
        if rng.random() < 0.03:
            home.all_day(rng.choice(["Trip", "Visiting family", "Holiday"]), day, day + timedelta(days=rng.randint(2, 9)),
                         location=rng.choice(["Coast", "Mountains", "Countryside"]))
            counts["all-day"] += 1
        if rng.random() < 0.015:
            team.all_day("Conference", day, day + timedelta(days=rng.randint(1, 3)), location="Convention center")
            counts["all-day"] += 1
        day += timedelta(days=1)

    for calendar in (work, team, home):
        path, count = calendar.write()
        print(f"{path.name}: {count} events")
    print(f"From {start} to {end}: about {sum(counts.values())} occurrences ({counts})")


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if a != "--busy-year"]
    base = date.fromisoformat(args[0]) if args else date.today()
    busy_year(base) if "--busy-year" in sys.argv else main(base)
