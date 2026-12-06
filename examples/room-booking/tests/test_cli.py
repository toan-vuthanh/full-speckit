"""End-to-end CLI test against contracts/cli.md (FR-001, FR-004, FR-005)."""
import io
import re
import unittest

from booking.cli import main
from helpers import TempDataMixin


class CliTest(TempDataMixin, unittest.TestCase):
    def run_cli(self, *args):
        out, err = io.StringIO(), io.StringIO()
        code = main(["--data", self.data_path, *args], out=out, err=err)
        return code, out.getvalue(), err.getvalue()

    def test_book_list_cancel(self):
        # 001:FR-001
        code, out, _ = self.run_cli("book", "--room", "Hanoi", "--organizer", "An",
                                    "--start", "2026-12-07T09:00", "--end", "2026-12-07T10:00")
        self.assertEqual(code, 0)
        booking_id = re.match(r"booked (\w{8}): Hanoi 2026-12-07 09:00-10:00 \(An\)", out).group(1)
        # 001:FR-004
        code, out, _ = self.run_cli("list", "--room", "Hanoi", "--date", "2026-12-07")
        self.assertEqual(out, f"{booking_id}  09:00-10:00  An\n")
        # 001:FR-005
        code, _, err = self.run_cli("cancel", "--id", booking_id, "--organizer", "Binh")
        self.assertEqual((code, err.strip()), (1, f"rejected: only An can cancel booking {booking_id}"))
        code, out, _ = self.run_cli("cancel", "--id", booking_id, "--organizer", "An")
        self.assertEqual((code, out.strip()), (0, f"cancelled {booking_id}"))
        self.assertEqual(self.run_cli("list", "--room", "Hanoi", "--date", "2026-12-07")[1], "no bookings\n")

    def test_rejections_exit_1(self):
        code, _, err = self.run_cli("book", "--room", "Hanoi", "--organizer", "An",
                                    "--start", "2026-12-07T17:00", "--end", "2026-12-07T19:00")
        self.assertEqual(code, 1)
        self.assertIn("working hours", err)
        code, _, err = self.run_cli("list", "--room", "Hanoi", "--date", "7/12/2026")
        self.assertEqual(code, 1)
        self.assertIn("error: date", err)


if __name__ == "__main__":
    unittest.main()
