# Working style

Work autonomously. Don't stop to ask permission for routine next steps; do them and report afterward.

- Carry work through: fix what you find, build, verify (see Verification resources), commit, merge to `main` and push.
- Every push gets a GitHub release (see Releases).
- Don't end a turn with "Should I…?" when the next step is obvious. Pick the sensible default, do it, and say what you chose.
- By default, publishing a new iOS release also authorizes signing with the existing credentials and uploading to the internal Family TestFlight group. An explicit repository-only request or instruction to skip TestFlight overrides that default.
- Ask before submitting a build for App Review or production release, changing signing credentials, using existing signing credentials outside an authorized build push, messaging testers or other people, using paid services, or deleting data.
- Also ask when a request has more than one reasonable product answer and the choice changes what users see.

# Releases

Publish a GitHub release whenever you push to `main`, so testers can install what's on GitHub.

- Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` when the last release already used them.
- Release with `python3 Tools/release.py`, never step by step by hand. After the commit is on `origin/main` it builds and checks both IPAs (`Amidst-<version>-unsigned.ipa`, `Amidst-<version>-fakesigned.ipa`), creates the `v<version>-review` pre-release, uploads to TestFlight's Family group, and sets App Store What's New, App Review notes and TestFlight beta review notes. It needs `--notes-file` (GitHub notes: what changed, what was verified, what wasn't), `--testers`, `--whats-new` and `--review-notes-file` (`~/.config/amidst-stores/app-review-notes.txt`; update it first when the build changes what reviewers see) or `--keep-review-notes`.
- Finish with `python3 Tools/release.py --check`; it must report nothing missing. These are not App Store builds, and nothing is submitted for review.
- If the same push changed the Android app, also release it from the Android repo with `python3 tools/release.py` (GitHub APK + Google APK + Play), then run its `--check`.

## TestFlight and App Store screenshots

Use the scripts in `Docs/STORE_UPLOADS.md` instead of Xcode's Organizer or the App Store Connect website: `python3 Tools/ship-testflight.py --notes "…"` uploads a build to the internal "Family" group, and `python3 Tools/upload-app-store-screenshots.py` replaces the App Store screenshots from `Marketing/App Store screenshots`. Include TestFlight with each iOS release unless the user opts out. Neither script submits for App Review.

# Screenshot tours in Xcode

When the user asks you to run a screenshot tour from the Xcode assistant, make it visible in Xcode's device-interaction side panel, not only as PNG files or an HTML gallery.

- Follow the `device-interaction` skill and create a clearly named session such as **Family Locator Screenshot Tour**.
- Use the dedicated tour simulator and Debug fixtures described in `Docs/UI_TOUR.md`; never use real family data for tour captures.
- Publish scene captures through `DeviceInteractionSynthesize` so they appear in that named session. The standalone runner's file-based scene requests can drive the same installed Debug app.
- Keep the HTML gallery/ZIP as a portable companion. CLI and GitHub runs alone cannot populate Xcode's device-interaction panel.
- Report the actual side-panel coverage if tools prevent publishing the full tour. Close the session after capture to release resources.

# Notifications

Every notification names the person (their nickname if known, otherwise their @username) and says exactly what happened. Never ship a generic "New activity" or "Activity from Amidst" text.

- The words live in one place per platform: iOS `Shared/FriendNotificationText.swift` (used by the app and the `AmidstNotifications` Notification Service Extension, which decrypts the relay's push on the phone) and Android `FriendNotifications.java` with its `notify_*` strings. Keep the two in step.
- Review rule: when a change adds or changes an event a friend can cause (a new `CommType`, a new relay wake kind in `PushRelay.wakeKind`, or new behaviour for an existing one), update both notification texts in the same change. Check that the event still notifies or stays silent on purpose, and list the notification changes in the release notes.
- Never notify about denials, blocks or sharing being turned off; the requests screen promises people aren't told.

# Verification resources

- This Mac has 8 GB of RAM. Run only one simulator or emulator at a time, including across iOS and Android. Shut down the current one before starting another.
- Cold boots are not required; reusing an already-booted simulator or an Android Quick Boot snapshot is fine.
- Finish memory-heavy release optimization and stop its build service before simulator verification on this 8 GB Mac.
