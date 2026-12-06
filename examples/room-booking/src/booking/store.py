"""JSON persistence (FR-006), written atomically so a crash cannot corrupt the file."""
import json
import os
import tempfile

from booking.models import Booking

FORMAT_VERSION = 1


class JsonStore:
    def __init__(self, path):
        self.path = os.fspath(path)

    def load(self):
        if not os.path.exists(self.path):
            return []
        with open(self.path, encoding="utf-8") as handle:
            data = json.load(handle)
        return [Booking.from_dict(item) for item in data.get("bookings", [])]

    def save(self, bookings):
        folder = os.path.dirname(os.path.abspath(self.path))
        os.makedirs(folder, exist_ok=True)
        payload = {"version": FORMAT_VERSION, "bookings": [booking.to_dict() for booking in bookings]}
        handle, temporary = tempfile.mkstemp(dir=folder, prefix=".bookings-", suffix=".json")
        try:
            with os.fdopen(handle, "w", encoding="utf-8") as stream:
                json.dump(payload, stream, ensure_ascii=False, indent=2)
                stream.write("\n")
            os.replace(temporary, self.path)
        except BaseException:
            if os.path.exists(temporary):
                os.remove(temporary)
            raise
