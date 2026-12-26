#!/usr/bin/env bash
# Linux-only source and offline package checks. See docs/CLOUD_HANDOFF.md for native gates.
set -euo pipefail
cd "$(dirname -- "$0")/.."
if [[ "$(uname -s)" != Linux ]]; then
    echo 'Use the native SwiftPM and Xcode steps in docs/CLOUD_HANDOFF.md on macOS.' >&2
    exit 2
fi
configuration="${1:-debug}"
if [[ $# -gt 1 || ( "$configuration" != debug && "$configuration" != release ) ]]; then
    echo 'Usage: ./scripts/check_portable.sh [debug|release]' >&2
    exit 2
fi
swift --version
plutil -lint -- ReelFinch/Info.plist ReelFinch/ReelFinch.entitlements ReelFinch.xcodeproj/project.pbxproj
python3 -I - <<'PY'
import json
from pathlib import Path
import plistlib
import xml.etree.ElementTree as ET

def unique_keys(pairs):
    mapping = {}
    for key, value in pairs:
        if key in mapping:
            raise ValueError(f"Duplicate JSON key {key!r}")
        mapping[key] = value
    return mapping

project = Path('ReelFinch.xcodeproj')
scheme = ET.parse(project / 'xcshareddata/xcschemes/ReelFinch.xcscheme')
targets = {item.attrib['BlueprintName'] for item in scheme.iter('BuildableReference')}
if not {'ReelFinch', 'ReelFinchUITests'}.issubset(targets):
    raise ValueError('The shared scheme must reference the app and its UI tests')
app = Path('ReelFinch')
info = plistlib.loads((app / 'Info.plist').read_bytes())
print(f"Source version {info['CFBundleShortVersionString']} ({info['CFBundleVersion']})")
resources = app / 'Resources'
catalog = json.loads((resources / 'Localizable.xcstrings').read_text(), object_pairs_hook=unique_keys)
strings = catalog['strings']
if catalog['sourceLanguage'] != 'en' or not strings:
    raise ValueError('Missing English source catalog')
for key, entry in strings.items():
    if not entry['localizations']['en']['stringUnit']['value'] and key:
        raise ValueError(f"Empty English localization for {key!r}")
assets = list(resources.rglob('Contents.json'))
if not assets:
    raise ValueError('Missing asset catalogs')
references = 0
for index in assets:
    contents = json.loads(index.read_text(), object_pairs_hook=unique_keys)
    for item in contents.get('images', []):
        if 'filename' in item:
            target = index.parent / item['filename']
            if not target.is_file():
                raise ValueError(f"Missing image {target}")
            references += 1
print(f"Checked the shared scheme, {len(strings)} English strings and {references} image references in {len(assets)} asset manifests")
PY
count=0
while IFS= read -r -d '' source; do
    swiftc -frontend -parse -swift-version 6 "$source"
    count=$((count + 1))
done < <(find ReelFinch ReelFinchUITests Packages/ReelFinchKit/Sources Packages/ReelFinchKit/Tests -type f -name '*.swift' -print0)
echo "Parsed $count Swift sources. Apple framework type checking and native tests require macOS."
args=(--package-path Packages/ReelFinchKit --configuration "$configuration" -Xswiftc -warnings-as-errors)
if [[ -n "${REELFINCH_SWIFT_SCRATCH:-}" ]]; then
    args+=(--scratch-path "$REELFINCH_SWIFT_SCRATCH")
fi
swift test "${args[@]}"
