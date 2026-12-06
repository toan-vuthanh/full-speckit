"""Booking entity (data-model.md)."""
import datetime
import uuid
from dataclasses import asdict, dataclass

TIME_FORMAT = "%Y-%m-%dT%H:%M"


def parse_time(text):
    try:
        return datetime.datetime.strptime(text.strip(), TIME_FORMAT)
    except ValueError:
        raise ValueError(f"time must look like 2026-12-07T09:00, got {text!r}") from None


def new_id():
    return uuid.uuid4().hex[:8]


@dataclass(frozen=True)
class Booking:
    id: str
    room: str
    organizer: str
    start: datetime.datetime
    end: datetime.datetime

    def to_dict(self):
        data = asdict(self)
        data["start"] = self.start.strftime(TIME_FORMAT)
        data["end"] = self.end.strftime(TIME_FORMAT)
        return data

    @classmethod
    def from_dict(cls, data):
        return cls(id=data["id"], room=data["room"], organizer=data["organizer"],
                   start=parse_time(data["start"]), end=parse_time(data["end"]))
