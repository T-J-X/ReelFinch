#!/usr/bin/env python3
"""Retain catalog entries and add English keys extracted by the current app build."""
import json
from pathlib import Path

root = Path(__file__).resolve().parent.parent
catalog_path = root / "ReelFinch/Resources/Localizable.xcstrings"
objects = root / ".build/Xcode/Build/Intermediates.noindex/ReelFinch.build/Debug/ReelFinch.build/Objects-normal"
catalog = json.loads(catalog_path.read_text())
entries = catalog["strings"]
extracted = {}
for source_file in sorted(objects.glob("*/*.stringsdata")):
    data = json.loads(source_file.read_text())
    for entry in data.get("tables", {}).get("Localizable", []):
        extracted[entry["key"]] = entry.get("comment", "")
if not extracted:
    raise SystemExit("No extracted strings found. Run ./scripts/build.sh first.")
added = 0
for key, comment in extracted.items():
    if key not in entries:
        entries[key] = {"localizations": {"en": {"stringUnit": {"state": "translated", "value": key}}}}
        if comment:
            entries[key]["comment"] = comment
        added += 1
catalog["strings"] = dict(sorted(entries.items()))
catalog_path.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n")
print(f"Added {added} English entries; {len(extracted)} extracted keys in {len(entries)} retained catalog entries.")
