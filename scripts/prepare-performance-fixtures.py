#!/usr/bin/env python3
"""Create synthetic inputs and fresh output directories for a Lightroom timing run."""
import argparse
from pathlib import Path
import shutil
import subprocess
import sys

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures" / "metadata"


def generate(destination, count, size, collisions):
    destination.mkdir(exist_ok=False)
    inputs = destination / "images"
    inputs.mkdir()
    outputs = destination / "outputs"
    outputs.mkdir()
    for name in ("standard", "plugin", "collision"):
        (outputs / name).mkdir()

    base = inputs / "FPR00001.jpg"
    source = FIXTURES / "phase2-sample.jpg"
    if size == "small":
        shutil.copyfile(source, base)
    else:
        if sys.platform != "darwin":
            raise ValueError("The larger synthetic fixtures use macOS sips; select small on other OSes.")
        width, height = {"6mp": (3000, 2000), "24mp": (6000, 4000)}[size]
        subprocess.run(
            ["/usr/bin/sips", "-z", str(height), str(width), str(source), "--out", str(base)],
            check=True, capture_output=True, text=True,
        )

    for i in range(1, count + 1):
        stem = f"FPR{i:05d}"
        if i != 1:
            shutil.copyfile(base, inputs / (stem + ".jpg"))
        shutil.copyfile(FIXTURES / "phase2-sample.xmp", inputs / (stem + ".xmp"))

    for i in range(collisions):
        stem = "collision" if i == 0 else f"collision_{i:03d}"
        shutil.copyfile(base, outputs / "collision" / (stem + ".jpg"))
    return destination


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="New directory; existing paths are rejected")
    parser.add_argument("--count", type=int, default=100)
    parser.add_argument("--size", choices=("small", "6mp", "24mp"), default="small")
    parser.add_argument("--collisions", type=int, default=0)
    args = parser.parse_args()
    if not (1 <= args.count <= 1000 and 0 <= args.collisions <= 9999):
        parser.error("count must be 1–1000 and collisions 0–9999")
    if args.size != "small" and sys.platform != "darwin":
        parser.error("6mp and 24mp require macOS")
    try:
        output = generate(args.destination, args.count, args.size, args.collisions)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Fixture generation failed (existing inputs were not overwritten): {error}\n")
    print(f"Generated {args.count} synthetic JPEG/XMP pairs and {args.collisions} existing output JPEGs in {output}")


if __name__ == "__main__":
    main()
