import datetime
import os
import tempfile

from booking.service import BookingService
from booking.store import JsonStore


def at(hour, minute=0, day=7):
    return datetime.datetime(2026, 12, day, hour, minute)


class TempDataMixin:
    def setUp(self):
        self._folder = tempfile.TemporaryDirectory()
        self.data_path = os.path.join(self._folder.name, "bookings.json")
        self.service = BookingService(JsonStore(self.data_path))

    def tearDown(self):
        self._folder.cleanup()
