"""Minimal App Store Connect API client shared by Tools/ship-testflight.py and Tools/upload-app-store-screenshots.py.

Settings and keys live outside the repository, in ~/.config/amidst-stores/config.json:

    {"apple": {"issuer_id": "...", "key_id": "...", "key_path": "~/.appstoreconnect/private_keys/AuthKey_KEYID.p8",
               "bundle_id": "com.bensanzone.amidst", "testflight_group": "Family"}}

The scripts need PyJWT, cryptography and requests. They run with ~/.local/opt/store-tools/bin/python, a private
virtual environment (create it with: python3 -m venv ~/.local/opt/store-tools &&
~/.local/opt/store-tools/bin/pip install pyjwt cryptography requests google-auth).
"""
import json
import os
import sys
import time
import warnings

warnings.filterwarnings('ignore')  # urllib3/LibreSSL noise on the system Python

try:
    import jwt
    import requests
except ImportError:
    venv = os.path.expanduser('~/.local/opt/store-tools')
    # The venv's python is a symlink to the system one, so compare environments, not executables.
    if os.path.exists(venv) and os.path.realpath(sys.prefix) != os.path.realpath(venv):
        os.execv(f'{venv}/bin/python', [f'{venv}/bin/python'] + sys.argv)
    sys.exit('Missing PyJWT/requests: see the setup note at the top of Tools/appstoreconnect.py')

CONFIG = os.path.expanduser('~/.config/amidst-stores/config.json')
BASE = 'https://api.appstoreconnect.apple.com/v1'


def settings():
    with open(CONFIG) as f:
        return json.load(f)['apple']


class Client:
    def __init__(self):
        self.cfg = settings()
        self._token, self._expires = None, 0

    def key_args(self):
        """Arguments that let xcodebuild sign and upload with the same API key."""
        c = self.cfg
        return ['-authenticationKeyPath', os.path.expanduser(c['key_path']),
                '-authenticationKeyID', c['key_id'], '-authenticationKeyIssuerID', c['issuer_id']]

    def _headers(self):
        now = int(time.time())
        if now > self._expires - 60:
            with open(os.path.expanduser(self.cfg['key_path'])) as f:
                key = f.read()
            self._expires = now + 1100
            self._token = jwt.encode({'iss': self.cfg['issuer_id'], 'iat': now, 'exp': self._expires,
                                      'aud': 'appstoreconnect-v1'}, key, algorithm='ES256',
                                     headers={'kid': self.cfg['key_id']})
        return {'Authorization': f'Bearer {self._token}'}

    def request(self, method, path, **kwargs):
        url = path if path.startswith('http') else BASE + path
        for attempt in range(4):
            r = requests.request(method, url, headers=self._headers(), timeout=60, **kwargs)
            if r.status_code in (429, 500, 502, 503) and attempt < 3:
                time.sleep(5 * (attempt + 1))
                continue
            if r.status_code >= 400:
                raise RuntimeError(f'{method} {path} -> {r.status_code}: {r.text[:800]}')
            return r.json() if r.text else {}

    def get(self, path, **params):
        return self.request('GET', path, params=params)

    def app(self):
        data = self.get('/apps', **{'filter[bundleId]': self.cfg['bundle_id']})['data']
        if not data:
            raise RuntimeError(f"No App Store Connect app with bundle ID {self.cfg['bundle_id']}")
        return data[0]
