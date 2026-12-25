"""Tests for how tests/headless/pixels.py reads its points and boxes, on a small screenshot made here.

Run: python -m unittest discover -s tests/qa -p "test_*.py" -v
"""

import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

PIXELS = Path(__file__).resolve().parents[1] / "headless" / "pixels.py"
BLACK, GRAY, WHITE = (0, 0, 0), (100, 100, 100), (255, 255, 255)
SCREEN = [[BLACK, GRAY, BLACK],
          [BLACK, BLACK, WHITE]]


def xwd(rows):
    """The rows as `xwd -root` writes them: 25 big-endian fields, then 32-bit pixels, blue first, and no colormap."""
    width, height = len(rows[0]), len(rows)
    header = struct.pack(">25I", 100, 7, 2, 24, width, height, 0, 0, 32, 0, 32, 32, 4 * width, 4,
                         0xFF0000, 0xFF00, 0xFF, 8, 256, 0, width, height, 0, 0, 0)
    return header + b"".join(bytes((b, g, r, 0)) for row in rows for r, g, b in row)


class Points(unittest.TestCase):
    def read(self, *points):
        """pixels.py's exit status, the lines it printed and its stderr, for these points on SCREEN."""
        with tempfile.TemporaryDirectory() as folder:
            shot = Path(folder) / "screen.xwd"
            shot.write_bytes(xwd(SCREEN))
            run = subprocess.run([sys.executable, str(PIXELS), str(shot), *points], capture_output=True, text=True)
        return run.returncode, run.stdout.splitlines(), run.stderr

    def test_a_point_is_that_pixel(self):
        self.assertEqual(self.read("1,0=100,100,100", "2,1=255,255,255"),
                         (0, ["1,0 100,100,100 (want 100,100,100)", "2,1 255,255,255 (want 255,255,255)"], ""))
        self.assertEqual(self.read("1,0=255,255,255"), (1, ["1,0 100,100,100 (want 255,255,255)"], ""))

    def test_a_point_off_the_screen_fails_and_the_next_is_still_read(self):
        for point in ("-1,0", "0,-1", "-1,-1", "3,0", "0,2"):
            with self.subTest(point=point):
                self.assertEqual(self.read(f"{point}=0,0,0", "1,0=100,100,100"),
                                 (1, [f"{point} is outside the 3 x 2 screen", "1,0 100,100,100 (want 100,100,100)"], ""))

    def test_a_box_is_its_brightest_pixel(self):
        self.assertEqual(self.read("0,0-1,1=100,100,100", "0,0-2,1=255,255,255", "0,0-0,1=0,0,0", "2,1-2,1=255,255,255"),
                         (0, ["0,0-1,1 100,100,100 (want 100,100,100)", "0,0-2,1 255,255,255 (want 255,255,255)",
                              "0,0-0,1 0,0,0 (want 0,0,0)", "2,1-2,1 255,255,255 (want 255,255,255)"], ""))
        self.assertEqual(self.read("0,0-2,1=0,0,0"), (1, ["0,0-2,1 255,255,255 (want 0,0,0)"], ""))

    def test_a_box_with_a_corner_off_the_screen_fails_and_the_next_is_still_read(self):
        # Even one whose part on the screen has the color asked for
        for box in ("-1,0-0,1", "0,-1-0,1", "0,0-0,2", "2,1-3,1", "-2,-2--1,-1"):
            with self.subTest(box=box):
                want = "255,255,255" if box == "2,1-3,1" else "0,0,0"
                self.assertEqual(self.read(f"{box}={want}", "1,0=100,100,100"),
                                 (1, [f"{box} is outside the 3 x 2 screen", "1,0 100,100,100 (want 100,100,100)"], ""))

    def test_a_box_with_its_corners_the_wrong_way_round_fails(self):
        for box in ("1,1-0,0", "1,0-0,1", "0,1-1,0"):
            with self.subTest(box=box):
                self.assertEqual(self.read(f"{box}=100,100,100")[0], 1)

    def test_anything_but_a_point_or_two_corners_is_refused(self):
        for point in ("0,0-1,0-1,1", "0,0-1", "0-1,1", "0,0-", "-0,0-", "0,0--", "0,0,1,1", "0", "x0,0-1,1", "0,0-1,1x",
                      "0,0-1,1\n"):
            with self.subTest(point=point):
                status, lines, stderr = self.read(f"{point}=100,100,100")  # what the box 0,0-1,1 would pass with
                self.assertEqual((status, lines), (1, []))
                self.assertIn("ValueError", stderr)


if __name__ == "__main__":
    unittest.main()
