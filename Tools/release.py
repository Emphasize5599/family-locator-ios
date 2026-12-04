#!/usr/bin/env python3
"""Publish one iOS release end to end, so no step is forgotten.

    python3 Tools/release.py --notes-file notes.md --testers "What to Test…" --whats-new "App Store text…" \\
        --review-notes-file ~/.config/amidst-stores/app-review-notes.txt
    python3 Tools/release.py --check        # audit the current version: GitHub assets, TestFlight, store text

Run it after committing and pushing the release commit to main. It:
  1. refuses a dirty tree, an unpushed commit, or a version whose tag already exists;
  2. builds an arm64 Release with CODE_SIGNING_ALLOWED=NO and packages Amidst-<v>-unsigned.ipa and
     Amidst-<v>-fakesigned.ipa (ad-hoc signed app and extension, placeholder entitlements from Tools/release-entitlements);
  3. checks version, build, minimum iOS, privacy manifest, arm64, and that the Debug tour fixtures are absent;
  4. creates the GitHub pre-release v<v>-review with both IPAs and checks they are attached;
  5. uploads to TestFlight's Family group with What to Test (Tools/ship-testflight.py);
  6. points the editable App Store version at <v> and sets What's New, App Review notes and TestFlight beta review
     notes. Nothing is submitted for review.
Review notes stay outside the repo (they sit next to the demo account). Pass --keep-review-notes only when the
previous notes are still accurate for this build.
"""
import argparse
import json
import plistlib
import re
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from appstoreconnect import Client  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
REPO = 'Emphasize5599/family-locator-ios'
ENTITLEMENTS = ROOT / 'Tools/release-entitlements'
# Live Requests while closed, and specific notification text. Each needs <name>.entitlements in ENTITLEMENTS.
EXTENSIONS = ['AmidstLocationPush', 'AmidstNotifications']
EDITABLE = {'PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'INVALID_BINARY'}
REVIEW_FIELDS = ('contactFirstName', 'contactLastName', 'contactPhone', 'contactEmail', 'demoAccountName',
                 'demoAccountPassword', 'demoAccountRequired')


def project_version():
    text = (ROOT / 'Zood iOS.xcodeproj/project.xcproj').read_text()
    return (re.search(r'"MARKETING_VERSION": "([^"]+)"', text).group(1),
            re.search(r'"CURRENT_PROJECT_VERSION": "([^"]+)"', text).group(1))


def sh(*cmd, capture=True, check=True, cwd=ROOT):
    r = subprocess.run(cmd, cwd=cwd, text=True, capture_output=capture)
    if check and r.returncode:
        sys.exit(f"Failed: {' '.join(map(str, cmd))}\n{(r.stdout or '')[-2000:]}{(r.stderr or '')[-2000:]}")
    return (r.stdout or '').strip()


def github_assets(tag):
    r = subprocess.run(['gh', 'release', 'view', tag, '-R', REPO, '--json', 'assets,isPrerelease'],
                       text=True, capture_output=True)
    return json.loads(r.stdout) if r.returncode == 0 else None


def check_github(version):
    tag = f'v{version}-review'
    info = github_assets(tag)
    if info is None:
        return [f'no GitHub release {tag}']
    have = {a['name'] for a in info['assets']}
    want = {f'Amidst-{version}-unsigned.ipa', f'Amidst-{version}-fakesigned.ipa'}
    problems = [f'{tag} is missing {m}' for m in sorted(want - have)]
    if not info['isPrerelease']:
        problems.append(f'{tag} should be a pre-release')
    return problems


def check_store(asc, version, build):
    app = asc.app()['id']
    problems = []
    builds = asc.get('/builds', **{'filter[app]': app, 'filter[version]': build,
                                   'filter[preReleaseVersion.version]': version})['data']
    if not builds:
        problems.append(f'build {version} ({build}) is not in TestFlight')
    elif not any(l['attributes'].get('whatsNew') for l in asc.get(f"/builds/{builds[0]['id']}/betaBuildLocalizations")['data']):
        problems.append('TestFlight build has no What to Test')
    v = next((v for v in asc.get(f'/apps/{app}/appStoreVersions', limit=20)['data']
              if v['attributes']['versionString'] == version), None)
    if not v:
        return problems + [f'no App Store version {version}']
    if not all(l['attributes'].get('whatsNew') for l in asc.get(f"/appStoreVersions/{v['id']}/appStoreVersionLocalizations")['data']):
        problems.append(f'App Store {version} has an empty What\'s New')
    return problems


def build_ipas(version, build, out):
    dd = out / 'dd'
    with open(out / 'build.log', 'w') as log:
        r = subprocess.run(['xcodebuild', '-project', 'Zood iOS.xcodeproj', '-scheme', 'Zood iOS', '-configuration', 'Release',
                            '-sdk', 'iphoneos', '-destination', 'generic/platform=iOS', 'ARCHS=arm64',
                            '-derivedDataPath', str(dd), 'CODE_SIGNING_ALLOWED=NO', 'build'],
                           cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    if r.returncode:
        sys.exit(f'Release build failed; see {out / "build.log"}')
    app = dd / 'Build/Products/Release-iphoneos/Amidst.app'

    info = plistlib.loads((app / 'Info.plist').read_bytes())
    if (info['CFBundleShortVersionString'], info['CFBundleVersion']) != (version, build):
        sys.exit(f"Built {info['CFBundleShortVersionString']} ({info['CFBundleVersion']}), expected {version} ({build})")
    if not (app / 'PrivacyInfo.xcprivacy').exists():
        sys.exit('The app has no privacy manifest')
    binary = (app / 'Amidst').read_bytes()
    if b'ZOOD_SCREENSHOT_TOUR' in binary or b'familydemo' in binary:
        sys.exit('Debug tour fixtures are in the Release binary')
    if sh('lipo', '-archs', str(app / 'Amidst')) != 'arm64':
        sys.exit('The Release binary is not arm64-only')
    extensions = sorted(e.stem for e in (app / 'PlugIns').glob('*.appex'))
    if extensions != EXTENSIONS:
        sys.exit(f'Expected extensions {EXTENSIONS}, built {extensions}')
    print(f"  built {version} ({build}), minimum iOS {info['MinimumOSVersion']}, privacy manifest, no tour fixtures, "
          f"extensions {', '.join(extensions)}")

    ipas = []
    for kind in ('unsigned', 'fakesigned'):
        stage = out / kind
        sh('ditto', str(app), str(stage / 'Payload/Amidst.app'))
        copy = stage / 'Payload/Amidst.app'
        if kind == 'fakesigned':
            for ext in (copy / 'PlugIns').glob('*.appex'):
                sh('codesign', '-f', '-s', '-', '--entitlements', str(ENTITLEMENTS / f'{ext.stem}.entitlements'), str(ext))
            sh('codesign', '-f', '-s', '-', '--entitlements', str(ENTITLEMENTS / 'app.entitlements'), str(copy))
            sh('codesign', '--verify', '--deep', str(copy))
        ipa = out / f'Amidst-{version}-{kind}.ipa'
        sh('zip', '-qry', str(ipa), 'Payload', cwd=stage)
        ipas.append(ipa)
    print('  packaged ' + ', '.join(i.name for i in ipas))
    return ipas


def update_store_text(asc, version, whats_new, review_notes):
    app = asc.app()['id']
    versions = asc.get(f'/apps/{app}/appStoreVersions', limit=20)['data']
    v = next((v for v in versions if v['attributes']['versionString'] == version), None)
    if v is None:
        draft = next((v for v in versions if v['attributes']['appStoreState'] in EDITABLE
                      and v['attributes']['platform'] == 'IOS'), None)
        if draft:
            v = asc.request('PATCH', f"/appStoreVersions/{draft['id']}", json={'data': {
                'type': 'appStoreVersions', 'id': draft['id'], 'attributes': {'versionString': version}}})['data']
        else:
            v = asc.request('POST', '/appStoreVersions', json={'data': {
                'type': 'appStoreVersions', 'attributes': {'platform': 'IOS', 'versionString': version},
                'relationships': {'app': {'data': {'type': 'apps', 'id': app}}}}})['data']
    if v['attributes']['appStoreState'] not in EDITABLE:
        sys.exit(f"App Store version {version} is {v['attributes']['appStoreState']}; its text can't change.")
    for loc in asc.get(f"/appStoreVersions/{v['id']}/appStoreVersionLocalizations")['data']:
        asc.request('PATCH', f"/appStoreVersionLocalizations/{loc['id']}", json={'data': {
            'type': 'appStoreVersionLocalizations', 'id': loc['id'], 'attributes': {'whatsNew': whats_new}}})

    # App Review details: keep contact and demo-account fields from the newest version that has them.
    previous = None
    for other in versions:
        try:
            previous = asc.get(f"/appStoreVersions/{other['id']}/appStoreReviewDetail")['data']['attributes']
            break
        except Exception:
            continue
    attrs = {k: previous[k] for k in REVIEW_FIELDS if previous and previous.get(k) is not None}
    attrs['notes'] = review_notes if review_notes is not None else (previous or {}).get('notes')
    try:
        detail = asc.get(f"/appStoreVersions/{v['id']}/appStoreReviewDetail")['data']
    except Exception:
        detail = None
    if detail:
        asc.request('PATCH', f"/appStoreReviewDetails/{detail['id']}", json={'data': {
            'type': 'appStoreReviewDetails', 'id': detail['id'], 'attributes': attrs}})
    else:
        asc.request('POST', '/appStoreReviewDetails', json={'data': {'type': 'appStoreReviewDetails', 'attributes': attrs,
                    'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': v['id']}}}}})
    beta = asc.get(f'/apps/{app}/betaAppReviewDetail')['data']
    asc.request('PATCH', f"/betaAppReviewDetails/{beta['id']}", json={'data': {
        'type': 'betaAppReviewDetails', 'id': beta['id'], 'attributes': attrs}})
    print(f"  App Store {version} ({v['attributes']['appStoreState']}): What's New, App Review notes, "
          'TestFlight beta review notes set. Not submitted.')


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--notes-file', help='GitHub release notes (Markdown): what changed, what was verified, what was not')
    p.add_argument('--testers', help='TestFlight "What to Test"')
    p.add_argument('--whats-new', help="App Store What's New for this version")
    p.add_argument('--review-notes-file', help='App Review Information → Notes (kept outside the repo)')
    p.add_argument('--keep-review-notes', action='store_true', help='Reuse the previous review notes unchanged')
    p.add_argument('--skip-testflight', action='store_true', help='Only when the user opted out of TestFlight')
    p.add_argument('--check', action='store_true', help="Only report what the current version's release is missing")
    args = p.parse_args()
    version, build = project_version()

    if args.check:
        problems = check_github(version) + check_store(Client(), version, build)
        print('\n'.join(problems) or f'{version} ({build}): GitHub IPAs, TestFlight and store text all present.')
        sys.exit(1 if problems else 0)
    missing = [f for f, ok in (('--notes-file', args.notes_file), ('--whats-new', args.whats_new),
                               ('--testers', args.testers or args.skip_testflight),
                               ('--review-notes-file or --keep-review-notes', args.review_notes_file or args.keep_review_notes))
               if not ok]
    if missing:
        sys.exit('Required: ' + ', '.join(missing))
    review_notes = Path(args.review_notes_file).expanduser().read_text().strip() if args.review_notes_file else None

    # 1. Preconditions
    if sh('git', 'status', '--porcelain', '--untracked-files=no'):
        sys.exit('Commit your changes first; the release must match a pushed commit.')
    branch = sh('git', 'rev-parse', '--abbrev-ref', 'HEAD')
    sh('git', 'fetch', '-q', 'origin', branch)
    head = sh('git', 'rev-parse', 'HEAD')
    if branch != 'main' or head != sh('git', 'rev-parse', 'origin/main'):
        sys.exit('Merge to main and push first; HEAD must equal origin/main.')
    if github_assets(f'v{version}-review') is not None:
        sys.exit(f'v{version}-review already exists. Bump MARKETING_VERSION and CURRENT_PROJECT_VERSION.')
    print(f'Amidst {version} ({build}) @ {head[:7]}')

    # 2–3. IPAs
    out = Path(tempfile.mkdtemp(prefix=f'amidst-{version}-'))
    ipas = build_ipas(version, build, out)

    # 4. GitHub pre-release
    sh('gh', 'release', 'create', f'v{version}-review', *map(str, ipas), '-R', REPO, '--target', head, '--prerelease',
       '--title', f'Amidst {version} (review)', '--notes-file', args.notes_file)
    problems = check_github(version)
    if problems:
        sys.exit('\n'.join(problems))
    print(f'  GitHub pre-release v{version}-review: both IPAs attached')

    # 5. TestFlight
    if not args.skip_testflight:
        sh(sys.executable, str(ROOT / 'Tools/ship-testflight.py'), '--notes', args.testers, capture=False)

    # 6. Store text
    asc = Client()
    update_store_text(asc, version, args.whats_new, review_notes)
    problems = [] if args.skip_testflight else check_store(asc, version, build)
    if problems:
        sys.exit('\n'.join(problems))
    print(f'Released {version} ({build}). Nothing was submitted for App Review.')


if __name__ == '__main__':
    main()
