#!/usr/bin/env python3
"""Archive Amidst, upload it to App Store Connect, and give it to the internal TestFlight group.

    python3 Tools/ship-testflight.py --notes "What to test…"     # archive, sign, upload, add to "Family"
    python3 Tools/ship-testflight.py --dry-run                     # archive and sign only; nothing is uploaded

Signing is automatic (team ZQ357M85HS) through the Apple account signed in to Xcode and Apple's cloud-managed
distribution certificate, the same way Xcode's Organizer uploads, so no certificates are created or stored here.
The App Store Connect API key in ~/.config/amidst-stores/config.json does everything else (checks, What to Test,
the TestFlight group). The script never submits anything for App Review. Bump MARKETING_VERSION
/ CURRENT_PROJECT_VERSION first: App Store Connect rejects a build number it has already seen.
"""
import argparse
import os
import plistlib
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from appstoreconnect import Client  # noqa: E402  (re-execs into the store-tools venv if needed)

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / 'Zood iOS.xcodeproj'
TEAM = 'ZQ357M85HS'


def project_version():
    text = (PROJECT / 'project.xcproj').read_text()
    version = re.search(r'"MARKETING_VERSION": "([^"]+)"', text).group(1)
    build = re.search(r'"CURRENT_PROJECT_VERSION": "([^"]+)"', text).group(1)
    return version, build


def run(cmd, log):
    print('$', ' '.join(cmd[:4]), '…', f'(log: {log})', flush=True)
    with open(log, 'w') as f:
        if subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT, cwd=ROOT).returncode:
            tail = Path(log).read_text().splitlines()[-25:]
            sys.exit('Failed:\n' + '\n'.join(tail))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--notes', help='"What to Test" text for TestFlight testers')
    p.add_argument('--dry-run', action='store_true', help='Archive and export a signed IPA locally; upload nothing')
    p.add_argument('--no-wait', action='store_true', help="Upload, but don't wait for processing or add to the group")
    args = p.parse_args()

    asc = Client()
    version, build = project_version()
    app = asc.app()
    seen = asc.get('/builds', **{'filter[app]': app['id'], 'filter[version]': build, 'limit': 1})['data']
    if seen and not args.dry_run:
        sys.exit(f'Build {build} is already in App Store Connect. Bump CURRENT_PROJECT_VERSION first.')
    if subprocess.run(['git', 'status', '--porcelain', '--untracked-files=no'], cwd=ROOT,
                      capture_output=True, text=True).stdout.strip():
        print('Note: the working tree has uncommitted changes; they will be in this build.')
    print(f"Amidst {version} ({build}) → {'local export only' if args.dry_run else 'TestFlight'}")

    work = Path(tempfile.mkdtemp(prefix='amidst-testflight.'))
    archive = work / 'Amidst.xcarchive'
    run(['xcodebuild', 'archive', '-project', str(PROJECT), '-scheme', 'Zood iOS', '-configuration', 'Release',
         '-destination', 'generic/platform=iOS', '-archivePath', str(archive), '-allowProvisioningUpdates'],
        work / 'archive.log')

    options = {'method': 'app-store-connect', 'teamID': TEAM, 'signingStyle': 'automatic',
               'destination': 'export' if args.dry_run else 'upload', 'uploadSymbols': True,
               'manageAppVersionAndBuildNumber': False}
    with open(work / 'ExportOptions.plist', 'wb') as f:
        plistlib.dump(options, f)
    run(['xcodebuild', '-exportArchive', '-archivePath', str(archive), '-exportPath', str(work / 'export'),
         '-exportOptionsPlist', str(work / 'ExportOptions.plist'), '-allowProvisioningUpdates'],
        work / 'export.log')
    if args.dry_run:
        print(f'Signed IPA (not uploaded): {work / "export"}')
        return
    print('Uploaded. App Store Connect is processing the build…')
    if args.no_wait:
        return

    # Wait for processing, then add the build to the internal group (internal groups may also auto-add it).
    deadline = time.time() + 45 * 60
    while True:
        found = asc.get('/builds', **{'filter[app]': app['id'], 'filter[version]': build,
                                      'filter[preReleaseVersion.version]': version, 'limit': 1})['data']
        state = found[0]['attributes']['processingState'] if found else 'NOT YET VISIBLE'
        if state == 'VALID':
            break
        if state in ('FAILED', 'INVALID'):
            sys.exit(f'App Store Connect marked build {build} {state}. Check your email for details.')
        if time.time() > deadline:
            sys.exit(f'Still {state} after 45 minutes; it will finish on its own. Rerun with --no-wait later.')
        print(f'  {state}…', flush=True)
        time.sleep(30)
    build_id = found[0]['id']

    if args.notes:
        locs = asc.get(f'/builds/{build_id}/betaBuildLocalizations')['data']
        loc = next((l for l in locs if l['attributes']['locale'] == 'en-US'), None)
        body = {'data': {'type': 'betaBuildLocalizations', 'attributes': {'whatsNew': args.notes}}}
        if loc:
            body['data']['id'] = loc['id']
            asc.request('PATCH', f"/betaBuildLocalizations/{loc['id']}", json=body)
        else:
            body['data']['attributes']['locale'] = 'en-US'
            body['data']['relationships'] = {'build': {'data': {'type': 'builds', 'id': build_id}}}
            asc.request('POST', '/betaBuildLocalizations', json=body)

    name = asc.cfg['testflight_group']
    groups = asc.get(f"/apps/{app['id']}/betaGroups")['data']
    group = next((g for g in groups if g['attributes']['name'] == name), None)
    if not group:
        sys.exit(f'No TestFlight group named {name!r}')
    if group['attributes'].get('hasAccessToAllBuilds'):
        # An internal group with automatic distribution gets every build; Apple refuses manual adds (404).
        state = asc.get(f'/builds/{build_id}/buildBetaDetail')['data']['attributes']['internalBuildState']
        print(f'Build {version} ({build}) is in TestFlight; "{name}" gets every build automatically ({state}).')
        return
    already = {b['id'] for b in asc.get(f"/betaGroups/{group['id']}/relationships/builds", limit=200)['data']}
    if build_id not in already:
        asc.request('POST', f"/betaGroups/{group['id']}/relationships/builds",
                    json={'data': [{'type': 'builds', 'id': build_id}]})
    print(f'Build {version} ({build}) is in TestFlight for "{name}".')


if __name__ == '__main__':
    main()
