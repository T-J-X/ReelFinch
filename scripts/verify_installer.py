#!/usr/bin/env python3
"""Inspect a local PKG without installing or launching anything."""

import hashlib
import json
import os
from pathlib import Path
import plistlib
import stat
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


def run(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.PIPE)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_receipt_version(info, source_info):
    expected = f"{source_info['CFBundleShortVersionString']}.{source_info['CFBundleVersion']}"
    require(info.get('version') == expected,
            f'Component receipt version must match the source app: expected {expected!r}.')


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def inventory(root):
    result = {}
    for path in sorted(root.rglob('*')):
        relative = path.relative_to(root).as_posix()
        mode = stat.S_IMODE(path.lstat().st_mode)
        if path.is_symlink():
            result[relative] = {'link': os.readlink(path), 'mode': mode}
        elif path.is_file():
            result[relative] = {'sha256': digest(path), 'bytes': path.stat().st_size, 'mode': mode}
        elif path.is_dir():
            result[relative] = {'directory': True, 'mode': mode}
        else:
            raise SystemExit(f'Unexpected special payload entry: {relative}')
    return result


def main():
    require(len(sys.argv) in (3, 4), 'Usage: verify_installer.py PACKAGE SOURCE_APP [MANIFEST.json]')
    package, source = (Path(value).resolve() for value in sys.argv[1:3])
    require(package.is_file() and source.is_dir(), 'Package and source app must exist.')
    source_info = plistlib.loads((source / 'Contents/Info.plist').read_bytes())
    require(source_info['CFBundleIdentifier'] == 'local.reelfinch.app', 'Incorrect source bundle.')
    architectures = set(run('lipo', '-archs', str(source / 'Contents/MacOS/ReelFinch')).split())
    source_files = inventory(source)
    run('codesign', '--verify', '--deep', '--strict', str(source))

    with tempfile.TemporaryDirectory(prefix='ReelFinch-PKG-Verify-') as temporary:
        expanded = Path(temporary) / 'expanded'
        run('pkgutil', '--expand-full', str(package), str(expanded))
        components = list(expanded.glob('*.pkg'))
        require(len(components) == 1, 'Expected exactly one component package.')
        component = components[0]
        require(not list(expanded.rglob('Scripts')), 'Installer scripts are not allowed.')
        info = ET.parse(component / 'PackageInfo').getroot()
        require(info.get('identifier') == 'local.reelfinch.installer.app', 'Incorrect receipt identifier.')
        verify_receipt_version(info, source_info)
        require(info.get('install-location') == '/Applications', 'Unexpected install location.')
        require(not info.findall('scripts/*') and not info.findall('relocate/*'),
                'Unexpected scripts or bundle relocation.')
        require(info.find("bundle-version/bundle[@id='local.reelfinch.app']") is not None,
                'Missing app bundle version check.')
        require(info.find("upgrade-bundle/bundle[@id='local.reelfinch.app']") is not None,
                'Whole-bundle replacement is required.')
        require(info.find("strict-identifier/bundle[@id='local.reelfinch.app']") is not None,
                'Strict bundle identity is required.')
        payload = component / 'Payload'
        require({path.name for path in payload.iterdir()} == {'ReelFinch.app'},
                'Payload must contain only ReelFinch.app.')
        installed = payload / 'ReelFinch.app'
        require(inventory(installed) == source_files,
                'Packaged file bytes, paths, types or permissions differ from the built app.')
        run('codesign', '--verify', '--deep', '--strict', str(installed))
        entitlements = plistlib.loads(run('codesign', '-d', '--entitlements', ':-', str(installed)).encode())
        expected = {
            'com.apple.security.app-sandbox', 'com.apple.security.files.bookmarks.app-scope',
            'com.apple.security.files.user-selected.read-write', 'com.apple.security.network.client',
        }
        require(entitlements == dict.fromkeys(expected, True),
                'Release entitlements must retain sandbox/access/network and exclude debugger permission.')

        distribution = ET.parse(expanded / 'Distribution').getroot()
        options = distribution.find('options')
        require(options is not None, 'Missing Installer options.')
        for key, value in {'customize': 'never', 'require-scripts': 'false',
                           'allow-external-scripts': 'false', 'rootVolumeOnly': 'true'}.items():
            require(options.get(key) == value, f'Unexpected Installer option {key}.')
        require(set(options.get('hostArchitectures', '').split(',')) == architectures,
                'Installer architectures do not match the executable.')
        domains = distribution.find('domains')
        require(domains is not None and domains.attrib == {
            'enable_anywhere': 'false', 'enable_currentUserHome': 'false', 'enable_localSystem': 'true',
        }, 'Install domain must be local system only.')
        os_version = distribution.find('volume-check/allowed-os-versions/os-version')
        require(os_version is not None and os_version.get('min') == source_info['LSMinimumSystemVersion'],
                'Minimum macOS requirement differs from the app.')
        require(distribution.find("pkg-ref/must-close/app[@id='local.reelfinch.app']") is not None,
                'Native app-close requirement is missing.')
        require(distribution.find('script') is None, 'Custom Installer JavaScript is not required.')
        require(all('customLocation' not in choice.attrib and
                    'customLocationAllowAlternateVolumes' not in choice.attrib
                    for choice in distribution.findall('choice')),
                'Installer choices must not override the fixed destination.')
        for tag in ('welcome', 'readme', 'conclusion', 'background', 'background-darkAqua'):
            resource = distribution.find(tag)
            require(resource is not None and (expanded / 'Resources' / resource.get('file', '')).is_file(),
                    f'Missing Installer {tag} resource.')
        package_refs = [node.text.strip() for node in distribution.findall('pkg-ref')
                        if node.text and node.text.strip()]
        require(package_refs in (['ReelFinch-App.pkg'], ['#ReelFinch-App.pkg']),
                f'Unexpected component or remote package reference: {package_refs!r}')
        resources = inventory(expanded / 'Resources')
        resource_source = Path(__file__).resolve().parents[1] / 'assets/installer/resources'
        require(resources == inventory(resource_source), 'Packaged Installer resources differ from source.')
        package_info = info.attrib

    report = {
        'package': package.name, 'sha256': digest(package), 'bytes': package.stat().st_size,
        'app_version': source_info['CFBundleShortVersionString'], 'app_build': source_info['CFBundleVersion'],
        'architectures': sorted(architectures), 'minimum_macos': source_info['LSMinimumSystemVersion'],
        'package_info': package_info, 'entitlements': entitlements,
        'app_entries': source_files, 'installer_resources': resources,
        'validation': 'PASS: exact app payload, app signatures, install/update policy, requirements, resources; no installation',
    }
    if len(sys.argv) == 4:
        # Preserve earlier validation records instead of silently replacing them.
        with Path(sys.argv[3]).open('x') as file:
            json.dump(report, file, indent=2, sort_keys=True)
            file.write('\n')
    print(report['validation'])
    print(f"{package.name}: {report['bytes']:,} bytes; {', '.join(sorted(architectures))}; macOS {report['minimum_macos']}+")
    print(f"SHA-256: {report['sha256']}")


if __name__ == '__main__':
    main()
