# Uploading to TestFlight and the App Store

Two scripts replace Xcode's Organizer and the App Store Connect website for routine work. Neither submits
anything for App Review; that stays a manual step in App Store Connect.

| Command | What it does |
| --- | --- |
| `python3 Tools/ship-testflight.py --notes "What to test…"` | Archives a Release build, signs it for the App Store, uploads it, waits for processing, sets "What to Test", and adds it to the internal **Family** TestFlight group. |
| `python3 Tools/ship-testflight.py --dry-run` | Archives and signs locally without uploading. |
| `python3 Tools/upload-app-store-screenshots.py --dry-run` | Checks every screenshot's size and opacity and shows what would change. |
| `python3 Tools/upload-app-store-screenshots.py` | Replaces the screenshots on the editable App Store version. |

## Before a TestFlight upload

Bump `CURRENT_PROJECT_VERSION` (and `MARKETING_VERSION` when it's a new version): App Store Connect rejects a
build number it has already seen, and the script checks first.

## Screenshot slots

| App Store Connect slot | Folder in `Marketing/App Store screenshots` |
| --- | --- |
| `APP_IPHONE_61` (iPhone 6.1/6.3-inch) | `iPhone 6.3-inch` 01–03, 1206 × 2622 |
| `APP_IPAD_PRO_3GEN_129` (iPad 13-inch) | `iPad 13-inch` 01–03, 2064 × 2752 |
| `APP_IPHONE_DUO` (both Duo screens) | `iPhone Duo outer` 01–03 (1398 × 2034), then `iPhone Duo inner` 01–03 (2007 × 2853) |

New images are uploaded and processed before the old ones are removed, so a failed run never empties a slot.
The product page header and search artwork aren't handled yet: upload those in App Store Connect.

## Setup (already done on this Mac)

- **API key:** an App Store Connect team key with the App Manager role at
  `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8`, plus `~/.config/amidst-stores/config.json` with its
  issuer ID, key ID, the bundle ID and the TestFlight group name. Both stay out of the repository.
- **Signing:** the Apple account signed in to Xcode, with Apple's cloud-managed distribution certificate (as the
  Organizer does). No distribution certificate is stored on this Mac, and the App Manager key can't create one.
- **Python libraries:** `python3 -m venv ~/.local/opt/store-tools && ~/.local/opt/store-tools/bin/pip install pyjwt cryptography requests google-auth`.
  The scripts switch to that environment by themselves.

Google Play has its own script in the Android repository: `tools/ship-play.py` (see its `Docs/PLAY_REVIEW.md`).
