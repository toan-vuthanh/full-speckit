"""Command line front end; see specs/001-room-booking/contracts/cli.md."""
import argparse
import datetime
import os
import sys

from booking.models import parse_time
from booking.rules import BookingError
from booking.service import BookingService
from booking.store import JsonStore


def build_parser():
    parser = argparse.ArgumentParser(prog="python -m booking", description="Book meeting rooms.")
    parser.add_argument("--data", default=os.environ.get("BOOKING_DATA", "bookings.json"),
                        help="bookings file (default: $BOOKING_DATA or bookings.json)")
    commands = parser.add_subparsers(dest="command", required=True)
    book = commands.add_parser("book", help="book a room")
    book.add_argument("--room", required=True)
    book.add_argument("--organizer", required=True)
    book.add_argument("--start", required=True, help="YYYY-MM-DDTHH:MM")
    book.add_argument("--end", required=True, help="YYYY-MM-DDTHH:MM")
    listing = commands.add_parser("list", help="list a room's bookings for a day")
    listing.add_argument("--room", required=True)
    listing.add_argument("--date", required=True, help="YYYY-MM-DD")
    cancel = commands.add_parser("cancel", help="cancel your booking")
    cancel.add_argument("--id", required=True)
    cancel.add_argument("--organizer", required=True)
    return parser


def main(argv=None, out=sys.stdout, err=sys.stderr):
    args = build_parser().parse_args(argv)
    service = BookingService(JsonStore(args.data))
    try:
        if args.command == "book":
            booking = service.book(args.room, args.organizer, parse_time(args.start), parse_time(args.end))
            print(f"booked {booking.id}: {booking.room} {booking.start:%Y-%m-%d %H:%M}-{booking.end:%H:%M} "
                  f"({booking.organizer})", file=out)
        elif args.command == "list":
            try:
                day = datetime.date.fromisoformat(args.date)
            except ValueError:
                print(f"error: date must look like 2026-12-07, got {args.date!r}", file=err)
                return 1
            bookings = service.list_day(args.room, day)
            for booking in bookings:
                print(f"{booking.id}  {booking.start:%H:%M}-{booking.end:%H:%M}  {booking.organizer}", file=out)
            if not bookings:
                print("no bookings", file=out)
        else:
            booking = service.cancel(args.id, args.organizer)
            print(f"cancelled {booking.id}", file=out)
    except BookingError as error:
        print(f"rejected: {error}", file=err)
        return 1
    except ValueError as error:
        print(f"error: {error}", file=err)
        return 1
    return 0
