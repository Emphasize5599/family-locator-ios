#!/usr/bin/env python3
"""Capture native Debug screens with fictional fixtures; build a searchable light/dark gallery."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import uuid
import zipfile

from tour_gallery import gallery

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = 'com.bensanzone.amidst'
SCENES = ['onboarding', 'map', 'map-many-friends', 'map-folders', 'map-folders-open', 'map-folders-open-long', 'map-folders-open-rename', 'friend-overlap', 'friend', 'friend-status', 'sharing-overview', 'friend-temporary-share', 'friend-short-name', 'friend-two-line-name', 'friend-long-name', 'friend-updated', 'friend-unsupported', 'friend-contact-photo', 'add-friend', 'add-friend-share', 'profile-nickname', 'requests', 'requests-empty',
          'safety-number', 'timed-share', 'friend-nickname', 'friend-nickname-scroll', 'account', 'settings', 'settings-permissions', 'settings-support', 'settings-nickname', 'notices', 'avatar-crop',
          'blocked-users', 'blocked-empty', 'delete-account', 'store-bridge-south', 'store-bridge-midspan',
          'store-bridge-north', 'store-central-park', 'store-westminster', 'store-griffith-park', 'store-requests']
SCENES += ['friend-temporary-share-selected', 'friend-temporary-active', 'permissions',
           'invite-modes', 'friend-photo', 'linked-contact', 'timed-share-end-time', 'timed-share-duration']
MENU_SCENES = [scene for scene in SCENES if not scene.startswith('store-')]
SHOWCASE_STEPS = ['map', 'friend', 'folder', 'requests', 'invite', 'timed', 'wheel', 'duration', 'android']
SCENES += [f'{location}-{step}' for location in ['store-central-park', 'store-highway'] for step in SHOWCASE_STEPS]
# App Store gallery panels, rendered in the app (Views/StoreGallery.swift).
SEARCH_ARTWORK = 'store-central-park-search-artwork'
WIDE_GALLERIES = {SEARCH_ARTWORK} | {f'store-central-park-gallery-{display}-{n}'
                  for display in ('ipad', 'duo-outer', 'duo-inner') for n in (1, 2, 3)}
SCENES += [f'store-central-park-gallery-{n}' for n in (1, 2, 3, 9)]  # 9: calibration grid


def run(*args, env=None, check=True, timeout=60):
    return subprocess.run(args, env=env, text=True, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, check=check, timeout=timeout).stdout.strip()


def sim(*args, **kwargs):
    return run('xcrun', 'simctl', *args, **kwargs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', nargs='?', default='/private/tmp/zood-ui-tour')
    parser.add_argument('--display', help='simctl display ID or name for devices with multiple screens')
    parser.add_argument('--device', help='Optional simulator UUID; otherwise a dedicated tour simulator is created/reused')
    parser.add_argument('--derived-data', default='/private/tmp/zood-tour-derived')
    parser.add_argument('--scenes', default=','.join(SCENES))
    parser.add_argument('--menus', action='store_true', help='Capture all app menus and regular app scenes')
    parser.add_argument('--variants', default='light,dark,large-text')
    parser.add_argument('--wait-for-ready-file', type=Path, help='Pause after launch until this file is created')
    parser.add_argument('--no-build', action='store_true')
    parser.add_argument('--shutdown', action='store_true',
                        help='Shut the simulator down afterwards. By default it stays booted (and keeps its pose, such as '
                             'a closed iPhone Duo) for the next capture; the next run still shuts down any other simulator.')
    parser.add_argument('--append', action='store_true', help='Retain existing captures while updating selected scenes/variants')
    args = parser.parse_args()
    scenes = MENU_SCENES if args.menus else args.scenes.split(',')
    variants = args.variants.split(',')
    if set(scenes) - set(SCENES) - WIDE_GALLERIES or set(variants) - {'light', 'dark', 'large-text'}:
        parser.error('Unknown scene or variant')
    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    captures, failures = [], []
    if args.append and (out / 'manifest.json').exists():
        allowed = {f'{variant}/{scene}.png' for variant in ['light', 'dark', 'large-text'] for scene in set(SCENES) | WIDE_GALLERIES}
        captures = [c for c in json.loads((out / 'manifest.json').read_text())['captures']
                    if c['file'] in allowed and (out / c['file']).is_file()]
    consecutive_failures = 0
    device = args.device
    if not device:
        devices = json.loads(sim('list', 'devices', 'available', '-j'))['devices']
        device = next((d['udid'] for group in devices.values() for d in group
                       if d['name'] == 'Family Locator Screenshot Tour'), None)
        if not device:
            runtimes = json.loads(sim('list', 'runtimes', '-j'))['runtimes']
            runtime = max((r for r in runtimes if r['isAvailable'] and '.iOS-' in r['identifier']),
                          key=lambda r: tuple(map(int, r['version'].split('.'))))
            types = json.loads(sim('list', 'devicetypes', '-j'))['devicetypes']
            phones = [d for d in types if d['name'].startswith('iPhone')]
            phone = next((d for d in reversed(phones) if 'Pro' in d['name'] and 'Max' not in d['name']), phones[-1])
            device = sim('create', 'Family Locator Screenshot Tour', phone['identifier'], runtime['identifier'])
    # This development Mac has 8 GB of RAM, so only one simulator may run at a time.
    # Shut down every other booted simulator, then reuse the tour simulator if it's already running.
    booted = json.loads(sim('list', 'devices', 'booted', '-j'))['devices']
    for other in (d['udid'] for group in booted.values() for d in group):
        if other != device:
            sim('shutdown', other, check=False)
    sim('boot', device, check=False)  # Fails harmlessly when it is already booted.
    # Some runtimes report a migration error while still completing boot. Installation below is authoritative.
    try:
        sim('bootstatus', device, '-b', check=False, timeout=30)
    except subprocess.TimeoutExpired:
        print('Boot status timed out; trying installation on the booted simulator.', flush=True)
    derived = Path(args.derived_data).resolve()
    if not args.no_build:
        device_family = ['TARGETED_DEVICE_FAMILY=1,2'] if any(scene in WIDE_GALLERIES for scene in scenes) else []
        with (out / 'build.log').open('w') as log:
            subprocess.run(['xcodebuild', '-project', str(ROOT / 'Zood iOS.xcodeproj'), '-scheme', 'Zood iOS',
                            '-configuration', 'Debug', '-sdk', 'iphonesimulator', '-destination', f'id={device}',
                            '-derivedDataPath', str(derived), 'CODE_SIGNING_ALLOWED=NO', *device_family, 'build'],
                           stdout=log, stderr=subprocess.STDOUT, check=True)
    app = derived / 'Build/Products/Debug-iphonesimulator/Amidst.app'
    sim('install', device, str(app), timeout=180)
    container = Path(sim('get_app_container', device, BUNDLE, 'data'))
    ready = container / 'Documents/tour-ready.txt'
    previous_appearance = sim('ui', device, 'appearance', check=False)
    ready.unlink(missing_ok=True)
    request_file = container / 'Documents/tour-request.json'
    request_file.parent.mkdir(parents=True, exist_ok=True)
    request_file.unlink(missing_ok=True)
    sim('launch', '--terminate-running-process', device, BUNDLE,
        env=dict(os.environ, SIMCTL_CHILD_ZOOD_SCREENSHOT_TOUR=scenes[0]))
    try:
        if args.wait_for_ready_file:
            print(f'Tour app launched. Waiting for {args.wait_for_ready_file}', flush=True)
            while not args.wait_for_ready_file.is_file():
                time.sleep(1)
        sim('status_bar', device, 'override', '--time', '9:41', '--dataNetwork', 'wifi',
            '--wifiMode', 'active', '--wifiBars', '3', '--batteryState', 'charged', '--batteryLevel', '100')
        for variant in variants:
            if consecutive_failures >= 3:
                break
            sim('ui', device, 'appearance', 'dark' if variant == 'dark' else 'light')
            for scene in scenes:
                try:
                    ready.unlink(missing_ok=True)
                    token = str(uuid.uuid4())
                    request_file.write_text(json.dumps({'scene': scene, 'token': token, 'largeText': variant == 'large-text'}))
                    deadline = time.monotonic() + 45
                    while time.monotonic() < deadline:
                        if ready.exists() and ready.read_text() == token:
                            break
                        time.sleep(0.2)
                    else:
                        raise RuntimeError('Tour did not signal readiness; refusing to capture a non-tour screen')
                    file = Path(variant) / f'{scene}.png'
                    (out / variant).mkdir(exist_ok=True)
                    display_flags = [f'--display={args.display}'] if args.display else []
                    sim('io', device, 'screenshot', *display_flags, str(out / file))
                    captures = [c for c in captures if c['file'] != file.as_posix()]
                    captures.append({'title': f'{scene} · {variant}', 'file': file.as_posix()})
                    consecutive_failures = 0
                    print(f'Captured {scene} ({variant})', flush=True)
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired, RuntimeError) as error:
                    failures.append({'scene': scene, 'variant': variant, 'error': str(error)})
                    consecutive_failures += 1
                    print(f'Failed {scene} ({variant}): {error}', flush=True)
                    if consecutive_failures >= 3:
                        break
    finally:
        try:
            sim('terminate', device, BUNDLE, check=False)
            sim('status_bar', device, 'clear', check=False)
            if previous_appearance in ['light', 'dark']:
                sim('ui', device, 'appearance', previous_appearance, check=False)
        except subprocess.TimeoutExpired:
            failures.append({'error': 'Simulator timed out during cleanup'})
        finally:
            if args.shutdown:
                sim('shutdown', device, check=False)
    gallery(out, captures, 'iOS')
    (out / 'manifest.json').write_text(json.dumps({'device': device, 'captures': captures, 'failures': failures}, indent=2))
    with zipfile.ZipFile(out / 'family-locator-ui-tour.zip', 'w', zipfile.ZIP_DEFLATED) as archive:
        for name in ['index.html', 'viewer.html', 'manifest.json']:
            archive.write(out / name, name)
        for capture in captures:
            archive.write(out / capture['file'], capture['file'])
    print(f'{len(captures)} captures, {len(failures)} failures: {out / "index.html"}', flush=True)
    return 1 if failures else 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(error.stderr or str(error), file=sys.stderr)
        sys.exit(1)
