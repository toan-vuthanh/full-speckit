# Data Model: Meeting Room Booking

## Booking

| Field | Type | Rules |
|-------|------|-------|
| `id` | string, 8 hex characters | Generated on creation; unique |
| `room` | string | Required, trimmed, compared case-insensitively |
| `organizer` | string | Required, trimmed, compared case-insensitively when cancelling (FR-005) |
| `start` | local datetime, minute precision | 08:00 or later (FR-003) |
| `end` | local datetime, minute precision | After `start`, same day, 18:00 or earlier, at most 4 hours after `start` (FR-003) |

Invariant: no two bookings of the same room overlap, using half-open intervals (FR-002).

## File format (FR-006)

```json
{
  "version": 1,
  "bookings": [
    {"id": "3f2a9c1e", "room": "Hanoi", "organizer": "An",
     "start": "2026-12-07T09:00", "end": "2026-12-07T10:00"}
  ]
}
```

A missing file is read as an empty list. Unknown fields are ignored on read and dropped on the next write.
