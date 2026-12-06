"""Slot rules and overlap (US1)."""
import unittest

from booking.rules import BookingError, check_slot, overlaps
from helpers import at


class SlotRulesTest(unittest.TestCase):
    def test_valid_slot_passes(self):
        check_slot(at(9), at(10))  # 001:FR-003

    def test_end_before_start_is_rejected(self):
        # 001:FR-003
        with self.assertRaisesRegex(BookingError, "after the start"):
            check_slot(at(10), at(9))

    def test_outside_working_hours_is_rejected(self):
        # 001:FR-003 (US1 scenario 3)
        with self.assertRaisesRegex(BookingError, "working hours"):
            check_slot(at(17), at(19))
        with self.assertRaisesRegex(BookingError, "working hours"):
            check_slot(at(7, 30), at(8, 30))

    def test_longer_than_four_hours_is_rejected(self):
        # 001:FR-003
        with self.assertRaisesRegex(BookingError, "4 hours"):
            check_slot(at(9), at(13, 30))

    def test_multi_day_is_rejected(self):
        # 001:FR-003
        with self.assertRaisesRegex(BookingError, "same day"):
            check_slot(at(17), at(9, day=8))


class OverlapTest(unittest.TestCase):
    def test_overlapping_slots(self):
        self.assertTrue(overlaps(at(9), at(10), at(9, 30), at(10, 30)))  # 001:FR-002

    def test_touching_slots_do_not_overlap(self):
        self.assertFalse(overlaps(at(9), at(10), at(10), at(11)))  # 001:FR-002 edge case


if __name__ == "__main__":
    unittest.main()
