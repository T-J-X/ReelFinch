#!/usr/bin/env python3
"""Package the saved ReelFinch artwork using standard macOS icon sizes."""

from pathlib import Path
import json
import subprocess
import tempfile


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    brand = root / "assets" / "brand"
    source = brand / "ReelFinch-generated.png"
    if not source.is_file():
        raise SystemExit(f"Missing generated source: {source}")

    master = brand / "ReelFinch-1024.png"
    subprocess.run(
        ["sips", "-z", "1024", "1024", str(source), "--out", str(master)],
        check=True, stdout=subprocess.DEVNULL,
    )
    catalog = root / "assets" / "AppIcon.appiconset"
    catalog.mkdir(parents=True, exist_ok=True)
    entries = []
    with tempfile.TemporaryDirectory(prefix="reelfinch-icons-") as staging:
        iconset = Path(staging) / "ReelFinch.iconset"
        iconset.mkdir()
        for points in (16, 32, 128, 256, 512):
            for scale in (1, 2):
                pixels = points * scale
                suffix = "@2x" if scale == 2 else ""
                filename = f"icon_{points}x{points}{suffix}.png"
                output = iconset / filename
                subprocess.run(
                    ["sips", "-z", str(pixels), str(pixels), str(master), "--out", str(output)],
                    check=True, stdout=subprocess.DEVNULL,
                )
                (catalog / filename).write_bytes(output.read_bytes())
                entries.append({"idiom": "mac", "size": f"{points}x{points}",
                                "scale": f"{scale}x", "filename": filename})
        subprocess.run(
            ["iconutil", "-c", "icns", str(iconset), "-o", str(brand / "ReelFinch.icns")],
            check=True,
        )
    (catalog / "Contents.json").write_text(
        json.dumps({"images": entries, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n"
    )
    print(f"Packaged {len(entries)} macOS icon entries, master PNG and ICNS in {root / 'assets'}")


if __name__ == "__main__":
    main()
