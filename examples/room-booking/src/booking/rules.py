"""Pure booking rules: FR-002 (no overlap) and FR-003 (slot rules)."""
import datetime

OPENS = datetime.time(8, 0)
CLOSES = datetime.time(18, 0)
MAX_LENGTH = datetime.timedelta(hours=4)


class BookingError(ValueError):
    """A request that breaks a booking rule; the message is shown to the user."""


def check_slot(start, end):
    """Raises BookingError when the slot breaks an office rule (FR-003)."""
    if end <= start:
        raise BookingError("the end must be after the start")
    if start.date() != end.date():
        raise BookingError("a booking must start and end on the same day")
    if start.time() < OPENS or end.time() > CLOSES:
        raise BookingError(f"bookings must fall within working hours {OPENS:%H:%M}-{CLOSES:%H:%M}")
    if end - start > MAX_LENGTH:
        raise BookingError("a booking cannot last more than 4 hours")


def overlaps(a_start, a_end, b_start, b_end):
    """Half-open intervals: touching slots do not overlap (FR-002)."""
    return a_start < b_end and b_start < a_end


def same_name(a, b):
    return a.strip().casefold() == b.strip().casefold()
