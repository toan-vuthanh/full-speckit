# Research: Meeting Room Booking

## Decision: JSON file instead of SQLite

- **Chosen**: a single JSON file written atomically (temp file, then `os.replace`).
- **Why**: a few thousand bookings a year fit in memory; JSON is readable in reviews and diffs; no driver or schema migration.
- **Rejected**: SQLite. Better for concurrent writers, but this release targets one shared machine. Revisit if bookings move to a server (tracked as a follow-up, not in scope).

## Decision: half-open time intervals

- **Chosen**: a slot is `[start, end)`. Two slots overlap when `a.start < b.end and b.start < a.end`.
- **Why**: back-to-back meetings (09:00-10:00, then 10:00-11:00) are normal and must not conflict (spec edge case).

## Decision: standard library only

- **Chosen**: `argparse`, `dataclasses`, `datetime`, `json`, `uuid`.
- **Why**: customer machines are often offline or locked down; nothing to install keeps SC-001 achievable everywhere.
