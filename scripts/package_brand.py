#!/usr/bin/env python3
"""Package ReelFinch's generated mark with Apple's native icon renderer.

No image generation, network requests, GUI automation or application launch.
Earlier artwork revisions remain preserved separately.
"""

from pathlib import Path
import json
import shutil
import subprocess
import tempfile


def run(*arguments: str) -> None:
    subprocess.run(arguments, check=True)


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    brand = root / "assets" / "brand" / "v4"
    mark = brand / "ReelFinchMark-generated.png"
    icon = root / "ReelFinch" / "Resources" / "ReelFinchIcon.icon"
    catalog_mark = root / "ReelFinch" / "Resources" / "Assets.xcassets" / "ReelFinchMark.imageset"
    developer = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
    renderer = developer.parent / "Applications" / "Icon Composer.app" / "Contents" / "Executables" / "ictool"
    if not renderer.is_file() or not mark.is_file() or not (icon / "icon.json").is_file():
        raise SystemExit("The generated mark, icon document and selected Xcode's Icon Composer CLI are required.")

    shutil.copyfile(mark, icon / "Assets" / "ReelFinchMark.png")
    shutil.copyfile(mark, catalog_mark / "ReelFinchMark.png")
    renditions = ("Default", "Dark", "ClearLight", "ClearDark", "TintedLight", "TintedDark")
    for rendition in renditions:
        run(str(renderer), str(icon), "--export-image", "--output-file",
            str(brand / f"ReelFinch-{rendition}-1024.png"), "--platform", "macOS",
            "--rendition", rendition, "--width", "1024", "--height", "1024", "--scale", "1",
            "--design-generation", "27")
    run(str(renderer), str(icon), "--export-image", "--output-file",
        str(brand / "ReelFinch-preview.png"), "--platform", "macOS",
        "--rendition", "Default", "--width", "256", "--height", "256", "--scale", "1",
        "--design-generation", "27")
    with tempfile.TemporaryDirectory(prefix="reelfinch-brand-") as directory:
        staging = Path(directory)
        run("xcrun", "actool", str(icon), "--compile", str(staging),
            "--platform", "macosx", "--minimum-deployment-target", "15.7",
            "--app-icon", "ReelFinchIcon", "--output-partial-info-plist",
            str(staging / "partial-info.plist"), "--output-format", "human-readable-text",
            "--warnings", "--notices")
        shutil.copyfile(staging / "ReelFinchIcon.icns", brand / "ReelFinch.icns")
    manifest = {
        "source": "ReelFinch/Resources/ReelFinchIcon.icon",
        "renderer": str(renderer),
        "renderer_version": subprocess.check_output([str(renderer), "--version"], text=True).strip(),
        "design_generation": 27,
        "minimum_deployment_target": "15.7",
        "renditions": list(renditions),
        "note": "Headless renderer exports; not Dock or GUI acceptance evidence.",
    }
    (brand / "packaging.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Packaged layered icon previews, transparent mark and legacy ICNS in {brand}")


if __name__ == "__main__":
    main()
