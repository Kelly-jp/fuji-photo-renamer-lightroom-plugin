"""Validate the shared archive and run the extracted Lua in an isolated test directory."""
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
        cls.plugin = verify_zip(args.archive, cls.root / "日本語 plugin's folder")

    @classmethod
    def tearDownClass(cls):
        cls.work.cleanup()

    def test_package_runs_without_a_tool_on_path(self):
        exercise(self.plugin, args.lua, self.root / "試験 photos")
        verify_files(self.plugin)

    def test_no_bundled_third_party_tools_or_private_inputs(self):
        with zipfile.ZipFile(args.archive) as data:
            for name in data.namelist():
                self.assertNotRegex(name.lower(), r"vendor|third_party|dkjson|exiftool|\.exe|\.dylib|\.sh|\.ps1|\.jpg|/tests/")

    def test_read_only_plugin_folder(self):
        folder = self.root / "readonly"
        shutil.copytree(self.plugin, folder)
        directories = [folder, *(p for p in folder.rglob("*") if p.is_dir())]
        try:
            for p in directories:
                p.chmod(0o555)
            exercise(folder, args.lua, self.root / "read only test")
            verify_files(folder)
        finally:
            for p in directories:
                p.chmod(0o755)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lua", type=Path, required=True)
    parser.add_argument("archive", type=Path)
    args = parser.parse_args()
    unittest.main(argv=[sys.argv[0]])
