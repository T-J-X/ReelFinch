#!/usr/bin/env python3
"""Compile coordinated Dock icon styles with Apple's native renderer and padding."""

from copy import deepcopy
from pathlib import Path
import json
import shutil
import subprocess
import tempfile


def color(hex_value: str) -> str:
    return "srgb:" + ",".join(f"{int(hex_value[i:i+2], 16) / 255:.5f}" for i in (0, 2, 4)) + ",1"


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    source = root / "assets/brand/v4/ReelFinchMark-generated.png"
    output = root / "assets/brand/variants"
    output.mkdir(exist_ok=True)
    catalog = root / "ReelFinch/Resources/Assets.xcassets"
    developer = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
    renderer = developer.parent / "Applications/Icon Composer.app/Contents/Executables/ictool"
    # Name, light tile, light foundation (None retains navy), dark tile, dark foundation.
    palettes = [
        ("Navy", "F8F2E6", None, "142D50", "F8F2E6"),
        ("Midnight", "E6ECF8", None, "101529", "E2E9FA"),
        ("Copper", "F6ECE0", "B56C38", "412A22", "EDC49D"),
        ("Forest", "E6EFE8", "2E654E", "17382F", "D8EADC"),
        ("Plum", "F1E7EE", "78496D", "352239", "EBD8E6"),
        ("Graphite", "E9EAED", "454B55", "252830", "D9DCE2"),
        ("Classic", "075565", "F8F2E6", "073B4A", "F8F2E6"),
    ]
    for name, light_tile, light_foundation, dark_tile, dark_foundation in palettes:
        asset = catalog / f"DockIcon{name}.imageset"
        asset.mkdir(exist_ok=True)
        images = []
        for appearance, tile, foundation in [("Light", light_tile, light_foundation), ("Dark", dark_tile, dark_foundation)]:
            icon = output / f"{name}{appearance}.icon"
            (icon / "Assets").mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, icon / "Assets/Swift.png")
            foreground = {
                "name": "Detailed swift", "image-name": "Swift.png", "glass": True,
                "opacity": 1 if foundation is None else 0.22,
                "position": {"scale": 0.68, "translation-in-points": [-15, 0]},
            }
            layers = [foreground]
            if foundation is not None:
                base = deepcopy(foreground)
                base.update({"name": "Color foundation", "opacity": 1, "fill": {"solid": color(foundation)}})
                layers.append(base)
            document = {
                "fill": {"automatic-gradient": color(tile)},
                "groups": [{"layers": layers, "shadow": {"kind": "neutral", "opacity": 0.25},
                            "translucency": {"enabled": False, "value": 0.5}}],
                "supported-platforms": {"squares": ["macOS"]},
            }
            (icon / "icon.json").write_text(json.dumps(document, indent=2) + "\n")
            subprocess.run([str(renderer), str(icon), "--export-image", "--output-file", str(output / f"{name}-{appearance}.png"),
                            "--platform", "macOS", "--rendition", "Default", "--width", "256", "--height", "256",
                            "--scale", "1", "--design-generation", "27"], check=True)
            # actool's classic output includes native icon margins; using that avoids oversized Dock tiles.
            with tempfile.TemporaryDirectory(prefix="reelfinch-dock-") as directory:
                staging = Path(directory)
                subprocess.run(["xcrun", "actool", str(icon), "--compile", str(staging), "--platform", "macosx",
                                "--minimum-deployment-target", "15.7", "--app-icon", icon.stem,
                                "--output-partial-info-plist", str(staging / "info.plist"),
                                "--output-format", "human-readable-text"], check=True)
                iconset = staging / "Rendered.iconset"
                subprocess.run(["iconutil", "-c", "iconset", str(staging / f"{icon.stem}.icns"), "-o", str(iconset)], check=True)
                image = iconset / "icon_128x128@2x.png"
                if not image.exists():
                    raise SystemExit(f"Expected native 256px Dock representation missing for {icon.stem}")
                filename = f"{appearance}.png"
                shutil.copyfile(image, asset / filename)
            entry = {"filename": filename, "idiom": "universal", "scale": "2x"}
            if appearance == "Dark":
                entry["appearances"] = [{"appearance": "luminosity", "value": "dark"}]
            images.append(entry)
        (asset / "Contents.json").write_text(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    mark_asset = catalog / "ReelFinchMenuBarMark.imageset"
    mark_asset.mkdir(exist_ok=True)
    entries = []
    for scale in (1, 2):
        size = 20 * scale
        filename = f"Mark{scale}x.png"
        subprocess.run(["sips", "-z", str(size), str(size), str(source), "--out", str(mark_asset / filename)],
                       check=True, stdout=subprocess.DEVNULL)
        entries.append({"filename": filename, "idiom": "universal", "scale": f"{scale}x"})
    (mark_asset / "Contents.json").write_text(json.dumps({"images": entries, "info": {"author": "xcode", "version": 1},
        "properties": {"template-rendering-intent": "template"}}, indent=2) + "\n")
    print("Packaged seven light/dark Dock styles and the template menu-bar mark.")


if __name__ == "__main__":
    main()
