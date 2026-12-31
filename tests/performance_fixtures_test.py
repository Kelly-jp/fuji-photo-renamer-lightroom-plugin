#!/usr/bin/env python3
"""Check the dataset generator without using Lightroom, photo files or external tools."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "prepare-performance-fixtures.py"
FIXTURES = ROOT / "fixtures" / "metadata"


class PerformanceFixturesTest(unittest.TestCase):
    def run_generator(self, destination, *args):
        return subprocess.run(
            [sys.executable, str(SCRIPT), str(destination), *args],
            capture_output=True, text=True,
        )

    def test_synthetic_inputs_and_collision_outputs_are_exact_copies(self):
        with tempfile.TemporaryDirectory() as temp:
            destination = Path(temp) / "new dataset"
            result = self.run_generator(destination, "--count", "3", "--collisions", "2")
            self.assertEqual(result.returncode, 0, result.stderr)
            images = destination / "images"
            for i in range(1, 4):
                for ext in ("jpg", "xmp"):
                    self.assertEqual(
                        (images / f"FPR{i:05d}.{ext}").read_bytes(),
                        (FIXTURES / f"phase2-sample.{ext}").read_bytes(),
                    )
            self.assertEqual(len(list(images.iterdir())), 6)
            self.assertEqual(
                sorted(p.name for p in (destination / "outputs" / "collision").iterdir()),
                ["collision.jpg", "collision_001.jpg"],
            )
            self.assertEqual(list((destination / "outputs" / "standard").iterdir()), [])
            self.assertEqual(list((destination / "outputs" / "plugin").iterdir()), [])

    def test_existing_destination_is_not_overwritten(self):
        with tempfile.TemporaryDirectory() as temp:
            destination = Path(temp)
            sentinel = destination / "private"
            sentinel.write_text("unchanged")
            result = self.run_generator(destination, "--count", "1")
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(sentinel.read_text(), "unchanged")
            self.assertEqual(list(destination.iterdir()), [sentinel])

    def test_count_limits_reject_without_creating_directory(self):
        with tempfile.TemporaryDirectory() as temp:
            destination = Path(temp) / "new"
            for args in (("--count", "0"), ("--count", "1001"), ("--collisions", "10000")):
                self.assertNotEqual(self.run_generator(destination, *args).returncode, 0)
                self.assertFalse(destination.exists())


if __name__ == "__main__":
    unittest.main()
