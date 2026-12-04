# UI screenshot tour

An on-demand tour of the native iPhone app, modeled after [Gasket's screenshot tour](https://github.com/Emphasize5599/gasket/blob/HEAD/docs/UI_TOUR.md). Uses fictional demo accounts and the public Golden Gate Bridge landmark; no real login is required.

## Run locally

Requires macOS, Xcode 27+, an installed iOS simulator runtime, and Python 3. Select Xcode's tools with `xcode-select` if necessary.

```sh
python3 Tools/screenshot-tour.py /private/tmp/zood-ui-tour
```

The runner creates or reuses **Family Locator Screenshot Tour**, a dedicated simulator. It builds/installs Debug, captures light/dark/large-text variants, and writes:

- `index.html`: searchable screenshot gallery.
- `viewer.html`: one screen at a time; Previous/Next and left/right arrow keys.
- `light/`, `dark/`, `large-text/`: PNG screenshots.
- `manifest.json`: captured states, simulator UUID and any failures.
- `family-locator-ui-tour.zip`: portable gallery with screenshots and manifest.
- `build.log`: local build diagnostics, excluded from the ZIP.

Open `index.html` in a browser or unzip the archive anywhere. A failed capture is recorded and makes the command exit nonzero; successful captures are retained.

Useful options:

```sh
python3 Tools/screenshot-tour.py /private/tmp/zood-ui-tour --scenes safety-number,requests --variants light,large-text
python3 Tools/screenshot-tour.py /private/tmp/zood-ui-tour --no-build --derived-data /private/tmp/zood-tour-derived
```

`--device UUID` selects another simulator. Prefer the dedicated simulator: the script changes appearance/status bar temporarily and installs the Debug bundle. It does not erase the simulator. To limit memory use, it shuts down other simulators, boots the selected simulator (reusing it if it's already running), and shuts it down after capture. Run Android emulator checks separately. Relaunch without tour flags to return to normal behavior. Output files are overwritten by matching scene names; the gallery/ZIP only include the current run's captures unless `--append` is passed to retain and update a previous gallery.

## GitHub

Actions → **UI screenshot tour** → Run workflow. Download the `family-locator-ui-tour` artifact. Optionally pass a comma-separated scene list. The hosted runner must have Xcode 27+ and an iOS runtime; the workflow checks the toolchain explicitly and fails clearly if the runner image is older. Local execution is the verified route; the hosted workflow has not been exercised from this workspace.

## Coverage and isolation

Scenes: onboarding, map (one friend / enough friends to scroll the friend bar / a friend folder closed and open), friend panel (normal/two-line nickname beside the avatar/long nickname below the header/just refreshed/Refresh unsupported), inline friend and profile nickname editors, including a draft that brings an offscreen friend tile into view, inline folder rename with a wrapping draft, Account, both fitted steps of Add Friend, including the horizontal sharing choices, pending requests (photo and no location / empty), Safety Number, Timed Sharing, Settings (top/Permissions/support), blocked users (populated/empty), Delete Account. Each is captured in light, dark, and the largest text size the app supports (it caps Dynamic Type at Accessibility 1; see `maxTextSize` in `MyApp.swift`). Set `ZOOD_LEGACY_STYLE=1` to see the pre-iOS 26 look (blur material, bordered buttons) on a newer simulator. These are viewport captures; long screens scroll normally in the app. This is an explicit scene tour, not automatic discovery of every alert, system picker or menu.

Debug-only `ZOOD_SCREENSHOT_TOUR` supplies an in-memory model before loading Keychain/local accounts and skips session/location startup. Backend API calls are rejected in tour mode, controls are read-only by default, and each file-based scene request receives a unique readiness marker after presentation. This prevents screenshots of a normal login session if an incompatible build is installed. Map tiles and address lookup still use Apple services and may vary with network availability. No family data, passwords, live sharing links, or real account keys belong in the screenshots. Fixtures cannot log in or upload locations. `ZOOD_TOUR_INTERACTIVE=1` enables local UI interactions for manual verification; local friend/safety writes and backup uploads remain disabled.

Release builds ignore tour flags and contain no fixture account/view implementation. The runner requires a Debug build, even when using `--no-build`; a Release build will fail readiness rather than capture personal screens.

Add new scenes to `ScreenshotTourView` and `SCENES` in the runner as features grow. Behavioral tests and real-device background testing remain separate from screenshot review.

The `store-*` scenes place fictional friends at distinct public locations in San Francisco, New York, London, and Los Angeles. The three bridge scenes start Maya at successive points on the Golden Gate Bridge and simulate fresh fixes as she drives north. They use the ordinary friend card and map pins. The store scenes require no location permissions or account access.

## App Store gallery

The three light-mode panels are live SwiftUI scenes. On a 6.9-inch iPhone use
`store-central-park-gallery-1` through `-3`. For the wider layouts, insert
`ipad`, `duo-outer`, or `duo-inner` before the panel number. For example:

```sh
python3 Tools/screenshot-tour.py /private/tmp/amidst-ipad --device IPAD_UUID --variants light \
  --scenes store-central-park-gallery-ipad-1,store-central-park-gallery-ipad-2,store-central-park-gallery-ipad-3
```

Use a 13-inch iPad Pro for 2064 × 2752. On the Duo simulator, set the pose in Device Hub before capture.
Use `--display primary` with the device closed for 1398 × 2034 and `--display primary-1` with the device
open in portrait for 2007 × 2853. Verify the pose and resolution before exporting.
Run `swift Tools/store-gallery-flatten.swift INPUT.png OUTPUT.png` for opaque RGB output and to
clear any simulator camera overlay in the sky. The runner leaves the simulator booted (and posed) for the next
capture; pass `--shutdown` when you are done with that device. Capture the scenes again after changing the app UI
or gallery layout.

## App Store Search Results artwork

The search image uses a live SwiftUI map, people bar, and timed-sharing card over the park artwork.
Capture it in portrait on the 13-inch iPad Pro simulator and export the centered 3:2 canvas as an opaque PNG.

```sh
python3 Tools/screenshot-tour.py /private/tmp/amidst-search --device IPAD_UUID --variants light \
  --scenes store-central-park-search-artwork
swift Tools/store-gallery-flatten.swift \
  /private/tmp/amidst-search/light/store-central-park-search-artwork.png \
  /private/tmp/amidst-search/search-3840x2560.png --search
```

## Xcode side panel

When the Xcode assistant runs a tour, it also creates a named **Family Locator Screenshot Tour** device-interaction session and captures scenes through Xcode's runtime tools. This is the same side-panel presentation used by **Verify Compact Safety UI**. The assistant follows `AGENTS.md` to provide these captures; the HTML/ZIP is a portable companion.

The Python CLI and GitHub Actions do not themselves have access to Xcode's assistant-only side-panel tools. To publish an already installed tour there, start a device-interaction session on the tour simulator, launch Debug with `ZOOD_SCREENSHOT_TOUR=map`, write `{scene, token, largeText}` to the app's `Documents/tour-request.json`, wait for `tour-ready.txt` to match the unique token, then capture with `DeviceInteractionSynthesize`. Use the device-interaction skill and close the session afterward. Capture coverage in the panel must be reported accurately if a runtime tool fails.

For a supervised capture, pass `--wait-for-ready-file /private/tmp/amidst-ios-ready` to the iOS runner with a path that does not exist yet. The runner opens the fixture app and waits for that file before taking screenshots.

For Android, install the GitHub Debug APK on the dedicated `family-layout-tour` emulator. Run `python3 Tools/android-screenshot-tour.py /private/tmp/amidst-android-tour --serial emulator-5554 --wait-for-ready-file /private/tmp/amidst-android-ready` with the emulator's actual serial. It captures the fictional friend and sharing screens in both appearances and writes a ZIP.

Use `--menus` on iOS to cover the app menus, sharing flows, friend cards, settings, and onboarding without the marketing layouts. The Android ZIP now includes the same searchable gallery and single-image viewer as iOS. Both archives include a manifest with scene names and capture failures.
