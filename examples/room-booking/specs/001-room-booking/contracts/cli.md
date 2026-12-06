# CLI Contract: `python -m booking`

Global option: `--data PATH` (default: `$BOOKING_DATA`, else `bookings.json`).

| Command | Arguments | Success (exit 0, stdout) | Failure (exit 1, stderr) |
|---------|-----------|--------------------------|--------------------------|
| `book` | `--room R --organizer O --start YYYY-MM-DDTHH:MM --end YYYY-MM-DDTHH:MM` | `booked <id>: <room> <start>-<end> (<organizer>)` | `rejected: <reason>` (FR-002, FR-003) |
| `list` | `--room R --date YYYY-MM-DD` | One line per booking, `<id>  <HH:MM>-<HH:MM>  <organizer>`, ordered by start; `no bookings` when empty | `error: <reason>` for a bad date |
| `cancel` | `--id ID --organizer O` | `cancelled <id>` | `rejected: <reason>` (not found, or not the organizer: FR-005) |

Exit code 2 is reserved for usage errors (argparse).
