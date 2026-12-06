"""Booking use cases, one test per acceptance scenario where possible."""
import datetime
import unittest

from booking.rules import BookingError
from booking.service import BookingService
from booking.store import JsonStore
from helpers import TempDataMixin, at


class BookTest(TempDataMixin, unittest.TestCase):
    def test_book_free_slot_returns_id(self):
        # 001:FR-001 (US1 scenario 1)
        booking = self.service.book("Hanoi", "An", at(9), at(10))
        self.assertEqual(len(booking.id), 8)

    def test_overlap_in_same_room_is_rejected(self):
        # 001:FR-002 (US1 scenario 2)
        self.service.book("Hanoi", "An", at(9), at(10))
        with self.assertRaisesRegex(BookingError, "already booked 09:00-10:00 by An"):
            self.service.book("hanoi", "Binh", at(9, 30), at(10, 30))

    def test_back_to_back_and_other_rooms_are_allowed(self):
        # 001:FR-002 edge cases
        self.service.book("Hanoi", "An", at(9), at(10))
        self.service.book("Hanoi", "Binh", at(10), at(11))
        self.service.book("Saigon", "Chi", at(9), at(10))

    def test_bookings_survive_restart(self):
        # 001:FR-006 (US1 scenario 4)
        booking = self.service.book("Hanoi", "An", at(9), at(10))
        restarted = BookingService(JsonStore(self.data_path))
        self.assertEqual(restarted.list_day("Hanoi", datetime.date(2026, 12, 7)), [booking])


class ListAndCancelTest(TempDataMixin, unittest.TestCase):
    def test_list_day_is_sorted_and_filtered(self):
        # 001:FR-004 (US2 scenario 1)
        late = self.service.book("Hanoi", "An", at(14), at(15))
        early = self.service.book("Hanoi", "Binh", at(9), at(10))
        self.service.book("Hanoi", "Chi", at(9, day=8), at(10, day=8))
        self.assertEqual(self.service.list_day("Hanoi", datetime.date(2026, 12, 7)), [early, late])

    def test_organizer_cancels_own_booking(self):
        # 001:FR-005 (US2 scenario 2)
        booking = self.service.book("Hanoi", "An", at(9), at(10))
        self.service.cancel(booking.id, "an")
        self.assertEqual(self.service.list_day("Hanoi", datetime.date(2026, 12, 7)), [])

    def test_someone_else_cannot_cancel(self):
        # 001:FR-005 (US2 scenario 3)
        booking = self.service.book("Hanoi", "An", at(9), at(10))
        with self.assertRaisesRegex(BookingError, "only An can cancel"):
            self.service.cancel(booking.id, "Binh")
        self.assertEqual(len(self.service.list_day("Hanoi", datetime.date(2026, 12, 7))), 1)

    def test_unknown_id_is_not_found(self):
        with self.assertRaisesRegex(BookingError, "not found"):  # 001:FR-005 edge case
            self.service.cancel("deadbeef", "An")


if __name__ == "__main__":
    unittest.main()
