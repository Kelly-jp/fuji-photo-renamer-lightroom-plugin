"""Verify the released Lua source and exercise it with a separate Lua 5.1 interpreter."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

from archive import extract

ROOT = Path(__file__).resolve().parents[1]
PLUGIN = "FujiPhotoRenamer.lrplugin"
SOURCE = ROOT / "src" / PLUGIN


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_files(plugin, platform):
    manifest = json.loads((plugin / "PACKAGE_MANIFEST.json").read_text(encoding="utf-8"))
    arch = {"windows": "x64", "macos": "arm64"}[platform]
    if (manifest.get("schemaVersion"), manifest.get("platform"), manifest.get("arch")) != (2, platform, arch):
        raise ValueError(f"Expected {platform} {arch} manifest v2")
    source_files = {p.relative_to(SOURCE).as_posix(): sha(p) for p in SOURCE.rglob("*.lua") if p.is_file()}
    source_files["LICENSE"] = sha(ROOT / "LICENSE")
    expected = {entry["path"]: entry["sha256"] for entry in manifest["files"]}
    if len(expected) != len(manifest["files"]) or any(entry["executable"] is not False for entry in manifest["files"]):
        raise ValueError("Duplicate or executable entry in manifest")
    if set(expected) != set(source_files) | {"INSTALL.md"}:
        raise ValueError("Unexpected or missing runtime file in manifest")
    if any(expected[name] != digest for name, digest in source_files.items()):
        raise ValueError("Package manifest differs from source")
    actual = {p.relative_to(plugin).as_posix(): sha(p)
              for p in plugin.rglob("*") if p.is_file() and p != plugin / "PACKAGE_MANIFEST.json"}
    if expected != actual:
        raise ValueError("Package payload differs from manifest")
    match = re.search(r"VERSION\s*=\s*\{\s*major\s*=\s*(\d+),\s*minor\s*=\s*(\d+),\s*revision\s*=\s*(\d+),\s*build\s*=\s*(\d+)",
                      (plugin / "Info.lua").read_text(encoding="utf-8"))
    if not match or manifest["version"] != ".".join(match.groups()[:3]) or manifest["build"] != int(match[4]):
        raise ValueError("Version mismatch in manifest")
    for name in source_files:
        if name.endswith(".lua"):
            code = (plugin / name).read_text(encoding="utf-8")
            if "\0" in code or re.search(r"ExifTool|dkjson|\.execute\b|io\.popen\b", code, re.I):
                raise ValueError(f"Unexpected external dependency or executable: {name}")
    return manifest


def verify_zip(archive, platform, folder):
    if Path(str(archive) + ".sha256").read_text(encoding="ascii") != f"{sha(archive)}  {archive.name}\n":
        raise ValueError("Invalid archive checksum or filename")
    with zipfile.ZipFile(archive) as data:
        for entry in data.infolist():
            mode = entry.external_attr >> 16
            if not entry.filename.startswith(PLUGIN + "/") or not stat.S_ISREG(mode) or mode & 0o111:
                raise ValueError(f"Invalid package member: {entry.filename}")
    extract(archive, folder)
    plugin = folder / PLUGIN
    manifest = verify_files(plugin, platform)
    if archive.name != f"fuji-photo-renamer-lightroom-plugin-{manifest['version']}-{platform}.zip":
        raise ValueError("Archive name differs from manifest")
    return plugin


def exercise(plugin, lua, work):
    work.mkdir()
    (work / "output").mkdir()
    fixtures = ROOT / "fixtures/metadata"
    jpeg, xmp = work / "写真 1.jpg", work / "写真 1.xmp"
    shutil.copyfile(fixtures / "phase2-sample.jpg", jpeg)
    shutil.copyfile(fixtures / "phase2-lightroom-look.xmp", xmp)
    before = sha(jpeg), sha(xmp)
    dom = subprocess.run([sys.executable, "tests/support/xml_dom.py", "xml", str(xmp)],
                         cwd=ROOT, check=True, capture_output=True, timeout=20)
    (work / "dom.txt").write_bytes(dom.stdout)
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith(("LUA", "PERL"))}
    env["PATH"] = ""
    result = subprocess.run([str(lua.resolve()), "tests/support/package_smoke.lua", plugin.as_posix(), work.as_posix()],
                            cwd=ROOT, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60)
    if result.returncode or "PASS Lua-only package" not in result.stdout:
        raise RuntimeError(f"Package smoke failed ({result.returncode}): {result.stdout}\n{result.stderr}")
    if (sha(jpeg), sha(xmp)) != before or set(work.iterdir()) != {jpeg, xmp, work / "dom.txt", work / "output"}:
        raise ValueError("Changed input or unexpected work file")
    if len(list((work / "output").iterdir())) != 2:
        raise ValueError("Unexpected number of exported JPEGs")
    print(result.stdout.strip())


def smoke(archive, platform, lua):
    with tempfile.TemporaryDirectory(prefix="fuji-release-") as temp:
        plugin = verify_zip(archive, platform, Path(temp) / "日本語 plugin's folder")
        exercise(plugin, lua, Path(temp) / "作業 photos")
        verify_files(plugin, platform)
