#!/bin/zsh
# Build a local native Installer archive from the existing Xcode app bundle.
# No installation, helper, installer scripts, signing identity or upload is used.
set -euo pipefail
cd "${0:A:h:h}"

app_bundle="${1:-.build/Xcode/Build/Products/Release/ReelFinch.app}"
output_package="${2:-.build/Installers/ReelFinch-Local-$(date +%Y%m%d-%H%M%S).pkg}"
[[ -d "$app_bundle" ]] || { print -u2 'Build first with ./scripts/build.sh -configuration Release'; exit 1; }
[[ ! -e "$output_package" && ! -L "$output_package" ]] || { print -u2 "Refusing to replace an existing artifact: $output_package"; exit 1; }
codesign --verify --deep --strict "$app_bundle"
mkdir -p "${output_package:h}"
staging_root="$(mktemp -d "${output_package:h}/.ReelFinch-PKG.XXXXXXXX")"
trap 'rm -rf -- "$staging_root"' EXIT
mkdir -p "$staging_root/root" "$staging_root/components"
ditto "$app_bundle" "$staging_root/root/ReelFinch.app"

# Derive requirements from the actual executable, not the build host.
python3 - "$staging_root" <<'PY'
import pathlib, plistlib, re, subprocess, sys
root = pathlib.Path(sys.argv[1])
bundle = root / 'root/ReelFinch.app'
info = plistlib.loads((bundle / 'Contents/Info.plist').read_bytes())
if info['CFBundleIdentifier'] != 'local.reelfinch.app':
    raise SystemExit('The source bundle is not ReelFinch.')
executable = info['CFBundleExecutable']
if pathlib.Path(executable).name != executable:
    raise SystemExit('Unexpected executable path.')
architectures = subprocess.check_output(
    ['lipo', '-archs', str(bundle / 'Contents/MacOS' / executable)], text=True).split()
if not architectures or not set(architectures) <= {'arm64', 'x86_64'}:
    raise SystemExit('Unsupported executable architecture.')
minimum_os = info['LSMinimumSystemVersion']
version = f"{info['CFBundleShortVersionString']}.{info['CFBundleVersion']}"
if not re.fullmatch(r'\d+(?:\.\d+)*', version + '.' + minimum_os):
    raise SystemExit('Expected numeric bundle and minimum-system versions.')
(root / 'version.txt').write_text(version)
with (root / 'requirements.plist').open('wb') as file:
    plistlib.dump({'os': [minimum_os], 'arch': architectures}, file)
with (root / 'components.plist').open('wb') as file:
    plistlib.dump([{
        'RootRelativeBundlePath': 'ReelFinch.app',
        'BundleIsRelocatable': False,
        'BundleIsVersionChecked': True,
        'BundleHasStrictIdentifier': True,
        'BundleOverwriteAction': 'upgrade',
    }], file)
PY

package_version="$(<"$staging_root/version.txt")"
pkgbuild --root "$staging_root/root" \
    --component-plist "$staging_root/components.plist" \
    --identifier local.reelfinch.installer.app --version "$package_version" \
    --install-location /Applications --ownership recommended \
    "$staging_root/components/ReelFinch-App.pkg"
productbuild --synthesize --product "$staging_root/requirements.plist" \
    --package "$staging_root/components/ReelFinch-App.pkg" "$staging_root/Distribution"

python3 - "$staging_root/Distribution" <<'PY'
from pathlib import Path
import sys
import xml.etree.ElementTree as ET
path = Path(sys.argv[1])
tree = ET.parse(path)
root = tree.getroot()
ET.SubElement(root, 'title').text = 'ReelFinch'
options = root.find('options')
if options is None:
    options = ET.SubElement(root, 'options')
options.set('customize', 'never')
options.set('require-scripts', 'false')
options.set('allow-external-scripts', 'false')
options.set('rootVolumeOnly', 'true')
ET.SubElement(root, 'domains', {
    'enable_anywhere': 'false', 'enable_currentUserHome': 'false',
    'enable_localSystem': 'true',
})
for tag in ('welcome', 'readme', 'conclusion'):
    ET.SubElement(root, tag, {'file': f'{tag}.rtf', 'mime-type': 'text/rtf'})
for tag, filename in (('background', 'background.png'), ('background-darkAqua', 'background-darkAqua.png')):
    ET.SubElement(root, tag, {
        'file': filename, 'mime-type': 'image/png',
        'alignment': 'bottomleft', 'scaling': 'none',
    })
closure = ET.SubElement(root, 'pkg-ref', {'id': 'local.reelfinch.installer.app'})
ET.SubElement(ET.SubElement(closure, 'must-close'), 'app', {'id': 'local.reelfinch.app'})
for choice in root.findall('choice'):
    choice.set('title', 'ReelFinch')
    choice.set('description', 'Movies, TV, anime and music — installed in Applications.')
ET.indent(tree, space='    ')
tree.write(path, encoding='utf-8', xml_declaration=True)
PY

productbuild --distribution "$staging_root/Distribution" \
    --resources assets/installer/resources --package-path "$staging_root/components" \
    --identifier local.reelfinch.installer --version "$package_version" \
    "$staging_root/ReelFinch.pkg"
python3 scripts/verify_installer.py "$staging_root/ReelFinch.pkg" "$app_bundle"

# Staging is beside the output: link publishes atomically and refuses overwrite.
ln "$staging_root/ReelFinch.pkg" "$output_package"
shasum -a 256 "$output_package"
print "Local native installer: $output_package"
