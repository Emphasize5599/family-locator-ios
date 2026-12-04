#!/usr/bin/env python3
"""Replace the App Store screenshots with the ones in Marketing/App Store screenshots.

    python3 Tools/upload-app-store-screenshots.py --dry-run   # check files and show what would change
    python3 Tools/upload-app-store-screenshots.py             # upload to the editable App Store version

Each App Store Connect slot gets its folder's 01–03.png in order. The iPhone Duo slot holds both screens: the
outer (folded) set first, then the inner. New screenshots are uploaded before the old ones are removed, so a
failed run never leaves a slot empty. Only an editable version (Prepare for Submission, rejected, and so on) is
changed; nothing is submitted for review.
"""
import argparse
import hashlib
import struct
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from appstoreconnect import Client  # noqa: E402

import requests  # noqa: E402

GALLERY = Path(__file__).resolve().parent.parent / 'Marketing' / 'App Store screenshots'
SLOTS = {  # App Store Connect display type → (folder, expected size) in upload order
    'APP_IPHONE_61': [('iPhone 6.3-inch', (1206, 2622))],
    'APP_IPAD_PRO_3GEN_129': [('iPad 13-inch', (2064, 2752))],
    'APP_IPHONE_DUO': [('iPhone Duo outer', (1398, 2034)), ('iPhone Duo inner', (2007, 2853))],
}
EDITABLE = {'PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED',
            'INVALID_BINARY', 'DEVELOPER_REMOVED_FROM_SALE'}


def png_size(path):
    with open(path, 'rb') as f:
        head = f.read(26)
    if head[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError(f'{path} is not a PNG')
    width, height = struct.unpack('>II', head[16:24])
    if head[25] in (4, 6):  # grey+alpha, RGBA
        raise ValueError(f'{path} has an alpha channel; App Store screenshots must be opaque')
    return width, height


def files_for(display_type):
    files = []
    for folder, size in SLOTS[display_type]:
        for n in (1, 2, 3):
            path = GALLERY / folder / f'{n:02}.png'
            if png_size(path) != size:
                raise ValueError(f'{path} is {png_size(path)}, expected {size}')
            files.append(path)
    return files


def upload(asc, set_id, path):
    data = path.read_bytes()
    created = asc.request('POST', '/appScreenshots', json={'data': {
        'type': 'appScreenshots', 'attributes': {'fileName': path.name, 'fileSize': len(data)},
        'relationships': {'appScreenshotSet': {'data': {'type': 'appScreenshotSets', 'id': set_id}}}}})['data']
    for op in created['attributes']['uploadOperations']:
        chunk = data[op['offset']:op['offset'] + op['length']]
        headers = {h['name']: h['value'] for h in op['requestHeaders']}
        r = requests.request(op['method'], op['url'], headers=headers, data=chunk, timeout=120)
        r.raise_for_status()
    asc.request('PATCH', f"/appScreenshots/{created['id']}", json={'data': {
        'type': 'appScreenshots', 'id': created['id'],
        'attributes': {'uploaded': True, 'sourceFileChecksum': hashlib.md5(data).hexdigest()}}})
    return created['id']


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--dry-run', action='store_true')
    p.add_argument('--version', help='App Store version string to update (default: the editable one)')
    p.add_argument('--only', choices=sorted(SLOTS), action='append', help='Limit to these slots')
    args = p.parse_args()

    plan = {t: files_for(t) for t in (args.only or SLOTS)}  # validates every file before touching anything
    asc = Client()
    app = asc.app()
    versions = asc.get(f"/apps/{app['id']}/appStoreVersions", limit=20)['data']
    if args.version:
        version = next((v for v in versions if v['attributes']['versionString'] == args.version), None)
    else:
        version = next((v for v in versions if v['attributes']['appStoreState'] in EDITABLE
                        and v['attributes']['platform'] == 'IOS'), None)
    if not version:
        sys.exit('No editable App Store version. Create the next version in App Store Connect first.')
    state = version['attributes']['appStoreState']
    if state not in EDITABLE:
        sys.exit(f"Version {version['attributes']['versionString']} is {state}; its screenshots can't change.")
    loc = next(l for l in asc.get(f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations")['data']
               if l['attributes']['locale'] == 'en-US')
    sets = {s['attributes']['screenshotDisplayType']: s
            for s in asc.get(f"/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets",
                             include='appScreenshots', limit=50)['data']}
    existing = {t: asc.get(f"/appScreenshotSets/{s['id']}/appScreenshots", limit=50)['data']
                for t, s in sets.items() if t in plan}
    matching = set()

    print(f"Version {version['attributes']['versionString']} ({state}), en-US")
    for display_type, files in plan.items():
        current = [asset['attributes'] for asset in existing.get(display_type, [])]
        checksums = [hashlib.md5(file.read_bytes()).hexdigest() for file in files]
        if (len(current) == len(files)
                and all(asset['assetDeliveryState']['state'] == 'COMPLETE'
                        and asset.get('sourceFileChecksum') == checksum
                        for asset, checksum in zip(current, checksums))):
            matching.add(display_type)
            print(f'  {display_type}: {len(files)} screenshots already match')
            continue
        old = [s['id'] for s in sets[display_type]['relationships']['appScreenshots']['data']] \
            if display_type in sets else []
        print(f'  {display_type}: replace {len(old)} with {len(files)} — '
              + ', '.join(f'{f.parent.name}/{f.name}' for f in files))
    if args.dry_run:
        print('Dry run: nothing changed.')
        return

    for display_type, files in plan.items():
        if display_type in matching:
            continue
        if display_type in sets:
            set_id = sets[display_type]['id']
            old = [s['id'] for s in sets[display_type]['relationships']['appScreenshots']['data']]
        else:
            set_id = asc.request('POST', '/appScreenshotSets', json={'data': {
                'type': 'appScreenshotSets', 'attributes': {'screenshotDisplayType': display_type},
                'relationships': {'appStoreVersionLocalization': {
                    'data': {'type': 'appStoreVersionLocalizations', 'id': loc['id']}}}}})['data']['id']
            old = []
        # A set holds at most 10 screenshots. When old + new won't fit (the Duo slot holds 6), remove just enough
        # old ones first, newest first, so leftovers from an interrupted run go before the originals.
        overflow = len(old) + len(files) - 10
        if overflow > 0:
            for i in old[-overflow:]:
                asc.request('DELETE', f'/appScreenshots/{i}')
            old = old[:-overflow]
        new = [upload(asc, set_id, f) for f in files]
        # Wait until Apple has processed the new images before removing the old ones.
        for _ in range(60):
            states = [asc.get(f'/appScreenshots/{i}')['data']['attributes']['assetDeliveryState']['state']
                      for i in new]
            if any(s == 'FAILED' for s in states):
                sys.exit(f'{display_type}: App Store Connect rejected an image; the old screenshots are untouched.')
            if all(s == 'COMPLETE' for s in states):
                break
            time.sleep(5)
        else:
            sys.exit(f'{display_type}: image processing timed out; the existing screenshots are still in place.')
        for i in old:
            asc.request('DELETE', f'/appScreenshots/{i}')
        asc.request('PATCH', f'/appScreenshotSets/{set_id}/relationships/appScreenshots',
                    json={'data': [{'type': 'appScreenshots', 'id': i} for i in new]})
        print(f'  {display_type}: done')
    print('Screenshots updated. Nothing was submitted for review.')


if __name__ == '__main__':
    main()
