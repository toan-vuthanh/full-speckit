"""Booking use cases: book (FR-001, FR-002), list_day (FR-004), cancel (FR-005)."""
from booking.models import Booking, new_id
from booking.rules import BookingError, check_slot, overlaps, same_name


class BookingService:
    def __init__(self, store):
        self.store = store

    def book(self, room, organizer, start, end):
        room, organizer = room.strip(), organizer.strip()
        if not room or not organizer:
            raise BookingError("room and organizer are required")
        check_slot(start, end)
        bookings = self.store.load()
        for other in bookings:
            if same_name(other.room, room) and overlaps(start, end, other.start, other.end):
                raise BookingError(
                    f"{room} is already booked {other.start:%H:%M}-{other.end:%H:%M} by {other.organizer}")
        booking = Booking(id=new_id(), room=room, organizer=organizer, start=start, end=end)
        self.store.save(bookings + [booking])
        return booking

    def list_day(self, room, day):
        return sorted((b for b in self.store.load() if same_name(b.room, room) and b.start.date() == day),
                      key=lambda b: b.start)

    def cancel(self, booking_id, organizer):
        bookings = self.store.load()
        booking = next((b for b in bookings if b.id == booking_id.strip()), None)
        if booking is None:
            raise BookingError(f"booking {booking_id} not found")
        if not same_name(booking.organizer, organizer):
            raise BookingError(f"only {booking.organizer} can cancel booking {booking.id}")
        self.store.save([b for b in bookings if b.id != booking.id])
        return booking
