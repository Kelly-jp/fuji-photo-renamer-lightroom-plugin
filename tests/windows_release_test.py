"""Portable tests for the package checker. Native Windows execution is a separate job."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from verify_package import SOURCE, exercise, sha, verify_files


class IntegrityTest(unittest.TestCase):
    def setUp(self):
        self.work = tempfile.TemporaryDirectory()
        self.addCleanup(self.work.cleanup)
        self.folder = Path(self.work.name)
        self.plugin = self.folder / "FujiPhotoRenamer.lrplugin"
        files = []
        for p in [*SOURCE.rglob("*.lua"), ROOT / "LICENSE"]:
            key = p.relative_to(SOURCE).as_posix() if p.parent != ROOT else p.name
            dest = self.plugin / key
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(p, dest)
            files.append({"path": key, "sha256": sha(p), "executable": False})
        (self.plugin / "INSTALL.md").write_bytes(b"docs")
        files.append({"path": "INSTALL.md", "sha256": hashlib.sha256(b"docs").hexdigest(), "executable": False})
        import re
        info = (SOURCE / "Info.lua").read_text(encoding="utf-8")
        numbers = re.findall(r"(?:major|minor|revision|build)\s*=\s*(\d+)", info)
        self.manifest = {"schemaVersion": 3, "targets": {"macos": "arm64", "windows": "x64"},
                         "version": ".".join(numbers[:3]), "build": int(numbers[3]), "files": files}
        self.save_manifest()

    def save_manifest(self):
        (self.plugin / "PACKAGE_MANIFEST.json").write_text(json.dumps(self.manifest), encoding="utf-8")

    def test_accepts_exact_shared_payload(self):
        verify_files(self.plugin)

    def test_rejects_changed_file(self):
        (self.plugin / "Info.lua").write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "manifest"):
            verify_files(self.plugin)

    def test_rejects_missing_file(self):
        (self.plugin / "MetadataLoader.lua").unlink()
        with self.assertRaisesRegex(ValueError, "manifest"):
            verify_files(self.plugin)

    def test_rejects_extra_file_even_when_its_hash_is_in_the_manifest(self):
        (self.plugin / "unexpected").write_bytes(b"extra")
        with self.assertRaisesRegex(ValueError, "manifest"):
            verify_files(self.plugin)
        self.manifest["files"].append({"path": "unexpected", "sha256": sha(self.plugin / "unexpected"), "executable": False})
        self.save_manifest()
        with self.assertRaisesRegex(ValueError, "manifest"):
            verify_files(self.plugin)

    def test_rejects_replacement_lua_even_with_an_updated_hash(self):
        first = self.manifest["files"][0]
        (self.plugin / first["path"]).write_bytes(b"return {}")
        first["sha256"] = sha(self.plugin / first["path"])
        self.save_manifest()
        with self.assertRaisesRegex(ValueError, "source"):
            verify_files(self.plugin)

    def test_rejects_wrong_schema_targets_or_version(self):
        for field, value in [("schemaVersion", 2), ("targets", {"windows": "x64"}),
                             ("targets", {"macos": "x64", "windows": "x64"}),
                             ("build", -1), ("version", "1.1.1")]:
            original = self.manifest[field]
            self.manifest[field] = value
            self.save_manifest()
            with self.assertRaisesRegex(ValueError, "manifest"):
                verify_files(self.plugin)
            self.manifest[field] = original

    def test_rejects_executable_and_duplicate_entries(self):
        files = self.manifest["files"]
        files[0]["executable"] = True
        self.save_manifest()
        with self.assertRaisesRegex(ValueError, "manifest"):
            verify_files(self.plugin)
        files[0]["executable"] = False
        files.append(files[0])
        self.save_manifest()
        with self.assertRaisesRegex(ValueError, "manifest"):
            verify_files(self.plugin)

    def test_reports_failure_or_missing_success_line(self):
        for status in (0, 3):
            dom = subprocess.CompletedProcess([], 0, b"unused", b"")
            lua = subprocess.CompletedProcess([], status, "", "smoke diagnostic")
            with patch("verify_package.subprocess.run", side_effect=[dom, lua]) as mock:
                with self.assertRaisesRegex(RuntimeError, "smoke diagnostic"):
                    exercise(self.plugin, self.folder / "lua.exe", self.folder / str(status))
                self.assertEqual(mock.call_args.kwargs["env"]["PATH"], "")


if __name__ == "__main__":
    unittest.main()
