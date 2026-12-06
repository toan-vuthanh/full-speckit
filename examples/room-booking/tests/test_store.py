"""JSON persistence (FR-006)."""
import json
import os
import unittest

from booking.models import Booking
from booking.store import JsonStore
from helpers import TempDataMixin, at


class JsonStoreTest(TempDataMixin, unittest.TestCase):
    def test_missing_file_means_no_bookings(self):
        self.assertEqual(JsonStore(self.data_path).load(), [])  # 001:FR-006 edge case

    def test_round_trip(self):
        # 001:FR-006
        booking = Booking("abc12345", "Hanoi", "An", at(9), at(10))
        JsonStore(self.data_path).save([booking])
        self.assertEqual(JsonStore(self.data_path).load(), [booking])
        with open(self.data_path, encoding="utf-8") as handle:
            self.assertEqual(json.load(handle)["bookings"][0]["start"], "2026-12-07T09:00")

    def test_save_leaves_no_temporary_files(self):
        JsonStore(self.data_path).save([])  # 001:FR-006
        self.assertEqual(os.listdir(os.path.dirname(self.data_path)), ["bookings.json"])


if __name__ == "__main__":
    unittest.main()
