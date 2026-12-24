"""Validate both OS archives and run the extracted Lua in an isolated test directory."""
import argparse
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from verify_package import verify_zip, exercise, verify_files


class PackageTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory(prefix="fuji-package-")
        cls.root = Path(cls.work.name)
        cls.mac = verify_zip(args.macos, "macos", cls.root / "日本語 plugin's folder")
        cls.win = verify_zip(args.windows, "windows", cls.root / "Windows")

    @classmethod
    def tearDownClass(cls):
        cls.work.cleanup()

    def test_lua_is_identical_in_both_archives(self):
        mac = verify_files(self.mac, "macos")
        win = verify_files(self.win, "windows")
        files = lambda data: {e["path"]: e["sha256"] for e in data["files"] if e["path"].endswith(".lua")}
        self.assertEqual(files(mac), files(win))
        self.assertIn("infrastructure/TiffReader.lua", files(mac))
        self.assertIn("core/JpegIntegrity.lua", files(win))

    def test_both_packages_run_without_a_tool_on_path(self):
        for os_name, plugin in (("macos", self.mac), ("windows", self.win)):
            exercise(plugin, args.lua, self.root / ("試験 " + os_name))
            verify_files(plugin, os_name)

    def test_no_bundled_third_party_tools_or_private_inputs(self):
        for archive in (args.macos, args.windows):
            with zipfile.ZipFile(archive) as data:
                for name in data.namelist():
                    self.assertNotRegex(name.lower(), r"vendor|third_party|dkjson|exiftool|\.exe|\.dylib|\.sh|\.ps1|\.jpg|/tests/")

    def test_read_only_plugin_folder(self):
        folder = self.root / "readonly"
        shutil.copytree(self.mac, folder)
        directories = [folder, *(p for p in folder.rglob("*") if p.is_dir())]
        try:
            for p in directories:
                p.chmod(0o555)
            exercise(folder, args.lua, self.root / "read only test")
            verify_files(folder, "macos")
        finally:
            for p in directories:
                p.chmod(0o755)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lua", type=Path, required=True)
    parser.add_argument("macos", type=Path)
    parser.add_argument("windows", type=Path)
    args = parser.parse_args()
    unittest.main(argv=[sys.argv[0]])
