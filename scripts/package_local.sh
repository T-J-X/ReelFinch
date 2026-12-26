#!/bin/zsh
# Package an already-built local app without installing, signing or uploading it.
set -euo pipefail
cd "${0:A:h:h}"

app_bundle="${1:-.build/Xcode/Build/Products/Release/ReelFinch.app}"
output_image="${2:-.build/Installers/ReelFinch-Local-$(date +%Y%m%d-%H%M%S).dmg}"
[[ -d "$app_bundle" ]] || { print -u2 'Build ReelFinch first with ./scripts/build.sh -configuration Release'; exit 1; }
[[ ! -e "$output_image" ]] || { print -u2 "Refusing to replace an existing artifact: $output_image"; exit 1; }
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app_bundle/Contents/Info.plist")" == 'local.reelfinch.app' ]] || {
    print -u2 'The source bundle is not ReelFinch.'; exit 1
}
codesign --verify --deep --strict "$app_bundle"
staging_root="$(mktemp -d "${TMPDIR:-/tmp}/ReelFinch-Package.XXXXXXXX")"
trap 'rm -rf -- "$staging_root"' EXIT
ditto "$app_bundle" "$staging_root/ReelFinch.app"
ln -s /Applications "$staging_root/Applications"
cat > "$staging_root/Read Me.txt" <<'EOF'
ReelFinch — local development build

Install or update
1. Quit an existing ReelFinch after any operation finishes.
2. Drag ReelFinch.app to Applications. If updating, use Finder's Replace action.
3. Open ReelFinch from Applications and eject this disk image.

Replacing the complete application also replaces its bundled light/dark icon.
Settings, folder grants and history remain in the app's existing sandbox container.
Settings > Appearance selects a Dock icon style; System Default uses the bundled
icon. Finder displays the bundled icon. macOS may briefly retain a cached icon.

This is a local, ad-hoc-signed development build, not a notarized public release.
The disk image does not run an installer, change security settings, or install
helpers. It does not start automatically or modify your media.

Start with Load Folder or Load Files. Choose metadata and a naming profile, then
review both filenames and full paths before applying any change. Rename in place
is the default. A selected destination may use the reviewed library-folder layout.
History provides validated Undo; changes made by other apps can block it.
EOF
mkdir -p "${output_image:h}"
hdiutil create -quiet -volname ReelFinch -srcfolder "$staging_root" -format UDZO "$output_image"
hdiutil verify "$output_image"
shasum -a 256 "$output_image"
print "Local installation image: $output_image"
